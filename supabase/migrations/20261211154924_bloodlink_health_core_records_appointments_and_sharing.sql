-- Recovered from the applied Supabase migration history.
-- Version: 20261211154924
-- Name: bloodlink_health_core_records_appointments_and_sharing


create table if not exists public.hospital_doctors (
 id uuid primary key default gen_random_uuid(), hospital_id uuid not null references public.hospitals(id) on delete cascade,
 full_name text not null, specialty text not null, professional_registration_number text,
 working_days smallint[] not null default array[1,2,3,4,5]::smallint[], working_hours jsonb not null default '{"start":"09:00","end":"17:00"}'::jsonb,
 status text not null default 'pending_review' check(status in ('pending_review','active','rejected','suspended')),
 created_by uuid not null references auth.users(id), approved_by uuid references auth.users(id), approved_at timestamptz,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.appointment_slots (
 id uuid primary key default gen_random_uuid(), hospital_id uuid not null references public.hospitals(id) on delete cascade,
 doctor_id uuid not null references public.hospital_doctors(id) on delete cascade, starts_at timestamptz not null, ends_at timestamptz not null,
 capacity int not null default 1 check(capacity between 1 and 100), is_open boolean not null default true,
 created_by uuid not null references auth.users(id), created_at timestamptz not null default now(),
 check(ends_at>starts_at), unique(doctor_id,starts_at)
);
create table if not exists public.appointments (
 id uuid primary key default gen_random_uuid(), booking_reference text not null unique default ('BLH-'||upper(substr(replace(gen_random_uuid()::text,'-',''),1,10))),
 slot_id uuid not null references public.appointment_slots(id), patient_id uuid not null references auth.users(id) on delete cascade,
 hospital_id uuid not null references public.hospitals(id), doctor_id uuid not null references public.hospital_doctors(id),
 reason text not null, patient_notes text, status text not null default 'pending' check(status in ('pending','approved','rejected','cancelled','completed','no_show')),
 decision_note text, decided_by uuid references auth.users(id), decided_at timestamptz,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index if not exists appointments_one_active_per_patient_slot on public.appointments(patient_id,slot_id) where status in ('pending','approved');
create index if not exists appointment_slots_date_idx on public.appointment_slots(hospital_id,starts_at) where is_open;
create index if not exists appointments_patient_date_idx on public.appointments(patient_id,created_at desc);

create table if not exists public.patient_conditions (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 condition_name text not null, details text, diagnosed_on date, status text not null default 'active',
 source_type text not null default 'patient_reported' check(source_type in ('patient_reported','clinician_recorded','imported')),
 recorded_by uuid references auth.users(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.patient_allergies (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 substance text not null, reaction text, severity text, status text not null default 'active',
 source_type text not null default 'patient_reported' check(source_type in ('patient_reported','clinician_recorded','imported')),
 recorded_by uuid references auth.users(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.patient_medications (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 medicine_name text not null, dose text, route text, frequency text, started_on date, ended_on date, instructions text,
 status text not null default 'current', source_type text not null default 'patient_reported' check(source_type in ('patient_reported','clinician_recorded','imported')),
 recorded_by uuid references auth.users(id), created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.patient_encounters (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 hospital_id uuid not null references public.hospitals(id), doctor_id uuid references public.hospital_doctors(id),
 appointment_id uuid references public.appointments(id), visit_at timestamptz not null default now(), reason text not null,
 symptoms text, observations jsonb not null default '{}'::jsonb, assessment text, diagnosis text,
 procedures jsonb not null default '[]'::jsonb, treatment_plan text, follow_up text, discharge_summary text,
 source_type text not null default 'clinician_recorded' check(source_type in ('clinician_recorded','imported')),
 recorded_by uuid not null references auth.users(id), amended_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists encounters_patient_date_idx on public.patient_encounters(patient_id,visit_at desc);
create table if not exists public.encounter_medications (
 id uuid primary key default gen_random_uuid(), encounter_id uuid not null references public.patient_encounters(id) on delete cascade,
 medicine_name text not null, dose text, route text, frequency text, duration text, instructions text, created_at timestamptz not null default now()
);
create table if not exists public.patient_test_results (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 hospital_id uuid references public.hospitals(id), encounter_id uuid references public.patient_encounters(id),
 test_name text not null, result_text text, result_value numeric, result_unit text, reference_range text,
 status text not null default 'unverified', source_type text not null default 'patient_reported' check(source_type in ('patient_reported','clinician_recorded','imported')),
 reported_at timestamptz not null default now(), recorded_by uuid references auth.users(id), created_at timestamptz not null default now()
);
create table if not exists public.health_record_shares (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 hospital_id uuid not null references public.hospitals(id) on delete cascade,
 scopes text[] not null default array['summary','allergies','medications','conditions','encounters','test_results']::text[],
 granted_at timestamptz not null default now(), expires_at timestamptz not null default (now()+interval '30 days'),
 revoked_at timestamptz, granted_by uuid not null references auth.users(id), created_at timestamptz not null default now()
);
create table if not exists public.health_access_audit (
 id bigint generated always as identity primary key, patient_id uuid not null references auth.users(id) on delete cascade,
 actor_id uuid not null references auth.users(id), hospital_id uuid references public.hospitals(id), action text not null,
 record_type text, record_id uuid, reason text, created_at timestamptz not null default now()
);
create table if not exists public.app_notifications (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 title text not null, body text not null, event_type text not null, data jsonb not null default '{}'::jsonb,
 read_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.email_outbox (
 id bigint generated always as identity primary key, recipient_email text not null, subject text not null, html_body text not null,
 text_body text not null, event_type text not null, status text not null default 'queued' check(status in ('queued','sending','sent','failed')),
 attempts int not null default 0, last_error text, provider_message_id text, created_at timestamptz not null default now(), sent_at timestamptz
);
create table if not exists public.push_device_tokens (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users(id) on delete cascade,
 expo_push_token text not null unique, device_label text, enabled boolean not null default true,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.health_platform_settings (
 key text primary key, value jsonb not null, updated_by uuid references auth.users(id), updated_at timestamptz not null default now()
);
insert into public.health_platform_settings(key,value) values ('verified_hospital_switch_days','30'::jsonb),('default_record_share_days','30'::jsonb),('default_appointment_booking_days','30'::jsonb) on conflict(key) do nothing;

create or replace function public.can_manage_hospital(p_hospital_id uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select coalesce(public.is_admin(),false)
 or exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.created_by=(select auth.uid()))
 or exists(select 1 from public.hospital_memberships hm where hm.hospital_id=p_hospital_id and hm.user_id=(select auth.uid()) and hm.status='active' and hm.membership_role='hospital_admin');
$$;
create or replace function public.can_view_health_record(p_patient_id uuid,p_hospital_id uuid,p_scope text)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select (select auth.uid())=p_patient_id or coalesce(public.is_admin(),false)
 or (p_hospital_id is not null and public.can_manage_hospital(p_hospital_id) and exists(
   select 1 from public.health_record_shares s where s.patient_id=p_patient_id and s.hospital_id=p_hospital_id
   and s.revoked_at is null and s.expires_at>now() and p_scope=any(s.scopes)));
$$;
revoke all on function public.can_manage_hospital(uuid) from public,anon;
grant execute on function public.can_manage_hospital(uuid) to authenticated;
revoke all on function public.can_view_health_record(uuid,uuid,text) from public,anon;
grant execute on function public.can_view_health_record(uuid,uuid,text) to authenticated;

alter table public.hospital_doctors enable row level security;
alter table public.appointment_slots enable row level security;
alter table public.appointments enable row level security;
alter table public.patient_conditions enable row level security;
alter table public.patient_allergies enable row level security;
alter table public.patient_medications enable row level security;
alter table public.patient_encounters enable row level security;
alter table public.encounter_medications enable row level security;
alter table public.patient_test_results enable row level security;
alter table public.health_record_shares enable row level security;
alter table public.health_access_audit enable row level security;
alter table public.app_notifications enable row level security;
alter table public.email_outbox enable row level security;
alter table public.push_device_tokens enable row level security;
alter table public.health_platform_settings enable row level security;

drop policy if exists health_doctors_read on public.hospital_doctors;
create policy health_doctors_read on public.hospital_doctors for select to authenticated using(status='active' or public.can_manage_hospital(hospital_id));
drop policy if exists health_doctors_manage on public.hospital_doctors;
create policy health_doctors_manage on public.hospital_doctors for all to authenticated using(public.can_manage_hospital(hospital_id)) with check(public.can_manage_hospital(hospital_id));
drop policy if exists health_slots_read on public.appointment_slots;
create policy health_slots_read on public.appointment_slots for select to authenticated using((is_open and starts_at>now()) or public.can_manage_hospital(hospital_id));
drop policy if exists health_slots_manage on public.appointment_slots;
create policy health_slots_manage on public.appointment_slots for all to authenticated using(public.can_manage_hospital(hospital_id)) with check(public.can_manage_hospital(hospital_id));
drop policy if exists health_appointments_read on public.appointments;
create policy health_appointments_read on public.appointments for select to authenticated using(patient_id=(select auth.uid()) or public.can_manage_hospital(hospital_id) or coalesce(public.is_admin(),false));
drop policy if exists health_appointments_insert on public.appointments;
create policy health_appointments_insert on public.appointments for insert to authenticated with check(patient_id=(select auth.uid()) and status='pending');
drop policy if exists health_appointments_update on public.appointments;
create policy health_appointments_update on public.appointments for update to authenticated using(patient_id=(select auth.uid()) or public.can_manage_hospital(hospital_id) or coalesce(public.is_admin(),false)) with check(patient_id=(select auth.uid()) or public.can_manage_hospital(hospital_id) or coalesce(public.is_admin(),false));

drop policy if exists health_conditions_read on public.patient_conditions;
create policy health_conditions_read on public.patient_conditions for select to authenticated using(public.can_view_health_record(patient_id,null,'conditions') or exists(select 1 from public.health_record_shares s where s.patient_id=patient_conditions.patient_id and public.can_view_health_record(s.patient_id,s.hospital_id,'conditions')));
drop policy if exists health_conditions_insert on public.patient_conditions;
create policy health_conditions_insert on public.patient_conditions for insert to authenticated with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists health_conditions_update on public.patient_conditions;
create policy health_conditions_update on public.patient_conditions for update to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false)) with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));

drop policy if exists health_allergies_read on public.patient_allergies;
create policy health_allergies_read on public.patient_allergies for select to authenticated using(public.can_view_health_record(patient_id,null,'allergies') or exists(select 1 from public.health_record_shares s where s.patient_id=patient_allergies.patient_id and public.can_view_health_record(s.patient_id,s.hospital_id,'allergies')));
drop policy if exists health_allergies_insert on public.patient_allergies;
create policy health_allergies_insert on public.patient_allergies for insert to authenticated with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists health_allergies_update on public.patient_allergies;
create policy health_allergies_update on public.patient_allergies for update to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false)) with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));

drop policy if exists health_meds_read on public.patient_medications;
create policy health_meds_read on public.patient_medications for select to authenticated using(public.can_view_health_record(patient_id,null,'medications') or exists(select 1 from public.health_record_shares s where s.patient_id=patient_medications.patient_id and public.can_view_health_record(s.patient_id,s.hospital_id,'medications')));
drop policy if exists health_meds_insert on public.patient_medications;
create policy health_meds_insert on public.patient_medications for insert to authenticated with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists health_meds_update on public.patient_medications;
create policy health_meds_update on public.patient_medications for update to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false)) with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));

