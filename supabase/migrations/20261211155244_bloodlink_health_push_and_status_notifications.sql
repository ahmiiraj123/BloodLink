-- Recovered from the applied Supabase migration history.
-- Version: 20261211155244
-- Name: bloodlink_health_push_and_status_notifications


create table if not exists public.push_outbox (
 id bigint generated always as identity primary key,
 notification_id uuid not null references public.app_notifications(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 status text not null default 'queued' check(status in ('queued','sending','sent','failed','no_token')),
 attempts int not null default 0, last_error text, created_at timestamptz not null default now(), sent_at timestamptz,
 unique(notification_id)
);
alter table public.push_outbox enable row level security;
revoke all on public.push_outbox from public,anon,authenticated;
create or replace function public.enqueue_push_for_notification()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 insert into public.push_outbox(notification_id,user_id) values(new.id,new.user_id) on conflict(notification_id) do nothing;
 return new;
end $$;
drop trigger if exists app_notification_push_enqueue on public.app_notifications;
create trigger app_notification_push_enqueue after insert on public.app_notifications for each row execute function public.enqueue_push_for_notification();
revoke all on function public.enqueue_push_for_notification() from public,anon,authenticated;

create or replace function public.claim_push_outbox(p_limit int default 10)
returns setof public.push_outbox language plpgsql security definer set search_path=public,pg_temp as $$
begin
 return query with picked as (
  select id from public.push_outbox where status in ('queued','failed') and attempts<5 order by created_at for update skip locked limit greatest(1,least(p_limit,50))
 ), claimed as (
  update public.push_outbox p set status='sending',attempts=p.attempts+1,last_error=null where p.id in(select id from picked) returning p.*
 ) select * from claimed;
end $$;
revoke all on function public.claim_push_outbox(int) from public,anon,authenticated;
grant execute on function public.claim_push_outbox(int) to service_role;
create or replace function public.finish_push_outbox(p_id bigint,p_status text,p_error text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if p_status not in ('sent','failed','no_token') then raise exception 'Invalid push status'; end if;
 update public.push_outbox set status=p_status,last_error=left(p_error,1000),sent_at=case when p_status='sent' then now() else null end where id=p_id and status='sending';
end $$;
revoke all on function public.finish_push_outbox(bigint,text,text) from public,anon,authenticated;
grant execute on function public.finish_push_outbox(bigint,text,text) to service_role;

create or replace function public.enqueue_profile_status_notice()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text;
begin
 if new.activation_status is distinct from old.activation_status then
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(new.id,'Profile status updated','Your profile status is now '||new.activation_status||'.','profile_status',jsonb_build_object('status',new.activation_status));
  select email into em from auth.users where id=new.id;
  if em is not null then
   insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
   values(em,'BloodLink Health profile update','<p>Your profile status is now <strong>'||new.activation_status||'</strong>.</p>','Your profile status is now '||new.activation_status||'.','profile_status');
  end if;
 end if;
 return new;
end $$;
drop trigger if exists profile_status_notice on public.profiles;
create trigger profile_status_notice after update of activation_status on public.profiles for each row execute function public.enqueue_profile_status_notice();
revoke all on function public.enqueue_profile_status_notice() from public,anon,authenticated;

create or replace function public.enqueue_hospital_status_notice()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text;
begin
 if new.status is distinct from old.status then
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(new.created_by,'Hospital application update','Your hospital application status is now '||new.status||'.','hospital_status',jsonb_build_object('hospital_id',new.id,'status',new.status));
  select email into em from auth.users where id=new.created_by;
  if em is not null then
   insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
   values(em,'BloodLink Health hospital application update','<p>Your hospital application for <strong>'||new.name||'</strong> is now <strong>'||new.status||'</strong>.</p>','Your hospital application for '||new.name||' is now '||new.status||'.','hospital_status');
  end if;
 end if;
 return new;
end $$;
drop trigger if exists hospital_status_notice on public.hospitals;
create trigger hospital_status_notice after update of status on public.hospitals for each row execute function public.enqueue_hospital_status_notice();
revoke all on function public.enqueue_hospital_status_notice() from public,anon,authenticated;

create or replace function public.enqueue_doctor_status_notice()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare owner_id uuid; em text; hname text;
begin
 if new.status is distinct from old.status then
  select created_by,name into owner_id,hname from public.hospitals where id=new.hospital_id;
  if owner_id is not null then
   insert into public.app_notifications(user_id,title,body,event_type,data)
   values(owner_id,'Doctor application update','Doctor application for '||new.full_name||' is now '||new.status||'.','doctor_status',jsonb_build_object('doctor_id',new.id,'hospital_id',new.hospital_id));
   select email into em from auth.users where id=owner_id;
   if em is not null then
    insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
    values(em,'BloodLink Health doctor application update','<p>Doctor <strong>'||new.full_name||'</strong> at '||coalesce(hname,'your hospital')||' is now <strong>'||new.status||'</strong>.</p>','Doctor '||new.full_name||' at '||coalesce(hname,'your hospital')||' is now '||new.status||'.','doctor_status');
   end if;
  end if;
 end if;
 return new;
end $$;
drop trigger if exists doctor_status_notice on public.hospital_doctors;
create trigger doctor_status_notice after update of status on public.hospital_doctors for each row execute function public.enqueue_doctor_status_notice();
revoke all on function public.enqueue_doctor_status_notice() from public,anon,authenticated;

