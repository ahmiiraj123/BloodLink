-- Recovered from the applied Supabase migration history.
-- Version: 20261211155652
-- Name: bloodlink_hospital_link_confirmation_workflow


alter table public.profiles add column if not exists hospital_link_changed_at timestamptz;
create table if not exists public.hospital_link_requests (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 from_hospital_id uuid references public.hospitals(id),
 to_hospital_id uuid not null references public.hospitals(id),
 status text not null default 'pending' check(status in ('pending','approved','rejected','cancelled')),
 requested_at timestamptz not null default now(),
 reviewed_by uuid references auth.users(id),
 reviewed_at timestamptz,
 note text,
 created_at timestamptz not null default now(),
 unique(user_id,to_hospital_id,status)
);
alter table public.hospital_link_requests enable row level security;
drop policy if exists hospital_link_request_read on public.hospital_link_requests;
create policy hospital_link_request_read on public.hospital_link_requests for select to authenticated using(user_id=(select auth.uid()) or public.can_manage_hospital(to_hospital_id) or coalesce(public.is_admin(),false));
revoke all on public.hospital_link_requests from anon,authenticated;
grant select on public.hospital_link_requests to authenticated;

create or replace function public.request_hospital_link(p_hospital_id uuid)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare p public.profiles%rowtype; daysv int; rid uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into p from public.profiles where id=auth.uid();
 if not found then raise exception 'Create your profile first'; end if;
 if not exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.status='active') then raise exception 'Choose an active hospital'; end if;
 if p.linked_hospital_id=p_hospital_id then raise exception 'This is already your linked hospital'; end if;
 if p.blood_group_verified then
  select coalesce((value #>> '{}')::int,30) into daysv from public.health_platform_settings where key='verified_hospital_switch_days';
  daysv:=coalesce(daysv,30);
  if p.hospital_link_changed_at is not null and p.hospital_link_changed_at>now()-make_interval(days=>daysv) then raise exception 'Verified users can change hospitals once every configured period'; end if;
 end if;
 update public.hospital_link_requests set status='cancelled' where user_id=auth.uid() and status='pending';
 insert into public.hospital_link_requests(user_id,from_hospital_id,to_hospital_id,status)
 values(auth.uid(),p.linked_hospital_id,p_hospital_id,'pending') returning id into rid;
 insert into public.app_notifications(user_id,title,body,event_type,data)
 select h.created_by,'Hospital link request','A user requested to link their profile to your hospital.','hospital_link_request',jsonb_build_object('request_id',rid,'hospital_id',p_hospital_id) from public.hospitals h where h.id=p_hospital_id;
 return rid;
end $$;
revoke all on function public.request_hospital_link(uuid) from public,anon;
grant execute on function public.request_hospital_link(uuid) to authenticated;

create or replace function public.review_hospital_link_request(p_request_id uuid,p_approve boolean,p_note text default null)
returns boolean language plpgsql security definer set search_path=public,pg_temp as $$
declare r public.hospital_link_requests%rowtype; old_verified boolean; em text;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into r from public.hospital_link_requests where id=p_request_id for update;
 if not found or r.status<>'pending' then raise exception 'Link request is no longer pending'; end if;
 if not (public.can_manage_hospital(r.to_hospital_id) or coalesce(public.is_admin(),false)) then raise exception 'Only the requested hospital or admin can review this link'; end if;
 if p_approve then
  update public.profiles set linked_hospital_id=r.to_hospital_id,hospital_link_changed_at=now(),
    activation_status=case when blood_group_verified then activation_status else 'pending_verification'::public.profile_activation end,
    updated_at=now(),updated_by=auth.uid() where id=r.user_id;
  update public.hospital_link_requests set status='approved',reviewed_by=auth.uid(),reviewed_at=now(),note=left(coalesce(p_note,''),500) where id=p_request_id;
 else
  update public.hospital_link_requests set status='rejected',reviewed_by=auth.uid(),reviewed_at=now(),note=left(coalesce(p_note,''),500) where id=p_request_id;
 end if;
 insert into public.app_notifications(user_id,title,body,event_type,data)
 values(r.user_id,'Hospital link request update',case when p_approve then 'Your new hospital confirmed your link request.' else 'Your new hospital declined your link request.' end,'hospital_link_update',jsonb_build_object('request_id',r.id,'hospital_id',r.to_hospital_id));
 select email into em from auth.users where id=r.user_id;
 if em is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
 values(em,'BloodLink Health hospital link update','<p>Your hospital link request was <strong>'||case when p_approve then 'approved' else 'rejected' end||'</strong>.</p>','Your hospital link request was '||case when p_approve then 'approved' else 'rejected' end||'.','hospital_link_update'); end if;
 return true;
end $$;
revoke all on function public.review_hospital_link_request(uuid,boolean,text) from public,anon;
grant execute on function public.review_hospital_link_request(uuid,boolean,text) to authenticated;

