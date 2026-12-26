// --exchange pairs the real service adapters. No graphical session is needed.
// Build windows/Tests in Debug first. Pass --linux or --windows for one suite.
import { spawn } from "node:child_process"
import { once } from "node:events"
import { mkdtemp, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { fileURLToPath } from "node:url"
import { join } from "node:path"

process.umask(0o077)
const root = fileURLToPath(new URL("../", import.meta.url))
const bridge = await mkdtemp(join(process.env.TW_BUILD_HOME ?? tmpdir(), "twogether-desktop-"))
process.env.TW_BRIDGE = process.env.TW_MAILBOX = bridge
const { start } = await import("../backend/local/service.mjs")
let service
const clients = new Set()
let interrupted = false
for (const signal of ["SIGINT", "SIGHUP", "SIGTERM"]) process.on(signal, () => {
  interrupted = true
  for (const child of clients) child.kill("SIGTERM")
})
async function run(command, args) {
  if (interrupted) throw new Error("Test cancelled")
  const child = spawn(command, args, { cwd: root, stdio: "inherit", timeout: 60000 })
  clients.add(child)
  try {
    const [code] = await once(child, "exit")
    if (code !== 0) throw new Error(command + " exited " + code)
  } finally {
    clients.delete(child)
  }
}
try {
  service = await start()
  const exchange = process.argv.includes("--exchange")
  if (exchange) {
    const peers = [
      run("dotnet", ["windows/Tests/bin/Debug/net10.0/Tests.dll", "--exchange"]),
      run("python3", ["-B", "linux/desktop_peer.py"]),
    ]
    try {
      await Promise.all(peers)
    } catch (failure) {
      for (const child of clients) child.kill("SIGTERM")
      await Promise.allSettled(peers)
      throw failure
    }
  }
  const wpf = process.argv.includes("--wpf")
  if (wpf) {
    if (process.platform !== "win32") throw new Error("The WPF test requires Windows")
    process.env.TW_WPF_JOURNEY = "1"
    await run("dotnet", ["windows/ViewTests/bin/Debug/net10.0-windows10.0.19041.0/Twogether.ViewTests.dll"])
  }
  if (!exchange && !wpf && !process.argv.includes("--linux") && !process.argv.includes("--gtk")) {
    await run("dotnet", ["windows/Tests/bin/Debug/net10.0/Tests.dll"])
  }
  if (!exchange && !wpf && !process.argv.includes("--windows")) {
    await run("python3", ["-B", "-m", "unittest", "discover", "-s", "linux", "-v"])
  }
  if (process.argv.includes("--gtk")) {
    if (process.env.TW_ISOLATED_GTK !== "1") throw new Error("Use a disposable desktop session")
    await run("python3", ["-B", "-u", "linux/gtk_journey.py"])
  }
} finally {
  await service?.close()
  await rm(bridge, { recursive: true, force: true })
}
