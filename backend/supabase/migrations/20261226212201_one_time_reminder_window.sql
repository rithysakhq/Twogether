-- A one-time opt-in reminder is local to the device. No jobs, device tokens
-- or reminder preferences are stored here. Return a bounded delivery window
-- only for the active caller's own unanswered question.
alter function tw_private.route(text,jsonb) rename to snapshot_action;
revoke all on function tw_private.snapshot_action(text,jsonb) from public,anon,authenticated,service_role;

create function tw_private.route(op text, arg jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  current_state jsonb;
  local_zone text;
  wanted integer;
  quiet_start integer;
  quiet_end integer;
  current_instant timestamptz;
  boundary timestamptz;
  fire_at timestamptz;
  stop_at timestamptz;
begin
  if op is distinct from 'reminder' then
    return tw_private.snapshot_action(op,arg);
  end if;
  current_state := tw_private.snapshot_action('state','{}'::jsonb);
  if current_state ? 'error' then return current_state; end if;
  if jsonb_typeof(arg) is distinct from 'object'
     or not current_state ? 'pair'
     or current_state#>>'{pair,id}' is distinct from arg->>'pair' then
    return '{"error":"pair_changed"}';
  end if;
  if current_state#>>'{today,id}' is distinct from arg->>'day'
     or current_state#>>'{today,prompt}' is distinct from arg->>'prompt'
     or current_state#>>'{today,state}' is distinct from 'open' then
    return '{"error":"day_changed"}';
  end if;
  local_zone := arg->>'zone';
  if not exists(select from pg_timezone_names where name=local_zone and (name='UTC' or name like '%/%')) then
    return '{"error":"timezone"}';
  end if;
  if exists (select from unnest(array['minute','quietFrom','quietUntil']) k
             where coalesce(arg->>k,'') !~ '^[0-9]{1,4}$') then
    return '{"error":"reminder_time"}';
  end if;
  wanted := (arg->>'minute')::int;
  quiet_start := (arg->>'quietFrom')::int;
  quiet_end := (arg->>'quietUntil')::int;
  if greatest(wanted,quiet_start,quiet_end)>1439 or quiet_start=quiet_end then
    return '{"error":"reminder_time"}';
  end if;
  if mod(wanted-quiet_start+1440,1440) < mod(quiet_end-quiet_start+1440,1440) then
    return '{"error":"quiet_hours"}';
  end if;

  current_instant := tw_private.instant();
  boundary := (current_state#>>'{today,reset}')::timestamptz;
  -- Search actual instants across a DST transition. Missing wall minutes are
  -- never normalized into quiet hours. A repeated hour matches once, first.
  with minutes as materialized (
    select tick, extract(hour from tick at time zone local_zone)::int*60
                 + extract(minute from tick at time zone local_zone)::int as m
    from generate_series(date_trunc('minute',current_instant) + interval '1 minute',
                         least(boundary - interval '1 minute',current_instant + interval '27 hours'),
                         interval '1 minute') tick
  ), first_possible as (
    select min(tick) as reminder from minutes where m=wanted and tick>=current_instant+interval '30 seconds'
  )
  select reminder, least(boundary, reminder+interval '1 hour',
    (select min(tick) from minutes where tick>reminder
     and mod(m-quiet_start+1440,1440)<mod(quiet_end-quiet_start+1440,1440)))
    into fire_at,stop_at from first_possible;
  if fire_at is null then return '{"error":"reminder_time"}'; end if;
  return jsonb_build_object('pairId',arg->>'pair','day',arg->>'day','prompt',arg->>'prompt',
         'fireAt',tw_private.iso(fire_at),'validUntil',tw_private.iso(stop_at),
         'reset',tw_private.iso(boundary),'zone',local_zone);
end $$;
revoke all on function tw_private.route(text,jsonb) from public,anon,authenticated,service_role;
grant execute on function tw_private.route(text,jsonb) to authenticated;
create or replace function public.together_v1(op text, arg jsonb default '{}'::jsonb)
returns jsonb language sql security invoker set search_path='' as $$
  select tw_private.route(op,arg)
$$;
revoke all on function public.together_v1(text,jsonb) from public,anon,service_role;
grant execute on function public.together_v1(text,jsonb) to authenticated;
