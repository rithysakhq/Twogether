import { request } from "node:http"
import { readMail } from "./mailbox.mjs"

// A second test client. No direct database access or test-only server endpoint.
// The binding is the actual port returned by this process's loopback listener.
export async function companion(service) {
  const url = new URL(service.origin)
  if (url.origin !== service.origin || url.hostname !== "127.0.0.1" ||
      url.protocol !== "http:" || !url.port) throw new Error("Use a disposable local service.")
  let token
  function post(path, value) {
    return new Promise((resolve, reject) => {
      const req = request({
        agent: false, method: "POST", hostname: "127.0.0.1", port: Number(url.port), path,
        timeout: 5500, headers: {
          "content-type": "application/json",
          ...(token ? { authorization: "Bearer " + token } : {}),
        },
      }, async response => {
        try {
          if (response.statusCode !== 200) throw new Error()
          const chunks = []
          for await (const chunk of response) chunks.push(chunk)
          const result = JSON.parse(Buffer.concat(chunks).toString())
          if (result.error) throw new Error()
          resolve(result)
        } catch {
          response.destroy()
          reject(new Error("The local request didn’t complete."))
        }
      })
      req.on("timeout", () => req.destroy(new Error("Timeout")))
      req.on("error", () => reject(new Error("The local service is unavailable.")))
      req.end(JSON.stringify(value))
    })
  }
  const rpc = (op, arg = {}) => post("/rest/v1/rpc/together_v1", { op, arg })
  const email = "mika@example.test"
  await post("/auth/v1/otp", { email })
  const account = await post("/auth/v1/verify", { email, token: await readMail(email), type: "email" })
  if (!account.access_token) throw new Error("Sign-in failed")
  token = account.access_token
  await rpc("profile", { name: "Mika", zone: "Australia/Brisbane" })
  const { invite } = await rpc("invite", { expected: "" })
  let day
  const show = snapshot => {
    day = null
    const { today, pair } = snapshot
    if (!today || !pair) return { phase: "unpaired" }
    if (today.state === "open") {
      day = { pair: pair.id, day: today.id, prompt: today.prompt }
      return { phase: "open", question: today.question }
    }
    return { phase: today.state }
  }
  return {
    invite: invite.code,
    async status() { return show(await rpc("state")) },
    async answer(text) {
      if (!day || !text.trim() || [...text].length > 1500) throw new Error("Read the current question first.")
      // Pin the submission to the exact day and relationship that were shown.
      return show(await rpc("answer", { ...day, text }))
    },
    async close() {
      try { await post("/auth/v1/logout", {}) } finally { token = undefined; day = null }
    },
  }
}
