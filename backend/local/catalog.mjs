import assert from "node:assert/strict"
import { fileURLToPath } from "node:url"
import { writeFile } from "node:fs/promises"
import { openCluster } from "./cluster.mjs"

const types = new Map(Object.entries({
  bool: "boolean", int4: "number", uuid: "string", text: "string", bytea: "Uint8Array",
  date: "string", timestamptz: "string", jsonb: "Json",
}))

function field(name, type, optional = false) {
  assert.match(name, /^[a-z][a-z0-9_]*$/)
  assert.ok(types.has(type), "Map PostgreSQL type " + type + " before regenerating")
  return name + (optional ? "?" : "") + ": " + types.get(type)
}

// Only inspect catalog metadata in the freshly migrated development database.
// No data, connection strings, remote clients or environment-selected projects.
export async function catalog(pool) {
  const { rows } = await pool.query(
    "select c.relname, a.attname, t.typname, a.attnotnull " +
    "from pg_catalog.pg_class c join pg_catalog.pg_attribute a on c.oid=a.attrelid " +
    "join pg_catalog.pg_type t on a.atttypid=t.oid " +
    "where c.relnamespace='tw_private'::regnamespace and c.relkind='r' " +
    "and a.attnum>0 and not a.attisdropped order by c.relname, a.attnum")
  const tables = Map.groupBy(rows, row => row.relname)
  assert.ok(tables.has("members") && tables.has("notes"))
  const { rows: functions } = await pool.query(
    "select p.proname, p.proargnames, p.pronargdefaults, r.typname as result, " +
    "array(select t.typname::text from unnest(p.proargtypes) with ordinality a(oid,n) " +
    "join pg_catalog.pg_type t on t.oid=a.oid order by a.n) as args " +
    "from pg_catalog.pg_proc p join pg_catalog.pg_type r on p.prorettype=r.oid " +
    "where p.pronamespace='public'::regnamespace and has_function_privilege('authenticated',p.oid,'EXECUTE')")
  assert.deepEqual(functions.map(f => f.proname), ["together_v1"])
  const fn = functions[0]
  assert.equal(fn.result, "jsonb")
  const args = fn.args.map((type, i) => field(fn.proargnames[i], type, i >= fn.args.length - fn.pronargdefaults))
  return [
    "// Generated with npm run types on disposable PostgreSQL. Do not edit.",
    "export type Json = null | string | boolean | number | Json[] | { [key: string]: Json }",
    "",
    "export type Database = {",
    "  public: {",
    "    Tables: Record<never, never>",
    "    Views: Record<never, never>",
    "    Functions: {",
    "      " + fn.proname + ": { Args: { " + args.join(", ") + " }, Returns: Json }",
    "    }",
    "    Enums: Record<never, never>",
    "    CompositeTypes: Record<never, never>",
    "  }",
    "}",
    "",
    "// Server rows for migration review. Dates use ISO strings, bytea uses raw bytes.",
    "// These private relations have no public client read or write interface.",
    "export type PrivateRows = {",
    ...[...tables].flatMap(([table, columns]) => [
      "  " + table + ": {",
      ...columns.map(c => "    " + field(c.attname, c.typname) + (c.attnotnull ? "" : " | null")),
      "  }",
    ]),
    "}",
    "",
  ].join("\n")
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const db = await openCluster()
  try {
    await writeFile(new URL("../database.types.ts", import.meta.url), await catalog(db.pool))
  } finally {
    await db.close()
  }
}