drop policy if exists health_encounters_read on public.patient_encounters;
create policy health_encounters_read on public.patient_encounters for select to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false) or (public.can_manage_hospital(hospital_id) and exists(select 1 from public.patient_encounters own where own.patient_id=patient_encounters.patient_id and own.hospital_id=patient_encounters.hospital_id)) or public.can_view_health_record(patient_id,hospital_id,'encounters'));
drop policy if exists health_encounters_insert on public.patient_encounters;
create policy health_encounters_insert on public.patient_encounters for insert to authenticated with check(recorded_by=(select auth.uid()) and public.can_manage_hospital(hospital_id));
drop policy if exists health_encounters_update on public.patient_encounters;
create policy health_encounters_update on public.patient_encounters for update to authenticated using(public.can_manage_hospital(hospital_id) or coalesce(public.is_admin(),false)) with check(public.can_manage_hospital(hospital_id) or coalesce(public.is_admin(),false));

drop policy if exists health_encounter_meds_read on public.encounter_medications;
create policy health_encounter_meds_read on public.encounter_medications for select to authenticated using(exists(select 1 from public.patient_encounters e where e.id=encounter_id and (e.patient_id=(select auth.uid()) or public.can_manage_hospital(e.hospital_id) or coalesce(public.is_admin(),false))));
drop policy if exists health_encounter_meds_manage on public.encounter_medications;
create policy health_encounter_meds_manage on public.encounter_medications for all to authenticated using(exists(select 1 from public.patient_encounters e where e.id=encounter_id and (public.can_manage_hospital(e.hospital_id) or coalesce(public.is_admin(),false)))) with check(exists(select 1 from public.patient_encounters e where e.id=encounter_id and (public.can_manage_hospital(e.hospital_id) or coalesce(public.is_admin(),false))));

