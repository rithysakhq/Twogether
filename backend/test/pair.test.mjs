import assert from "node:assert/strict"
import { before, after, test } from "node:test"
import { openCluster } from "../local/cluster.mjs"

let db
before(async () => { db = await openCluster() })
after(async () => { await db?.close() })

async function person(alias, zone = "UTC") {
  const id = await db.userFor(alias.toLowerCase() + "@example.test")
  const initial = await db.call(id, "state")
  assert.equal(initial.me.id, id)
  assert.equal(initial.me.name, "")
  assert.equal((await db.call(id, "profile", { name: alias, zone })).me.name, alias)
  return id
}

async function partners(label) {
  const a = await person("Fern" + label, "Australia/Brisbane")
  const b = await person("Mika" + label, "America/Los_Angeles")
  const { invite } = await db.call(a, "invite")
  const { pair, today } = await db.call(b, "join", { code: invite.code })
  assert.equal(pair.zone, "Australia/Brisbane")
  return { a, b, pair: pair.id, day: today.id, prompt: today.prompt }
}

test("partner only sees a sealed day, never the first answer or searchable history", async () => {
  const { a, b, ...key } = await partners("Letter")
  const stranger = await person("River")
  const first = await db.call(a, "answer", { ...key, text: "Under the plane trees" })
  assert.equal(first.today.state, "waiting")
  assert.equal(first.today.theirs, undefined)
  const sealed = await db.call(b, "state")
  assert.equal(sealed.today.state, "open")
  assert.doesNotMatch(JSON.stringify(sealed), /plane trees/)
  assert.equal(sealed.today.theirs, undefined)
  assert.deepEqual((await db.call(b, "history", { ...key, query: "trees" })).memories, [])
  assert.equal((await db.call(b, "favourite", { ...key, enabled: true })).error, "locked")
  for (const op of ["history","answer","audio","react","unpair","favourite","skip"]) {
    assert.equal((await db.call(stranger, op, key)).error, "pair_changed")
  }
  const reveal = await db.call(b, "answer", { ...key, text: "A cup of tea at sunset" })
  assert.equal(reveal.today.state, "revealed")
  assert.equal(reveal.today.theirs.text, "Under the plane trees")
  assert.equal(reveal.pair.streak, 1)
  assert.equal((await db.call(a, "history", key)).memories[0].theirs.text, "A cup of tea at sunset")
  assert.equal((await db.call(a, "history", { ...key, query: "unrelated" })).memories.length, 0)
})

async function at(iso) {
  assert.match(iso, /^[0-9T:Z.-]+$/)
  await db.pool.query("create or replace function tw_private.instant() returns timestamptz language sql stable set search_path='' as $$ select '" + iso + "'::timestamptz $$")
}
function nextDay(key, today) {
  return { pair: key.pair, day: today.id, prompt: today.prompt }
}

test("one winner per invitation, no self join, no replacement or third seat", async () => {
  const a = await person("Brook")
  const b = await person("Ash")
  const c = await person("Birch")
  const { invite } = await db.call(a, "invite")
  const arg = { code: invite.code.toLowerCase() }
  assert.equal((await db.call(a, "join", arg)).error, "self")
  const results = await Promise.all([b, c].map(x => db.call(x, "join", arg)))
  assert.equal(results.filter(x => x.pair).length, 1)
  assert.equal(results.filter(x => x.error === "expired").length, 1)
  const loser = results[0].pair ? c : b
  const stillAlone = await db.call(loser, "state")
  assert.equal(stillAlone.pair, undefined)
  const offer = await db.call(loser, "invite")
  assert.equal((await db.call(a, "join", offer.invite)).error, "already_paired")
  assert.equal((await db.call(a, "invite")).error, "already_paired")
  assert.equal((await db.call(loser, "join", arg)).error, "expired")
})

