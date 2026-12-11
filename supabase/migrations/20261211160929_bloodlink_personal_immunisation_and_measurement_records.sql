-- Recovered from applied Supabase migration history.
-- Version: 20261211160929
-- Name: bloodlink_personal_immunisation_and_measurement_records


create table if not exists public.patient_immunisations (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 vaccine_name text not null, administered_on date, provider text, notes text,
 source_type text not null default 'patient_reported' check(source_type in ('patient_reported','clinician_recorded','imported')),
 recorded_by uuid references auth.users(id), created_at timestamptz not null default now()
);
create table if not exists public.patient_measurements (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 metric_type text not null check(metric_type in ('weight','height','blood_pressure_systolic','blood_pressure_diastolic','temperature','pulse','oxygen_saturation','blood_glucose')),
 value numeric not null, unit text not null, measured_at timestamptz not null default now(),
 source_type text not null default 'patient_reported' check(source_type in ('patient_reported','clinician_recorded','imported')),
 recorded_by uuid references auth.users(id), created_at timestamptz not null default now()
);
alter table public.patient_immunisations enable row level security;
alter table public.patient_measurements enable row level security;
drop policy if exists patient_immunisations_read on public.patient_immunisations;
create policy patient_immunisations_read on public.patient_immunisations for select to authenticated using(public.can_view_health_record(patient_id,null,'immunisations') or exists(select 1 from public.health_record_shares s where s.patient_id=patient_immunisations.patient_id and s.revoked_at is null and s.expires_at>now() and public.can_view_health_record(s.patient_id,s.hospital_id,'immunisations')));
drop policy if exists patient_immunisations_insert on public.patient_immunisations;
create policy patient_immunisations_insert on public.patient_immunisations for insert to authenticated with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists patient_immunisations_update on public.patient_immunisations;
create policy patient_immunisations_update on public.patient_immunisations for update to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false)) with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists patient_measurements_read on public.patient_measurements;
create policy patient_measurements_read on public.patient_measurements for select to authenticated using(public.can_view_health_record(patient_id,null,'measurements') or exists(select 1 from public.health_record_shares s where s.patient_id=patient_measurements.patient_id and s.revoked_at is null and s.expires_at>now() and public.can_view_health_record(s.patient_id,s.hospital_id,'measurements')));
drop policy if exists patient_measurements_insert on public.patient_measurements;
create policy patient_measurements_insert on public.patient_measurements for insert to authenticated with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
drop policy if exists patient_measurements_update on public.patient_measurements;
create policy patient_measurements_update on public.patient_measurements for update to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false)) with check(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
grant select,insert,update on public.patient_immunisations,public.patient_measurements to authenticated;

create or replace function public.guard_patient_record_provenance()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_doctor_ok boolean;
begin
 if tg_table_name in ('patient_conditions','patient_allergies','patient_medications','patient_immunisations','patient_measurements') then
  if tg_op='INSERT' then
   if coalesce(public.is_admin(),false) then return new; end if;
   if new.patient_id<>(select auth.uid()) then raise exception 'Only the patient or an administrator can add this record'; end if;
   new.source_type:='patient_reported'; new.recorded_by:=(select auth.uid());
  elsif tg_op='UPDATE' then
   if coalesce(public.is_admin(),false) then return new; end if;
   if old.patient_id<>(select auth.uid()) or old.source_type<>'patient_reported' then raise exception 'Only patient-reported records can be edited by the patient'; end if;
   new.patient_id:=old.patient_id; new.source_type:=old.source_type; new.recorded_by:=old.recorded_by;
  end if;
 elsif tg_table_name='patient_test_results' then
  if tg_op='INSERT' then
   if coalesce(public.is_admin(),false) then return new; end if;
   if new.patient_id=(select auth.uid()) then
    new.source_type:='patient_reported'; new.status:='unverified'; new.recorded_by:=(select auth.uid()); new.hospital_id:=null; new.encounter_id:=null; new.doctor_id:=null;
   else
    if new.hospital_id is null or not public.can_manage_hospital(new.hospital_id) or new.recorded_by<>(select auth.uid()) then raise exception 'Not authorised to add a clinical test result'; end if;
    select exists(select 1 from public.hospital_doctors d where d.id=new.doctor_id and d.hospital_id=new.hospital_id and d.status='active') into v_doctor_ok;
    if not coalesce(v_doctor_ok,false) then raise exception 'Select an approved doctor at this hospital'; end if;
    new.source_type:='clinician_recorded';
   end if;
  elsif tg_op='UPDATE' and not coalesce(public.is_admin(),false) then
   raise exception 'Test results can only be amended through an authorised clinical workflow';
  end if;
 end if;
 return new;
end $$;
drop trigger if exists patient_immunisations_provenance_guard on public.patient_immunisations;
create trigger patient_immunisations_provenance_guard before insert or update on public.patient_immunisations for each row execute function public.guard_patient_record_provenance();
drop trigger if exists patient_measurements_provenance_guard on public.patient_measurements;
create trigger patient_measurements_provenance_guard before insert or update on public.patient_measurements for each row execute function public.guard_patient_record_provenance();

alter table public.health_record_shares alter column scopes set default array['summary','allergies','medications','conditions','encounters','test_results','documents','immunisations','measurements']::text[];
create or replace function public.grant_health_record_share(p_hospital_id uuid,p_scopes text[],p_days int default 30)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare sid uuid; daysv int;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if not exists(select 1 from public.hospitals where id=p_hospital_id and status='active') then raise exception 'Choose an active hospital'; end if;
 if coalesce(array_length(p_scopes,1),0)=0 or exists(select 1 from unnest(p_scopes) x where x not in ('summary','conditions','allergies','medications','encounters','test_results','documents','immunisations','measurements')) then raise exception 'Invalid sharing scope'; end if;
 daysv:=greatest(1,least(coalesce(p_days,30),365));
 insert into public.health_record_shares(patient_id,hospital_id,scopes,expires_at,granted_by) values(auth.uid(),p_hospital_id,p_scopes,now()+make_interval(days=>daysv),auth.uid()) returning id into sid;
 insert into public.health_access_audit(patient_id,actor_id,hospital_id,action,reason) values(auth.uid(),auth.uid(),p_hospital_id,'share_granted','Patient granted time-limited access');
 return sid;
end $$;
revoke all on function public.grant_health_record_share(uuid,text[],int) from public,anon;
grant execute on function public.grant_health_record_share(uuid,text[],int) to authenticated;

