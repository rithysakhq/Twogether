import { test } from "node:test"
import assert from "node:assert/strict"
import { openCluster } from "../local/cluster.mjs"

test("adding run lengths to a populated pair preserves gaps, favourites, reactions and blind replies", async () => {
  const db = await openCluster({ until: 2 })
  try {
    const { pool, call, upgrade } = db
    async function setDay(n) {
      assert.ok(Number.isInteger(n) && n >= 1 && n <= 30)
      const instant = "2030-04-" + String(n).padStart(2,"0") + "T02:00:00Z"
      await pool.query(`create or replace function tw_private.instant()
        returns timestamptz language sql stable set search_path = ''
        as $$ select '${instant}'::timestamptz $$`)
    }
    await setDay(1)
    const a = await db.userFor("clover@example.test")
    const b = await db.userFor("ash@example.test")
    await call(a, "profile", {name:"Clover",zone:"Australia/Brisbane"})
    await call(b, "profile", {name:"Ash",zone:"America/Los_Angeles"})
    const { invite } = await call(a, "invite")
    const { pair } = await call(b, "join", invite)
    const scope = { pair:pair.id }
    const key = today => ({...scope,day:today.id,prompt:today.prompt})
    for (let day = 1; day <= 27; day++) {
      await setDay(day)
      const { today } = await call(a,"state")
      const args = key(today)
      if (day === 11) {
        await call(a,"skip",args)
        await call(b,"skip",args)
        continue
      }
      if (day === 20) continue
      await call(a,"answer",{...args,text:day===27 ? "Unopened letter" : "A morning walk"})
      if (day === 27) break
      await call(b,"answer",{...args,text:"Coffee outdoors"})
      if (day % 2 === 0) {
        await call(a,"favourite",{...args,enabled:true})
        await call(b,"react",{...args,reaction:"heart"})
      }
    }
    const before = await call(a,"state")
    const first = await call(a,"history",scope)
    const next = await call(a,"history",{...scope,before:first.next})
    const saved = await call(a,"history",{...scope,favourites:"true"})
    assert.equal(first.memories.length,20)
    assert.equal(next.memories.length,4)
    assert.equal(before.pair.streak,6)
    await upgrade()
    const after = await call(a,"state")
    assert.deepEqual(after,before)
    assert.deepEqual(await call(a,"history",scope),first)
    assert.deepEqual(await call(a,"history",{...scope,before:first.next}),next)
    assert.deepEqual(await call(a,"history",{...scope,favourites:"true"}),saved)
    assert.deepEqual((await call(b,"history",{...scope,query:"Unopened"})).memories,[])
    assert.doesNotMatch(JSON.stringify(await call(b,"state")),/Unopened/)
    const finished = await call(b,"answer",{...key(after.today),text:"The long way around"})
    assert.equal(finished.pair.streak,7)
    assert.deepEqual((await call(b,"history",scope)).memories[0],finished.today)
    await setDay(29)
    assert.equal((await call(b,"state")).pair.streak,0)
    await setDay(30)
    const args = key((await call(a,"state")).today)
    await call(a,"answer",{...args,text:"Under a lamp"})
    const restart = await call(b,"answer",{...args,text:"On the bus"})
    assert.equal(restart.pair.streak,1)
  } finally {
    await db.close()
  }
})