test("invites expire, rotate, cancel and throttle repeated attempts", async () => {
  await at("2026-01-02T00:00:00Z")
  const a = await person("Yarrow")
  const b = await person("Pear")
  const first = await db.call(a, "invite")
  const second = await db.call(a, "invite")
  assert.equal((await db.call(b, "join", first.invite)).error, "expired")
  await db.call(a, "cancelInvite")
  assert.equal((await db.call(b, "join", second.invite)).error, "expired")
  const third = await db.call(a, "invite")
  await db.call(a, "invite")
  const last = await db.call(a, "invite")
  assert.notEqual(third.invite.code, last.invite.code)
  assert.equal((await db.call(a, "invite")).error, "slow_down")
  await at("2026-01-03T00:00:00Z")
  assert.equal((await db.call(b, "join", last.invite)).error, "expired")
  for (let n = 0; n < 11; n++) await db.call(b, "join", { code: "invalid" })
  const fresh = await db.call(a, "invite")
  assert.equal((await db.call(b, "join", fresh.invite)).error, "slow_down")
  await at("2026-01-03T00:15:00Z")
  assert.ok((await db.call(b, "join", fresh.invite)).pair)
})

test("concurrent replies are atomic, a retry is idempotent and cannot overwrite", async () => {
  const { a, b, ...key } = await partners("Race")
  const [first, second] = await Promise.all([
    db.call(a, "answer", { ...key, text: "Clouds" }),
    db.call(b, "answer", { ...key, text: "A breeze" }),
  ])
  assert.deepEqual([first.today.state, second.today.state].sort(), ["revealed", "waiting"])
  assert.equal((await db.call(a, "answer", { ...key, text: "Clouds" })).today.state, "revealed")
  assert.equal((await db.call(a, "answer", { ...key, text: "Changed" })).error, "already_sent")
  assert.equal((await db.call(b, "state")).today.theirs.text, "Clouds")
  assert.equal((await db.call(a, "history", key)).memories.length, 1)
  assert.equal((await db.call(a, "react", { ...key, reaction: "heart" })).today.theirs.reaction, "heart")
  assert.equal((await db.call(b, "state")).today.mine.reaction, "heart")
  assert.equal((await db.call(a, "favourite", { ...key, enabled: true })).today.favourite, true)
  assert.equal((await db.call(b, "state")).today.favourite, false)
  assert.equal((await db.call(a, "history", { ...key, favourites: true })).memories.length, 1)
  assert.equal((await db.call(b, "history", { ...key, favourites: true })).memories.length, 0)
  const exported = await db.call(a, "export", { confirm: a })
  assert.equal(exported.entries.length, 1)
  assert.doesNotMatch(JSON.stringify(exported), /breeze/)
})

test("midnight is shared, stale retries cannot leak into tomorrow, skip requires two", async () => {
  await at("2026-02-01T13:59:59Z")
  const { a, b, ...key } = await partners("Reset")
  assert.equal(key.day, "2026-02-01")
  const vote = await db.call(a, "skip", key)
  assert.equal(vote.today.state, "open")
  assert.equal(vote.today.skipRequested, true)
  assert.equal((await db.call(b, "state")).today.partnerSkip, true)
  assert.equal((await db.call(a, "skip", { ...key, enabled: false })).today.skipRequested, false)
  await db.call(a, "skip", key)
  assert.equal((await db.call(b, "skip", key)).today.state, "skipped")
  assert.equal((await db.call(a, "answer", { ...key, text: "Too late" })).error, "skipped")
  await at("2026-02-01T14:00:00Z")
  const today = (await db.call(b, "state")).today
  assert.equal(today.id, "2026-02-02")
  assert.equal(today.reset, "2026-02-02T14:00:00Z")
  assert.equal((await db.call(a, "answer", { ...key, text: "A stale answer" })).error, "day_changed")
  assert.equal((await db.call(a, "answer", { ...key, day: today.id, text: "Wrong prompt" })).error, "day_changed")
  const next = nextDay(key, today)
  await db.call(a, "answer", { ...next, text: "New day" })
  assert.equal((await db.call(b, "skip", next)).error, "skip_closed")
  assert.equal((await db.call(b, "history", next)).memories.length, 0)
  await at("2026-02-03T14:00:01Z")
  assert.equal((await db.call(b, "state")).pair.streak, 0)
})

