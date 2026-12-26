import assert from "node:assert/strict"
import { readFile, readdir } from "node:fs/promises"
import { test } from "node:test"
import { openCluster } from "../local/cluster.mjs"

// Local substitute only. These tables and operation names model Storage RLS.
// There is no object network, service key, signed URL or hosted database here.
const storage = `
  create schema storage;
  create table storage.buckets (id text primary key, public boolean not null);
  create table storage.objects (id uuid primary key default gen_random_uuid(),
    name text not null, bucket_id text not null references storage.buckets,
    unique(bucket_id,name));
  alter table storage.objects enable row level security;
  create function storage.allow_only_operation(wanted text) returns boolean
    language sql stable set search_path='' as $$
      select coalesce(current_setting('tw_test.operation',true)=wanted,false)
    $$;
  grant usage on schema storage to authenticated,anon;
  grant select,update,insert,delete on storage.objects to authenticated,anon;
  create policy deliberately_broad_fixture on storage.objects for all
    to authenticated,anon using (true) with check (true);
`
const get = "storage.object.get_authenticated"

test("archived audio requires verified private storage, current members and the exact download operation", async () => {
  const db = await openCluster()
  const { call, pool, userFor } = db
  try {
    const directory = new URL("../storage-review/supabase/migrations/", import.meta.url)
    const [file] = (await readdir(directory)).filter(x => x.endsWith("_private_voice_reads.sql"))
    const policy = await readFile(new URL(file, directory), "utf8")
    await pool.query(storage)
    await assert.rejects(pool.query(policy), /Private bucket/)
    await pool.query("insert into storage.buckets values ('twogether-voice-v1',true), ('other',false)")
    await assert.rejects(pool.query(policy), /Private bucket/)
    await pool.query("update storage.buckets set public=false")
    await pool.query(policy)

    const a = await userFor("juniper@example.test")
    const b = await userFor("sage@example.test")
    const c = await userFor("reed@example.test")
    await call(a,"profile",{name:"Juniper"})
    await call(b,"profile",{name:"Sage"})
    const { pair, today } = await call(b,"join",(await call(a,"invite")).invite)
    const key = {pair:pair.id,day:today.id,prompt:today.prompt}
    const bytes = Buffer.alloc(24)
    bytes.write("ftypM4A ",4)
    await call(a,"answer",{...key,audio:bytes.toString("base64")})
    const { rows:[{ object_path:path }] } = await pool.query(
      "insert into tw_private.voice_archive(pair,day,author) values ($1,$2,$3) returning object_path",
      [key.pair,key.day,a])
    assert.match(path,/^v1\/[a-f0-9-]{36}\.m4a$/)
    const { rows:[{ id }] } = await pool.query(
      "insert into storage.objects(name,bucket_id) values ($1,'twogether-voice-v1') returning id",[path])
    await pool.query("insert into storage.objects(name,bucket_id) values ('orphan','twogether-voice-v1'), ('unrelated','other')")

    async function as(user, op=get, sql="select id from storage.objects where bucket_id='twogether-voice-v1'") {
      const client = await pool.connect()
      try {
        await client.query("begin")
        await client.query("select set_config('request.jwt.claim.sub',$1,true),set_config('tw_test.operation',$2,true)",[user ?? "",op])
        await client.query(user ? "set local role authenticated" : "set local role anon")
        return (await client.query(sql)).rows
      } finally {
        await client.query("rollback")
        client.release()
      }
    }
    const verify = () => pool.query("update tw_private.voice_archive set object_id=$1,verified_at=now()",[id])
    await verify()
    assert.deepEqual(await as(a),[])
    assert.deepEqual(await as(b),[])
    await pool.query("update tw_private.voice_archive set object_id=null,verified_at=null")
    await call(b,"answer",{...key,text:"A little music"})
    assert.deepEqual(await as(b),[])
    await verify()
    for (const user of [a,b]) assert.deepEqual(await as(user),[{id}])
    for (const user of [c,null]) assert.deepEqual(await as(user),[])
    for (const op of ["","storage.object.list","storage.object.sign","storage.object.get_authenticated_info"]) {
      assert.deepEqual(await as(b,op),[])
    }
    assert.deepEqual(await as(b,get,"select name from storage.objects where bucket_id='other'"),[{name:"unrelated"}])
    await assert.rejects(as(a,get,"select * from tw_private.voice_archive"),/permission denied/)
    for (const user of [a,null]) {
      await assert.rejects(as(user,get,"insert into storage.objects(name,bucket_id) values ('fake','twogether-voice-v1')"),/row-level security/)
      await assert.rejects(as(user,get,"update storage.objects set bucket_id='twogether-voice-v1' where name='unrelated'"),/row-level security/)
      assert.deepEqual(await as(user,get,"delete from storage.objects where bucket_id='twogether-voice-v1' returning id"),[])
      assert.deepEqual(await as(user,get,"update storage.objects set name='new' where bucket_id='twogether-voice-v1' returning id"),[])
    }
    await pool.query("update storage.objects set id=gen_random_uuid() where name=$1",[path])
    assert.deepEqual(await as(a),[])
    await pool.query("update storage.objects set id=$1 where name=$2",[id,path])
    await pool.query("update storage.buckets set public=true where id='twogether-voice-v1'")
    assert.deepEqual(await as(a),[])
    await pool.query("update storage.buckets set public=false where id='twogether-voice-v1'")
    assert.deepEqual(await as(a),[{id}])
    await call(b,"unpair",{...key,confirm:b})
    assert.deepEqual(await as(b),[])
    const again = await call(a,"join",(await call(b,"invite")).invite)
    assert.notEqual(again.pair.id,key.pair)
    assert.deepEqual(await as(a),[])
    await call(a,"delete",{pair:again.pair.id,confirm:a})
    assert.equal((await pool.query("select from tw_private.voice_archive")).rowCount,0)
  } finally {
    await db.close()
  }
})