drop policy if exists health_tests_read on public.patient_test_results;
create policy health_tests_read on public.patient_test_results for select to authenticated using(public.can_view_health_record(patient_id,hospital_id,'test_results') or exists(select 1 from public.health_record_shares s where s.patient_id=patient_test_results.patient_id and public.can_view_health_record(s.patient_id,s.hospital_id,'test_results')));
drop policy if exists health_tests_insert on public.patient_test_results;
create policy health_tests_insert on public.patient_test_results for insert to authenticated with check(patient_id=(select auth.uid()) or (recorded_by=(select auth.uid()) and hospital_id is not null and public.can_manage_hospital(hospital_id)));

drop policy if exists health_shares_read on public.health_record_shares;
create policy health_shares_read on public.health_record_shares for select to authenticated using(patient_id=(select auth.uid()) or public.can_manage_hospital(hospital_id) or coalesce(public.is_admin(),false));
drop policy if exists health_shares_insert on public.health_record_shares;
create policy health_shares_insert on public.health_record_shares for insert to authenticated with check(patient_id=(select auth.uid()) and granted_by=(select auth.uid()));
drop policy if exists health_shares_update on public.health_record_shares;
create policy health_shares_update on public.health_record_shares for update to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false)) with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists health_audit_read on public.health_access_audit;
create policy health_audit_read on public.health_access_audit for select to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists health_notifications_read on public.app_notifications;
create policy health_notifications_read on public.app_notifications for select to authenticated using(user_id=(select auth.uid()));
drop policy if exists health_notifications_update on public.app_notifications;
create policy health_notifications_update on public.app_notifications for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
drop policy if exists health_push_tokens_own on public.push_device_tokens;
create policy health_push_tokens_own on public.push_device_tokens for all to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
drop policy if exists health_settings_read on public.health_platform_settings;
create policy health_settings_read on public.health_platform_settings for select to authenticated using(coalesce(public.is_admin(),false));
drop policy if exists health_settings_write on public.health_platform_settings;
create policy health_settings_write on public.health_platform_settings for all to authenticated using(coalesce(public.is_admin(),false)) with check(coalesce(public.is_admin(),false));