test("DST day lengths and safe timezone validation", async () => {
  await at("2026-03-08T08:00:00Z")
  const a = await person("Dawn", "America/Los_Angeles")
  const b = await person("Night", "Australia/Brisbane")
  const { invite } = await db.call(a, "invite")
  const { today } = await db.call(b, "join", invite)
  assert.equal(today.reset, "2026-03-09T07:00:00Z")
  assert.equal((await db.call(a, "profile", { name: "Dawn", zone: "Wrong/Zone" })).error, "timezone")
  await at("2026-11-01T07:00:00Z")
  const autumn = (await db.call(a, "state")).today
  assert.equal(autumn.reset, "2026-11-02T08:00:00Z")
  assert.deepEqual(autumn, (await db.call(b, "state")).today)
})

test("pagination, original prompt cycle, streak computed on completions only", async () => {
  await at("2026-04-01T00:00:00Z")
  const { a, b, ...key } = await partners("Archive")
  const prompts = new Set()
  for (let i = 0; i < 72; i++) {
    await at(new Date(Date.UTC(2026, 3, 1 + i)).toISOString())
    const { today } = await db.call(a, "state")
    prompts.add(today.question)
    if (i < 23) {
      const item = nextDay(key, today)
      await db.call(a, "answer", { ...item, text: "First " + i })
      const reveal = await db.call(b, "answer", { ...item, text: "Next " + i })
      assert.equal(reveal.pair.streak, i + 1)
    }
    if (i === 23) assert.equal((await db.call(b,"state")).pair.streak, 23)
    if (i === 24) assert.equal((await db.call(a,"state")).pair.streak, 0)
  }
  assert.equal(prompts.size, 72)
  const first = await db.call(a, "history", key)
  assert.equal(first.memories.length, 20)
  assert.equal(first.next, first.memories.at(-1).id)
  const second = await db.call(a, "history", { ...key, before: first.next })
  assert.equal(second.next, undefined)
  assert.equal(second.memories.length, 3)
  assert.equal(second.memories.at(-1).mine.text, "First 0")
  assert.equal((await db.call(b, "history", { ...key, query: "fiRST 22" })).memories.length, 1)
})

test("fresh relationship keys isolate former partners even on the same day", async () => {
  const { a, b, ...key } = await partners("Former")
  await db.call(a, "answer", { ...key, text: "Old" })
  await db.call(b, "answer", { ...key, text: "Secret" })
  assert.equal((await db.call(a, "unpair", { ...key, confirm: b })).error, "confirmation")
  assert.equal((await db.call(a, "unpair", { ...key, confirm: a })).pair, undefined)
  assert.equal((await db.call(b, "state")).pair, undefined)
  assert.equal((await db.call(b, "history", key)).error, "pair_changed")
  const fresh = await db.call(a, "join", (await db.call(b, "invite")).invite)
  assert.notEqual(fresh.pair.id, key.pair)
  assert.equal(fresh.today.mine, undefined)
  assert.equal((await db.call(a, "history", { pair: fresh.pair.id })).memories.length, 0)
  assert.equal((await db.call(b, "answer", { ...key, text: "Stale" })).error, "pair_changed")
  assert.equal((await db.call(b, "delete", { ...key, confirm: b })).error, "pair_changed")
  assert.equal((await db.call(b, "delete", { pair: fresh.pair.id, confirm: b })).deleted, true)
  assert.equal((await db.call(b, "state")).error, "signed_out")
  assert.equal((await db.call(a, "state")).pair, undefined)
})

test("raw tables, internal helpers and anonymous RPCs are inaccessible", async () => {
  const { rows } = await db.pool.query(`
    select tablename, rowsecurity, has_table_privilege('authenticated','tw_private.'||tablename,'SELECT,INSERT,UPDATE,DELETE') as granted
    from pg_tables where schemaname='tw_private'`)
  assert.ok(rows.length >= 10)
  assert.ok(rows.every(r => r.rowsecurity && !r.granted))
  const { rows: grants } = await db.pool.query(`
    select proname from pg_proc where pronamespace='tw_private'::regnamespace
    and has_function_privilege('authenticated',oid,'execute')`)
  assert.deepEqual(grants.map(g => g.proname), ["route"])
  assert.equal((await db.call(null, "state")).error, "signed_out")
  const client = await db.pool.connect()
  try {
    await client.query("set role anon")
    await assert.rejects(client.query("select public.together_v1('state')"), { code: "42501" })
    await client.query("reset role")
    await client.query("set role authenticated")
    await assert.rejects(client.query("select * from tw_private.notes"), { code: "42501" })
  } finally {
    client.release(true)
  }
})

