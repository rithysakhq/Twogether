-- The revision is random and unrelated to the redeemable code. A second
-- session can retire an old display without acquiring the original secret.
alter table tw_private.invitations add column revision uuid not null default gen_random_uuid();

-- An incomplete historical pair has no read rights. Release the remaining
-- membership on resume, preserving the relationship and all archived rows.
-- New pairs always create both membership rows in one transaction.
create function tw_private.retire_incomplete(actor uuid)
returns void language plpgsql security invoker set search_path='' as $$
declare
  broken tw_private.pairs;
begin
  select p.* into broken from tw_private.members m
    join tw_private.pairs p on p.id=m.pair
    where m.person=actor and (
      p.ended_at is not null or actor not in (p.first_id,p.second_id)
      or not exists (select from tw_private.members other where other.pair=p.id
                     and other.person=case when actor=p.first_id then p.second_id else p.first_id end)
    ) for update of p;
  if not found then return; end if;

  if actor not in (broken.first_id,broken.second_id) then
    delete from tw_private.members where pair=broken.id and person=actor;
  else
    update tw_private.pairs set ended_at=coalesce(ended_at,tw_private.instant()) where id=broken.id;
    delete from tw_private.members where pair=broken.id;
  end if;
end $$;
revoke all on function tw_private.retire_incomplete(uuid) from public,anon,authenticated,service_role;

create or replace function tw_private.route(op text, arg jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  u uuid := auth.uid();
  result jsonb;
  k uuid;
  lang text;
  current_visit date;
  requested date;
  today date;
  translated text;
  entries jsonb;
  active_revision uuid;
begin
  -- Keep the same lock order for profile changes and relationship changes.
  if u is not null and op in ('invite','cancelInvite','language') then
    perform from tw_private.people where id=u for update;
  end if;
  if u is not null and op in ('state','invite','profile','join') then
    perform tw_private.retire_incomplete(u);
  end if;
  if op in ('invite','cancelInvite') and arg ? 'expected' then
    select revision into active_revision from tw_private.invitations
      where owner_id=u and expires_at>tw_private.instant();
    if arg->>'expected' is distinct from coalesce(active_revision::text,'') then
      return '{"error":"invite_changed"}';
    end if;
  end if;
  result := tw_private.locked_action(case when op in ('language','visit') then 'state' else op end, arg);
  if result ? 'error' or result ? 'deletionRequested' or op='audio' or result ? 'memories' then
    return result;
  end if;

  if op='language' then
    if coalesce(arg->>'language','') not in ('es','en') then return '{"error":"invalid"}'; end if;
    update tw_private.people set question_language=arg->>'language' where id=u;
  end if;
  select question_language into lang from tw_private.people where id=u;

  if result ? 'entries' then
    if lang='es' then
      select coalesce(jsonb_agg(jsonb_set(entry,'{question}',to_jsonb(coalesce(q.spanish,entry->>'question')))
              order by ord),'[]'::jsonb) into entries
        from jsonb_array_elements(result->'entries') with ordinality e(entry,ord)
        left join tw_private.prompts q on q.question=entry->>'question';
      result := jsonb_set(result,'{entries}',entries);
    end if;
    return result;
  end if;

  k := (result#>>'{pair,id}')::uuid;
  if k is not null then
    select visit_day into current_visit from tw_private.pairs where id=k and ended_at is null;
  end if;
  if k is null and result ? 'me' then
    if result ? 'invite' then
      update tw_private.invitations set revision=gen_random_uuid() where owner_id=u
        returning revision into active_revision;
      result := jsonb_set(result,'{invite,id}',to_jsonb(active_revision));
    else
      select revision into active_revision from tw_private.invitations
        where owner_id=u and expires_at>tw_private.instant();
    end if;
    if active_revision is not null then
      result := jsonb_set(result,'{invitationId}',to_jsonb(active_revision));
    end if;
  end if;
  if op='visit' then
    if k is null or k::text is distinct from arg->>'pair' then return '{"error":"pair_changed"}'; end if;
    if jsonb_typeof(arg->'visit') is distinct from 'string' or
       jsonb_typeof(arg->'expected') is distinct from 'string' then return '{"error":"invalid"}'; end if;
    if arg->>'visit' <> '' then
      if arg->>'visit' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return '{"error":"visit_date"}'; end if;
      requested := (arg->>'visit')::date;
      today := (result#>>'{today,id}')::date;
      if requested < today then return '{"error":"visit_date"}'; end if;
    end if;
    if coalesce(current_visit::text,'') <> arg->>'expected' and requested is distinct from current_visit then
      return '{"error":"visit_changed"}';
    end if;
    update tw_private.pairs set visit_day=requested where id=k;
    current_visit := requested;
  end if;

  if current_visit is not null then
    result := jsonb_set(result,'{pair,visit}',to_jsonb(current_visit));
  end if;
  if lang='es' then
    result := jsonb_set(result,'{me,language}',to_jsonb(lang));
    if k is not null then
      select spanish into translated from tw_private.prompts where id=result#>>'{today,prompt}';
      result := jsonb_set(result,'{today,question}',to_jsonb(translated));
    end if;
  end if;
  return result;
exception when invalid_datetime_format or datetime_field_overflow then
  return '{"error":"visit_date"}';
end $$;
revoke all on function tw_private.route(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function tw_private.route(text,jsonb) to authenticated;
