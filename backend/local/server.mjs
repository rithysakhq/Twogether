import { asyncExitHook } from "exit-hook"
import { pathToFileURL } from "node:url"
import { start } from "./service.mjs"

export async function serve(port = 47832, online) {
  const service = await start({ port, online })
  console.log("Twogether local demo listening at " + service.origin)
  console.log("Use only example.test addresses. Stop with Control-C to discard the demo.")
  let closing
  const stop = () => closing ??= service.close().then(() => {
    console.log("Demo stopped. Temporary database removed.")
  })
  asyncExitHook(stop, { wait: 5000 })
  process.once("SIGHUP", stop)
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) await serve()
