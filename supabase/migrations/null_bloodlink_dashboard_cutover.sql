-- Fix conversation timestamp trigger used when a message is delivered.
alter table public.conversations add column if not exists updated_at timestamptz not null default now();

-- Apply opt-out to incoming messages in both existing and newly opened chats.
-- This does not change participants' ability to read their past messages.
create or replace function public.guard_chat_message_blocking()
returns trigger language plpgsql security definer set search_path='' as $$
declare c public.conversations%rowtype; recipient uuid;
begin
 if auth.uid() is null or new.sender_id<>auth.uid() then
   raise exception 'Sign in as the message sender' using errcode='42501';
 end if;
 select * into c from public.conversations where id=new.conversation_id;
 if not found or (c.donor_id<>new.sender_id and c.requester_id<>new.sender_id) then
   raise exception 'You are not a participant in this conversation' using errcode='42501';
 end if;
 recipient:=case when c.donor_id=new.sender_id then c.requester_id else c.donor_id end;
 if not exists(select 1 from public.profiles p where p.id=recipient and p.activation_status='active' and p.allow_in_app_contact)
 or exists(select 1 from public.user_blocks b where (b.blocker_id=c.donor_id and b.blocked_id=c.requester_id)
       or (b.blocker_id=c.requester_id and b.blocked_id=c.donor_id)) then
   raise exception 'The recipient is not available for messages' using errcode='42501';
 end if;
 if length(trim(coalesce(new.body,'')))<1 or length(new.body)>3000 then
   raise exception 'Messages must contain 1 to 3000 characters' using errcode='22023';
 end if;
 return new;
end $$;
revoke all on function public.guard_chat_message_blocking() from public,anon,authenticated;
-- Internal appointment queue, separate from clinical visits and bookings.
create table private.bloodlink_donor_verification_visits (
 user_id uuid primary key references private.bloodlink_donor_applications(user_id) on delete cascade,
 hospital_id uuid not null references public.hospitals(id) on delete cascade,
 requested_at timestamptz not null default now(),
 scheduled_at timestamptz,
 attended_at timestamptz,
 scheduled_by uuid references auth.users(id),
 attended_by uuid references auth.users(id)
);
alter table private.bloodlink_donor_verification_visits enable row level security;
revoke all on private.bloodlink_donor_verification_visits from public,anon,authenticated;
create index bloodlink_donor_verification_queue_idx on private.bloodlink_donor_verification_visits(hospital_id, requested_at);

insert into private.bloodlink_donor_verification_visits(user_id,hospital_id,requested_at)
select user_id,hospital_id,submitted_at from private.bloodlink_donor_applications where status='pending_review';

create function private.bloodlink_queue_verification_visit()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.status='pending_review' then
  insert into private.bloodlink_donor_verification_visits as v(user_id,hospital_id) values(new.user_id,new.hospital_id)
  on conflict(user_id) do update
   set hospital_id=excluded.hospital_id,requested_at=now(),scheduled_at=null,attended_at=null,scheduled_by=null,attended_by=null
   where v.hospital_id is distinct from excluded.hospital_id;
 end if;
 return new;
end $$;
revoke all on function private.bloodlink_queue_verification_visit() from public,anon,authenticated;
create trigger bloodlink_queue_verification_visit after insert or update of hospital_id on private.bloodlink_donor_applications
for each row execute function private.bloodlink_queue_verification_visit();

create function private.bloodlink_require_attended_verification()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if ((new.identity_verified_at is not null and old.identity_verified_at is null) or
     (new.group_verified_at is not null and old.group_verified_at is null))
 and not exists(select 1 from private.bloodlink_donor_verification_visits v
 where v.user_id=new.user_id and v.hospital_id=new.hospital_id and v.attended_at is not null) then
  raise exception using errcode='22023',message='Record attendance at the verification visit before reviewing donor identity or blood group.';
 end if;
 return new;
end $$;
revoke all on function private.bloodlink_require_attended_verification() from public,anon,authenticated;
create trigger bloodlink_require_attended_verification before update of identity_verified_at,group_verified_at on private.bloodlink_donor_applications
for each row execute function private.bloodlink_require_attended_verification();

