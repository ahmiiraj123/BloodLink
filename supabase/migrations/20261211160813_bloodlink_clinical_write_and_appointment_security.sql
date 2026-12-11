-- Recovered from applied Supabase migration history.
-- Version: 20261211160813
-- Name: bloodlink_clinical_write_and_appointment_security


-- Active hospital accounts can maintain their own details without changing approval state.
drop policy if exists "Hospital creator updates active details" on public.hospitals;
create policy "Hospital creator updates active details" on public.hospitals for update to authenticated
using(created_by=(select auth.uid()) and status='active')
with check(created_by=(select auth.uid()) and status='active');

-- Doctor status changes are admin-only, including the initial insert.
create or replace function public.guard_health_critical_fields()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if tg_table_name='hospital_doctors' then
  if tg_op='INSERT' then
   if new.status<>'pending_review' and not coalesce(public.is_admin(),false) then
    raise exception 'Only a platform administrator can approve a doctor';
   end if;
  elsif tg_op='UPDATE' then
   if new.status is distinct from old.status and not coalesce(public.is_admin(),false) then
    raise exception 'Only a platform administrator can approve or change a doctor verification status';
   end if;
  end if;
 elsif tg_table_name='profiles' then
  if tg_op='UPDATE' and old.blood_group_verified and new.blood_group is distinct from old.blood_group and not coalesce(public.is_admin(),false) then
   raise exception 'A verified blood group cannot be changed directly. Submit a correction request for review.';
  end if;
 end if;
 return new;
end $$;
drop trigger if exists guard_doctor_approval_status on public.hospital_doctors;
create trigger guard_doctor_approval_status before insert or update on public.hospital_doctors for each row execute function public.guard_health_critical_fields();

-- Appointment capacity and state transitions must go through locked SECURITY DEFINER RPCs.
drop policy if exists health_appointments_insert on public.appointments;
drop policy if exists health_appointments_update on public.appointments;
revoke insert,update,delete on public.appointments from anon,authenticated;
grant select on public.appointments to authenticated;

-- Record sharing is created/revoked through validated RPCs, never arbitrary table updates.
revoke insert,update,delete on public.health_record_shares from anon,authenticated;

alter table public.patient_test_results add column if not exists doctor_id uuid references public.hospital_doctors(id);

create or replace function public.guard_patient_record_provenance()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare v_doctor_ok boolean;
begin
 if tg_table_name in ('patient_conditions','patient_allergies','patient_medications') then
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
drop trigger if exists patient_conditions_provenance_guard on public.patient_conditions;
create trigger patient_conditions_provenance_guard before insert or update on public.patient_conditions for each row execute function public.guard_patient_record_provenance();
drop trigger if exists patient_allergies_provenance_guard on public.patient_allergies;
create trigger patient_allergies_provenance_guard before insert or update on public.patient_allergies for each row execute function public.guard_patient_record_provenance();
drop trigger if exists patient_medications_provenance_guard on public.patient_medications;
create trigger patient_medications_provenance_guard before insert or update on public.patient_medications for each row execute function public.guard_patient_record_provenance();
drop trigger if exists patient_test_results_provenance_guard on public.patient_test_results;
create trigger patient_test_results_provenance_guard before insert or update on public.patient_test_results for each row execute function public.guard_patient_record_provenance();
revoke all on function public.guard_patient_record_provenance() from public,anon,authenticated;

create or replace function public.guard_patient_encounter_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare doctor_ok boolean; relationship_ok boolean;
begin
 if coalesce(public.is_admin(),false) then return new; end if;
 if not public.can_manage_hospital(new.hospital_id) or new.recorded_by<>(select auth.uid()) then raise exception 'Not authorised to record an encounter at this hospital'; end if;
 select exists(select 1 from public.hospital_doctors d where d.id=new.doctor_id and d.hospital_id=new.hospital_id and d.status='active') into doctor_ok;
 if not coalesce(doctor_ok,false) then raise exception 'Select an approved doctor at this hospital'; end if;
 select (
  exists(select 1 from public.profiles p where p.id=new.patient_id and p.linked_hospital_id=new.hospital_id)
  or exists(select 1 from public.appointments a where a.patient_id=new.patient_id and a.hospital_id=new.hospital_id and a.status in ('approved','completed'))
  or exists(select 1 from public.health_record_shares s where s.patient_id=new.patient_id and s.hospital_id=new.hospital_id and s.revoked_at is null and s.expires_at>now())
  or exists(select 1 from public.patient_encounters e where e.patient_id=new.patient_id and e.hospital_id=new.hospital_id)
 ) into relationship_ok;
 if not coalesce(relationship_ok,false) then raise exception 'Patient must be linked, booked, or have shared their record with this hospital'; end if;
 return new;
end $$;
drop trigger if exists patient_encounter_write_guard on public.patient_encounters;
create trigger patient_encounter_write_guard before insert on public.patient_encounters for each row execute function public.guard_patient_encounter_write();
revoke all on function public.guard_patient_encounter_write() from public,anon,authenticated;

