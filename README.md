# BloodLink

A UK-first blood donation and blood-request mobile app for iOS and Android, built with Expo React Native, TypeScript and Supabase.

## Live browser test preview

Open the browser test app at: https://ahmiiraj123.github.io/BloodLink/

Open the expanded personal-health workspace at: https://ahmiiraj123.github.io/BloodLink/health.html

The browser preview is a lightweight HTML client using the same Supabase Auth and Postgres database as the Expo app. GitHub Actions deploys the static preview; the separate Expo validation workflow runs TypeScript checking and exports the native app's web bundle as an artifact.

## Current status

The database now includes the original blood donation workflows plus health records, hospital doctors, appointment slots and bookings, patient encounters, medicines, allergies, conditions, test results, time-limited health-record sharing, hospital-link confirmation, private accepted-donor contact details, in-app notifications, email outbox and push outbox. The new browser workspace adds patient, hospital and admin dashboards. See [Health platform implementation notes](docs/HEALTH_PLATFORM.md).

**Important:** the first administrator account has been assigned. Email and Expo push dispatchers are deployed, but email delivery requires the Resend secrets documented in `docs/HEALTH_PLATFORM.md`; native push requires valid Expo/EAS and platform credentials. The app is a prototype and is not ready for real patient data or public medical use.

## Features

- Email registration and sign-in with live-site confirmation redirect
- Donor profile with availability, explicit opt-in, and visibility settings
- Donor search limited by row-level security to verified, active, opted-in donors
- Hospital registration and administrator approval
- Hospital-managed doctor applications with specialties, working days, hours and administrator approval
- Account linking to an active hospital and account activation before blood requests
- Hospital appointment booking, per-doctor daily capacity, configurable booking windows and transparent test-service fees
- Hospital verification of donor blood groups; changing a group resets verification
- Blood requests with unique request numbers, hospital review, and doctor/admin urgency escalation
- Donation history, hospital verification and recognition points
- Private in-app donor/requester chat, account blocking and user reports
- In-app, email-outbox and push-outbox notification workflows; Resend and native push delivery require provider/platform configuration
- Row Level Security and column-level grants for sensitive profile fields

## Testing the browser preview

1. Open the [BloodLink Health workspace](https://ahmiiraj123.github.io/BloodLink/health.html).
2. Sign in with a confirmed test account and save a profile.
3. Open **Hospitals** to find approved hospitals and review your current hospital link. Hospital accounts must be approved by an administrator before managing patients or appointments.
4. Link an active hospital and activate the account before submitting a request.
5. Donor search requires an active profile, explicit availability/opt-in, and a hospital-verified blood group.
6. Test notification delivery only after a delivery worker and provider credentials are configured.

## Stack

- Expo + React Native + TypeScript
- Supabase Auth and Postgres
- GitHub Actions for type checking and Expo web export

## Supabase project

- Project URL: `https://ibhuapplvzaquftpaygz.supabase.co`
- Region: EU Central (Frankfurt)
- Public client configuration: `EXPO_PUBLIC_SUPABASE_URL` and `EXPO_PUBLIC_SUPABASE_ANON_KEY`. A Supabase publishable key is supported in the second variable.
- Never put a Supabase service-role/secret key in the mobile app or commit it to GitHub. The client key is intentionally public; database policies must protect all data.

## Local development

Install Node.js LTS, run `npm install`, copy `.env.example` to `.env`, set the project URL and publishable/anon client key, then run `npx expo start`.

## Testing

The pull-request validation workflow runs the TypeScript check and exports the Expo web bundle before changes are merged.

1. Open the browser preview when the GitHub Pages workflow has deployed.
2. Create an account with an email address you can access. If email confirmation is enabled, confirm the message before signing in.
3. Save a profile, explicitly opt in to donor search, then search for it from a second test account.
4. Submit a test request and verify it appears only in the submitting account's request list.

## Safety and privacy

This is a prototype and is not ready for real patient or donor data or public medical use. Before launch, arrange appropriate UK data-protection review, moderation, safeguarding, clinical-safety review and operational oversight. Do not enter patient names, NHS numbers or other sensitive medical information. BloodLink is not medical advice or an emergency service. In a life-threatening emergency in the UK, call 999 and follow hospital/NHS Blood and Transplant guidance.
