-- Recovered from the applied Supabase migration history.
-- Version: 20261211144809
-- Name: bloodlink_roles_hospitals_and_donation_workflows


-- BloodLink v2: role-safe hospital, verification, request, messaging and donation foundations.
create type public.app_role as enum ('basic_user','doctor','admin');
create type public.profile_activation as enum ('incomplete','pending_verification','active','suspended');
create type public.donor_visibility as enum ('hidden','hospitals_only','all_users');
create type public.hospital_status as enum ('pending_review','active','rejected','suspended');
create type public.test_booking_status as enum ('requested','confirmed','completed','cancelled');
create type public.donation_status as enum ('reported','hospital_verified','disputed');
create type public.request_response_status as enum ('offered','accepted','withdrawn','completed','declined');

create table public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role public.app_role not null default 'basic_user',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.set_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end; $$;

create or replace function public.bootstrap_user_role()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.user_roles(user_id, role) values (new.id, 'basic_user')
  on conflict (user_id) do nothing;
  return new;
end; $$;

drop trigger if exists on_auth_user_created_role on auth.users;
create trigger on_auth_user_created_role after insert on auth.users
for each row execute function public.bootstrap_user_role();

insert into public.user_roles(user_id, role)
select id, 'basic_user'::public.app_role from auth.users
on conflict (user_id) do nothing;

alter table public.profiles
  add column if not exists activation_status public.profile_activation not null default 'incomplete',
  add column if not exists blood_group_verified boolean not null default false,
  add column if not exists blood_group_verified_at timestamptz,
  add column if not exists blood_group_verified_by uuid references auth.users(id) on delete set null,
  add column if not exists linked_hospital_id uuid,
  add column if not exists donor_visibility public.donor_visibility not null default 'hidden',
  add column if not exists contact_phone text,
  add column if not exists contact_email_visible boolean not null default false,
  add column if not exists contact_phone_visible boolean not null default false,
  add column if not exists allow_in_app_contact boolean not null default true,
  add column if not exists donation_points integer not null default 0 check (donation_points >= 0),
  add column if not exists last_donation_at timestamptz,
  add column if not exists updated_by uuid references auth.users(id) on delete set null;

create table public.hospitals (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 180),
  address text not null check (char_length(address) between 5 and 300),
  postcode text not null check (char_length(postcode) between 3 and 12),
  area text not null check (char_length(area) between 2 and 120),
  phone text,
  email text,
  website text,
  latitude double precision,
  longitude double precision,
  status public.hospital_status not null default 'pending_review',
  verification_notes text,
  created_by uuid not null references auth.users(id) on delete restrict,
  verified_by uuid references auth.users(id) on delete set null,
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((latitude is null and longitude is null) or (latitude between -90 and 90 and longitude between -180 and 180))
);

alter table public.profiles
  add constraint profiles_linked_hospital_fk foreign key (linked_hospital_id) references public.hospitals(id) on delete set null;

