import { readMail } from "./mailbox.mjs"

try {
  if (!process.stdout.isTTY) throw new Error("Use an interactive terminal")
  const code = await readMail(process.argv[2]?.trim().toLowerCase())
  process.stdout.write("Local one-time code  " + code + "\n")
} catch {
  console.error("Request a code at an example.test address first, then check it in a private terminal.")
  process.exitCode = 1
}
