-- Fictional users, session claims and business data; no communications worker runs.
create function pg_temp.assert_ok(ok boolean, description text) returns text language plpgsql as $$
begin if ok is not true then raise exception 'Assertion failed: %', description; end if; return description; end $$;
create function pg_temp.fixture_id(n int) returns uuid language sql immutable as $$
  select ('10000000-0000-4000-8000-' || lpad(n::text,12,'0'))::uuid $$;
create function pg_temp.as_actor(n int, level text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims',jsonb_build_object('sub',pg_temp.fixture_id(n),'session_id',pg_temp.fixture_id(n+100),'aal',level,'role','authenticated')::text,false) $$;

insert into auth.users(id,email,email_confirmed_at)
select pg_temp.fixture_id(n), label || '@bloodlink.invalid', now()
from (values (1,'patient'),(2,'hospital'),(3,'clinician'),(4,'administrator'),(5,'donor'),(6,'second-patient')) users(n,label);
insert into auth.sessions(id,user_id)
select pg_temp.fixture_id(n+100),pg_temp.fixture_id(n) from generate_series(1,6) n;
insert into private.platform_bootstrap_allowlist(email) values('administrator@bloodlink.invalid');

set role authenticated;
select pg_temp.as_actor(4);
do $$
begin
  perform public.platform_admin_bootstrap();
  raise exception 'Test failed: platform bootstrapped without MFA';
exception when insufficient_privilege then
  if sqlerrm <> 'Multi-factor authentication is required for platform administration.' then raise; end if;
end $$;
select 'Platform bootstrap rejects an AAL1 session' test;
select pg_temp.as_actor(4,'aal2');
select pg_temp.assert_ok((public.platform_admin_bootstrap()->>'role')='super_admin',
  'Allowlisted synthetic account bootstraps at AAL2') test;
select pg_temp.as_actor(2);
insert into public.hospitals(id,name,address,area,postcode,created_by)
values(pg_temp.fixture_id(20),'Training Hospital','5 Fictional Lane','Training Area','XX1 1XX',auth.uid());
select pg_temp.assert_ok((select status='pending_review' from public.hospitals where id=pg_temp.fixture_id(20)),
  'Hospital account submits a pending fictional hospital') test;

select pg_temp.as_actor(4,'aal2');
select public.platform_admin_review_hospital(pg_temp.fixture_id(20),'active','Fictional exercise');
select pg_temp.assert_ok((select status='active' from public.hospitals where id=pg_temp.fixture_id(20)),
  'MFA-authenticated platform admin approves hospital') test;

select pg_temp.as_actor(2);
insert into public.hospital_doctors(id,hospital_id,full_name,specialty,professional_registration_number,working_days,created_by)
values(pg_temp.fixture_id(21),pg_temp.fixture_id(20),'Dr Training','Training','DEMO-ONLY-1',array[0,1,2,3,4,5,6]::smallint[],auth.uid());
select pg_temp.assert_ok((select status='pending_review' from public.hospital_doctors where id=pg_temp.fixture_id(21)),
  'Hospital submits a doctor for separate approval') test;

select pg_temp.as_actor(4,'aal2');
select public.platform_review_doctor(pg_temp.fixture_id(21),'active');
select public.set_doctor_account_binding(pg_temp.fixture_id(21),pg_temp.fixture_id(3));
select pg_temp.as_actor(3);
select pg_temp.assert_ok((select count(*)=1 from public.list_my_doctor_profiles() where doctor_id=pg_temp.fixture_id(21)),
  'Verified doctor sees the bound profile in their workspace') test;

select pg_temp.as_actor(2);
insert into public.appointment_slots(id,hospital_id,doctor_id,starts_at,ends_at,capacity,created_by)
select pg_temp.fixture_id(22),pg_temp.fixture_id(20),pg_temp.fixture_id(21),
  ((now() at time zone 'Europe/London')::date+1+time '10:00') at time zone 'Europe/London',
  ((now() at time zone 'Europe/London')::date+1+time '10:20') at time zone 'Europe/London',
  1,auth.uid();

select pg_temp.as_actor(1);
insert into public.profiles(id,display_name,area) values(auth.uid(),'Fictional Patient','Training Area');
select pg_temp.assert_ok((select role='basic_user' from public.user_roles where user_id=auth.uid())
  and (select count(*)=0 from public.list_my_doctor_profiles()), 'New patient defaults to basic user with no doctor workspace') test;
select pg_temp.assert_ok((select count(*)=0 from public.list_available_appointment_slots(pg_temp.fixture_id(20),pg_temp.fixture_id(21))),
  'Unlinked patient sees no bookable linked-hospital slots') test;
select set_config('bloodlink.link_request',public.request_hospital_link(pg_temp.fixture_id(20))::text,false);

select pg_temp.as_actor(2);
select public.review_hospital_link_request(current_setting('bloodlink.link_request')::uuid,true,'Fixture approval');
select pg_temp.as_actor(1);
select public.activate_my_profile();
select pg_temp.assert_ok((select linked_hospital_id=pg_temp.fixture_id(20) and activation_status='active'
  from public.profiles where id=auth.uid()),'Hospital confirms link and patient activates profile') test;
select pg_temp.assert_ok((select available_count=1 from public.list_available_appointment_slots(pg_temp.fixture_id(20),pg_temp.fixture_id(21))),
  'Activated linked patient sees correct available appointment capacity') test;
select set_config('bloodlink.booking',(public.book_appointment(pg_temp.fixture_id(22),'Synthetic appointment')).id::text,false);
select pg_temp.assert_ok((select status='pending' and booking_reference like 'BLH-%'
  from public.appointments where id=current_setting('bloodlink.booking')::uuid),
  'Patient creates a pending appointment and receives a booking reference') test;
select pg_temp.assert_ok((select available_count=0 from public.list_available_appointment_slots(pg_temp.fixture_id(20),pg_temp.fixture_id(21))),
  'The remaining slot capacity becomes zero after booking') test;

select pg_temp.as_actor(6);
insert into public.profiles(id,display_name,area) values(auth.uid(),'Fictional Second Patient','Training Area');
select pg_temp.assert_ok(not exists(select 1 from public.appointments where id=current_setting('bloodlink.booking')::uuid),
  'Unrelated patient cannot see appointment in their history') test;
select set_config('bloodlink.second_link',public.request_hospital_link(pg_temp.fixture_id(20))::text,false);

select pg_temp.as_actor(2);
select public.review_hospital_link_request(current_setting('bloodlink.second_link')::uuid,true,'Fixture approval');
select pg_temp.as_actor(6);
select public.activate_my_profile();
update public.profiles set blood_group='A+', is_available=true, contact_opt_in=true,donor_visibility='all_users'
where id=auth.uid();
do $$
begin
  perform public.book_appointment(pg_temp.fixture_id(22),'Synthetic second appointment');
  raise exception 'Test failed: sold-out appointment unexpectedly booked';
exception when raise_exception then
  if sqlerrm <> 'All appointments for this slot are booked' then raise; end if;
end $$;
select 'A second linked patient cannot book a full slot' test;

select pg_temp.as_actor(2);
select public.decide_appointment(current_setting('bloodlink.booking')::uuid,'approved','Fixture confirmation');
select pg_temp.as_actor(3);
select pg_temp.assert_ok((select count(*)=1 from public.list_my_doctor_appointments(pg_temp.fixture_id(21))
  where appointment_id=current_setting('bloodlink.booking')::uuid and status='approved'),
  'Assigned doctor sees the hospital-approved booking') test;
select pg_temp.as_actor(1);
select pg_temp.assert_ok((select status='approved' from public.appointments
  where id=current_setting('bloodlink.booking')::uuid),
  'Patient sees approved status in their own history') test;
select public.decide_appointment(current_setting('bloodlink.booking')::uuid,'cancelled','Fixture cancellation');
select pg_temp.assert_ok((select available_count=1 from public.list_available_appointment_slots(pg_temp.fixture_id(20),pg_temp.fixture_id(21))),
  'Cancelling the appointment reopens slot capacity') test;

reset role;
select pg_temp.assert_ok((select count(*)>=1 from public.email_outbox where recipient_email='patient@bloodlink.invalid'
  and event_type like 'appointment%'), 'Patient appointment events enqueue mock-address mail without sending') test;

set role authenticated;
select pg_temp.as_actor(1);
insert into public.patient_conditions(patient_id,condition_name) values(auth.uid(),'Fictional record');
select pg_temp.assert_ok((select count(*)=1 from public.patient_conditions where source_type='patient_reported'),
  'Patient saves a record with patient-reported provenance') test;
select pg_temp.as_actor(2);
select pg_temp.assert_ok(not exists(select 1 from public.patient_conditions where patient_id=pg_temp.fixture_id(1)),
  'Hospital link alone does not expose the health record') test;
select pg_temp.as_actor(1);
select set_config('bloodlink.share',public.grant_health_record_share(pg_temp.fixture_id(20),array['conditions'],7)::text,false);
select pg_temp.as_actor(2);
select pg_temp.assert_ok((select count(*)=1 from public.patient_conditions where patient_id=pg_temp.fixture_id(1)),
  'Hospital can read a health record only after a scoped patient share') test;
select pg_temp.as_actor(1);
select public.revoke_health_record_share(current_setting('bloodlink.share')::uuid);
select pg_temp.as_actor(2);
select pg_temp.assert_ok(not exists(select 1 from public.patient_conditions where patient_id=pg_temp.fixture_id(1)),
  'Revoking consent removes hospital access to the record') test;

-- One synthetic approved clinical membership for legacy donation verification workflows.
reset role;
insert into public.hospital_memberships(hospital_id,user_id,status)
values(pg_temp.fixture_id(20),pg_temp.fixture_id(3),'active');
set role authenticated;
select pg_temp.as_actor(5);
insert into public.profiles(id,display_name,area,blood_group,is_available,contact_opt_in,donor_visibility)
values(auth.uid(),'Fictional Donor','Training Area','O-',true,true,'all_users');
select set_config('bloodlink.donor_link',public.request_hospital_link(pg_temp.fixture_id(20))::text,false);
select pg_temp.as_actor(2);
select public.review_hospital_link_request(current_setting('bloodlink.donor_link')::uuid,true,'Fixture approval');
select pg_temp.as_actor(5);
select public.activate_my_profile();
select public.apply_to_be_donor();
select pg_temp.as_actor(6);
select public.apply_to_be_donor();
do $$
begin
  perform public.review_donor_application(pg_temp.fixture_id(6),true,'A+');
  raise exception 'Donor verified their own identity';
exception when insufficient_privilege then null;
end $$;
select 'An applicant cannot verify their own identity' test;
select pg_temp.as_actor(3);
do $$
begin
  perform public.verify_donor_blood_group(pg_temp.fixture_id(5),'O-');
  raise exception 'Legacy caller bypassed identity verification';
exception when invalid_parameter_value then null;
end $$;
select pg_temp.as_actor(2);
select 'The old verification endpoint cannot bypass identity confirmation' test;
select pg_temp.assert_ok((select count(*)=2 from public.list_donor_applications(pg_temp.fixture_id(20))),
  'The linked hospital sees its own donor applications only') test;
select pg_temp.assert_ok((select count(*)=2 from public.list_donor_verification_visits(pg_temp.fixture_id(20))),
  'New applications queue one verification visit each') test;
do $$ begin
 perform public.review_donor_application(pg_temp.fixture_id(5),true,null);
 raise exception 'Identity was accepted before verification attendance';
exception when invalid_parameter_value then null;
end $$;
select public.manage_donor_verification_visit(pg_temp.fixture_id(5),now()+interval '1 day',false);
select public.manage_donor_verification_visit(pg_temp.fixture_id(6),now()+interval '1 day',false);
do $$ begin
 perform public.manage_donor_verification_visit(pg_temp.fixture_id(5),null,true);
 raise exception 'A future verification visit was marked attended';
exception when invalid_parameter_value then null;
end $$;
reset role;
update private.bloodlink_donor_verification_visits set scheduled_at=now()-interval '1 hour';
set role authenticated;
select pg_temp.as_actor(2);
select public.manage_donor_verification_visit(pg_temp.fixture_id(5),null,true);
select public.manage_donor_verification_visit(pg_temp.fixture_id(6),null,true);
select 'Hospital can confirm attendance after the verification appointment, never before' as test;
select public.review_donor_application(pg_temp.fixture_id(5),true,null);
select pg_temp.as_actor(5);
select pg_temp.assert_ok((select status='pending_review' and identity_verified and not blood_group_verified
  from public.my_donor_application()),'Checking identity alone does not verify the donor blood group') test;
select pg_temp.as_actor(2);
do $$
begin
  perform public.review_donor_application(pg_temp.fixture_id(5),false,'O-');
  raise exception 'Hospital manager unexpectedly attested a blood group';
exception when insufficient_privilege then null;
end $$;
select 'Hospital administrative ownership does not confer clinical verification authority' test;
select public.review_donor_application(pg_temp.fixture_id(6),true,null);
select pg_temp.as_actor(3);
select public.verify_donor_blood_group(pg_temp.fixture_id(5),'O-');
select public.review_donor_application(pg_temp.fixture_id(6),false,'A+');
select 'An active bound clinician can attest blood groups after a separate identity check' test;

select pg_temp.as_actor(1);
select pg_temp.assert_ok(exists(select 1 from public.profiles where id=pg_temp.fixture_id(5) and blood_group_verified and contact_opt_in),
  'Patient can see an active opted-in donor after hospital verification') test;
select set_config('bloodlink.request',(public.create_blood_request_v2('O-','Training Area',pg_temp.fixture_id(20),null,
  'Fictional request details','Fixture reason',null,null,null,null,null,null,null)).id::text,false);
select pg_temp.assert_ok((select request_number is not null and status='pending_review'
  from public.blood_requests where id=current_setting('bloodlink.request')::uuid),
  'Patient creates a uniquely numbered v2 blood request awaiting hospital review') test;
select pg_temp.assert_ok((public.create_blood_request('O-','Training Area',pg_temp.fixture_id(20),null,'Native fixture')).status='pending_review',
  'The native v1 request also waits for review') test;
insert into public.blood_requests(requester_id,blood_group,area,details,hospital_id)
  values(auth.uid(),'O-','Training Area','Web fixture',pg_temp.fixture_id(20));
select pg_temp.assert_ok((select status='pending_review' from public.blood_requests where requester_id=auth.uid() and details='Web fixture'),
  'The legacy browser table submission waits for review') test;
select set_config('bloodlink.external_request',(public.create_blood_request_v2('O-','Training Area',null,'Fictional External Centre',
  'Another fictional request','Fixture reason',null,null,'Fictional Address',null,null,null,null)).id::text,false);
select pg_temp.assert_ok((select hospital_id is null and not (to_jsonb(r) ? 'review_hospital_id')
  from public.blood_requests r where id=current_setting('bloodlink.external_request')::uuid),
  'The public request row does not contain a private review hospital identifier') test;

select pg_temp.as_actor(2);
select pg_temp.assert_ok(exists(select 1 from public.list_hospital_blood_reviews(pg_temp.fixture_id(20)) x
  where x.request_number=(select request_number from public.blood_requests
    where id=current_setting('bloodlink.external_request')::uuid) and x.status='pending_review'),
  'An external destination is privately routed to the linked hospital review queue') test;
select public.escalate_blood_request((select request_number from public.blood_requests
  where id=current_setting('bloodlink.external_request')::uuid),'Fictional pending review priority',pg_temp.fixture_id(21));
select pg_temp.as_actor(5);
do $$
begin
  perform public.list_hospital_blood_reviews(pg_temp.fixture_id(20));
  raise exception 'Test failed: non-staff unexpectedly accessed the hospital queue';
exception when insufficient_privilege then null;
end $$;
select 'A donor cannot use the staff queue to see private routing' test;
select pg_temp.assert_ok(not exists(select 1 from public.app_notifications where event_type='urgent_blood_request'),
  'A staff priority flag does not notify donors before request approval') test;
select pg_temp.assert_ok(not exists(select 1 from public.blood_requests where id=current_setting('bloodlink.request')::uuid)
  and not exists(select 1 from public.app_notifications where event_type='matching_blood_request'),
  'Donor sees neither the pending request nor a donor alert') test;
do $$
begin
  perform public.respond_to_blood_request(current_setting('bloodlink.request')::uuid,true,'Too early');
  raise exception 'Test failed: a pending request unexpectedly accepted a donor response';
exception when raise_exception then
  if sqlerrm <> 'This request is no longer active' then raise; end if;
end $$;
select 'Pending request cannot accept a donor response' test;
select pg_temp.as_actor(2);
select pg_temp.assert_ok((select status='pending_review' from public.blood_requests where id=current_setting('bloodlink.request')::uuid),
  'Assigned hospital owner sees the pending review queue') test;
select public.review_blood_request((select request_number from public.blood_requests where id=current_setting('bloodlink.request')::uuid),
  'approved','Fictional review');
select public.review_blood_request((select request_number from public.blood_requests where id=current_setting('bloodlink.request')::uuid),
  'approved','Duplicate click fixture');
select pg_temp.as_actor(6);
select pg_temp.assert_ok(not exists(select 1 from public.app_notifications where event_type='matching_blood_request')
  and not exists(select 1 from public.notification_outbox where event_type='blood_request_approved'),
  'A verified opted-in nonmatching donor receives no alerts in either queue') test;
select pg_temp.as_actor(5);
select pg_temp.assert_ok((select count(*)=1 from public.app_notifications
  where event_type='matching_blood_request' and data->>'request_id'=current_setting('bloodlink.request')),
  'Donor receives exactly one match notification after hospital approval') test;
select pg_temp.assert_ok((public.respond_to_blood_request(current_setting('bloodlink.request')::uuid,true,'Fictional acceptance')).status='accepted',
  'Verified donor accepts a reviewed matching request') test;
with reported as (
  insert into public.blood_donations(donor_id,hospital_id,donated_at,reason)
  values(auth.uid(),pg_temp.fixture_id(20),current_date,'Fictional test report') returning id
) select set_config('bloodlink.donation',id::text,false) from reported;
select pg_temp.as_actor(3);
select public.verify_donation(current_setting('bloodlink.donation')::uuid,true,'Fictional verification');
select public.review_blood_request((select request_number from public.blood_requests where id=current_setting('bloodlink.request')::uuid),
  'fulfilled','Fictional completion');
select pg_temp.as_actor(5);
select pg_temp.assert_ok((select status='hospital_verified' from public.blood_donations where id=current_setting('bloodlink.donation')::uuid)
  and (select donation_points=100 from public.profiles where id=auth.uid()),
  'Hospital verification records a donation and awards one test ledger credit') test;
select pg_temp.as_actor(1);
select pg_temp.assert_ok((select status='fulfilled' and fulfilled_at is not null
  from public.blood_requests where id=current_setting('bloodlink.request')::uuid),
  'Patient can see the request was fulfilled') test;
reset role;

-- Keep the public client outside every application relation, irrespective of RLS.
do $$
begin
  if exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relkind in ('r','p','v','m','f')
    and has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ) then raise exception 'Anonymous role still has application relation privileges'; end if;
  if not has_table_privilege('authenticated','public.appointments','SELECT')
  then raise exception 'Existing signed-in appointments lost access'; end if;
