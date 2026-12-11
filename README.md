# BloodLink

A UK-first blood donation and blood-request mobile app for iOS and Android, built with Expo React Native, TypeScript and Supabase.

## Live browser test preview

Open the live browser test app at: https://ibhuapplvzaquftpaygz.supabase.co/functions/v1/bloodlink-preview

This lightweight web test client is hosted as a public Supabase Edge Function and uses the same Supabase Auth and Postgres database as the app. GitHub Pages deployment is not used because the connected GitHub integration cannot create the Pages site in repository settings. The GitHub Actions workflow validates TypeScript and exports the Expo web bundle as an artifact.

## Current status

The app screens are now connected to Supabase Auth and live database operations. Users can register or sign in, save their donor profile, opt in to the donor directory, search available opted-in donors, submit blood requests for review, and view their own requests. The UI no longer displays fictional donor profiles.

The database is provisioned in Supabase EU Central (Frankfurt). Row Level Security is enabled on both user-facing tables, client grants are limited to SELECT/INSERT/UPDATE for signed-in users, and anonymous table access is revoked.

## Features

- Email registration and sign-in
- Donor profile with blood group, general area, availability and explicit directory opt-in
- Donor search filtered by blood group and area
- Blood request submission and private list of the signed-in user's requests
- Row Level Security policies and least-privilege client table grants
- Expo web preview build and GitHub Actions validation workflow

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
