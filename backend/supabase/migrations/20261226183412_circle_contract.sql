-- Only this schema's private entry point has elevated rights. PostgREST sees one
-- invoker wrapper. The trusted identity comes exclusively from auth.uid().
create function tw_private.instant() returns timestamptz language sql stable
set search_path = '' as $$ select statement_timestamp() $$;

create function tw_private.iso(t timestamptz) returns text language sql immutable
set search_path = '' as $$ select to_char(t at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"') $$;

create function tw_private.question_id(k uuid, d date) returns text language sql stable
set search_path = '' as $$
    select id from tw_private.prompts
    where ordinal = mod(mod((d - date '2026-01-01') + get_byte(uuid_send(k),0), 72) + 72, 72)
$$;

create function tw_private.allow_attempt(u uuid, task text, at_time timestamptz)
returns boolean language plpgsql set search_path = '' as $$
declare used int;
begin
    insert into tw_private.attempts as a (actor,purpose,start_at,attempts)
    values (u,task,at_time,1)
    on conflict (actor,purpose) do update set
        attempts = case when a.start_at <= at_time - interval '15 minutes' then 1 else least(a.attempts+1,100) end,
        start_at = case when a.start_at <= at_time - interval '15 minutes' then at_time else a.start_at end
    returning attempts into used;
    return used <= case when task='invite' then 5 else 12 end;
end $$;

create function tw_private.streak(k uuid, today date) returns int language sql stable
set search_path = '' as $$
    with days as (
        select day, max(day) over () as latest, row_number() over (order by day desc) as n
        from tw_private.days where pair = k and completed_at is not null and day <= today
    )
    select count(*)::int from days where latest >= today-1 and latest - day = n-1
$$;

-- The other person's row is joined only when the transaction already marked
-- both contributions complete. The same projection serves Today and Memories.
create function tw_private.card(p tw_private.pairs, d date, u uuid)
returns jsonb language sql stable set search_path = '' as $$
    select jsonb_strip_nulls(jsonb_build_object(
        'id', d, 'prompt', q.id, 'question', q.question,
        'reset', tw_private.iso((d+1)::timestamp at time zone p.zone),
        'state', case when mutual then 'revealed' when skip_one and skip_two then 'skipped'
                      when a.author is not null then 'waiting' else 'open' end,
        'mine', case when a.author is not null then jsonb_build_object(
            'text', a.body, 'voice', a.has_voice, 'reaction', a.reaction) end,
        'theirs', case when mutual then jsonb_build_object(
            'text', b.body, 'voice', b.has_voice, 'reaction', b.reaction) end,
        'favourite', f.person is not null and mutual,
        'skipRequested', coalesce(case when p.first_id=u then skip_one else skip_two end,false),
        'partnerSkip', coalesce(case when p.first_id=u then skip_two else skip_one end,false)
    ))
    from (select 1) base
    left join tw_private.days c on c.pair=p.id and c.day=d
    join tw_private.prompts q on q.id=coalesce(c.prompt,tw_private.question_id(p.id,d))
    left join tw_private.notes a on a.pair=p.id and a.day=d and a.author=u
    left join tw_private.notes b on b.pair=p.id and b.day=d and b.author<>u and c.completed_at is not null
    left join tw_private.favourites f on f.pair=p.id and f.day=d and f.person=u
    cross join lateral (select a.author is not null and b.author is not null as mutual) visible
    where u in (p.first_id,p.second_id) and p.ended_at is null
$$;

create function tw_private.history_page(p tw_private.pairs, u uuid, arg jsonb)
returns jsonb language sql stable set search_path = '' as $$
    with page as (
        select c.day, row_number() over (order by c.day desc) as n
        from tw_private.days c join tw_private.prompts q on c.prompt=q.id
        where c.pair=p.id and c.completed_at is not null
          and c.day < coalesce(nullif(arg->>'before','')::date,'infinity'::date)
          and (coalesce(arg->>'favourites','') <> 'true' or exists (
              select from tw_private.favourites f where f.pair=p.id and f.day=c.day and f.person=u))
          and (coalesce(arg->>'query','')='' or
              strpos(lower(q.question), lower(left(arg->>'query',120)))>0 or exists (
                  select from tw_private.notes n where n.pair=p.id and n.day=c.day
                  and strpos(lower(n.body),lower(left(arg->>'query',120)))>0))
        order by c.day desc limit 21
    )
    select jsonb_strip_nulls(jsonb_build_object(
        'pairId', p.id,
        'memories', coalesce(jsonb_agg(tw_private.card(p,day,u) order by day desc)
            filter (where n<=20),'[]'::jsonb),
        'next', case when count(*)>20 then min(day) filter (where n<=20) end
    )) from page
$$;

create function tw_private.route(op text, arg jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
    u uuid := auth.uid();
    t timestamptz := tw_private.instant();
    me tw_private.people;
    p tw_private.pairs;
    other uuid;
    partner_name text;
    invitation jsonb;
    code text;
    digest bytea;
    target date;
    today date;
    q text;
    body text;
    audio bytea;
    n tw_private.notes;
    card tw_private.days;
    next_vote boolean;
    err_day constant jsonb := '{"error":"day_changed"}';
    err_pair constant jsonb := '{"error":"pair_changed"}';
    err_locked constant jsonb := '{"error":"locked"}';
begin
    if u is null or not exists(select from auth.users where id=u)
        or exists(select from tw_private.deletion_requests where person=u) then
        return '{"error":"signed_out"}';
    end if;
    if op is null or jsonb_typeof(arg) is distinct from 'object'
       or op not in ('state','profile','invite','cancelInvite','join','answer','skip',
                     'history','react','favourite','unpair','delete','export','audio') then
        return '{"error":"invalid"}';
    end if;
    insert into tw_private.people(id) values (u) on conflict do nothing;
    -- Resolve an invitation before taking locks, then validate it again inside
    -- the locked section. Sort lock acquisition to make reciprocal joins safe.
    if op='join' then
        if not tw_private.allow_attempt(u,op,t) then return '{"error":"slow_down"}'; end if;
        code := upper(regexp_replace(coalesce(arg->>'code',''),'[[:space:]-]','','g'));
        digest := sha256(convert_to(code,'UTF8'));
        select owner_id into other from tw_private.invitations where code_hash=digest and expires_at>t;
        if other is null then return '{"error":"expired"}'; end if;
        if other=u then return '{"error":"self"}'; end if;
        perform from tw_private.people where id in (u,other) order by id for update;
        if not exists (select from tw_private.invitations
            where owner_id=other and code_hash=digest and expires_at>t) then
            return '{"error":"expired"}';
        end if;
        if exists (select from tw_private.members where person in (u,other)) then
            return '{"error":"already_paired"}';
        end if;
        if exists(select from tw_private.people where id in (u,other) and name='') then
            return '{"error":"name_required"}';
        end if;
        insert into tw_private.pairs(first_id,second_id,zone,since)
            select other,u,zone,t from tw_private.people where id=other returning * into p;
        insert into tw_private.members(person,pair) values (u,p.id),(other,p.id);
        delete from tw_private.invitations where owner_id in (u,other);
    elsif op in ('profile','invite','cancelInvite','delete','unpair') then
        perform from tw_private.people where id=u for update;
    end if;
    if op='profile' then
        if char_length(btrim(coalesce(arg->>'name',''))) not between 1 and 48
            or (arg->>'name') ~ '[[:cntrl:]]' then return '{"error":"name_required"}'; end if;
        if arg ? 'zone' and not exists(select from pg_timezone_names
            where name=arg->>'zone' and (name='UTC' or name like '%/%')) then
            return '{"error":"timezone"}';
        end if;
        update tw_private.people set name=btrim(arg->>'name'),zone=coalesce(arg->>'zone',zone) where id=u;
    end if;
    select * into me from tw_private.people where id=u;
    select r.* into p from tw_private.members m join tw_private.pairs r on r.id=m.pair
        where m.person=u and u in (r.first_id,r.second_id) and r.ended_at is null for update of r;
    if p.id is not null then
        other := case when u=p.first_id then p.second_id else p.first_id end;
        select a.name into partner_name from tw_private.people a join tw_private.members m on a.id=m.person
            where m.pair=p.id and a.id=other;
        if partner_name is null then p.id := null; end if;
    end if;
    if op not in ('state','profile','join','invite','cancelInvite','delete','export')
        and (p.id is null or p.id::text is distinct from arg->>'pair') then return err_pair; end if;

    if op='invite' then
        if p.id is not null then return '{"error":"already_paired"}'; end if;
        if me.name='' then return '{"error":"name_required"}'; end if;
        if not tw_private.allow_attempt(u,op,t) then return '{"error":"slow_down"}'; end if;
        code := upper(left(replace(gen_random_uuid()::text,'-',''),10));
        insert into tw_private.invitations(owner_id,code_hash,expires_at)
            values (u,sha256(convert_to(code,'UTF8')),t+interval '24 hours')
            on conflict (owner_id) do update set code_hash=excluded.code_hash,expires_at=excluded.expires_at;
        invitation := jsonb_build_object('code',code,'expires',tw_private.iso(t+interval '24 hours'));
    elsif op='cancelInvite' then
        delete from tw_private.invitations where owner_id=u;
    elsif op='delete' then
        if arg->>'confirm' is distinct from u::text or p.id::text is distinct from arg->>'pair'
        then return err_pair; end if;
        insert into tw_private.deletion_requests(person,requested_at) values (u,t);
        delete from tw_private.people where id=u;
        return '{"deletionRequested":true}';
    elsif op='unpair' then
        if arg->>'confirm' is distinct from u::text then return '{"error":"confirmation"}'; end if;
        update tw_private.pairs set ended_at=t where id=p.id;
        delete from tw_private.members where pair=p.id;
        p.id := null;
    elsif op='export' then
        if arg->>'confirm' is distinct from u::text then return '{"error":"confirmation"}'; end if;
        return jsonb_build_object('version',1,'name',me.name,'zone',me.zone,
            'entries',coalesce((select jsonb_agg(jsonb_build_object(
                'day',a.day,'question',b.question,'text',a.body,'voice',a.has_voice) order by a.day desc)
                from tw_private.notes a join tw_private.days c on c.pair=a.pair and c.day=a.day
                join tw_private.prompts b on b.id=c.prompt
                where a.author=u and a.pair=p.id),'[]'::jsonb));
    end if;

    if p.id is null then
        return jsonb_strip_nulls(jsonb_build_object('me',jsonb_build_object('id',u,'name',me.name,
            'zone',me.zone),'invite',invitation));
    end if;
    today := (t at time zone p.zone)::date;
    if op='history' then return tw_private.history_page(p,u,arg); end if;
    if op in ('answer','skip','react','favourite','audio') then
        if coalesce(arg->>'day','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return err_day; end if;
        target := (arg->>'day')::date;
        if op in ('answer','skip') then
            q := tw_private.question_id(p.id,today);
            if target<>today or arg->>'prompt' is distinct from q then return err_day; end if;
            insert into tw_private.days(pair,day,prompt) values (p.id,today,q) on conflict do nothing;
        end if;
        select * into card from tw_private.days where pair=p.id and day=target;
        if not found then return err_locked; end if;
        if op in ('react','favourite','audio') and card.completed_at is null then return err_locked; end if;
        if op='answer' then
            if card.skip_one and card.skip_two then return '{"error":"skipped"}'; end if;
            body := regexp_replace(coalesce(arg->>'text',''),'^[[:space:]]+|[[:space:]]+$','','g');
            if arg ? 'audio' then
                if length(arg->>'audio')>699052 then return '{"error":"audio_invalid"}'; end if;
                audio := decode(arg->>'audio','base64');
                if octet_length(audio) not between 16 and 524288
                    or substring(audio from 5 for 4)<>convert_to('ftyp','UTF8') then
                    return '{"error":"audio_invalid"}';
                end if;
            end if;
            if (body='' and audio is null) or char_length(body)>1500 then return '{"error":"length"}'; end if;
            select * into n from tw_private.notes where pair=p.id and day=target and author=u;
            if found then
                if n.body<>body or n.has_voice<>(audio is not null) or (audio is not null and not exists(
                    select from tw_private.clips where pair=p.id and day=target and author=u and bytes=audio))
                then return '{"error":"already_sent"}'; end if;
            else
                insert into tw_private.notes(pair,day,author,body,has_voice)
                    values (p.id,target,u,body,audio is not null);
                if audio is not null then
                    insert into tw_private.clips(pair,day,author,bytes) values (p.id,target,u,audio);
                end if;
                update tw_private.days set skip_one=false,skip_two=false,
                    completed_at=case when exists(select from tw_private.notes
                        where pair=p.id and day=target and author=other) then t end
                    where pair=p.id and day=target;
            end if;
        elsif op='skip' then
            if (card.skip_one and card.skip_two) or exists(select from tw_private.notes
                where pair=p.id and day=target) then return '{"error":"skip_closed"}'; end if;
            next_vote := coalesce(arg->>'enabled','true')='true';
            update tw_private.days
                set skip_one=case when u=p.first_id then next_vote else skip_one end,
                    skip_two=case when u=p.second_id then next_vote else skip_two end
                where pair=p.id and day=target;
        elsif op='react' then
            if coalesce(arg->>'reaction','') not in ('','heart','talk','smile') then
                return '{"error":"invalid"}';
            end if;
            update tw_private.notes set reaction=nullif(arg->>'reaction','')
                where pair=p.id and day=target and author=other;
        elsif op='favourite' then
            if arg->>'enabled'='true' then
                insert into tw_private.favourites(pair,day,person) values (p.id,target,u) on conflict do nothing;
            else
                delete from tw_private.favourites where pair=p.id and day=target and person=u;
            end if;
        elsif op='audio' then
            select bytes into audio from tw_private.clips where pair=p.id and day=target
                and author=case when arg->>'speaker'='mine' then u else other end;
            if not found then return err_locked; end if;
            return jsonb_build_object('audio',replace(encode(audio,'base64'),chr(10),''));
        end if;
    end if;

    return jsonb_build_object('me',jsonb_build_object('id',u,'name',me.name,'zone',me.zone),
        'pair',jsonb_build_object('id',p.id,'partner',partner_name,'zone',p.zone,
            'since',tw_private.iso(p.since),'streak',tw_private.streak(p.id,today)),
        'today',tw_private.card(p,today,u));
exception
    when invalid_datetime_format or datetime_field_overflow or invalid_parameter_value
        then return '{"error":"invalid"}';
end $$;

revoke all on all functions in schema tw_private from public, anon, authenticated, service_role;
grant usage on schema tw_private to authenticated;
grant execute on function tw_private.route(text,jsonb) to authenticated;
create function public.together_v1(op text, arg jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path = '' as $$
    select tw_private.route(op,arg)
$$;
revoke all on function public.together_v1(text,jsonb) from public, anon, service_role;
grant execute on function public.together_v1(text,jsonb) to authenticated;