end $$;
select 'No anonymous grants to application relations; signed-in appointment grants preserved' as test;

reset role;
insert into storage.objects(bucket_id,name)
values ('health-records',pg_temp.fixture_id(1)::text || '/fictional-document.pdf');
set role authenticated;
select pg_temp.as_actor(1);
select set_config('fixture.storage.operation','storage.object.get_authenticated',false);
select pg_temp.assert_ok((select count(*)=1 from storage.objects where bucket_id='health-records'),
  'Patient can download their own private document with an authenticated session') test;
select pg_temp.as_actor(6);
select pg_temp.assert_ok(not exists(select 1 from storage.objects where bucket_id='health-records'),
  'Unrelated patients cannot download another patient document') test;
select pg_temp.as_actor(2);
select pg_temp.assert_ok(not exists(select 1 from storage.objects where bucket_id='health-records'),
  'Hospital cannot download patient documents without document-specific consent') test;
select pg_temp.as_actor(1);
select set_config('bloodlink.document_share',public.grant_health_record_share(pg_temp.fixture_id(20),array['documents'],7)::text,false);
select pg_temp.as_actor(2);
select pg_temp.assert_ok(exists(select 1 from storage.objects where bucket_id='health-records'),
  'Approved hospital can download document while consent is active') test;
select set_config('fixture.storage.operation','storage.object.sign',false);
select pg_temp.assert_ok(not exists(select 1 from storage.objects where bucket_id='health-records'),
  'Approved hospital cannot create public bearer download links') test;
