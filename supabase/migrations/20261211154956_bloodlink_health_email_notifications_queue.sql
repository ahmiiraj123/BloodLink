-- Recovered from the applied Supabase migration history.
-- Version: 20261211154956
-- Name: bloodlink_health_email_notifications_queue


create or replace function public.enqueue_appointment_emails()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare patient_email text; hospital_email text; hospital_name text; body_text text; subject_text text;
begin
 if tg_op='INSERT' then
   select email into patient_email from auth.users where id=new.patient_id;
   select h.email,h.name into hospital_email,hospital_name from public.hospitals h where h.id=new.hospital_id;
   if patient_email is not null then
    insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
    values(patient_email,'BloodLink Health appointment received','<p>Your appointment request <strong>'||new.booking_reference||'</strong> was received.</p><p>Status: Pending hospital approval.</p>','Your appointment request '||new.booking_reference||' was received. Status: Pending hospital approval.','appointment_created');
   end if;
   if hospital_email is not null then
    insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
    values(hospital_email,'New appointment request','<p>A new appointment request <strong>'||new.booking_reference||'</strong> needs review at '||coalesce(hospital_name,'your hospital')||'.</p>','A new appointment request '||new.booking_reference||' needs review at '||coalesce(hospital_name,'your hospital')||'.','appointment_created_hospital');
   end if;
   return new;
 end if;
 if new.status is distinct from old.status then
   select email into patient_email from auth.users where id=new.patient_id;
   if patient_email is not null then
    insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
    values(patient_email,'BloodLink Health appointment update','<p>Your appointment <strong>'||new.booking_reference||'</strong> status changed to <strong>'||new.status||'</strong>.</p>'||case when new.decision_note is null then '' else '<p>Note: '||left(new.decision_note,1000)||'</p>' end,
    'Your appointment '||new.booking_reference||' status changed to '||new.status||'. '||coalesce(new.decision_note,''),'appointment_status_'||new.status);
   end if;
 end if;
 return new;
end $$;
drop trigger if exists appointments_email_outbox on public.appointments;
create trigger appointments_email_outbox after insert or update of status on public.appointments for each row execute function public.enqueue_appointment_emails();
revoke all on function public.enqueue_appointment_emails() from public,anon,authenticated;

create or replace function public.claim_email_outbox(p_limit int default 10)
returns setof public.email_outbox language plpgsql security definer set search_path=public,pg_temp as $$
begin
 return query
 with picked as (
  select id from public.email_outbox where status in ('queued','failed') and attempts<5
  order by created_at for update skip locked limit greatest(1,least(p_limit,50))
 ), claimed as (
  update public.email_outbox e set status='sending',attempts=e.attempts+1,last_error=null
  where e.id in (select id from picked) returning e.*
 )
 select * from claimed;
end $$;
revoke all on function public.claim_email_outbox(int) from public,anon,authenticated;
grant execute on function public.claim_email_outbox(int) to service_role;

create or replace function public.finish_email_outbox(p_id bigint,p_success boolean,p_message_id text default null,p_error text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 update public.email_outbox set status=case when p_success then 'sent' else 'failed' end,
 provider_message_id=p_message_id,last_error=left(p_error,1000),sent_at=case when p_success then now() else null end
 where id=p_id and status='sending';
end $$;
revoke all on function public.finish_email_outbox(bigint,boolean,text,text) from public,anon,authenticated;
grant execute on function public.finish_email_outbox(bigint,boolean,text,text) to service_role;

