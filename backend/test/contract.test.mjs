import assert from "node:assert/strict"
import { catalog } from "../local/catalog.mjs"
import { mkdtemp, readFile, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { after, before, test } from "node:test"
import { openCluster } from "../local/cluster.mjs"

const folder = await mkdtemp(join(tmpdir(), "twogether-test-"))
process.env.TW_MAILBOX = folder
const { start } = await import("../local/service.mjs")
const { readMail } = await import("../local/mailbox.mjs")
let db, service
let online = true
let elapsed = 0

before(async () => {
  db = await openCluster({ until: 1 })
  const planted = await db.userFor("seed@example.test")
  await db.pool.query("insert into tw_private.people(id,name) values ($1, 'Seed')", [planted])
  await db.upgrade()
  service = await start({ port: 0, db, online: () => online, now: () => Date.now() + elapsed })
})
after(async () => {
  await service?.close()
  await db?.close()
  await rm(folder, { recursive: true, force: true })
})

test("upgraded database still matches generated server and public RPC types", async () => {
  const checkedIn = await readFile(new URL("../database.types.ts", import.meta.url), "utf8")
  assert.equal(await catalog(db.pool), checkedIn)
})

async function send(path, data, token, headers) {
  const response = await fetch(service.origin + path, {
    method: "POST", redirect: "error",
    headers: { "content-type": "application/json", ...(token ? { authorization: "Bearer " + token } : {}), ...headers },
    body: JSON.stringify(data)
  })
  assert.match(response.headers.get("cache-control"), /no-store/)
  return response.json()
}
const rpc = "/rest/v1/rpc/together_v1"

async function signIn(name) {
  const email = name.toLowerCase() + "@example.test"
  assert.deepEqual(await send("/auth/v1/otp", { email }), {})
  const token = await readMail(email)
  const session = await send("/auth/v1/verify", { email, token, type: "email" })
  assert.ok(session.access_token)
  assert.equal((await send("/auth/v1/verify", { email, token, type: "email" })).error, "invalid_code")
  const call = (op, arg = {}) => send(rpc, { op, arg }, session.access_token)
  const initial = await call("state")
  if (!initial.me.name) await call("profile", { name, zone: "UTC" })
  return { call, id: session.user.id, logout: () => send("/auth/v1/logout", {}, session.access_token) }
}

test("staged upgrade keeps an existing local profile and verifies OTP only once", async () => {
  const seed = await signIn("seed")
  assert.equal((await seed.call("state")).me.name, "Seed")
  await seed.logout()
  assert.equal((await seed.call("state")).error, "signed_out")
})

test("no real addresses, browser origins, unauthenticated calls or table endpoints", async () => {
  assert.equal((await send("/auth/v1/otp", { email: "someone@example.org" })).error, "local_email")
  assert.equal((await send("/auth/v1/otp", {}, null, { origin: "https://example.test" })).error, "denied")
  assert.equal((await send(rpc, { op: "state" })).error, "signed_out")
  assert.equal((await send("/rest/v1/notes", {})).error, "signed_out")
})

test("clip access is authenticated, revocable and requires a mutual day", async () => {
  const a = await signIn("May")
  const b = await signIn("Sam")
  const c = await signIn("Noor")
  const invite = await a.call("invite")
  const { pair, today } = await b.call("join", invite.invite)
  const key = { pair: pair.id, day: today.id, prompt: today.prompt }
  const bytes = Buffer.alloc(24)
  bytes.write("ftypM4A ", 4)
  const audio = bytes.toString("base64")
  assert.equal((await a.call("answer", { ...key, audio: "AA==" })).error, "audio_invalid")
  assert.equal((await a.call("answer", { ...key, audio })).today.state, "waiting")
  const sealed = await b.call("state")
  assert.equal(sealed.today.theirs, undefined)
  assert.equal(JSON.stringify(sealed).includes(audio), false)
  assert.equal((await b.call("audio", key)).error, "locked")
  assert.equal((await a.call("audio", { ...key, speaker: "mine" })).error, "locked")
  await b.call("answer", { ...key, text: "A listening bench" })
  assert.equal((await b.call("audio", key)).audio, audio)
  assert.equal((await c.call("audio", key)).error, "pair_changed")
  const otherDevice = await signIn("May")
  assert.equal((await otherDevice.call("history", key)).memories.length, 1)
  await a.logout()
  assert.equal((await a.call("audio", key)).error, "signed_out")
  await b.call("unpair", { ...key, confirm: b.id })
  assert.equal((await otherDevice.call("audio", key)).error, "pair_changed")
  assert.equal((await b.call("audio", key)).error, "pair_changed")
  const thirdDevice = await signIn("May")
  assert.equal((await otherDevice.call("delete", { confirm: a.id })).deleted, true)
  assert.equal((await thirdDevice.call("state")).error, "signed_out")
})

test("an offline send can be retried once without duplicate history or premature reveal", async () => {
  const a = await signIn("Robin")
  const b = await signIn("Cedar")
  const { invite } = await a.call("invite")
  const { pair, today } = await b.call("join", invite)
  const key = { pair:pair.id, day:today.id, prompt:today.prompt }
  const first = { ...key, text:"A morning in the garden" }
  online = false
  try { await assert.rejects(a.call("answer", first), TypeError) }
  finally { online = true }
  assert.equal((await a.call("state")).today.state, "open")
  assert.equal((await a.call("answer", first)).today.state, "waiting")
  assert.equal((await b.call("state")).today.theirs, undefined)
  assert.equal((await a.call("answer", first)).today.state,"waiting")
  await b.call("answer", { ...key, text:"A quiet cup of tea" })
  assert.equal((await a.call("history",key)).memories.length,1)
})

test("terminal companion observes the sealed protocol and cannot answer after unpair", async () => {
  const { companion } = await import("../local/companion.mjs")
  await assert.rejects(companion({ origin: "https://example.test" }))
  const second = await companion(service)
  try {
    const fern = await signIn("Lark")
    assert.deepEqual(await second.status(), { phase: "unpaired" })
    const joined = await fern.call("join", { code: second.invite })
    const pair = joined.pair.id
    const args = { pair, day: joined.today.id, prompt: joined.today.prompt }
    await assert.rejects(second.answer("No question yet"))
    assert.equal((await fern.call("answer", { ...args, text: "Honey on toast" })).today.state, "waiting")
    assert.deepEqual(await second.status(), { phase: "open", question: joined.today.question })
    assert.deepEqual(await second.answer("The smell of mint"), { phase: "revealed" })
    assert.equal((await fern.call("state")).today.theirs.text, "The smell of mint")
    assert.equal((await fern.call("history", { pair })).memories.length, 1)
    await assert.rejects(second.answer("Another answer"))
    await fern.call("unpair", { pair, confirm: fern.id })
    assert.deepEqual(await second.status(), { phase: "unpaired" })
    await assert.rejects(second.answer("Too late"))
    await fern.logout()
  } finally { await second.close() }
})

test("deleting an account retires the outstanding sign-in email on a second device", async () => {
  const first = await signIn("Juniper")
  const email = "juniper@example.test"
  assert.deepEqual(await send("/auth/v1/otp", { email }), {})
  const token = await readMail(email)
  assert.equal((await first.call("delete", { confirm: first.id })).deleted, true)
  const reply = await send("/auth/v1/verify", { email, token, type: "email" })
  assert.equal(reply.error, "invalid_code")
  await assert.rejects(() => readMail(email))
  const next = await signIn("Juniper")
  assert.notEqual(next.id, first.id)
  assert.equal((await first.call("state")).error, "signed_out")
  await next.logout()
})

test("only the newest code can be used once when two devices request mail together", async () => {
  const email = "marigold@example.test"
  const deliveries = await Promise.all([send("/auth/v1/otp", { email }), send("/auth/v1/otp", { email })])
  assert.deepEqual(deliveries, [{}, {}])
  const token = await readMail(email)
  const attempt = () => send("/auth/v1/verify", { email, token, type: "email" })
  const results = await Promise.all([attempt(), attempt()])
  assert.equal(results.filter(r => r.error === "invalid_code").length, 1)
  assert.equal(results.filter(r => r.access_token).length, 1)
  await send("/auth/v1/logout", {}, results.find(r => r.access_token).access_token)
})

test("expired mail and an expired session cannot reopen a note or play a recording", async () => {
  const email = "orchid@example.test"
  const one = await signIn("Linden")
  const two = await signIn("Orchid")
  const invite = await one.call("invite")
  const { pair, today } = await two.call("join", invite.invite)
  const key = { pair: pair.id, day: today.id, prompt: today.prompt }
  const clip = Buffer.alloc(24)
  clip.write("ftypM4A ", 4)
  await one.call("answer", { ...key, audio: clip.toString("base64") })
  await two.call("answer", { ...key, text: "By the harbour" })
  assert.ok((await two.call("audio", key)).audio)
  assert.deepEqual(await send("/auth/v1/otp", { email }), {})
  const token = await readMail(email)
  elapsed += 10 * 60 * 1000
  assert.equal((await send("/auth/v1/verify", { email, token, type: "email" })).error, "invalid_code")
  await assert.rejects(() => readMail(email))
  elapsed += 24 * 60 * 60 * 1000
  for (const op of ["state", "history", "audio"]) {
    assert.deepEqual(await two.call(op, key), { error: "signed_out" })
  }
  const fresh = await signIn("Orchid")
  assert.equal(fresh.id, two.id)
  assert.equal((await fresh.call("history", key)).memories.length, 1)
  await fresh.logout()
})