create function public.list_donor_verification_visits(p_hospital_id uuid default null)
returns table(user_id uuid,requested_at timestamptz,scheduled_at timestamptz,attended_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
 if not private.bloodlink_session_current() or (p_hospital_id is not null and not private.bloodlink_manage_role_queue(p_hospital_id)) then
  raise exception using errcode='42501',message='This verification queue is not available.';
 end if;
 return query select v.user_id,v.requested_at,v.scheduled_at,v.attended_at
 from private.bloodlink_donor_verification_visits v
 join private.bloodlink_donor_applications a using(user_id)
 join public.profiles p on p.id=v.user_id and p.linked_hospital_id=v.hospital_id
 join public.hospitals h on h.id=v.hospital_id and h.status='active'
 where a.status='pending_review' and
  ((p_hospital_id is null and v.user_id=auth.uid()) or v.hospital_id=p_hospital_id)
 order by v.requested_at desc limit 100;
end $$;

create function public.manage_donor_verification_visit(p_user_id uuid,p_scheduled_at timestamptz default null,p_mark_attended boolean default false)
returns boolean language plpgsql security definer set search_path='' as $$
declare v private.bloodlink_donor_verification_visits; target_hospital uuid;
begin
 if auth.uid()=p_user_id or not private.bloodlink_session_current() then
  raise exception using errcode='42501',message='An authorised hospital staff member must manage the visit.';
 end if;
 select p.linked_hospital_id into target_hospital
 from public.profiles p join public.hospitals h on h.id=p.linked_hospital_id and h.status='active'
 where p.id=p_user_id for update of p;
 if target_hospital is null or not private.bloodlink_manage_role_queue(target_hospital) then
  raise exception using errcode='42501',message='An authorised staff member at the linked hospital must manage the visit.';
 end if;
 perform 1 from private.bloodlink_donor_applications a
 where a.user_id=p_user_id and a.hospital_id=target_hospital and a.status='pending_review' for update;
 if not found then raise exception using errcode='22023',message='No pending donor application.'; end if;
 select * into v from private.bloodlink_donor_verification_visits q
 where q.user_id=p_user_id and q.hospital_id=target_hospital for update;
 if not found or v.attended_at is not null then
  raise exception using errcode='22023',message='No open visit to update.';
 end if;
 if p_mark_attended then
  if v.scheduled_at is null or v.scheduled_at>now() then
   raise exception using errcode='22023',message='The verification visit has not taken place yet.';
  end if;
  update private.bloodlink_donor_verification_visits set attended_at=now(),attended_by=auth.uid() where user_id=p_user_id;
 else
  if p_scheduled_at is null or p_scheduled_at<=now() or p_scheduled_at>now()+interval '180 days' then
   raise exception using errcode='22023',message='Choose a future verification time within 180 days.';
  end if;
  update private.bloodlink_donor_verification_visits set scheduled_at=p_scheduled_at,scheduled_by=auth.uid() where user_id=p_user_id;
  if v.scheduled_at is distinct from p_scheduled_at then
   insert into public.app_notifications(user_id,title,body,event_type,data)
   values(p_user_id,'Donor verification visit scheduled','Open Blood Donation to see the appointment time.','donor_verification_scheduled',
          jsonb_build_object('scheduled_at',p_scheduled_at));
  end if;
 end if;
 insert into public.audit_logs(actor_id,action,target_type,target_id)
 values(auth.uid(),case when p_mark_attended then 'donor_visit_attended' else 'donor_visit_scheduled' end,'profile',p_user_id);
 return true;
end $$;
revoke all on function public.list_donor_verification_visits(uuid),public.manage_donor_verification_visit(uuid,timestamptz,boolean) from public,anon;
grant execute on function public.list_donor_verification_visits(uuid),public.manage_donor_verification_visit(uuid,timestamptz,boolean) to authenticated;

-- Suspension invalidates current donor attestations; reactivation never restores them.
create function private.bloodlink_pause_hospital_donor_attestations()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.status='active' and new.status<>'active' then
  update public.profiles set blood_group_verified=false,blood_group_verified_by=null,blood_group_verified_at=null
    where linked_hospital_id=new.id and blood_group_verified;
  update private.bloodlink_donor_applications set status='pending_review',identity_verified_at=null,identity_verified_by=null,
    group_verified_at=null,group_verified_by=null,reviewed_at=null,reviewed_by=null
    where hospital_id=new.id and status in ('pending_review','approved');
  update private.bloodlink_donor_verification_visits set scheduled_at=null,attended_at=null,scheduled_by=null,attended_by=null
    where hospital_id=new.id;
 end if;
 return new;
end $$;
revoke all on function private.bloodlink_pause_hospital_donor_attestations() from public,anon,authenticated;
create trigger bloodlink_pause_hospital_donor_attestations after update of status on public.hospitals
for each row execute function private.bloodlink_pause_hospital_donor_attestations();
