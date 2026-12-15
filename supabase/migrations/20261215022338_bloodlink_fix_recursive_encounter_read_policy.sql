-- Remove the redundant same-row recursive check without changing the intended care scope.
alter policy health_encounters_read on public.patient_encounters using (
 patient_id=(select auth.uid()) or coalesce(public.is_admin(),false) or public.can_manage_hospital(hospital_id)
 or exists(select 1 from public.health_record_shares s where s.patient_id=patient_encounters.patient_id
  and s.revoked_at is null and s.expires_at>now() and 'encounters'=any(s.scopes)
  and public.can_manage_hospital(s.hospital_id))
);
