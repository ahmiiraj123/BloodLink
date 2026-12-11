-- Recovered from the applied Supabase migration history.
-- Version: 20261211155205
-- Name: bloodlink_health_privacy_and_approval_hardening


create or replace function public.guard_health_critical_fields()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if tg_table_name='hospital_doctors' and new.status is distinct from old.status and not coalesce(public.is_admin(),false) then
  raise exception 'Only a platform administrator can approve or change a doctor verification status';
 end if;
 if tg_table_name='profiles' and old.blood_group_verified and new.blood_group is distinct from old.blood_group and not coalesce(public.is_admin(),false) then
  raise exception 'A verified blood group cannot be changed directly. Submit a correction request for review.';
 end if;
 return new;
end $$;
drop trigger if exists guard_doctor_approval_status on public.hospital_doctors;
create trigger guard_doctor_approval_status before update on public.hospital_doctors for each row execute function public.guard_health_critical_fields();
drop trigger if exists guard_verified_blood_group on public.profiles;
create trigger guard_verified_blood_group before update on public.profiles for each row execute function public.guard_health_critical_fields();
revoke all on function public.guard_health_critical_fields() from public,anon,authenticated;

drop policy if exists health_encounters_read on public.patient_encounters;
create policy health_encounters_read on public.patient_encounters for select to authenticated
using (
 patient_id=(select auth.uid())
 or coalesce(public.is_admin(),false)
 or (public.can_manage_hospital(hospital_id) and exists(select 1 from public.patient_encounters own where own.patient_id=patient_encounters.patient_id and own.hospital_id=patient_encounters.hospital_id))
 or exists(select 1 from public.health_record_shares s where s.patient_id=patient_encounters.patient_id and s.revoked_at is null and s.expires_at>now() and 'encounters'=any(s.scopes) and public.can_manage_hospital(s.hospital_id))
);

drop policy if exists health_profiles_admin_read on public.profiles;
create policy health_profiles_admin_read on public.profiles for select to authenticated using(coalesce(public.is_admin(),false));
drop policy if exists health_profiles_hospital_linked_read on public.profiles;
create policy health_profiles_hospital_linked_read on public.profiles for select to authenticated
using (
 linked_hospital_id is not null and public.can_manage_hospital(linked_hospital_id)
 or exists(select 1 from public.health_record_shares s where s.patient_id=profiles.id and s.revoked_at is null and s.expires_at>now() and public.can_manage_hospital(s.hospital_id))
);

create or replace function public.hospital_review_user_profile(p_user_id uuid,p_approve boolean,p_note text default null)
returns boolean language plpgsql security definer set search_path=public,pg_temp as $$
declare h_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select linked_hospital_id into h_id from public.profiles where id=p_user_id;
 if h_id is null or not public.can_manage_hospital(h_id) then raise exception 'User is not linked to your hospital'; end if;
 if coalesce(public.is_admin(),false) then
  update public.profiles set activation_status=case when p_approve then 'active'::public.profile_activation else 'suspended'::public.profile_activation end,updated_at=now(),updated_by=auth.uid() where id=p_user_id;
 else
  update public.profiles set activation_status=case when p_approve then 'active'::public.profile_activation else 'pending_verification'::public.profile_activation end,updated_at=now(),updated_by=auth.uid() where id=p_user_id and activation_status<>'active';
 end if;
 if not found then raise exception 'Profile status unchanged or already active'; end if;
 insert into public.audit_logs(actor_id,action,target_type,target_id,details)
 values(auth.uid(),case when p_approve then 'hospital_approved_user_profile' else 'hospital_rejected_user_profile' end,'user',p_user_id,jsonb_build_object('hospital_id',h_id,'note',left(coalesce(p_note,''),500)));
 insert into public.app_notifications(user_id,title,body,event_type,data)
 values(p_user_id,'Profile review update',case when p_approve then 'Your linked hospital approved your profile.' else 'Your profile needs further review by your linked hospital.' end,'profile_review',jsonb_build_object('hospital_id',h_id));
 return true;
end $$;
revoke all on function public.hospital_review_user_profile(uuid,boolean,text) from public,anon;
grant execute on function public.hospital_review_user_profile(uuid,boolean,text) to authenticated;

create or replace function public.record_health_access(p_patient_id uuid,p_hospital_id uuid,p_action text,p_reason text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if not (coalesce(public.is_admin(),false) or (p_hospital_id is not null and public.can_manage_hospital(p_hospital_id) and (
  p_patient_id in (select id from public.profiles where linked_hospital_id=p_hospital_id)
  or exists(select 1 from public.health_record_shares s where s.patient_id=p_patient_id and s.hospital_id=p_hospital_id and s.revoked_at is null and s.expires_at>now())
  or exists(select 1 from public.patient_encounters e where e.patient_id=p_patient_id and e.hospital_id=p_hospital_id)
 ))) then raise exception 'Not authorised to access this patient record'; end if;
 insert into public.health_access_audit(patient_id,actor_id,hospital_id,action,reason)
 values(p_patient_id,auth.uid(),p_hospital_id,left(p_action,100),left(coalesce(p_reason,''),500));
end $$;
revoke all on function public.record_health_access(uuid,uuid,text,text) from public,anon;
grant execute on function public.record_health_access(uuid,uuid,text,text) to authenticated;

