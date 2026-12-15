# BloodLink Health — implementation notes

## Browser test workspace
- Main preview: https://ahmiiraj123.github.io/BloodLink/
- Health workspace: https://ahmiiraj123.github.io/BloodLink/health.html
- Platform administration: https://ahmiiraj123.github.io/BloodLink/admin.html
- The health workspace uses the same Supabase Auth and Postgres project as the Expo client. Platform roles and permissions are separate from healthcare roles.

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

## Platform administration and database migrations

The project migration history is checked into `supabase/migrations/`. Platform administration is handled separately in `admin.html`; its role table is not the healthcare `user_roles` table.

After the fresh data reset, no accounts exist. Create the first owner account through `admin.html` using the server-side allowlisted owner email. If email confirmation is enabled, confirm the email and sign in again. Enrol and verify an authenticator TOTP factor; all platform admin RPCs require an AAL2 session. A manager can only receive the specific permissions assigned by the Super Admin. Initial bootstrap is closed after the first Super Admin is created.

Before production, enable Supabase Auth leaked-password protection in the Auth security settings and review all existing SECURITY DEFINER RPC permissions. The browser UI does not replace database-side authorization.

## Email delivery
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

## Doctor and appointments preview
- In **Platform administration → Hospital review**, a Super Admin with MFA verifies the doctor’s registration, reviews the application, then links a confirmed user ID from **Users**. A doctor's professional identity is not self-editable.
- The doctor signs in through the Health workspace and opens **Doctor workspace**. Only their linked appointments, booking references and scheduled times appear. No patient clinical history is included in this view.
- The doctor can update their own bio, working days, hours and whether they accept new bookings. Hospital staff can manage the active schedule in **Doctors & slots**. A change blocks new bookings outside availability and leaves existing appointments unchanged.
- An active patient can request an appointment only at their linked active hospital. Displayed capacity is based on the database slot and doctor-day limits. Booking is confirmed by the server, not by the displayed count.
- Use only synthetic patient and staff profiles in this preview. Native builds, physical-device push, clinical data deployment and live email delivery are not certified by this preview.
