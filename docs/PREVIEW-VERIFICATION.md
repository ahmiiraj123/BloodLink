# BloodLink test preview verification

## Run locally

Use Node.js 22 or later for the validation commands. No account or provider keys are needed for the browser or database exercise:

```sh
npm ci
npm run typecheck
node scripts/check-health-html.mjs
npm test
npm run test:db
npx playwright install chromium
npm run test:browser
EXPO_NO_TELEMETRY=1 npx expo export --platform web
```

Use `CHROMIUM_PATH=/absolute/path/to/chromium` for a supported system Chromium. The browser script starts a loopback server itself; it intercepts the pinned test client and all transport, rejects unexpected origins, creates fictional accounts, uses reserved `.invalid` addresses, and closes the browser and server afterward. It never creates real accounts in hosted Supabase or sends messages. Don't test with real patient details, identifiers or uploaded files.

## What the two layers test

- **Browser journey:** sign up as a fictional patient, edit the profile, request a hospital link, approve it from a separate staff session, activate, choose a doctor and slot, book, approve, view as the clinician, edit clinician availability, add a patient-reported item, grant and revoke a limited share, cancel, read in-app status and sign out. Staff review of a fictional blood request is included. Mobile layouts test overflow on landing, patient, and clinician screens; staff overview is also exercised on desktop.
- **Database journey:** replays the ordered PostgreSQL migrations into fresh, in-memory PostgreSQL and uses the actual tables, row policies and RPCs with synthetic roles. See [database smoke tests](../scripts/db-smoke/README.md). Browser transport fixtures do not replace the SQL checks; neither replaces a staging test on the actual hosted services.

## Public design references

The [NHS Blood Donation](https://www.blood.co.uk/) page puts the primary donation action first; the [American Red Cross donor app](https://www.redcrossblood.org/blood-donor-app.html) separates finding, scheduling and tracking. BloodLink borrows those navigation patterns, not their marks, clinical claims or assets.

## Release boundaries

Keep this as a test preview. Apply the migration first on **a separately provisioned staging project** with fictional data before pointing any browser preview at it. Check real hosted account confirmation and MFA, staff account provisioning, actual email/push delivery in a sandbox, storage policies, backup/restore, and audit retention. Handle clinical governance, accessibility review, and data-protection launch sign-off separately. This branch does not change hosted auth configuration, connect Gmail to the BloodLink app, or authorize real patient/donor outreach.
