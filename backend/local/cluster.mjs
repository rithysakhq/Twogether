import { randomBytes } from "node:crypto"
import { mkdtemp, readdir, readFile, rm } from "node:fs/promises"
import { createServer } from "node:net"
import { tmpdir } from "node:os"
import { join } from "node:path"
import EmbeddedPostgres from "embedded-postgres"
import pg from "pg"

const loopback = "127.0.0.1"
const migrations = new URL("../supabase/migrations/", import.meta.url)

async function freePort() {
  const socket = createServer()
  await new Promise((resolve, reject) => {
    socket.once("error", reject)
    socket.listen(0, loopback, resolve)
  })
  const { port } = socket.address()
  await new Promise(resolve => socket.close(resolve))
  return port
}

// The embedded server and the HTTP gateway both receive termination signals.
// Drain the connection pool once before either caller stops the same database.
class LocalPostgres extends EmbeddedPostgres {
  #stopping
  stop() {
    return this.#stopping ??= (async () => {
      await this.drain?.()
      await super.stop()
    })()
  }
}

// No connection string, Docker daemon or inherited PG target. A new, private
// database directory and password are allocated for each invocation.
export async function openCluster({ until = Infinity } = {}) {
  process.umask(0o077)
  for (const key of Object.keys(process.env)) {
    if (key.startsWith("PG")) delete process.env[key]
  }
  const root = await mkdtemp(join(tmpdir(), "twogether-pg-"))
  const password = randomBytes(32).toString("hex")
  const port = await freePort()
  const user = "tw_runner"
  const server = new LocalPostgres({
    databaseDir: join(root, "data"), port, user, password,
    authMethod: "scram-sha-256",
    initdbFlags: ["--encoding=UTF8", "--locale=C"],
    postgresFlags: ["-h", loopback, "-c", "unix_socket_directories=",
      "-c", "log_statement=none", "-c", "log_min_error_statement=panic",
      "-c", "log_parameter_max_length_on_error=0", "-c", "timezone=UTC"],
    persistent: false, autoRehydrateSymlinks: true,
    onLog() {}, onError() {},
  })
  const pool = new pg.Pool({
    host: loopback, user, password, port, database: "postgres",
    max: 6, connectionTimeoutMillis: 3500, statement_timeout: 5000, ssl: false,
  })
  let index = 0
  let shuttingDown = false
  pool.on("error", () => {
    // node-postgres discards failed idle connections. Never log a client object.
    if (!shuttingDown) console.warn("A local database connection closed. The next request will reconnect.")
  })
  server.drain = async () => {
    shuttingDown = true
    await pool.end()
  }
  const close = async () => {
    await server.stop()
    await rm(root, { recursive: true, force: true })
  }
  async function upgrade(count = Infinity) {
    const paths = (await readdir(migrations)).filter(x => /^\d+_.*\.sql$/.test(x)).sort()
    while (index < Math.min(paths.length, count)) {
      const sql = await readFile(new URL(paths[index], migrations), "utf8")
      const connection = await pool.connect()
      try {
        await connection.query("begin")
        await connection.query(sql)
        await connection.query("commit")
        index++
      } catch (error) {
        await connection.query("rollback")
        throw error
      } finally {
        connection.release()
      }
    }
  }
  try {
    await server.initialise()
    await server.start()
    await pool.query(await readFile(new URL("./auth.sql", import.meta.url), "utf8"))
    await upgrade(until)
  } catch (error) {
    await close()
    throw error
  }

  async function userFor(email) {
    const { rows } = await pool.query(
      "insert into auth.users(email) values ($1) on conflict(email) do update set email=excluded.email returning id", [email])
    return rows[0].id
  }

  // Substitute only the work normally performed by the trusted API gateway.
  // The RPC executes as authenticated, with a transaction-local subject.
  async function call(id, op, arg = {}) {
    const connection = await pool.connect()
    try {
      await connection.query("begin")
      await connection.query("select set_config('request.jwt.claim.sub', $1, true)", [id])
      await connection.query("set local role authenticated")
      const { rows: [row] } = await connection.query(
        "select public.together_v1($1, $2::jsonb) as result", [op, JSON.stringify(arg)])
      if (op === "delete" && row.result.deletionRequested) {
        await connection.query("reset role")
        await connection.query("delete from auth.users where id=$1 and exists (select from tw_private.deletion_requests where person=$1)", [id])
        row.result = { deleted: true }
      }
      await connection.query("commit")
      return row.result
    } catch (error) {
      await connection.query("rollback")
      throw error
    } finally {
      connection.release()
    }
  }
  return { call, close, userFor, pool, upgrade }
}