create table public.hospital_memberships (
  id uuid primary key default gen_random_uuid(),
  hospital_id uuid not null references public.hospitals(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  membership_role text not null default 'doctor' check (membership_role in ('doctor','hospital_admin')),
  status text not null default 'pending_review' check (status in ('pending_review','active','rejected','suspended')),
  professional_registration_number text,
  verification_notes text,
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique(hospital_id,user_id)
);

create table public.donor_test_bookings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  hospital_id uuid not null references public.hospitals(id) on delete restrict,
  status public.test_booking_status not null default 'requested',
  fee_pence integer not null default 0 check (fee_pence >= 0),
  fee_currency text not null default 'GBP' check (fee_currency = 'GBP'),
  fee_description text,
  requested_slot timestamptz,
  confirmed_slot timestamptz,
  result_blood_group public.blood_group,
  verified_by uuid references auth.users(id) on delete set null,
  verified_at timestamptz,
  user_notes text check (user_notes is null or char_length(user_notes) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.blood_donations (
  id uuid primary key default gen_random_uuid(),
  donor_id uuid not null references auth.users(id) on delete cascade,
  hospital_id uuid references public.hospitals(id) on delete set null,
  donated_at date not null,
  reason text check (reason is null or char_length(reason) <= 500),
  status public.donation_status not null default 'reported',
  verified_by uuid references auth.users(id) on delete set null,
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.blood_requests
  add column if not exists request_number bigint generated by default as identity,
  add column if not exists hospital_id uuid references public.hospitals(id) on delete set null,
  add column if not exists reason text check (reason is null or char_length(reason) <= 500),
  add column if not exists is_urgent boolean not null default false,
  add column if not exists urgency_note text check (urgency_note is null or char_length(urgency_note) <= 500),
  add column if not exists escalated_by uuid references auth.users(id) on delete set null,
  add column if not exists escalated_at timestamptz,
  add column if not exists expires_at timestamptz,
  add column if not exists fulfilled_at timestamptz;
create unique index if not exists blood_requests_request_number_idx on public.blood_requests(request_number);

create table public.request_responses (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.blood_requests(id) on delete cascade,
  donor_id uuid not null references auth.users(id) on delete cascade,
  status public.request_response_status not null default 'offered',
  message text check (message is null or char_length(message) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(request_id,donor_id)
);

create table public.conversations (
  id uuid primary key default gen_random_uuid(),
  request_id uuid references public.blood_requests(id) on delete set null,
  donor_id uuid not null references auth.users(id) on delete cascade,
  requester_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  last_message_at timestamptz not null default now(),
  check (donor_id <> requester_id),
  unique(request_id,donor_id,requester_id)
);

create table public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 3000),
  read_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.notification_preferences (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email_enabled boolean not null default true,
  push_enabled boolean not null default true,
  sms_enabled boolean not null default false,
  request_alerts boolean not null default true,
  donation_updates boolean not null default true,
  updated_at timestamptz not null default now()
);

create table public.notification_outbox (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  event_type text not null,
  channel text not null check (channel in ('email','push','sms','in_app')),
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'queued' check (status in ('queued','processing','sent','failed','skipped')),
  attempts integer not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);

create table public.points_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  points integer not null check (points > 0),
  reason text not null,
  donation_id uuid references public.blood_donations(id) on delete set null,
  created_at timestamptz not null default now()
);

create table public.audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_type text not null,
  target_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists profiles_hospital_idx on public.profiles(linked_hospital_id);
create index if not exists hospitals_status_area_idx on public.hospitals(status, area);
create index if not exists memberships_user_status_idx on public.hospital_memberships(user_id,status);
create index if not exists donations_donor_date_idx on public.blood_donations(donor_id, donated_at desc);
create index if not exists request_responses_request_idx on public.request_responses(request_id,status);
create index if not exists messages_conversation_created_idx on public.messages(conversation_id,created_at);
create index if not exists notifications_user_status_idx on public.notification_outbox(user_id,status,created_at desc);

create or replace function public.current_app_role()
returns public.app_role language sql stable security definer set search_path = ''
as $$ select coalesce((select ur.role from public.user_roles ur where ur.user_id = (select auth.uid())), 'basic_user'::public.app_role) $$;

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = ''
as $$ select public.current_app_role() = 'admin'::public.app_role $$;

create or replace function public.is_active_doctor_for(p_hospital_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (
  select 1 from public.hospital_memberships hm
  join public.hospitals h on h.id = hm.hospital_id
  where hm.user_id = (select auth.uid()) and hm.hospital_id = p_hospital_id
    and hm.status = 'active' and h.status = 'active'
) $$;

create or replace function public.is_fully_activated()
returns boolean language sql stable security definer set search_path = ''
as $$ select exists (
  select 1 from public.profiles p
  where p.id = (select auth.uid()) and p.activation_status = 'active'
    and p.linked_hospital_id is not null
    and exists (select 1 from public.hospitals h where h.id = p.linked_hospital_id and h.status = 'active')
) $$;

create or replace function public.link_my_hospital(p_hospital_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.status='active') then
    raise exception 'Choose an active, verified hospital.';
  end if;
  update public.profiles set linked_hospital_id=p_hospital_id, updated_at=now()
  where id=(select auth.uid());
  if not found then raise exception 'Save your profile before linking a hospital.'; end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id)
  values ((select auth.uid()),'link_hospital','profile',(select auth.uid()));
end; $$;

create or replace function public.approve_hospital(p_hospital_id uuid, p_approve boolean, p_notes text default null)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Only an administrator can review hospitals.'; end if;
  update public.hospitals set status=case when p_approve then 'active'::public.hospital_status else 'rejected'::public.hospital_status end,
    verification_notes=left(p_notes,1000), verified_by=(select auth.uid()), verified_at=now(), updated_at=now()
  where id=p_hospital_id;
  if not found then raise exception 'Hospital not found.'; end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values ((select auth.uid()),case when p_approve then 'hospital_approved' else 'hospital_rejected' end,'hospital',p_hospital_id,jsonb_build_object('notes',left(p_notes,1000)));
end; $$;

create or replace function public.review_hospital_membership(p_membership_id uuid, p_approve boolean, p_notes text default null)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Only an administrator can review doctor access.'; end if;
  update public.hospital_memberships set status=case when p_approve then 'active' else 'rejected' end,
    verification_notes=left(p_notes,1000), reviewed_by=(select auth.uid()), reviewed_at=now()
  where id=p_membership_id;
  if not found then raise exception 'Membership request not found.'; end if;
  if p_approve then update public.user_roles set role='doctor',updated_at=now()
    where user_id=(select user_id from public.hospital_memberships where id=p_membership_id); end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id)
  values ((select auth.uid()),case when p_approve then 'doctor_approved' else 'doctor_rejected' end,'hospital_membership',p_membership_id);
end; $$;

create or replace function public.verify_donor_blood_group(p_user_id uuid, p_group public.blood_group)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_hospital uuid;
begin
  select hm.hospital_id into v_hospital from public.hospital_memberships hm
  where hm.user_id=(select auth.uid()) and hm.status='active'
  order by hm.created_at limit 1;
  if not public.is_admin() and (v_hospital is null or not public.is_active_doctor_for(v_hospital)) then
    raise exception 'Only an approved hospital doctor or administrator can verify a blood group.';
  end if;
  if not public.is_admin() and not exists(select 1 from public.profiles p where p.id=p_user_id and p.linked_hospital_id=v_hospital) then
    raise exception 'You can only verify a profile linked to your hospital.';
  end if;
  update public.profiles set blood_group=p_group,blood_group_verified=true,
    blood_group_verified_by=(select auth.uid()),blood_group_verified_at=now(),updated_at=now()
  where id=p_user_id;
  if not found then raise exception 'Profile not found.'; end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values ((select auth.uid()),'blood_group_verified','profile',p_user_id,jsonb_build_object('hospital_id',v_hospital,'blood_group',p_group));
end; $$;

create or replace function public.escalate_blood_request(p_request_number bigint, p_note text)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if not public.is_admin() and not exists(
    select 1 from public.hospital_memberships hm join public.hospitals h on h.id=hm.hospital_id
    where hm.user_id=(select auth.uid()) and hm.status='active' and h.status='active'
  ) then raise exception 'Only an approved hospital doctor or administrator can mark requests urgent.'; end if;
  update public.blood_requests set is_urgent=true,urgency_note=left(p_note,500),
    escalated_by=(select auth.uid()),escalated_at=now(),updated_at=now()
  where request_number=p_request_number returning id into v_id;
  if v_id is null then raise exception 'Request number not found.'; end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values ((select auth.uid()),'request_escalated','blood_request',v_id,jsonb_build_object('request_number',p_request_number,'note',left(p_note,500)));
end; $$;

create or replace function public.activate_my_profile()
returns void language plpgsql security definer set search_path = ''
as $$
declare v_id uuid := (select auth.uid());
begin
  if not exists(select 1 from public.profiles p where p.id=v_id and char_length(trim(p.display_name))>0 and char_length(trim(p.area))>0) then
    raise exception 'Complete your profile first.';
  end if;
  if not exists(select 1 from public.profiles p join public.hospitals h on h.id=p.linked_hospital_id where p.id=v_id and h.status='active') then
    raise exception 'Link your profile to an active verified hospital first.';
  end if;
  update public.profiles set activation_status='active',updated_at=now() where id=v_id;
end; $$;

-- Replace broad write grants with column-level permissions. Client-supplied role, verification,
-- activation, linked hospital and points are never writable directly.
revoke all on public.user_roles from anon, authenticated;
grant select on public.user_roles to authenticated;
revoke insert, update on public.profiles from authenticated;
grant insert (id,display_name,blood_group,area,is_available,contact_opt_in,donor_visibility,contact_phone,contact_email_visible,contact_phone_visible,allow_in_app_contact)
  on public.profiles to authenticated;
grant update (display_name,blood_group,area,is_available,contact_opt_in,donor_visibility,contact_phone,contact_email_visible,contact_phone_visible,allow_in_app_contact,updated_at)
  on public.profiles to authenticated;
revoke insert, update on public.blood_requests from authenticated;
grant insert (requester_id,blood_group,area,hospital_name,details,reason,hospital_id,expires_at)
  on public.blood_requests to authenticated;
grant update (area,hospital_name,details,reason,expires_at,updated_at)
  on public.blood_requests to authenticated;

alter table public.user_roles enable row level security;
alter table public.hospitals enable row level security;
alter table public.hospital_memberships enable row level security;
alter table public.donor_test_bookings enable row level security;
alter table public.blood_donations enable row level security;
alter table public.request_responses enable row level security;
alter table public.conversations enable row level security;
alter table public.messages enable row level security;
alter table public.notification_preferences enable row level security;
alter table public.notification_outbox enable row level security;
alter table public.points_ledger enable row level security;
alter table public.audit_logs enable row level security;

drop policy if exists "Donor directory is visible to signed-in users" on public.profiles;
create policy "Profiles visible to owner admin opted-in directory or linked hospital"
on public.profiles for select to authenticated using (
  id=(select auth.uid()) or public.is_admin()
  or (is_available=true and contact_opt_in=true and donor_visibility='all_users')
  or (is_available=true and contact_opt_in=true and donor_visibility='hospitals_only'
      and exists(select 1 from public.hospital_memberships hm where hm.user_id=(select auth.uid()) and hm.status='active' and hm.hospital_id=profiles.linked_hospital_id))
  or exists(select 1 from public.hospital_memberships hm where hm.user_id=(select auth.uid()) and hm.status='active' and hm.hospital_id=profiles.linked_hospital_id)
);
create policy "Users read own role or admin reads all" on public.user_roles for select to authenticated
using (user_id=(select auth.uid()) or public.is_admin());
create policy "Active hospitals are searchable" on public.hospitals for select to authenticated
using (status='active' or created_by=(select auth.uid()) or public.is_admin() or exists(select 1 from public.hospital_memberships hm where hm.hospital_id=hospitals.id and hm.user_id=(select auth.uid())));
create policy "Signed-in users register hospitals" on public.hospitals for insert to authenticated
with check (created_by=(select auth.uid()) and status='pending_review');
create policy "Hospital creator updates pending listing" on public.hospitals for update to authenticated
using (created_by=(select auth.uid()) and status='pending_review')
with check (created_by=(select auth.uid()) and status='pending_review');
create policy "Membership visible to member or admin" on public.hospital_memberships for select to authenticated
using (user_id=(select auth.uid()) or public.is_admin() or public.is_active_doctor_for(hospital_id));
create policy "Doctor requests membership" on public.hospital_memberships for insert to authenticated
with check (user_id=(select auth.uid()) and status='pending_review' and membership_role='doctor');
create policy "Test bookings visible to owner hospital doctor or admin" on public.donor_test_bookings for select to authenticated
using (user_id=(select auth.uid()) or public.is_admin() or public.is_active_doctor_for(hospital_id));
create policy "Users book tests at active hospitals" on public.donor_test_bookings for insert to authenticated
with check (user_id=(select auth.uid()) and exists(select 1 from public.hospitals h where h.id=hospital_id and h.status='active'));
create policy "Donations visible to donor hospital doctor or admin" on public.blood_donations for select to authenticated
using (donor_id=(select auth.uid()) or public.is_admin() or (hospital_id is not null and public.is_active_doctor_for(hospital_id)));
create policy "Users report own donation" on public.blood_donations for insert to authenticated
with check (donor_id=(select auth.uid()) and status='reported' and verified_by is null and verified_at is null);
create policy "Responses visible to participants" on public.request_responses for select to authenticated
using (donor_id=(select auth.uid()) or exists(select 1 from public.blood_requests br where br.id=request_id and br.requester_id=(select auth.uid())) or public.is_admin());
create policy "Active opted-in donors can respond" on public.request_responses for insert to authenticated
with check (donor_id=(select auth.uid()) and status='offered' and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.is_available and p.contact_opt_in and p.activation_status='active'));
create policy "Participants update own response" on public.request_responses for update to authenticated
using (donor_id=(select auth.uid()) or exists(select 1 from public.blood_requests br where br.id=request_id and br.requester_id=(select auth.uid())) or public.is_admin())
with check (donor_id=(select auth.uid()) or exists(select 1 from public.blood_requests br where br.id=request_id and br.requester_id=(select auth.uid())) or public.is_admin());
create policy "Conversation participants can view" on public.conversations for select to authenticated
using (donor_id=(select auth.uid()) or requester_id=(select auth.uid()) or public.is_admin());
create policy "Users create conversations for requests" on public.conversations for insert to authenticated
with check ((donor_id=(select auth.uid()) or requester_id=(select auth.uid())) and donor_id<>requester_id and exists(select 1 from public.blood_requests br where br.id=request_id and br.status='approved'));
create policy "Participants read messages" on public.messages for select to authenticated
using (exists(select 1 from public.conversations c where c.id=conversation_id and ((c.donor_id=(select auth.uid())) or (c.requester_id=(select auth.uid())))));
create policy "Participants send messages as themselves" on public.messages for insert to authenticated
with check (sender_id=(select auth.uid()) and exists(select 1 from public.conversations c where c.id=conversation_id and ((c.donor_id=(select auth.uid())) or (c.requester_id=(select auth.uid())))));
create policy "Users manage own notification preferences" on public.notification_preferences for select to authenticated using(user_id=(select auth.uid()) or public.is_admin());
create policy "Users create own notification preferences" on public.notification_preferences for insert to authenticated with check(user_id=(select auth.uid()));
create policy "Users update own notification preferences" on public.notification_preferences for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy "Users view own notifications" on public.notification_outbox for select to authenticated using(user_id=(select auth.uid()) or public.is_admin());
create policy "Users view own points" on public.points_ledger for select to authenticated using(user_id=(select auth.uid()) or public.is_admin());
create policy "Admins view audit log" on public.audit_logs for select to authenticated using(public.is_admin());