select pg_temp.as_actor(1);
select set_config('fixture.storage.operation','storage.object.sign_many',false);
select pg_temp.assert_ok(not exists(select 1 from storage.objects where bucket_id='health-records'),
  'Patient cannot create bearer links in bulk for health files') test;
select set_config('fixture.storage.operation','storage.object.sign_upload_url',false);
do $$ begin
  insert into storage.objects(bucket_id,name) values('health-records',auth.uid()::text || '/signed.pdf');
  raise exception 'A signed upload policy unexpectedly passed';
exception when insufficient_privilege then null;
end $$;
select 'Bearer upload requests are also denied' as test;
select public.revoke_health_record_share(current_setting('bloodlink.document_share')::uuid);
select pg_temp.as_actor(2);
select set_config('fixture.storage.operation','storage.object.get_authenticated',false);
select pg_temp.assert_ok(not exists(select 1 from storage.objects where bucket_id='health-records'),
  'Revoking consent removes document access on the next download attempt') test;
set role authenticated;
select pg_temp.as_actor(1);
select pg_temp.assert_ok((public.my_bloodlink_onboarding()->>'complete')='false','Personal account starts without a completed profile') test;
select public.complete_my_bloodlink_onboarding('Training Patient','Training Area','Training_Patient');
select pg_temp.assert_ok((public.my_bloodlink_onboarding()->>'username')='training_patient','Private username normalized and persisted') test;
select pg_temp.as_actor(6);
do $$
begin
  perform public.complete_my_bloodlink_onboarding('Second Patient','Training Area','TRAINING_PATIENT');
  raise exception 'Duplicate username was accepted';
