-- Recovered from applied Supabase migration history.
-- Version: 20261211161942
-- Name: bloodlink_restrict_patient_profile_access_after_cancelled_appointments


drop policy if exists health_profiles_hospital_linked_read on public.profiles;
create policy health_profiles_hospital_linked_read on public.profiles for select to authenticated
using(
 (linked_hospital_id is not null and public.can_manage_hospital(linked_hospital_id))
 or exists(select 1 from public.appointments a where a.patient_id=profiles.id and public.can_manage_hospital(a.hospital_id) and a.status in ('pending','approved','completed','no_show'))
 or exists(select 1 from public.health_record_shares s where s.patient_id=profiles.id and s.revoked_at is null and s.expires_at>now() and public.can_manage_hospital(s.hospital_id))
);

create or replace function public.record_health_access(p_patient_id uuid,p_hospital_id uuid,p_action text,p_reason text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if not (coalesce(public.is_admin(),false) or (p_hospital_id is not null and public.can_manage_hospital(p_hospital_id) and (
  p_patient_id in (select id from public.profiles where linked_hospital_id=p_hospital_id)
  or exists(select 1 from public.health_record_shares s where s.patient_id=p_patient_id and s.hospital_id=p_hospital_id and s.revoked_at is null and s.expires_at>now())
  or exists(select 1 from public.patient_encounters e where e.patient_id=p_patient_id and e.hospital_id=p_hospital_id)
  or exists(select 1 from public.appointments a where a.patient_id=p_patient_id and a.hospital_id=p_hospital_id and a.status in ('pending','approved','completed','no_show'))
 ))) then raise exception 'Not authorised to access this patient record'; end if;
 insert into public.health_access_audit(patient_id,actor_id,hospital_id,action,reason)
 values(p_patient_id,auth.uid(),p_hospital_id,left(p_action,100),left(coalesce(p_reason,''),500));
end $$;
revoke all on function public.record_health_access(uuid,uuid,text,text) from public,anon;
grant execute on function public.record_health_access(uuid,uuid,text,text) to authenticated;

