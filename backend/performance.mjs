// Recreate both measurements inside one disposable cluster. No connection
// string, external project data, or previously prepared database is used.
import assert from "node:assert/strict"
import { performance } from "node:perf_hooks"
import { openCluster } from "./local/cluster.mjs"

const size = 3650
const trials = 60
const db = await openCluster({ until: 2 })
try {
  const { pool, call, userFor } = db
  await pool.query(`create or replace function tw_private.instant()
    returns timestamptz language sql stable set search_path='' as $$
    select '2036-07-15T04:00:00Z'::timestamptz $$`)
  const a = await userFor("north@example.test")
  const b = await userFor("south@example.test")
  await call(a, "profile", {name:"North",zone:"Australia/Brisbane"})
  await call(b, "profile", {name:"South",zone:"America/Los_Angeles"})
  const invitation = await call(a, "invite")
  const { pair, today } = await call(b, "join", {code:invitation.invite.code})
  const args = {pair:pair.id, day:today.id, prompt:today.prompt}
  await pool.query(`insert into tw_private.days(pair, day, prompt, completed_at)
    select $1, $2::date-n, tw_private.question_id($1::uuid,$2::date-n), $2::date-n
    from generate_series(1,$3::int) as s(n)`, [pair.id,today.id,size])
  await pool.query(`insert into tw_private.notes(pair, day, author, body, has_voice)
    select d.pair,d.day,m.person,repeat('A synthetic note for timing. ',4),false
    from tw_private.days d join tw_private.members m using(pair) where d.pair=$1`,[pair.id])
  await pool.query(`insert into tw_private.favourites(pair, day, person)
    select pair, day,$2 from tw_private.days where pair=$1 and extract(day from day)=3`,[pair.id,a])
  async function measure(version) {
    await pool.query("analyze tw_private.days; analyze tw_private.notes; analyze tw_private.favourites")
    const runs = {}
    async function timed(task, perform, iteration) {
      const start = performance.now()
      const value = await perform()
      const ms = performance.now() - start
      if (iteration >= 0) (runs[task] ??= []).push(ms)
      return value
    }
    for (let i = -8; i < trials; i++) {
      // Only the fixture owner rewinds the synthetic couple day between runs.
      await pool.query("delete from tw_private.days where pair=$1 and day=$2", [pair.id,today.id])
      const streak = await timed("streakQuery", () => pool.query(
        "select tw_private.streak($1, $2) as count", [pair.id, today.id]), i)
      assert.equal(streak.rows[0].count, size)
      const state = await timed("today", () => call(a,"state"), i)
      assert.equal(state.pair.streak, size)
      const sealed = await call(a,"answer",{...args, text:"Small things"})
      assert.equal(sealed.today.state,"waiting")
      const open = await timed("secondSubmit", () => call(b,"answer",{...args,text:"Green hills"}), i)
      assert.equal(open.today.state, "revealed")
      assert.equal(open.pair.streak, size + 1)
      const first = await timed("pageOfTwenty", () => call(a,"history",{pair:pair.id}), i)
      assert.equal(first.memories.length, 20)
      assert.equal(first.memories[0].theirs.text, "Green hills")
      const next = await timed("nextPage", () => call(a,"history",{pair:pair.id,before:first.next}), i)
      assert.equal(next.memories.length, 20)
      assert.ok(next.memories[0].id < first.next)
      const saved = await timed("favourites", () => call(a,"history",{pair:pair.id,favourites:"true"}), i)
      assert.equal(saved.memories.length,20)
      assert.ok(saved.memories.every(x => x.favourite && x.mine && x.theirs))
    }
    const results = {}
    for (const [key, values] of Object.entries(runs)) {
      values.sort((a,b) => a-b)
      const quantile = p => +values[Math.ceil(trials*p)-1].toFixed(3)
      results[key] = {p50:quantile(0.5), p95:quantile(0.95)}
    }
    console.log(JSON.stringify({version, unit:"ms",trials,priorDays:size, results}))
  }
  await measure("v1 at second migration")
  await db.upgrade()
  await measure("current")
} finally {
  await db.close()
}