exception when unique_violation then null;
end $$;
select 'Case-insensitive username duplication is rejected' test;
select pg_temp.assert_ok((public.my_bloodlink_onboarding()->>'complete')='false','Another account cannot read the first username') test;
reset role;
-- Role assignment uses only exact, private, user-selected usernames.
set role authenticated;
select pg_temp.as_actor(6);
select public.complete_my_bloodlink_onboarding('Fictional Future Clinician','Training Area','clinician_invitee');
do $$
begin
  insert into public.hospital_memberships(hospital_id,user_id,status) values(pg_temp.fixture_id(20),auth.uid(),'pending_review');
  raise exception 'An ordinary user could create a doctor membership';
exception when insufficient_privilege then null;
end $$;
do $$
begin
  perform public.invite_doctor_by_username(pg_temp.fixture_id(20),'clinician_invitee');
  raise exception 'An ordinary user could send a doctor invitation';
exception when insufficient_privilege then null;
end $$;
select 'A normal user cannot self-apply for doctor access or invite themselves' test;
select pg_temp.as_actor(2);
select pg_temp.assert_ok(public.invite_doctor_by_username(pg_temp.fixture_id(20),'nobody_known'),
 'A missing username cannot be inferred from the invite acknowledgement') test;
select pg_temp.assert_ok(public.invite_doctor_by_username(pg_temp.fixture_id(20),' CLINICIAN_INVITEE '),
 'The verified hospital can send an invitation using an exact normalized username') test;