revoke all on public.email_outbox from anon,authenticated;
revoke all on public.health_access_audit from anon,authenticated;
grant select,insert,update,delete on public.hospital_doctors,public.appointment_slots,public.appointments,public.patient_conditions,public.patient_allergies,public.patient_medications,public.patient_encounters,public.encounter_medications,public.patient_test_results,public.health_record_shares,public.app_notifications,public.push_device_tokens,public.health_platform_settings to authenticated;
grant select on public.health_access_audit to authenticated;

create or replace function public.book_appointment(p_slot_id uuid,p_reason text,p_patient_notes text default null)
returns public.appointments language plpgsql security definer set search_path=public,pg_temp as $$
declare s public.appointment_slots%rowtype; n int; outrow public.appointments%rowtype; maxdays int;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if length(trim(coalesce(p_reason,'')))<3 then raise exception 'Enter the reason for the appointment'; end if;
 select coalesce((value #>> '{}')::int,30) into maxdays from public.health_platform_settings where key='default_appointment_booking_days'; maxdays:=coalesce(maxdays,30);
 select * into s from public.appointment_slots where id=p_slot_id for update;
 if not found or not s.is_open or s.starts_at<=now() then raise exception 'Slot is not available'; end if;
 if s.starts_at>now()+make_interval(days=>maxdays) then raise exception 'Outside the booking window'; end if;
 if not exists(select 1 from public.hospitals h where h.id=s.hospital_id and h.status='active') then raise exception 'Hospital is not active'; end if;
 if not exists(select 1 from public.hospital_doctors d where d.id=s.doctor_id and d.status='active') then raise exception 'Doctor is not active'; end if;
 select count(*) into n from public.appointments a where a.slot_id=p_slot_id and a.status in ('pending','approved');
 if n>=s.capacity then raise exception 'All appointments for this slot are booked'; end if;
 insert into public.appointments(slot_id,patient_id,hospital_id,doctor_id,reason,patient_notes) values(s.id,auth.uid(),s.hospital_id,s.doctor_id,trim(p_reason),nullif(trim(p_patient_notes),'')) returning * into outrow;
 insert into public.app_notifications(user_id,title,body,event_type,data) select h.created_by,'New appointment booking','A patient booked an appointment requiring review.','appointment_new',jsonb_build_object('appointment_id',outrow.id,'hospital_id',s.hospital_id) from public.hospitals h where h.id=s.hospital_id;
 return outrow;
end $$;
revoke all on function public.book_appointment(uuid,text,text) from public,anon;
grant execute on function public.book_appointment(uuid,text,text) to authenticated;

create or replace function public.grant_health_record_share(p_hospital_id uuid,p_scopes text[],p_days int default 30)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare sid uuid; daysv int;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if not exists(select 1 from public.hospitals where id=p_hospital_id and status='active') then raise exception 'Choose an active hospital'; end if;
 if coalesce(array_length(p_scopes,1),0)=0 or exists(select 1 from unnest(p_scopes) x where x not in ('summary','conditions','allergies','medications','encounters','test_results')) then raise exception 'Invalid sharing scope'; end if;
 daysv:=greatest(1,least(coalesce(p_days,30),365));
 insert into public.health_record_shares(patient_id,hospital_id,scopes,expires_at,granted_by) values(auth.uid(),p_hospital_id,p_scopes,now()+make_interval(days=>daysv),auth.uid()) returning id into sid;
 insert into public.health_access_audit(patient_id,actor_id,hospital_id,action,reason) values(auth.uid(),auth.uid(),p_hospital_id,'share_granted','Patient granted time-limited access');
 return sid;
end $$;
revoke all on function public.grant_health_record_share(uuid,text[],int) from public,anon;
grant execute on function public.grant_health_record_share(uuid,text[],int) to authenticated;
create or replace function public.revoke_health_record_share(p_share_id uuid)
returns boolean language plpgsql security definer set search_path=public,pg_temp as $$
declare r public.health_record_shares%rowtype;
begin
 update public.health_record_shares set revoked_at=now() where id=p_share_id and patient_id=auth.uid() and revoked_at is null returning * into r;
 if not found then return false; end if;
 insert into public.health_access_audit(patient_id,actor_id,hospital_id,action,reason) values(r.patient_id,auth.uid(),r.hospital_id,'share_revoked','Patient revoked access'); return true;
end $$;
revoke all on function public.revoke_health_record_share(uuid) from public,anon;
grant execute on function public.revoke_health_record_share(uuid) to authenticated;

create or replace function public.decide_appointment(p_appointment_id uuid,p_decision text,p_note text default null)
returns public.appointments language plpgsql security definer set search_path=public,pg_temp as $$
declare a public.appointments%rowtype;
begin
 if p_decision not in ('approved','rejected','cancelled','completed','no_show') then raise exception 'Invalid decision'; end if;
 select * into a from public.appointments where id=p_appointment_id for update; if not found then raise exception 'Appointment not found'; end if;
 if not (public.can_manage_hospital(a.hospital_id) or (a.patient_id=auth.uid() and p_decision='cancelled') or coalesce(public.is_admin(),false)) then raise exception 'Not authorised'; end if;
 if a.status not in ('pending','approved') then raise exception 'Appointment already closed'; end if;
 update public.appointments set status=p_decision,decision_note=nullif(trim(p_note),''),decided_by=auth.uid(),decided_at=now(),updated_at=now() where id=p_appointment_id returning * into a;
 insert into public.app_notifications(user_id,title,body,event_type,data) values(a.patient_id,'Appointment update','Your appointment '||a.booking_reference||' is now '||p_decision||'.','appointment_'||p_decision,jsonb_build_object('appointment_id',a.id));
 return a;
end $$;
revoke all on function public.decide_appointment(uuid,text,text) from public,anon;
grant execute on function public.decide_appointment(uuid,text,text) to authenticated;

