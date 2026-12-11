# BloodLink

A UK-first blood donation and blood-request app for iOS and Android, built with Expo React Native and TypeScript.

## Project status

Initial project setup is in progress. This repository will contain the mobile app, backend schema, and setup documentation.

## Development goals

- Donor profiles and blood-group selection
- Search for eligible donors by blood group and area
- Create and track urgent blood requests
- Consent-based contact and privacy controls
- Moderation and abuse prevention
- Clear safety guidance: BloodLink does not replace NHS or emergency medical services

## Stack

- Expo + React Native + TypeScript
- Supabase for authentication and database (free tier during development)
- Environment variables for public project configuration; never commit service-role keys

## Local development

Install Node.js LTS, then run `npm install` and `npx expo start`. Copy `.env.example` to `.env` and add the Supabase project URL and anon/publishable key when the backend is configured.

## Important

Do not use real donor or patient data until privacy, security, safeguarding, and UK data-protection requirements have been reviewed. The app is a coordination tool, not a medical service.