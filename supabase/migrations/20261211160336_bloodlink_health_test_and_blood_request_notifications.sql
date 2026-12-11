-- Recovered from applied Supabase migration history.
-- Version: 20261211160336
-- Name: bloodlink_health_test_and_blood_request_notifications


create or replace function public.notify_hospital_link_request_email()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text; hname text;
begin
 select h.email,h.name into em,hname from public.hospitals h where h.id=new.to_hospital_id;
 if em is null then select email into em from auth.users where id=(select created_by from public.hospitals where id=new.to_hospital_id); end if;
 if em is not null then
  insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
  values(em,'BloodLink Health: hospital link request','<p>A patient requested to link their profile to '||left(coalesce(hname,'your hospital'),180)||'. Sign in to review the request.</p>','A patient requested to link their profile to your hospital. Sign in to review the request.','hospital_link_request');
 end if;
 return new;
end $$;
drop trigger if exists hospital_link_request_email on public.hospital_link_requests;
create trigger hospital_link_request_email after insert on public.hospital_link_requests for each row execute function public.notify_hospital_link_request_email();
revoke all on function public.notify_hospital_link_request_email() from public,anon,authenticated;

create or replace function public.notify_patient_test_result()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text;
begin
 if new.recorded_by is not null and new.recorded_by<>new.patient_id then
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(new.patient_id,'Test result added','A test result was added to your health record. Review it with your healthcare professional.','test_result_added',jsonb_build_object('test_result_id',new.id,'hospital_id',new.hospital_id));
  select email into em from auth.users where id=new.patient_id;
  if em is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
   values(em,'BloodLink Health: test result added','<p>A test result was added to your health record by a healthcare organisation.</p><p>Sign in to review it.</p>','A test result was added to your health record. Sign in to review it.','test_result_added'); end if;
 end if;
 return new;
end $$;
drop trigger if exists patient_test_result_notice on public.patient_test_results;
create trigger patient_test_result_notice after insert on public.patient_test_results for each row execute function public.notify_patient_test_result();
revoke all on function public.notify_patient_test_result() from public,anon,authenticated;

create or replace function public.notify_blood_request_updates()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text; recipient uuid;
begin
 if new.is_urgent is distinct from old.is_urgent and new.is_urgent then
  for recipient in
   select p.id from public.profiles p where p.id<>new.requester_id and p.activation_status='active' and p.is_available and p.blood_group_verified and p.blood_group=new.blood_group and p.donor_visibility<>'hidden'
    and (p.donor_visibility='all_users' or (p.donor_visibility='hospitals_only' and new.hospital_id is not null and p.linked_hospital_id=new.hospital_id))
  loop
   insert into public.app_notifications(user_id,title,body,event_type,data)
   values(recipient,'Urgent matching blood request','A doctor or administrator marked a matching request urgent.','urgent_blood_request',jsonb_build_object('request_id',new.id,'request_number',new.request_number,'area',new.area));
  end loop;
 end if;
 if new.status is distinct from old.status then
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(new.requester_id,'Blood request update','Your blood request #'||new.request_number||' is now '||new.status||'.','blood_request_status',jsonb_build_object('request_id',new.id,'status',new.status));
  for recipient in select rr.donor_id from public.request_responses rr where rr.request_id=new.id and rr.status='accepted'
  loop
   insert into public.app_notifications(user_id,title,body,event_type,data)
   values(recipient,'Blood request status update','Blood request #'||new.request_number||' is now '||new.status||'.','blood_request_status',jsonb_build_object('request_id',new.id,'status',new.status));
  end loop;
  select email into em from auth.users where id=new.requester_id;
  if em is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
   values(em,'BloodLink Health blood request update','<p>Your blood request <strong>#'||new.request_number||'</strong> is now <strong>'||new.status||'</strong>.</p>','Your blood request #'||new.request_number||' is now '||new.status||'.','blood_request_status'); end if;
 end if;
 return new;
end $$;
drop trigger if exists blood_request_update_notice on public.blood_requests;
create trigger blood_request_update_notice after update of status,is_urgent on public.blood_requests for each row execute function public.notify_blood_request_updates();
revoke all on function public.notify_blood_request_updates() from public,anon,authenticated;

