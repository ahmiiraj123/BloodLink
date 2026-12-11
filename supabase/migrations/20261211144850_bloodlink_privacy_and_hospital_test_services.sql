-- Recovered from the applied Supabase migration history.
-- Version: 20261211144850
-- Name: bloodlink_privacy_and_hospital_test_services


-- BloodLink v2.1: tighten column privacy and add transparent hospital blood-test services.
create table public.hospital_services (
  id uuid primary key default gen_random_uuid(),
  hospital_id uuid not null unique references public.hospitals(id) on delete cascade,
  blood_group_test_available boolean not null default false,
  test_is_free boolean not null default true,
  test_fee_pence integer not null default 0 check (test_fee_pence >= 0),
  fee_description text not null default 'Blood-group testing' check (char_length(fee_description) <= 300),
  booking_instructions text check (booking_instructions is null or char_length(booking_instructions) <= 1000),
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  check ((test_is_free and test_fee_pence=0) or (not test_is_free and test_fee_pence>=0))
);
alter table public.hospital_services enable row level security;
create policy "Services visible for active hospitals or admins/doctors"
on public.hospital_services for select to authenticated using (
  exists(select 1 from public.hospitals h where h.id=hospital_id and h.status='active')
  or public.is_admin() or public.is_active_doctor_for(hospital_id)
);
create policy "Active hospital doctors manage service details"
on public.hospital_services for insert to authenticated
with check (public.is_admin() or public.is_active_doctor_for(hospital_id));
create policy "Active hospital doctors update service details"
on public.hospital_services for update to authenticated
using (public.is_admin() or public.is_active_doctor_for(hospital_id))
with check (public.is_admin() or public.is_active_doctor_for(hospital_id));
grant select, insert, update on public.hospital_services to authenticated;

-- Never expose a donor's phone number or verification actor IDs via the donor directory.
revoke select on public.profiles from authenticated;
grant select (id,display_name,blood_group,area,is_available,contact_opt_in,created_at,updated_at,
  activation_status,blood_group_verified,linked_hospital_id,donor_visibility,donation_points,last_donation_at,
  contact_email_visible,contact_phone_visible,allow_in_app_contact)
on public.profiles to authenticated;

drop policy if exists "Profiles visible to owner admin opted-in directory or linked hospital" on public.profiles;
create policy "Profiles visible to owner admin verified opted-in directory or linked hospital"
on public.profiles for select to authenticated using (
  id=(select auth.uid()) or public.is_admin()
  or (is_available=true and contact_opt_in=true and blood_group_verified=true and activation_status='active'
      and donor_visibility='all_users')
  or (is_available=true and contact_opt_in=true and blood_group_verified=true and activation_status='active'
      and donor_visibility='hospitals_only'
      and exists(select 1 from public.hospital_memberships hm where hm.user_id=(select auth.uid()) and hm.status='active' and hm.hospital_id=profiles.linked_hospital_id))
  or exists(select 1 from public.hospital_memberships hm where hm.user_id=(select auth.uid()) and hm.status='active' and hm.hospital_id=profiles.linked_hospital_id)
);

-- Test fee settings are visible only for active hospitals or authorised staff.
create or replace function public.set_hospital_test_service(
  p_hospital_id uuid,
  p_available boolean,
  p_is_free boolean,
  p_fee_pence integer,
  p_fee_description text,
  p_booking_instructions text default null
) returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() and not public.is_active_doctor_for(p_hospital_id) then
    raise exception 'Only an approved doctor at this hospital or an administrator can change test fees.';
  end if;
  if p_fee_pence < 0 or (p_is_free and p_fee_pence <> 0) then
    raise exception 'Free tests must have a zero fee and paid tests must have a non-negative fee.';
  end if;
  if not exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.status='active') and not public.is_admin() then
    raise exception 'Hospital must be active before it can offer test bookings.';
  end if;
  insert into public.hospital_services(hospital_id,blood_group_test_available,test_is_free,test_fee_pence,fee_description,booking_instructions,updated_by,updated_at)
  values(p_hospital_id,p_available,p_is_free,p_fee_pence,left(p_fee_description,300),left(p_booking_instructions,1000),(select auth.uid()),now())
  on conflict(hospital_id) do update set blood_group_test_available=excluded.blood_group_test_available,
    test_is_free=excluded.test_is_free,test_fee_pence=excluded.test_fee_pence,
    fee_description=excluded.fee_description,booking_instructions=excluded.booking_instructions,
    updated_by=excluded.updated_by,updated_at=now();
end; $$;
grant execute on function public.set_hospital_test_service(uuid,boolean,boolean,integer,text,text) to authenticated;

-- Users may only book tests at hospitals that have explicitly enabled this service.
drop policy if exists "Users book tests at active hospitals" on public.donor_test_bookings;
create policy "Users book tests at hospitals offering tests" on public.donor_test_bookings for insert to authenticated
with check (
  user_id=(select auth.uid())
  and exists(select 1 from public.hospital_services hs join public.hospitals h on h.id=hs.hospital_id
    where hs.hospital_id=donor_test_bookings.hospital_id and hs.blood_group_test_available=true and h.status='active')
  and status='requested' and verified_by is null and verified_at is null
);

-- Do not allow users to fake test results or verified donation records.
revoke insert, update on public.donor_test_bookings from authenticated;
grant insert (user_id,hospital_id,status,fee_pence,fee_currency,fee_description,requested_slot,user_notes)
  on public.donor_test_bookings to authenticated;
grant update (requested_slot,user_notes,status) on public.donor_test_bookings to authenticated;
revoke insert, update on public.blood_donations from authenticated;
grant insert (donor_id,hospital_id,donated_at,reason,status) on public.blood_donations to authenticated;
revoke insert, update on public.request_responses from authenticated;
grant insert (request_id,donor_id,status,message) on public.request_responses to authenticated;
grant update (status,message,updated_at) on public.request_responses to authenticated;

-- Only authorised backend/admin workflows can write notification delivery state, points and audit events.
revoke insert, update, delete on public.notification_outbox, public.points_ledger, public.audit_logs from anon, authenticated;
revoke insert, update on public.user_roles from anon, authenticated;
revoke insert, update on public.profiles from authenticated;
grant insert (id,display_name,blood_group,area,is_available,contact_opt_in,donor_visibility,contact_phone,contact_email_visible,contact_phone_visible,allow_in_app_contact,updated_at)
  on public.profiles to authenticated;
grant update (display_name,blood_group,area,is_available,contact_opt_in,donor_visibility,contact_phone,contact_email_visible,contact_phone_visible,allow_in_app_contact,updated_at)
  on public.profiles to authenticated;

-- Client can never set urgency/status; all escalation goes through the audited RPC.
revoke update on public.blood_requests from authenticated;
grant update (area,hospital_name,details,reason,expires_at,updated_at) on public.blood_requests to authenticated;

