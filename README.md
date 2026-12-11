# BloodLink

A UK-first blood donation and blood-request mobile app for iOS and Android, built with Expo React Native and TypeScript.

## Current status

The Supabase project is connected and the initial database has been created. It contains `profiles` and `blood_requests` tables with Row Level Security enabled. The repository contains the first mobile UI prototype and typed Supabase API helpers. The current screens still use fictional local demo data; authentication and live database data must be connected to the UI before real-world testing.

## Features in the prototype

- Home screen with safety guidance
- Donor directory screen with blood-group and area filters (fictional demo profiles)
- Blood request form prototype
- Donor profile and availability controls (local demo state)
- Supabase API helpers for email authentication, profile saving, donor search, and blood requests
- Row Level Security policies in `supabase/schema.sql`

## Stack

- Expo + React Native + TypeScript
- Supabase Auth and Postgres
- GitHub Actions for type checking and Expo bundle validation

## Supabase project

- Project URL: `https://ibhuapplvzaquftpaygz.supabase.co`
- Region: EU Central (Frankfurt)
- Public client configuration uses `EXPO_PUBLIC_SUPABASE_URL` and `EXPO_PUBLIC_SUPABASE_ANON_KEY` (a Supabase publishable key is also supported in this variable).
- Never put a Supabase service-role/secret key in the mobile app or commit it to GitHub.

## Local development

Install Node.js LTS, run `npm install`, copy `.env.example` to `.env`, set the project URL and publishable/anon client key, then run `npx expo start`.

## Safety and privacy

Do not use real donor or patient data until data-protection, security, safeguarding, moderation, and clinical-safety processes have been reviewed. BloodLink is a community coordination tool, not medical advice or an emergency service. Users must follow NHS Blood and Transplant and hospital guidance.
