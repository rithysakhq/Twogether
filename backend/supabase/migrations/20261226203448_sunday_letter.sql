-- A new history projection reuses the existing authenticated pair lock. The
-- editor gets only the reader's own text. No partner reply or voice data can
-- be added to a letter automatically.
alter function tw_private.history_page(tw_private.pairs,uuid,jsonb) rename to history_list;
revoke all on function tw_private.history_list(tw_private.pairs,uuid,jsonb)
  from public, anon, authenticated, service_role;

create function tw_private.history_page(p tw_private.pairs, u uuid, arg jsonb)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  anchor date;
  today date;
  monday date;
  entries jsonb;
begin
  if not arg ? 'sunday' then
    return tw_private.history_list(p,u,arg);
  end if;
  if p.ended_at is not null or u not in (p.first_id,p.second_id)
     or p.id::text is distinct from arg->>'pair' then
    return '{"error":"pair_changed"}';
  end if;
  today := (tw_private.instant() at time zone p.zone)::date;
  if arg->>'sunday'='this' then anchor := today;
  elsif arg->>'sunday'='previous' then anchor := today-7;
  elsif arg->>'sunday' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
    anchor := (arg->>'sunday')::date;
    if anchor > today then return '{"error":"day_changed"}'; end if;
  else return '{"error":"invalid"}';
  end if;
  monday := anchor - (extract(isodow from anchor)::int - 1);

  select coalesce(jsonb_agg(jsonb_build_object(
      'day', d.day, 'question', q.question, 'text', a.body, 'voice', a.has_voice
    ) order by d.day), '[]'::jsonb)
    into entries
    from tw_private.days d
    join tw_private.prompts q on q.id=d.prompt
    join tw_private.favourites f on f.pair=d.pair and f.day=d.day and f.person=u
    join tw_private.notes a on a.pair=d.pair and a.day=d.day and a.author=u
    join tw_private.notes b on b.pair=d.pair and b.day=d.day
      and b.author=case when u=p.first_id then p.second_id else p.first_id end
    where d.pair=p.id and d.completed_at is not null
      and d.day between monday and least(monday+6,today);
  return jsonb_build_object('pairId',p.id,'author',u,'ending',monday+6,'entries',entries);
end $$;
revoke all on function tw_private.history_page(tw_private.pairs,uuid,jsonb)
  from public,anon,authenticated,service_role;
