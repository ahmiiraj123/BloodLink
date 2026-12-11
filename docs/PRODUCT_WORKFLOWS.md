# BloodLink product workflows and launch plan

BloodLink is a UK-first community coordination prototype. It must not replace NHS Blood and Transplant, a hospital blood bank, clinical triage, or emergency services.

## Account and role model

- **Basic user**: creates an account, confirms email, completes a profile, chooses an active verified hospital, opts into the directory, requests a blood-group test, reports donations, responds to approved requests, and messages other participants where consent is enabled.
- **Doctor / hospital staff**: applies with a professional registration number and hospital association. Access remains pending until an administrator verifies the hospital and professional details. Active hospital members can view profiles linked to their hospital, verify blood groups, configure test-booking fees, review requests for their hospital, and escalate any request by request number.
- **Administrator**: reviews hospitals and doctor access, manages account roles and activation, reviews requests, handles reports and disputes, suspends accounts, and audits sensitive actions. Role changes are never accepted from user-editable profile fields.

## Account activation and blood-group verification

1. Register and confirm the email address.
2. Complete a profile with display name and general area.
3. Link to a verified active hospital.
4. Activate the account. Active account status permits submitting requests; it does **not** certify medical eligibility.
5. A donor may enter a blood group, but it remains unverified until an approved hospital verifies it. Changing the blood group resets verification.
6. Donor search only returns available, opted-in, active profiles with hospital-verified blood groups. The donor chooses hidden, hospitals-only, or all signed-in users.
7. Users may request a blood-group test only at hospitals that have enabled the service. The fee is shown in GBP before booking; the hospital confirms the appointment and any applicable fee.

## Hospital onboarding

1. A doctor submits official hospital details and professional registration.
2. Hospital and doctor membership applications remain pending.
3. An administrator verifies the institution and professional details independently, then approves each record.
4. Only active hospital members can see profiles linked to that hospital or use doctor tools.
5. Hospital staff can publish whether blood-group tests are offered, whether they are free, the exact fee in pence/GBP, and booking instructions.

## Blood-request workflow

1. An active user submits a request with blood group requested, area, optional hospital, reason, and minimal coordination details.
2. The request begins as pending_review; it is not broadcast before hospital review.
3. The assigned/linked hospital team or administrator approves or rejects it. The app shows a unique request number.
4. An approved request is queued for in-app, email and push notifications to eligible opted-in donors. SMS is queued only for users who explicitly enable it and provide a phone number.
5. An approved doctor or administrator can mark any request urgent by request number, with a reason and audit trail. This creates urgent notification jobs.
6. A donor can offer to help, and the requester can respond. Donor contact details are not exposed by default; use consented in-app messaging.
7. Hospital teams confirm fulfilment. BloodLink never decides medical compatibility or clinical urgency.

## Donation history and points

- Users may report a donation date, hospital and optional reason.
- A reported donation is not treated as verified until an approved hospital confirms it.
- Each hospital-verified donation adds 100 points in the points ledger. Points are recognition only, not money, medical priority, or a claim about donation eligibility.
- Duplicate verification is prevented; disputes and review actions are audited.

## Safety, privacy and moderation

- BloodLink does not sell blood or facilitate payment to donors. UK blood donors are unpaid volunteers; see [NHS Blood and Transplant](https://www.nhsbt.nhs.uk/what-we-do/blood-services/blood-transfusion/transfusion-faqs/). Any future expense-reimbursement feature would require specialist legal and clinical review.
- Do not store patient names, NHS numbers, diagnoses, or detailed medical records in request descriptions.
- Blood group, donation history, test bookings and hospital linkage may reveal health information. Before real-world launch, complete a UK GDPR lawful-basis and Article 9 condition assessment, data-protection impact assessment, retention schedule, privacy notice, incident process and independent security review. See [ICO special-category data guidance](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/lawful-basis/a-guide-to-lawful-basis/special-category-data/).
- Users can hide their donor listing, disable contact, block accounts and report concerns.
- Use general area rather than exact home address in public donor search. Never expose phone numbers unless the user has separately consented.
- BloodLink is not an emergency service. Users must contact their hospital team or call 999 for a life-threatening emergency.

## Current implementation status

### Database foundation implemented
- Role table with a default basic-user role; client-side users cannot promote themselves.
- Hospitals and pending doctor memberships with administrator approval RPCs.
- Account activation and hospital linking.
- Blood-group verification and automatic reset if a user changes their entered blood group.
- Donor visibility preferences and safer column-level access to profile information.
- Test booking records and transparent hospital service fees.
- Request number, doctor/admin review, urgent escalation with audit trail.
- Donation history, verification and points ledger.
- In-app conversation/message tables, user blocking/reporting, notification preferences and notification outbox.

### Browser preview UI implemented
- Hospital listing, hospital registration and doctor application.
- Hospital linking and account activation.
- Donor visibility and in-app contact preference.
- Blood-group test booking request and hospital fee configuration.
- Hospital-linked profile lookup and blood-group verification tools.
- Admin queues for hospital, doctor and request review.
- Doctor/admin urgent escalation by request number.

### Still requires implementation and end-to-end tests
- Assign the first administrator account securely.
- Real email delivery worker for queued notifications.
- Expo push token registration and push delivery worker.
- SMS provider integration and phone verification (SMS is likely paid).
- Complete in-app chat screens and donor offer/acceptance UI.
- Full native-app parity with the browser preview.
- Admin account suspension, report moderation, request assignment, audit-log UI, deletion/export requests, rate limits, abuse prevention, and automated tests.
- Clinical, legal, safeguarding, accessibility, and data-protection review before public use.

## Notifications: what is and is not live

The database queues email, push, SMS and in-app notification jobs after request approval and urgent escalation. Queueing is implemented; delivery is **not** live until a trusted worker and provider credentials are configured. Do not tell users that an email, push or SMS was sent until the provider confirms delivery.
