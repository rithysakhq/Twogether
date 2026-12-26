import { test } from "node:test"
import assert from "node:assert/strict"
import { spawn } from "node:child_process"
import { once } from "node:events"
import { mkdtemp, readdir, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"

test("stopping a local demo closes idle clients and erases pending mail", {
  timeout: 25000, skip: process.platform === "win32"
}, async () => {
  const folder = await mkdtemp(join(tmpdir(), "twogether-stop-"))
  const child = spawn(process.execPath, ["--input-type=module", "-e",
    "import { serve } from './local/server.mjs'; await serve(0)"], {
    cwd: new URL("../", import.meta.url), stdio: ["ignore", "pipe", "pipe"],
    env: { ...process.env, TW_MAILBOX: folder, TMPDIR: folder }, timeout: 20000
  })
  const done = once(child, "exit")
  let logs = ""
  for (const stream of [child.stdout, child.stderr]) stream.on("data", b => { logs += b })
  try {
    const origin = await new Promise((resolve, reject) => {
      child.stdout.on("data", () => {
        const match = /listening at (http:\/\/127\.0\.0\.1:\d+)/.exec(logs)
        if (match) resolve(match[1])
      })
      child.once("exit", () => reject(new Error("Test server stopped before it was ready.")))
    })
    const response = await fetch(origin + "/auth/v1/otp", {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ email: "closing@example.test" })
    })
    assert.equal(response.status, 200)
    await response.text()
    child.kill("SIGTERM")
    const [code] = await done
    assert.ok(code === 143 || code === 0)
    assert.match(logs, /Temporary database removed/)
    assert.doesNotMatch(logs, /Unhandled|error:|closing@example/)
    assert.deepEqual(await readdir(folder), [])
  } finally {
    if (child.exitCode === null && !child.signalCode) child.kill("SIGTERM")
    await done
    await rm(folder, { recursive: true, force: true })
  }
})

test("interactive demo refuses redirected credentials before starting", { timeout: 6500 }, async () => {
  const child = spawn(process.execPath, ["local/demo.mjs"], {
    cwd: new URL("../", import.meta.url), stdio: ["ignore", "pipe", "pipe"], timeout: 5000,
  })
  const done = once(child, "exit")
  let text = ""
  for (const stream of [child.stdout, child.stderr]) stream.on("data", chunk => { text += chunk })
  const [code] = await done
  assert.equal(code, 1)
  assert.match(text, /private interactive terminal/)
  assert.doesNotMatch(text, /[0-9]{6}|@example\.test/i)
})