select pg_temp.as_actor(1);
select pg_temp.assert_ok(not exists(select 1 from public.list_my_doctor_invites()),
 'Another patient cannot see the invitation') test;
select pg_temp.as_actor(6);
select pg_temp.assert_ok(not exists(select 1 from public.list_my_doctor_profiles()),
 'The invitation alone grants no access to doctor data') test;
select set_config('bloodlink.new_doctor',(public.accept_doctor_invite(
 (select invite_id from public.list_my_doctor_invites()),'Fixture Future Doctor','DEMO-ONLY-2','Training'))::text,false);
select pg_temp.assert_ok(not exists(select 1 from public.list_my_doctor_profiles()),
 'Accepting an invitation does not grant access before approval') test;
select pg_temp.as_actor(2);
do $$
begin
  update public.hospital_doctors set status='active' where id=current_setting('bloodlink.new_doctor')::uuid;
  raise exception 'Hospital bypassed platform approval';
exception when raise_exception then
  if sqlerrm <> 'Only a platform administrator can approve or change a doctor verification status' then raise; end if;
end $$;
select 'Hospital cannot activate the clinician before platform approval' test;
select pg_temp.as_actor(4,'aal2');
select public.platform_review_doctor(current_setting('bloodlink.new_doctor')::uuid,'active');
select pg_temp.as_actor(6);
select pg_temp.assert_ok(exists(select 1 from public.list_my_doctor_profiles()
 where doctor_id=current_setting('bloodlink.new_doctor')::uuid),
 'Only a consented approved doctor reaches the existing doctor workspace') test;
