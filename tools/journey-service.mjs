// Private companion to check-mobile.py and check-mac.py. No test-control HTTP endpoints.
import assert from "node:assert/strict"
import { existsSync } from "node:fs"
import { lstat, writeFile } from "node:fs/promises"
import { join } from "node:path"
import { setTimeout as pause } from "node:timers/promises"
import { openCluster } from "../backend/local/cluster.mjs"
import { start } from "../backend/local/service.mjs"

process.umask(0o077)
const directory = process.env.TW_BRIDGE
assert.ok(directory && directory === process.env.TW_MAILBOX)
const folder = await lstat(directory)
assert.ok(folder.isDirectory() && folder.uid === process.getuid() && !(folder.mode & 0o077))
const measuring = process.argv.includes("--measure")
const marker = name => join(directory, name)
let round = 0
let calls = {}
let submission
let stopping = false
for (const signal of ["SIGINT", "SIGHUP", "SIGTERM"]) process.once(signal, () => { stopping = true })

const db = await openCluster()
let service
try {
  // Record operation names and time only, without request or response bodies.
  const measured = {
    userFor: db.userFor,
    async call(id, op, args) {
      const result = await db.call(id, op, args)
      if (measuring && round && ["state", "answer", "history"].includes(op)) {
        calls[op] = (calls[op] ?? 0) + 1
        if (op === "answer" && result.today?.state === "revealed") submission = Date.now()
        if (op === "history") {
          assert.equal(result.memories?.length, 20)
          assert.ok(result.memories.some(day => day.mine?.text?.includes("ferry ride")))
        }
      }
      return result
    },
  }
  service = await start({ db: measured, online: () => !existsSync(marker("disconnected")) })
  if (measuring) {
    const mac = process.argv.includes("--mac")
    const a = await db.userFor(mac ? "rory@example.test" : "fern@example.test")
    const b = await db.userFor("mika@example.test")
    await db.call(a, "profile", { name: mac ? "Rory" : "Fern", zone: "Australia/Brisbane" })
    await db.call(b, "profile", { name: "Mika", zone: "America/Los_Angeles" })
    const { pair } = await db.call(b, "join", (await db.call(a, "invite")).invite)
    // Only the test database owner can advance this deterministic clock.
    await db.pool.query(`insert into tw_private.days(pair,day,prompt,completed_at,run_length)
      select $1, date '2032-03-01'-n,tw_private.question_id($1::uuid,date '2032-03-01'-n),
             date '2032-03-01'-n,121-n from generate_series(1,120) s(n)`, [pair.id])
    await db.pool.query(`insert into tw_private.notes(pair,day,author,body,has_voice)
      select d.pair, d.day, m.person, repeat('Remember the ferry ride across the bay? ',3), false
      from tw_private.days d join tw_private.members m using(pair) where d.pair=$1`, [pair.id])
    const advance = async number => {
      assert.ok(Number.isInteger(number) && number >= 1 && number <= 4)
      await db.pool.query(`create or replace function tw_private.instant() returns timestamptz
        language sql stable set search_path='' as $$ select make_timestamptz(2032,3,` +
        number + ",1,0,0,'UTC') $$")
      const { today } = await db.call(b, "state")
      const state = await db.call(b, "answer", { pair: pair.id, day: today.id, prompt: today.prompt,
        text: "I kept the last postcard" })
      assert.equal(state.today.state, "waiting")
      round = number
      calls = {}
      submission = undefined
      await writeFile(marker("ready-" + round), "ready")
    }
    await advance(1)
    console.log("Synthetic timing service listening")
    while (!stopping && !existsSync(marker("finished-service"))) {
      if (round && existsSync(marker("completed-" + round))) {
        assert.ok(submission && calls.answer === 1 && calls.history >= 1)
        await writeFile(marker("counts-" + round), JSON.stringify({ round, calls, submission }))
        if (round < 4) await advance(round + 1)
        else round = 0
      }
      await pause(120)
    }
  } else {
    console.log("Synthetic pairing service listening")
    while (!stopping && !existsSync(marker("finished-service"))) await pause(150)
  }
} finally {
  await service?.close()
  await db.close()
}
