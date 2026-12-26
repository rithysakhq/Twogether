import { createServer } from "node:http"
import { randomBytes, randomInt, createHash } from "node:crypto"
import { openCluster } from "./cluster.mjs"
import { isAddress, deliver, forget } from "./mailbox.mjs"

const seconds = 1000
const hash = s => createHash("sha256").update(s).digest("hex")
const clean = text => typeof text === "string" ? text.trim().toLowerCase() : ""

export async function start({ port = 47832, db = null, online = () => true, now = Date.now } = {}) {
  const cluster = db ?? await openCluster()
  const codes = new Map()
  const sessions = new Map()
  const recent = new Map()
  // Only work for the same mailbox queues up. In particular, verifying a
  // challenge cannot race a replacement delivery or account deletion.
  const pendingMail = new Map()
  async function withMailbox(email, work) {
    const previous = pendingMail.get(email) ?? Promise.resolve()
    const current = previous.then(work, work)
    pendingMail.set(email, current)
    try {
      return await current
    } finally {
      if (pendingMail.get(email) === current) pendingMail.delete(email)
    }
  }
  async function retireCode(email) {
    codes.delete(email)
    await forget(email)
  }

  const limit = (key, max, interval) => {
    const time = now()
    const hits = (recent.get(key) ?? []).filter(stamp => stamp > time - interval)
    if (hits.length >= max) return false
    recent.set(key, hits.concat(time))
    return true
  }
  const server = createServer(async (req, res) => {
    // Integration tests may disconnect this in-process server. No network
    // endpoint can change connectivity or select another database.
    if (!online()) { req.socket.destroy(); return }
    const reply = (status, object) => {
      res.writeHead(status, {
        "Content-Type": "application/json; charset=utf-8",
        "Cache-Control": "no-store, private",
        "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer",
        "Content-Security-Policy": "default-src 'none'",
      })
      res.end(JSON.stringify(object))
    }
    const error = (status, code) => reply(status, { error: code })
    try {
      const hosts = ["127.0.0.1", "localhost", "10.0.2.2"].map(h => h + ":" + server.address().port)
      if (!hosts.includes(req.headers.host) || req.headers.origin || req.headers["sec-fetch-site"]) {
        return error(403, "denied")
      }
      if (req.method === "GET" && req.url === "/health") return reply(200, { local: true, contract: 1 })
      if (req.method !== "POST" || !/^application\/json(?:;|$)/i.test(req.headers["content-type"] ?? "")) {
        return error(400, "invalid")
      }
      const parts = []
      let bytes = 0
      for await (const chunk of req) {
        bytes += chunk.length
        if (bytes > 740000) return error(413, "length")
        parts.push(chunk)
      }
      let data
      try { data = JSON.parse(Buffer.concat(parts).toString("utf8")) }
      catch { return error(400, "invalid") }
      if (!data || Array.isArray(data) || typeof data !== "object") return error(400, "invalid")
      if (req.url === "/auth/v1/otp" || req.url === "/auth/v1/verify") {
        const email = clean(data.email)
        if (!isAddress(email)) return error(400, "local_email")
        if (!limit("mail", 100, 60 * seconds)) return error(429, "slow_down")
        return await withMailbox(email, async () => {
          if (req.url.endsWith("/otp")) {
            if (!limit("send:" + email, 5, 15 * 60 * seconds)) return error(429, "slow_down")
            const token = String(randomInt(0, 1000000)).padStart(6, "0")
            const expires = now() + 10 * 60 * seconds
            codes.delete(email)
            await deliver(email, token, expires)
            codes.set(email, { digest: hash(token), expires, failures: 0 })
            return reply(200, {})
          }
          const pending = codes.get(email)
          if (!pending || pending.expires <= now() || pending.failures >= 5 ||
              pending.digest !== hash(clean(data.token)) || data.type !== "email") {
            if (pending) {
              pending.failures += 1
              if (pending.failures >= 5 || pending.expires <= now()) await retireCode(email)
            }
            return error(400, "invalid_code")
          }
          await retireCode(email)
          const id = await cluster.userFor(email)
          const token = randomBytes(32).toString("base64url")
          const ttl = 24 * 60 * 60
          sessions.set(hash(token), { id, email, expires: now() + ttl * seconds })
          return reply(200, { access_token: token, token_type: "bearer", expires_in: ttl, user: { id } })
        })
      }
      const bearer = /^Bearer ([a-zA-Z0-9_-]+)$/i.exec(req.headers.authorization ?? "")
      const digest = hash(bearer?.[1] ?? "")
      const session = sessions.get(digest)
      if (!session || session.expires <= now()) {
        sessions.delete(digest)
        return error(401, "signed_out")
      }
      if (req.url === "/auth/v1/logout") {
        sessions.delete(digest)
        return reply(200, {})
      }
      if (req.url !== "/rest/v1/rpc/together_v1") return error(404, "unavailable")
      if (typeof data.op !== "string" || data.op.length > 24) return error(400, "invalid")
      if (data.op === "delete") {
        return await withMailbox(session.email, async () => {
          if (sessions.get(digest) !== session || session.expires <= now()) return error(401, "signed_out")
          const result = await cluster.call(session.id, data.op, data.arg ?? {})
          if (result.deleted) {
            for (const [key, entry] of sessions) if (entry.id === session.id) sessions.delete(key)
            await retireCode(session.email)
          }
          return reply(200, result)
        })
      }
      return reply(200, await cluster.call(session.id, data.op, data.arg ?? {}))
    } catch {
      // No request, authentication or database details in diagnostics.
      if (!res.headersSent) error(500, "unavailable")
    }
  })
  server.requestTimeout = 12000
  server.headersTimeout = 8000
  server.maxConnections = 32
  try {
    await new Promise((resolve, reject) => {
      server.once("error", reject)
      server.listen(port, "127.0.0.1", resolve)
    })
  } catch (error) {
    if (!db) await cluster.close()
    throw error
  }
  return {
    origin: "http://127.0.0.1:" + server.address().port,
    async close() {
      await new Promise(resolve => {
        server.close(resolve)
        server.closeAllConnections()
      })
      await Promise.allSettled([...pendingMail.values()])
      for (const email of codes.keys()) await forget(email)
      if (!db) await cluster.close()
    }
  }
}
