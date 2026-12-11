-- Recovered from the applied Supabase migration history.
-- Version: 20261211155614
-- Name: bloodlink_health_encounter_and_sharing_notifications


create or replace function public.notify_patient_encounter_created()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text; hname text;
begin
 select name into hname from public.hospitals where id=new.hospital_id;
 insert into public.app_notifications(user_id,title,body,event_type,data)
 values(new.patient_id,'New hospital visit recorded','A visit record was added by '||coalesce(hname,'a hospital')||'. Review your health timeline for details.','encounter_created',jsonb_build_object('encounter_id',new.id,'hospital_id',new.hospital_id));
 select email into em from auth.users where id=new.patient_id;
 if em is not null then
  insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
  values(em,'BloodLink Health: visit record added','<p>A hospital visit record was added to your BloodLink Health timeline by an authorised hospital.</p><p>Sign in to review your health record.</p>','A hospital visit record was added to your BloodLink Health timeline. Sign in to review it.','encounter_created');
 end if;
 return new;
end $$;
drop trigger if exists patient_encounter_created_notice on public.patient_encounters;
create trigger patient_encounter_created_notice after insert on public.patient_encounters for each row execute function public.notify_patient_encounter_created();
revoke all on function public.notify_patient_encounter_created() from public,anon,authenticated;

create or replace function public.notify_health_share_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare owner_id uuid; em text; hname text; action_name text;
begin
 if tg_op='INSERT' then action_name:='record_access_granted'; else action_name:='record_access_revoked'; end if;
 select created_by,name into owner_id,hname from public.hospitals where id=coalesce(new.hospital_id,old.hospital_id);
 if owner_id is not null then
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(owner_id,'Patient record sharing update','A patient updated record sharing for '||coalesce(hname,'your hospital')||'.','record_share_update',jsonb_build_object('patient_id',coalesce(new.patient_id,old.patient_id),'hospital_id',coalesce(new.hospital_id,old.hospital_id),'action',action_name));
 end if;
 return coalesce(new,old);
end $$;
drop trigger if exists health_share_change_notice on public.health_record_shares;
create trigger health_share_change_notice after insert or update of revoked_at on public.health_record_shares for each row execute function public.notify_health_share_change();
revoke all on function public.notify_health_share_change() from public,anon,authenticated;

