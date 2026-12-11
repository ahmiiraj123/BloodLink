-- Recovered from applied Supabase migration history.
-- Version: 20261211161515
-- Name: bloodlink_health_share_email_notice


create or replace function public.notify_health_share_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare owner_id uuid; owner_email text; hname text; action_name text;
begin
 if tg_op='INSERT' then action_name:='record_access_granted'; else action_name:='record_access_revoked'; end if;
 select created_by,name into owner_id,hname from public.hospitals where id=new.hospital_id;
 if owner_id is not null then
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(owner_id,'Patient record sharing update','A patient updated record sharing for '||coalesce(hname,'your hospital')||'.','record_share_update',jsonb_build_object('patient_id',new.patient_id,'hospital_id',new.hospital_id,'action',action_name));
  select email into owner_email from auth.users where id=owner_id;
  if owner_email is not null then
   insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
   values(owner_email,'BloodLink Health: patient record sharing update','<p>A patient changed their health record sharing permissions for your hospital.</p><p>Sign in to review the current access status.</p>','A patient changed their health record sharing permissions for your hospital. Sign in to review access.','record_share_update');
  end if;
 end if;
 return new;
end $$;