-- Client grants are explicit; no client can write role/verification/urgent/audit/notification state directly.
grant select on public.hospitals, public.hospital_memberships, public.donor_test_bookings, public.blood_donations,
  public.request_responses, public.conversations, public.messages, public.notification_preferences,
  public.notification_outbox, public.points_ledger, public.audit_logs to authenticated;
grant insert on public.hospitals, public.hospital_memberships, public.donor_test_bookings, public.blood_donations,
  public.request_responses, public.conversations, public.messages, public.notification_preferences to authenticated;
grant update on public.hospitals, public.hospital_memberships, public.donor_test_bookings, public.request_responses,
  public.conversations, public.messages, public.notification_preferences to authenticated;
grant usage, select on all sequences in schema public to authenticated;

revoke execute on function public.bootstrap_user_role() from public, anon, authenticated;
grant execute on function public.current_app_role() to authenticated;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_active_doctor_for(uuid) to authenticated;
grant execute on function public.is_fully_activated() to authenticated;
grant execute on function public.link_my_hospital(uuid) to authenticated;
grant execute on function public.approve_hospital(uuid,boolean,text) to authenticated;
grant execute on function public.review_hospital_membership(uuid,boolean,text) to authenticated;
grant execute on function public.verify_donor_blood_group(uuid,public.blood_group) to authenticated;
grant execute on function public.escalate_blood_request(bigint,text) to authenticated;
grant execute on function public.activate_my_profile() to authenticated;

