-- Optional rehearsal in an empty staging project, separate from the app
-- migrations. A trusted worker must create the private bucket via Storage.
-- The policy never writes to managed tables or trusts client path metadata.
do $$
begin
  if not exists (
    select from storage.buckets where id = 'twogether-voice-v1' and public is false
  ) or not exists (
    select from pg_catalog.pg_class
    where oid = 'storage.objects'::regclass and relrowsecurity
  ) or to_regprocedure('storage.allow_only_operation(text)') is null then
    raise exception 'Private bucket, object RLS and operation-aware Storage required';
  end if;
end $$;

-- The importer reserves a random path, uploads without overwrite, then records
-- the returned object identity and verification timestamp in one transaction.
create table tw_private.voice_archive (
  pair uuid not null,
  day date not null,
  author uuid not null,
  object_path text not null unique default ('v1/' || gen_random_uuid()::text || '.m4a'),
  object_id uuid unique,
  verified_at timestamptz,
  primary key (pair, day, author),
  foreign key (pair, day, author) references tw_private.clips on delete cascade,
  check ((object_id is null) = (verified_at is null)),
  check (object_path ~ '^v1/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}[.]m4a$')
);
alter table tw_private.voice_archive enable row level security;
revoke all on tw_private.voice_archive from public,anon,authenticated,service_role;

create function tw_private.may_hear(object_key uuid, path text) returns boolean
language sql stable security definer set search_path='' as $$
  select exists (
    select from tw_private.voice_archive v
    join tw_private.pairs p on p.id=v.pair and p.ended_at is null
    join tw_private.members one on one.pair=p.id and one.person=p.first_id
    join tw_private.members two on two.pair=p.id and two.person=p.second_id
    join tw_private.days d on d.pair=p.id and d.day=v.day and d.completed_at is not null
    join tw_private.notes a on a.pair=p.id and a.day=v.day and a.author=p.first_id
    join tw_private.notes b on b.pair=p.id and b.day=v.day and b.author=p.second_id
    where v.object_id=object_key and v.object_path=path and v.verified_at is not null
      and ((v.author=p.first_id and a.has_voice) or (v.author=p.second_id and b.has_voice))
      and (select auth.uid()) in (p.first_id,p.second_id)
      and not exists (select from tw_private.deletion_requests where person in (p.first_id,p.second_id))
      and exists (select from storage.buckets where id='twogether-voice-v1' and public is false)
  )
$$;
revoke all on function tw_private.may_hear(uuid,text) from public,anon,authenticated,service_role;
grant execute on function tw_private.may_hear(uuid,text) to authenticated;

-- Restrictive rules also constrain broad permissive policies. Only a private,
-- authenticated download may read this bucket. Never list, sign, or mutate.
create policy tw_voice_get on storage.objects for select to authenticated
  using (bucket_id='twogether-voice-v1');
create policy tw_voice_boundary on storage.objects as restrictive for select to authenticated
  using (bucket_id <> 'twogether-voice-v1' or (
    (select storage.allow_only_operation('storage.object.get_authenticated'))
    and tw_private.may_hear(id,name)
  ));
create policy tw_voice_no_anon on storage.objects as restrictive for all to anon
  using (bucket_id <> 'twogether-voice-v1') with check (bucket_id <> 'twogether-voice-v1');
create policy tw_voice_no_upload on storage.objects as restrictive for insert to authenticated
  with check (bucket_id <> 'twogether-voice-v1');
create policy tw_voice_no_change on storage.objects as restrictive for update to authenticated
  using (bucket_id <> 'twogether-voice-v1') with check (bucket_id <> 'twogether-voice-v1');
create policy tw_voice_no_delete on storage.objects as restrictive for delete to authenticated
  using (bucket_id <> 'twogether-voice-v1');
