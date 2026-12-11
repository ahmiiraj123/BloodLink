-- Recovered from the applied Supabase migration history.
-- Version: 20261211155341
-- Name: bloodlink_health_application_notifications


create or replace function public.notify_new_hospital_application()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text; a record;
begin
 select email into em from auth.users where id=new.created_by;
 insert into public.app_notifications(user_id,title,body,event_type,data)
 values(new.created_by,'Hospital application received','Your hospital application is waiting for location verification and admin review.','hospital_application_received',jsonb_build_object('hospital_id',new.id));
 if em is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
 values(em,'BloodLink Health hospital application received','<p>We received the application for <strong>'||left(new.name,180)||'</strong>.</p><p>Status: '||case when new.latitude is null or new.longitude is null then 'Pending location' else 'Pending admin review' end||'.</p>','We received the application for '||new.name||'. Status: pending review.','hospital_application_received'); end if;
 for a in select u.id,au.email from public.user_roles u join auth.users au on au.id=u.user_id where u.role::text='admin' loop
  insert into public.app_notifications(user_id,title,body,event_type,data) values(a.id,'New hospital application','A hospital application requires review.','hospital_application_new',jsonb_build_object('hospital_id',new.id));
  if a.email is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type) values(a.email,'BloodLink Health: hospital application to review','<p>A new hospital application requires review.</p>','A new hospital application requires review.','hospital_application_new'); end if;
 end loop;
 return new;
end $$;
drop trigger if exists hospital_application_notice on public.hospitals;
create trigger hospital_application_notice after insert on public.hospitals for each row execute function public.notify_new_hospital_application();
revoke all on function public.notify_new_hospital_application() from public,anon,authenticated;

create or replace function public.notify_new_doctor_application()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare owner_id uuid; em text; a record; hname text;
begin
 select created_by,name into owner_id,hname from public.hospitals where id=new.hospital_id;
 if owner_id is not null then
  insert into public.app_notifications(user_id,title,body,event_type,data) values(owner_id,'Doctor application submitted','Doctor '||new.full_name||' is waiting for admin approval.','doctor_application_received',jsonb_build_object('doctor_id',new.id,'hospital_id',new.hospital_id));
  select email into em from auth.users where id=owner_id;
  if em is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type) values(em,'BloodLink Health doctor application submitted','<p>Doctor <strong>'||left(new.full_name,120)||'</strong> was submitted for '||left(coalesce(hname,'your hospital'),180)||'.</p><p>The doctor is pending admin approval.</p>','Doctor '||new.full_name||' was submitted and is pending admin approval.','doctor_application_received'); end if;
 end if;
 for a in select u.id,au.email from public.user_roles u join auth.users au on au.id=u.user_id where u.role::text='admin' loop
  insert into public.app_notifications(user_id,title,body,event_type,data) values(a.id,'New doctor application','A doctor record requires review.','doctor_application_new',jsonb_build_object('doctor_id',new.id,'hospital_id',new.hospital_id));
  if a.email is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type) values(a.email,'BloodLink Health: doctor application to review','<p>A doctor application requires review.</p>','A doctor application requires review.','doctor_application_new'); end if;
 end loop;
 return new;
end $$;
drop trigger if exists doctor_application_notice on public.hospital_doctors;
create trigger doctor_application_notice after insert on public.hospital_doctors for each row execute function public.notify_new_doctor_application();
revoke all on function public.notify_new_doctor_application() from public,anon,authenticated;