create trigger hospitals_updated_at before update on public.hospitals for each row execute function public.set_updated_at();
create trigger donor_test_bookings_updated_at before update on public.donor_test_bookings for each row execute function public.set_updated_at();
create trigger request_responses_updated_at before update on public.request_responses for each row execute function public.set_updated_at();
create trigger conversations_updated_at before update on public.conversations for each row execute function public.set_updated_at();
create trigger notification_preferences_updated_at before update on public.notification_preferences for each row execute function public.set_updated_at();

-- Requests require a completed account and verified active linked hospital.
drop policy if exists "Users create own requests for review" on public.blood_requests;
create policy "Activated users create own requests" on public.blood_requests for insert to authenticated
with check (requester_id=(select auth.uid()) and status='pending_review' and public.is_fully_activated());
drop policy if exists "View own or approved requests" on public.blood_requests;
create policy "Requests visible to requester participants hospital or admin" on public.blood_requests for select to authenticated
using (requester_id=(select auth.uid()) or status='approved' or public.is_admin()
  or (hospital_id is not null and public.is_active_doctor_for(hospital_id))
  or exists(select 1 from public.profiles p where p.id=requester_id and p.linked_hospital_id is not null and public.is_active_doctor_for(p.linked_hospital_id)));

-- Keep request review/urgency/status fields immutable from direct client writes.
revoke update on public.blood_requests from authenticated;
grant update (area,hospital_name,details,reason,expires_at,updated_at) on public.blood_requests to authenticated;

