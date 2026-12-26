-- Each completion records its run once. Looking at Today should not need a
-- window over all earlier days. Only the current day can be answered through
-- the RPC. Backdated imports must recompute the same groups before cutover.
alter table tw_private.days add column run_length integer not null default 0
  check (run_length >= 0);

with completed as (
  select pair, day, day - (row_number() over (partition by pair order by day))::integer as anchor
  from tw_private.days where completed_at is not null
), numbered as (
  select pair, day, row_number() over (partition by pair,anchor order by day)::integer as n
  from completed
)
update tw_private.days d set run_length = n.n
from numbered n where d.pair = n.pair and d.day = n.day;

create function tw_private.record_completion() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  new.run_length := case when new.completed_at is null then 0 else
    1 + coalesce((select d.run_length from tw_private.days d
      where d.pair = new.pair and d.day = new.day - 1 and d.completed_at is not null),0)
    end;
  return new;
end
$$;
revoke all on function tw_private.record_completion() from public, anon, authenticated, service_role;
create trigger count_mutual_days before insert or update of completed_at on tw_private.days
for each row execute function tw_private.record_completion();

create or replace function tw_private.streak(k uuid, today date) returns int
language sql stable set search_path = '' as $$
  select coalesce((
    select run_length from tw_private.days
    where pair = k and completed_at is not null and day between today - 1 and today
    order by day desc limit 1
  ),0)
$$;
revoke all on function tw_private.streak(uuid,date) from public,anon,authenticated,service_role;

-- Resolve a bounded page in one set. Membership is checked under the pair
-- lock by route. The two authored joins below also require a mutual day.
create or replace function tw_private.history_page(p tw_private.pairs, u uuid, arg jsonb)
returns jsonb language sql stable set search_path = '' as $$
  with page as materialized (
    select c.day, c.prompt, fav.person is not null as saved
    from tw_private.days c
    left join tw_private.favourites fav on fav.pair=c.pair and fav.day=c.day and fav.person=u
    where u in (p.first_id,p.second_id) and p.ended_at is null
      and c.pair=p.id and c.completed_at is not null
      and c.day < coalesce(nullif(arg->>'before','')::date,'infinity'::date)
      and (coalesce(arg->>'favourites','') <> 'true' or fav.person is not null)
      and (coalesce(arg->>'query','') = '' or exists (
          select from tw_private.prompts q where q.id=c.prompt
            and strpos(lower(q.question),lower(left(arg->>'query',120)))>0)
        or exists (
          select from tw_private.notes n where n.pair=p.id and n.day=c.day
            and strpos(lower(n.body),lower(left(arg->>'query',120)))>0))
    order by c.day desc limit 21
  ), letters as (
    select c.day, jsonb_build_object(
      'id',c.day,'prompt',q.id,'question',q.question,
      'reset',tw_private.iso((c.day+1)::timestamp at time zone p.zone),
      'state','revealed',
      'mine',jsonb_build_object('text',a.body,'voice',a.has_voice,'reaction',a.reaction),
      'theirs',jsonb_build_object('text',b.body,'voice',b.has_voice,'reaction',b.reaction),
      'favourite',c.saved,'skipRequested',false,'partnerSkip',false
    ) as letter
    from (select * from page order by day desc limit 20) c
    join tw_private.prompts q on q.id=c.prompt
    join tw_private.notes a on a.pair=p.id and a.day=c.day and a.author=u
    join tw_private.notes b on b.pair=p.id and b.day=c.day
      and b.author=case when u=p.first_id then p.second_id else p.first_id end
  )
  select jsonb_strip_nulls(jsonb_build_object(
    'pairId',p.id,
    'memories',coalesce(jsonb_agg(letter order by day desc),'[]'::jsonb),
    'next',case when (select count(*) from page)>20 then min(day) end
  )) from letters
$$;
revoke all on function tw_private.history_page(tw_private.pairs,uuid,jsonb)
  from public, anon, authenticated, service_role;
