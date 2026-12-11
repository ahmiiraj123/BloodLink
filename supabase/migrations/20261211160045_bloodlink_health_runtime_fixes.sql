-- Recovered from applied Supabase migration history.
-- Version: 20261211160045
-- Name: bloodlink_health_runtime_fixes


create or replace function public.guard_health_critical_fields()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if tg_table_name='hospital_doctors' then
  if new.status is distinct from old.status and not coalesce(public.is_admin(),false) then
   raise exception 'Only a platform administrator can approve or change a doctor verification status';
  end if;
 elsif tg_table_name='profiles' then
  if old.blood_group_verified and new.blood_group is distinct from old.blood_group and not coalesce(public.is_admin(),false) then
   raise exception 'A verified blood group cannot be changed directly. Submit a correction request for review.';
  end if;
 end if;
 return new;
end $$;

create or replace function public.record_health_access(p_patient_id uuid,p_hospital_id uuid,p_action text,p_reason text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if not (coalesce(public.is_admin(),false) or (p_hospital_id is not null and public.can_manage_hospital(p_hospital_id) and (
  p_patient_id in (select id from public.profiles where linked_hospital_id=p_hospital_id)
  or exists(select 1 from public.health_record_shares s where s.patient_id=p_patient_id and s.hospital_id=p_hospital_id and s.revoked_at is null and s.expires_at>now())
  or exists(select 1 from public.patient_encounters e where e.patient_id=p_patient_id and e.hospital_id=p_hospital_id)
  or exists(select 1 from public.appointments a where a.patient_id=p_patient_id and a.hospital_id=p_hospital_id)
 ))) then raise exception 'Not authorised to access this patient record'; end if;
 insert into public.health_access_audit(patient_id,actor_id,hospital_id,action,reason)
 values(p_patient_id,auth.uid(),p_hospital_id,left(p_action,100),left(coalesce(p_reason,''),500));
end $$;

create or replace function public.notify_health_share_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare owner_id uuid; hname text; action_name text;
begin
 if tg_op='INSERT' then action_name:='record_access_granted'; else action_name:='record_access_revoked'; end if;
 select created_by,name into owner_id,hname from public.hospitals where id=new.hospital_id;
 if owner_id is not null then
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(owner_id,'Patient record sharing update','A patient updated record sharing for '||coalesce(hname,'your hospital')||'.','record_share_update',jsonb_build_object('patient_id',new.patient_id,'hospital_id',new.hospital_id,'action',action_name));
 end if;
 return new;
end $$;

