// Run with node tools/check-pair.mjs after npm ci --ignore-scripts in backend.
// Tests exchange only a short-lived invitation and synchronization markers.
import { spawn } from "node:child_process"
import { once } from "node:events"
import { mkdtemp, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { fileURLToPath } from "node:url"
import { join } from "node:path"

process.umask(0o077)
const root = fileURLToPath(new URL("../", import.meta.url))
const bridge = await mkdtemp(join(process.env.TW_BUILD_HOME ?? tmpdir(), "twogether-pair-"))
const clients = new Set()
process.env.TW_BRIDGE = process.env.TW_MAILBOX = bridge
const { start } = await import("../backend/local/service.mjs")
const service = await start()

function run(command, args, cwd = root) {
  const child = spawn(command, args, { cwd, stdio: "inherit", timeout: 210000 })
  clients.add(child)
  return once(child, "exit").then(([code]) => {
    clients.delete(child)
    if (code !== 0) throw new Error(command + " exited " + code)
  })
}
function stop() { for (const child of clients) child.kill("SIGTERM") }
for (const signal of ["SIGINT", "SIGHUP", "SIGTERM"]) process.on(signal, stop)
const swift = ["test", "--package-path", "apple/TwogetherKit", "--jobs", "2", "--filter", "localPairAcrossLanguages"]
const home = process.env.TW_BUILD_HOME
if (home) for (const [option, suffix] of Object.entries({
  "scratch-path": "build", "cache-path": "cache", "config-path": "config", "security-path": "security",
})) swift.push("--" + option, join(home, "spm", suffix))
const compose = process.argv.includes("--compose")
if (process.argv.includes("--voice") && !compose) process.env.TW_TEST_VOICE = "1"
const tests = compose
  ? [":app:testDebugUnitTest", "--rerun", "--tests", "*LocalJourneyTest"]
  : ["-PdomainOnly", ":core:test", "--rerun", "--tests", "*LocalPairTest"]
try {
  await Promise.all([
    run("swift", swift),
    run(process.platform === "win32" ? "gradlew.bat" : "./gradlew",
      ["--no-daemon", "--max-workers=1", ...tests], join(root, "android")),
  ])
  if (process.env.TW_TEST_VOICE === "1") console.log("Both synthetic AAC uploads and authenticated downloads passed.")
  console.log("Both roles passed. Swift and Kotlin each sent first, observed the lock, verified history and denied former access.")
} finally {
  stop()
  await service.close()
  await rm(bridge, { recursive: true, force: true })
}
