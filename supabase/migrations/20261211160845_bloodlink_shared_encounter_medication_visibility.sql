-- Recovered from applied Supabase migration history.
-- Version: 20261211160845
-- Name: bloodlink_shared_encounter_medication_visibility


drop policy if exists health_encounter_meds_read on public.encounter_medications;
create policy health_encounter_meds_read on public.encounter_medications for select to authenticated
using(exists(
 select 1 from public.patient_encounters e
 where e.id=encounter_id and (
  e.patient_id=(select auth.uid())
  or coalesce(public.is_admin(),false)
  or public.can_manage_hospital(e.hospital_id)
  or exists(select 1 from public.health_record_shares s where s.patient_id=e.patient_id and s.revoked_at is null and s.expires_at>now() and public.can_manage_hospital(s.hospital_id) and ('medications'=any(s.scopes) or 'encounters'=any(s.scopes)))
 )
));

