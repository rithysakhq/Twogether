import { start } from "./service.mjs"

const service = await start()
console.log("Twogether local demo listening at " + service.origin)
console.log("Use only example.test addresses. Stop with Control-C to discard the demo.")
let closing = false
async function stop() {
  if (closing) return
  closing = true
  await service.close()
  console.log("Demo stopped. Temporary database removed.")
}
for (const event of ["SIGINT", "SIGTERM", "SIGHUP"]) process.on(event, stop)
