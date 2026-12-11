# BloodLink build plan

## Phase 1 — Mobile foundation
- Expo + React Native + TypeScript
- Mobile-first navigation and core screens
- Demo data clearly marked as fictional
- Initial safety and privacy messaging

## Phase 2 — Backend
- Create Supabase project and configure environment variables
- Apply and review `supabase/schema.sql`
- Add authentication, profile persistence, donor search, and request submission
- Add server-side moderation; do not expose privileged keys in the app

## Phase 3 — Safety and quality
- Validate inputs and prevent abuse/spam
- Consent-based donor visibility and contact flow
- Privacy notice, terms, data retention/deletion controls
- Test access policies and common mobile flows

## Phase 4 — Device builds
- Configure Expo Application Services if needed
- Create internal iOS/Android builds
- Store publication is a separate later phase

## Before real users
This product involves sensitive health-adjacent information and urgent requests. Complete a UK GDPR/data-protection review, threat model, moderation workflow, and NHS-aligned safety review before accepting real user data or publishing live requests. BloodLink must not imply clinical eligibility or replace NHS Blood and Transplant, hospitals, or emergency services.
