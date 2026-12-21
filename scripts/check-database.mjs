import { readFile, readdir } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
const require = createRequire(import.meta.url);
const { PGlite } = require(process.env.BLOODLINK_PGLITE_MODULE
  ? resolve(process.env.BLOODLINK_PGLITE_MODULE) : '@electric-sql/pglite');
const db = new PGlite();
const path = name => new URL(name, import.meta.url);
try {
  await db.exec(await readFile(path('./db-smoke/platform.sql'), 'utf8'));
  const migrations = (await readdir(path('../supabase/migrations/'))).filter(x => /^\d{14}_.+\.sql$/.test(x)).sort();
  for (const name of migrations) {
    const sql = await readFile(path('../supabase/migrations/' + name), 'utf8');
    // This extension is not bundled by PGlite. Core PostgreSQL supplies gen_random_uuid().
    const statement = name === '20261211134936_bloodlink_initial_schema.sql'
      ? sql.replace(/^create extension if not exists pgcrypto;$/m, '') : sql;
    try { await db.exec(statement); }
    catch (error) { throw new Error(`Migration ${name}: ${error.message}`, { cause: error }); }
  }
  console.log(`PASS: ${migrations.length} ordered migrations applied to fresh in-memory PostgreSQL`);
  const result = await db.exec(await readFile(path('./db-smoke/journeys.sql'), 'utf8'));
  for (const statement of result) for (const row of statement.rows)
    if (row.test) console.log(`PASS: ${row.test}`);
} catch (error) {
  console.error(error.stack);
  process.exitCode = 1;
} finally {
  await db.close();
}
