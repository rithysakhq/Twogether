import { mkdir, lstat, readFile, rm, writeFile } from "node:fs/promises"
import { join, resolve } from "node:path"
import { tmpdir } from "node:os"

export const mailbox = resolve(process.env.TW_MAILBOX ?? join(tmpdir(), "twogether-local-inbox"))
export const isAddress = value => typeof value === "string" && /^[a-z0-9][a-z0-9._+-]{0,47}@example\.test$/.test(value)

async function pathFor(email) {
  if (!isAddress(email)) throw new Error("Use a synthetic address at example.test")
  await mkdir(mailbox, { recursive: true, mode: 0o700 })
  const stat = await lstat(mailbox)
  if (!stat.isDirectory() || (process.getuid && (stat.uid !== process.getuid() || (stat.mode & 0o077)))) {
    throw new Error("Choose a private TW_MAILBOX directory")
  }
  return join(mailbox, email)
}

export async function deliver(email, token, expires) {
  const path = await pathFor(email)
  await rm(path, { force: true })
  await writeFile(path, JSON.stringify({ token, expires }), { mode: 0o600, flag: "wx" })
}

export async function forget(email) {
  await rm(await pathFor(email), { force: true })
}

export async function readMail(email) {
  const path = await pathFor(email)
  const stat = await lstat(path)
  if (!stat.isFile() || stat.size > 128) throw new Error("Invalid local mail")
  const { token, expires } = JSON.parse(await readFile(path, "utf8"))
  if (expires <= Date.now() || !/^[0-9]{6}$/.test(token)) throw new Error("Expired")
  return token
}
