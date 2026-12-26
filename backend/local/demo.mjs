import { asyncExitHook } from "exit-hook"
import { mkdtemp, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { createInterface } from "node:readline/promises"

async function demo() {
  process.umask(0o077)
  const directory = await mkdtemp(join(tmpdir(), "twogether-demo-"))
  process.env.TW_MAILBOX = directory
  const { start } = await import("./service.mjs")
  const { readMail } = await import("./mailbox.mjs")
  const { companion } = await import("./companion.mjs")
  let service, partner, terminal, closing
  const close = () => closing ??= (async () => {
    terminal?.close()
    process.stdin.pause()
    await service?.close()
    await rm(directory, { recursive: true, force: true })
  })()
  asyncExitHook(close, { wait: 6500 })
  process.once("SIGHUP", close)
  try {
    service = await start()
    partner = await companion(service)
    terminal = createInterface({ input: process.stdin, output: process.stdout, historySize: 0 })
    terminal.once("SIGINT", () => terminal.close())
    console.log("Twogether • disposable local demo. Use only fictional notes.")
    console.log("1. In the app, request a code for fern@example.test. Enter mail here.")
    console.log("2. Sign in and enter Mika’s single-use invitation in the app.")
    console.log("   " + partner.invite)
    console.log("3. Enter today here to read Mika’s question. Send your first note from the app.")
    console.log("4. Type reply followed by a fictional note here to answer as Mika.")
    console.log("Enter quit when finished. The database is temporary.")
    const show = result => {
      if (result.phase === "open") console.log(result.question)
      else if (result.phase === "waiting") console.log("Mika’s note is sealed. Answer in the app to open both.")
      else if (result.phase === "revealed") console.log("Both notes are open. See the reveal and Memories in the app.")
      else if (result.phase === "skipped") console.log("Both people took today off.")
      else console.log("Waiting for the app to pair. Restart the demo to get a new invitation.")
    }
    terminal.setPrompt("Mika › ")
    terminal.prompt()
    for await (const line of terminal) {
      const command = line.trim()
      if (command === "quit") break
      try {
        if (command === "mail") {
          try { console.log("One-time code  " + await readMail("fern@example.test")) }
          catch { console.log("Request a fresh code for fern@example.test in the app.") }
        } else if (command === "today") show(await partner.status())
        else if (command.startsWith("reply ")) show(await partner.answer(command.slice(6).trim()))
        else console.log("Use mail, today, reply followed by your note, or quit.")
      } catch { console.log("That didn’t go through. Enter today, then check the question before replying.") }
      terminal.prompt()
    }
    await partner.close()
  } finally { await close() }
  console.log("Demo closed. Temporary data removed.")
}

if (!process.stdin.isTTY || !process.stdout.isTTY) {
  console.error("Use a private interactive terminal for the local demo.")
  process.exitCode = 1
} else {
  try { await demo() }
  catch {
    console.error("Couldn’t run the temporary demo. Check that port 47832 is free and dependencies are installed.")
    process.exitCode = 1
  }
}