reset role;

insert into auth.users(id,email,email_confirmed_at) values(pg_temp.fixture_id(7),'first-profile@bloodlink.invalid',now());
insert into auth.sessions(id,user_id) values(pg_temp.fixture_id(107),pg_temp.fixture_id(7));
set role authenticated;
select pg_temp.as_actor(7);
select pg_temp.assert_ok((public.complete_my_bloodlink_onboarding('First Profile','Training Area','first_profile')->>'username')='first_profile',
 'Verified account with no profile row can finish onboarding') test;
select pg_temp.assert_ok(exists(select 1 from public.profiles where id=pg_temp.fixture_id(7) and not is_available and not contact_opt_in),
 'New profile remains unavailable as a donor and opted out of contact') test;
reset role;

-- Existing participants can chat, but even an existing thread respects opt-out.
set role authenticated;
select pg_temp.as_actor(1);
select set_config('bloodlink.fixture_chat',public.start_bloodlink_conversation(pg_temp.fixture_id(5),current_setting('bloodlink.request')::uuid)::text,false);
insert into public.messages(conversation_id,sender_id,body)
values(current_setting('bloodlink.fixture_chat')::uuid,auth.uid(),'Fictional permitted message');
select pg_temp.as_actor(5);
select pg_temp.assert_ok(exists(select 1 from public.messages where conversation_id=current_setting('bloodlink.fixture_chat')::uuid and body='Fictional permitted message'),
 'A recipient can read their own conversation') test;
update public.profiles set allow_in_app_contact=false where id=auth.uid();
select pg_temp.as_actor(1);
do $$ begin
  insert into public.messages(conversation_id,sender_id,body)
  values(current_setting('bloodlink.fixture_chat')::uuid,auth.uid(),'Fictional after opt-out');
  raise exception 'New messages were allowed after recipient opted out';
exception when insufficient_privilege then null;
end $$;
select 'An existing conversation cannot send new messages to an opted-out recipient' as test;
reset role;

select set_config('request.jwt.claims','{}',false);
update public.hospitals set status='suspended' where id=pg_temp.fixture_id(20);
set role authenticated;
select pg_temp.as_actor(5);
select pg_temp.assert_ok((select status='pending_review' and not identity_verified and not blood_group_verified from public.my_donor_application()),
 'Suspended hospital moves its verified donors back to fresh review') test;
select pg_temp.as_actor(1);
select pg_temp.assert_ok(not exists(select 1 from public.profiles where id=pg_temp.fixture_id(5) and blood_group_verified),
 'A suspended verifier no longer leaves a donor verified in the directory') test;
reset role;