test("Sunday Letter selects a private week of mutual favourites in the couple zone", async () => {
  await at("2030-04-06T13:59:00Z")
  const { a, b, ...key } = await partners("Week")
  const c = await person("Willow")
  const args = { pair:key.pair, sunday:"this" }
  const get = (user, selection=args) => db.call(user,"history",selection)
  const empty = { pairId:key.pair, author:a, ending:"2030-04-07", entries:[] }
  assert.deepEqual(await get(a),empty)
  await db.call(a,"answer",{...key,text:"A tiny garden"})
  assert.equal((await db.call(a,"favourite",{...key,enabled:"true"})).error,"locked")
  assert.deepEqual(await get(a),empty)
  await db.call(b,"answer",{...key,text:"Never include this line"})
  await db.call(a,"favourite",{...key,enabled:true})
  assert.deepEqual(await get(b),{...empty,author:b})
  const one = await get(a)
  assert.equal(one.entries[0].day,"2030-04-06")
  assert.equal(one.entries[0].text,"A tiny garden")
  assert.doesNotMatch(JSON.stringify(one),/Never include|theirs|audio/)
  assert.deepEqual(await get(a),one)
  assert.equal((await get(c)).error,"pair_changed")
  await at("2030-04-06T14:00:00Z")
  const second = nextDay(key,(await db.call(a,"state")).today)
  const audio = Buffer.alloc(24)
  audio.write("ftypM4A ",4)
  await db.call(a,"answer",{...second,audio:audio.toString("base64")})
  await db.call(b,"answer",{...second,text:"Our window"})
  await db.call(a,"favourite",{...second,enabled:true})
  const both = await get(a)
  assert.deepEqual(both.entries.map(x => x.day),["2030-04-06","2030-04-07"])
  assert.equal(both.entries[1].voice,true)
  assert.equal(both.entries[1].text,"")
  assert.doesNotMatch(JSON.stringify(both),/Our window|Never include|theirs|audio/)
  await at("2030-04-07T14:00:00Z")
  assert.deepEqual(await get(a),{...empty,ending:"2030-04-14"})
  assert.deepEqual(await get(a,{...args,sunday:"previous"}),both)
  assert.deepEqual(await get(a,{...args,sunday:key.day}),both)
  assert.equal((await get(a,{...args,sunday:"2030-04-21"})).error,"day_changed")
  assert.equal((await get(a,{...args,sunday:"2030-02-30"})).error,"invalid")
  assert.equal((await get(a,{...args,sunday:"last"})).error,"invalid")
  await db.call(a,"favourite",{...second,enabled:false})
  assert.deepEqual(await get(a,{...args,sunday:"previous"}),one)
  await db.call(a,"unpair",{...key,confirm:a})
  assert.equal((await get(a,{...args,sunday:"previous"})).error,"pair_changed")
  await db.call(b,"join",(await db.call(a,"invite")).invite)
  assert.equal((await get(a,{...args,sunday:"previous"})).error,"pair_changed")
})

