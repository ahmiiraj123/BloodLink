# BloodLink Health — implementation notes

## Browser test workspace
- Main preview: https://ahmiiraj123.github.io/BloodLink/
- Health workspace: https://ahmiiraj123.github.io/BloodLink/health.html
- The health workspace uses the same Supabase Auth and Postgres project as the Expo client.

## Current implemented areas
- Normal user signup/login and hospital application signup.
- Hospital GPS capture and pending-location application state.
- Admin hospital and doctor review, and user profile approval.
- Patient-reported conditions, allergies, medicines, immunisations, measurements, test results and private health-document uploads; visit timeline with hospital, procedures, treatments and medicines.
- Hospital doctor records, registration references, working days/hours, per-doctor daily appointment limits, overlap-checked slot generation, configurable booking windows, capacity-limited booking, approval/rejection/cancellation.
- Hospital patient lookup constrained by linked/appointment/share permissions; encounter and test-result entry.
- Time-limited patient-controlled health record sharing and revocation.
- Hospital-link request/confirmation workflow, with a configurable verified-user switch interval.
- Blood requests, matching donor notification records, donor acceptance and contact details restricted to the requester and accepted donors.
- In-app notification records, email outbox, push outbox, email and Expo push dispatch Edge Functions.
- Database RLS policies, private-schema authorization helpers, access audit entries and database-side booking-capacity checks.

## Database migrations\nThe project migration history is checked into `supabase/migrations/`. The initial admin bootstrap file is intentionally a no-op for fresh installations; assign the first admin only after creating and confirming the account.\n\n## Email delivery
The email dispatcher is deployed as Supabase Edge Function `bloodlink-email-dispatcher`. The database queues email events; the dispatcher sends them through Resend.

Configure these Supabase Edge Function secrets before expecting email delivery:
- `RESEND_API_KEY`: a Resend API key.
- `BLOODLINK_FROM_EMAIL`: a sender identity verified with Resend, e.g. `BloodLink Health <notifications@your-verified-domain.example>`.

Until those secrets are configured, the dispatcher intentionally returns a clear configuration error and queued messages remain in the database. Supabase Auth confirmation emails are controlled separately by Supabase Auth SMTP settings.

## Push delivery
The `bloodlink-push-dispatcher` Edge Function processes the push outbox through Expo Push Service. The native Expo client now attempts to request notification permission and register its Expo push token in `push_device_tokens`.

Native push delivery still depends on Expo/EAS project configuration and valid iOS/Android push credentials. Devices without a registered token receive in-app notifications but cannot receive a push alert. Web browsers do not register Expo native push tokens.

## Safety and readiness
This is a development prototype, not a clinically validated electronic health record. Do not enter real patient data until the project has undergone a UK GDPR/Data Protection Act review, clinical safety review, threat modelling, backup/restore testing, retention policy implementation, incident response planning and appropriate healthcare interoperability assessment.

Clinical records distinguish patient-reported information from clinician-recorded or imported information. The platform should not be represented as an NHS-connected record system unless the required agreements and technical integrations have actually been completed.
