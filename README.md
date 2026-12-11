# BloodLink

A UK-first blood donation and blood-request mobile app for iOS and Android, built with Expo React Native and TypeScript.

## Current status

The repository contains the first mobile UI prototype, typed Supabase API helpers, an initial database schema, and automated validation workflow. The app currently uses fictional local demo data in its screens; authentication and real database data are not yet wired into the screens.

## Features in the prototype

- Home screen with safety guidance
- Donor directory screen with blood-group and area filters (fictional demo profiles)
- Blood request form prototype
- Donor profile and availability controls (local demo state)
- Supabase API helpers for email authentication, profile saving, donor search, and blood requests
- Row Level Security starter policies in `supabase/schema.sql`

## Stack

- Expo + React Native + TypeScript
- Supabase Auth and Postgres
- GitHub Actions for type checking and Expo bundle validation

## Configuration

The app is designed to read these public client values from environment variables:

- `EXPO_PUBLIC_SUPABASE_URL`
- `EXPO_PUBLIC_SUPABASE_ANON_KEY`

Never put a Supabase service-role key in the mobile app or commit secrets to GitHub.

## Local development

Install Node.js LTS, run `npm install`, copy `.env.example` to `.env`, add the public Supabase project URL and anon/publishable key once a project exists, then run `npx expo start`.

## Safety and privacy

Do not use real donor or patient data until the data-protection, security, safeguarding, moderation, and clinical-safety processes have been reviewed. BloodLink is a community coordination tool, not medical advice or an emergency service. Users must follow NHS Blood and Transplant and hospital guidance.