test("question language is personal and preserves prompt identity, search and both answers", async () => {
  const { a, b, ...key } = await partners("Language")
  const en = (await db.call(b,"state")).today
  const es = await db.call(a,"language",{language:"es"})
  assert.equal(es.me.language,"es")
  assert.equal(es.today.prompt,en.prompt)
  assert.equal(es.today.id,en.id)
  assert.equal(es.today.reset,en.reset)
  assert.match(es.today.question,/¿.+\?$/)
  assert.equal((await db.call(b,"state")).today.question,en.question)
  assert.equal((await db.call(a,"language",{language:"invalid"})).error,"invalid")
  const { rows:[count] } = await db.pool.query(
    "select count(*)::int as n from tw_private.prompts where spanish like '%¿%?' and question<>spanish")
  assert.equal(count.n,72)
  await db.call(a,"answer",{...key,text:"One cup of tea"})
  assert.deepEqual((await db.call(b,"history",{...key,query:"tea"})).memories,[])
  await db.call(b,"answer",{...key,text:"Una taza de café"})
  await db.call(a,"favourite",{...key,enabled:true})
  const own = (await db.call(a,"history",{...key,query:es.today.question})).memories
  assert.equal(own.length,1)
  assert.equal(own[0].question,es.today.question)
  assert.equal(own[0].theirs.text,"Una taza de café")
  assert.equal(own[0].mine.text,"One cup of tea")
  assert.equal((await db.call(a,"history",{...key,sunday:"this"})).entries[0].question,es.today.question)
  assert.equal((await db.call(a,"export",{confirm:a})).entries[0].question,es.today.question)
  assert.equal((await db.call(a,"language",{language:"en"})).today.question,en.question)
  assert.equal((await db.call(a,"history",key)).memories[0].mine.text,"One cup of tea")
})

test("the visit belongs to the current pair, uses its calendar and cannot silently replace a newer date", async () => {
  await at("2030-04-07T14:00:00Z")
  const { a, b, ...key } = await partners("Visit")
  const c = await person("Cove")
  const write = (u,visit,expected="") => db.call(u,"visit",{pair:key.pair,visit,expected})
  assert.equal((await write(c,"2030-04-09")).error,"pair_changed")
  assert.equal((await write(a,"2030-04-07")).error,"visit_date")
  assert.equal((await write(a,"2030-02-30")).error,"visit_date")
  assert.equal((await write(a,null)).error,"invalid")
  const results = await Promise.all([write(a,"2030-04-09"),write(b,"2030-04-10")])
  assert.equal(results.filter(r => r.error === "visit_changed").length,1)
  const date = results.find(r => r.pair).pair.visit
  assert.equal((await write(a,date)).pair.visit,date)
  assert.equal((await db.call(b,"state")).pair.visit,date)
  assert.equal((await write(a,"")).error,"visit_changed")
  assert.equal((await write(b,"",date)).pair.visit,undefined)
  assert.equal((await write(b,"2030-04-08")).pair.visit,"2030-04-08")
  await db.call(a,"unpair",{...key,confirm:a})
  const again = await db.call(a,"join",(await db.call(b,"invite")).invite)
  assert.equal(again.pair.visit,undefined)
  assert.equal((await write(a,"2030-04-12")).error,"pair_changed")
})

test("rotating an invitation on another device retires the old card without sharing its code", async () => {
  const a = await person("BaySessions")
  const b = await person("AshSessions")
  const first = await db.call(a, "invite", { expected: "" })
  assert.match(first.invitationId, /^[a-f0-9-]{36}$/)
  assert.equal(first.invitationId, first.invite.id)
  const again = await db.call(a, "state")
  assert.equal(again.invitationId, first.invitationId)
  assert.equal(again.invite, undefined)
  assert.ok(!JSON.stringify(again).includes(first.invite.code))
  assert.equal((await db.call(b, "state")).invitationId, undefined)
  assert.equal((await db.call(b, "join", { code: first.invitationId })).error, "expired")
  const [one, two] = await Promise.all([1, 2].map(() => db.call(a, "invite", { expected: first.invitationId })))
  const second = one.invite ? one : two
  assert.equal((one.invite ? two : one).error, "invite_changed")
  assert.notEqual(second.invitationId, first.invitationId)
  assert.equal((await db.call(a, "cancelInvite", { expected: first.invitationId })).error, "invite_changed")
  assert.equal((await db.call(b, "join", first.invite)).error, "expired")
  assert.ok((await db.call(b, "join", second.invite)).pair)
  assert.equal((await db.call(a, "state")).invitationId, undefined)
})

