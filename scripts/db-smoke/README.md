# BloodLink database smoke test

From the BloodLink checkout, run with Node.js (no Supabase account, Docker, database URL or credentials):

```sh
fixture_tools="$(mktemp -d)"
npm install --prefix "$fixture_tools" --no-audit --no-fund @electric-sql/pglite@0.3.14
BLOODLINK_PGLITE_MODULE="$fixture_tools/node_modules/@electric-sql/pglite" node scripts/check-database.mjs
```

The test makes an in-memory PostgreSQL database, supplies minimal equivalents for
the Supabase-owned Auth and Storage objects referenced by the migrations, then
applies the ordered BloodLink migrations and exercises actual RPCs, table
constraints, server-side triggers, grants and row-level policies. The one
historical `CREATE EXTENSION pgcrypto` is omitted: it is not bundled by this
PGlite version and BloodLink uses only PostgreSQL's built-in `gen_random_uuid()`.
All accounts, addresses, records and emails are fictional; no provider is
contacted by the test.

The harness exercises account role creation, a synthetic AAL2 platform
bootstrap, hospital and doctor approval, linked patient booking, capacity,
bookings owned by the patient, record share and revocation, donor verification
and donation credit. It does not test password authentication, email
verification, authenticator enrollment, PostgREST, cloud storage, actual
communications delivery, or concurrent database connections. AAL1/AAL2 and
the JWT session identifiers are supplied as local fixtures, not proof of a
real authentication exchange. A passing test is not clinical validation.