test("an orphaned relationship remains private and does not prevent a fresh start", async () => {
  const { a, b, ...key } = await partners("Incomplete")
  await db.call(a, "answer", { ...key, text: "On a hill" })
  await db.call(b, "answer", { ...key, text: "Beside a lake" })
  // Simulate a historical lone membership in the disposable cluster.
  await db.pool.query("delete from tw_private.members where person=$1", [b])
  assert.equal((await db.call(a, "history", key)).error, "pair_changed")
  assert.equal((await db.call(a, "state")).pair, undefined)
  const [first, other] = await Promise.all([db.call(a, "invite"), db.call(b, "state")])
  assert.equal(other.pair, undefined)
  const current = await db.call(b, "join", first.invite)
  assert.ok(current.pair)
  assert.notEqual(current.pair.id, key.pair)
  assert.equal((await db.call(a, "history", key)).error, "pair_changed")
  assert.deepEqual((await db.call(b, "history", { pair: current.pair.id })).memories, [])
  const { rows } = await db.pool.query("select count(*)::int as n from tw_private.notes where pair=$1", [key.pair])
  assert.equal(rows[0].n, 2)
})

test("personal reminder checks caller, date, quiet hours and the couple's reset", async () => {
  await at("2026-12-26T20:00:00Z")
  const { a, b, ...key } = await partners("Reminder")
  const outsider = await person("Clock")
  const args = { ...key, zone: "America/Los_Angeles", minute: "1275", quietFrom: "1320", quietUntil: "480" }
  const planned = await db.call(a, "reminder", args)
  assert.deepEqual(planned, { pairId: key.pair, day: key.day, prompt: key.prompt, zone: args.zone,
    fireAt: "2026-12-27T05:15:00Z", validUntil: "2026-12-27T06:00:00Z", reset: "2026-12-27T14:00:00Z" })
  assert.equal((await db.call(outsider, "reminder", args)).error, "pair_changed")
  assert.equal((await db.call(a, "reminder", { ...args, minute: "1320" })).error, "quiet_hours")
  assert.equal((await db.call(a, "reminder", { ...args, minute: "120" })).error, "quiet_hours")
  assert.equal((await db.call(a, "reminder", { ...args, minute: "480" })).error, "reminder_time")
  assert.equal((await db.call(a, "reminder", { ...args, zone: "bad" })).error, "timezone")
  assert.equal((await db.call(a, "reminder", { ...args, quietFrom: "x" })).error, "reminder_time")
  assert.equal((await db.call(a, "reminder", { ...args, minute: "1440" })).error, "reminder_time")
  await db.call(a, "answer", { ...key, text: "No need for a reminder" })
  assert.equal((await db.call(a, "reminder", args)).error, "day_changed")
  assert.deepEqual(await db.call(b, "reminder", args), planned)
  await at("2026-12-27T14:00:00Z")
  assert.equal((await db.call(b, "reminder", args)).error, "day_changed")
  await db.call(a, "unpair", { ...key, confirm: a })
  assert.equal((await db.call(b, "reminder", args)).error, "pair_changed")
})

test("reminders skip missing DST minutes, choose the first available repeat and respect ordinary daytime quiet hours", async () => {
  await at("2026-03-08T08:00:00Z")
  const { a, ...key } = await partners("ChangeClock")
  const args = { ...key, zone: "America/Los_Angeles", minute: "150", quietFrom: "720", quietUntil: "780" }
  assert.equal((await db.call(a, "reminder", args)).error, "reminder_time")
  assert.equal((await db.call(a, "reminder", { ...args, minute: "180" })).fireAt, "2026-03-08T10:00:00Z")
  await at("2026-11-01T07:00:00Z")
  const autumn = { ...args, ...nextDay(key, (await db.call(a, "state")).today), minute: "90" }
  assert.equal((await db.call(a, "reminder", autumn)).fireAt, "2026-11-01T08:30:00Z")
  await at("2026-11-01T08:45:00Z")
  assert.equal((await db.call(a, "reminder", autumn)).fireAt, "2026-11-01T09:30:00Z")
  assert.equal((await db.call(a, "reminder", { ...autumn, minute: "725" })).error, "quiet_hours")
})
