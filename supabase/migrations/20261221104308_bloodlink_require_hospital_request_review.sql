-- Keep patient-created blood requests private until an assigned hospital reviews them.
-- The review destination is private even when the treatment destination is public.
create table private.blood_request_review_hospitals (
  request_id uuid primary key references public.blood_requests(id) on delete cascade,
  hospital_id uuid not null references public.hospitals(id) on delete restrict
);
alter table private.blood_request_review_hospitals enable row level security;
revoke all on private.blood_request_review_hospitals from public, anon, authenticated;
create index blood_requests_hospital_review_idx
  on private.blood_request_review_hospitals (hospital_id, request_id);

insert into private.blood_request_review_hospitals(request_id, hospital_id)
select r.id, coalesce(r.hospital_id, p.linked_hospital_id)
from public.blood_requests r join public.profiles p on p.id = r.requester_id
where r.status = 'pending_review' and coalesce(r.hospital_id, p.linked_hospital_id) is not null;

create function private.guard_patient_blood_request()
returns trigger language plpgsql security definer set search_path = '' as $$
declare linked_hospital uuid;
begin
  if auth.uid() is not null and new.requester_id = auth.uid() then
    select p.linked_hospital_id into linked_hospital
    from public.profiles p
    join public.hospitals h on h.id = p.linked_hospital_id and h.status = 'active'
    where p.id = auth.uid() and p.activation_status = 'active'
    for share of p, h;
    if linked_hospital is null then
      raise exception using errcode = '42501', message = 'Activate your profile and link an active hospital before requesting review.';
    end if;
    perform 1 from public.hospitals h
    where h.id = coalesce(new.hospital_id, linked_hospital) and h.status = 'active'
    for share of h;
    if not found then
      raise exception using errcode = '22023', message = 'Choose an active hospital for review.';
    end if;
    new.status := 'pending_review';
  end if;
  return new;
end $$;
revoke all on function private.guard_patient_blood_request() from public, anon, authenticated;
create trigger bloodlink_guard_patient_blood_request
before insert on public.blood_requests
for each row execute function private.guard_patient_blood_request();

create function private.record_blood_request_review_hospital()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is not null and new.requester_id = auth.uid() then
    insert into private.blood_request_review_hospitals(request_id, hospital_id)
    select new.id, coalesce(new.hospital_id, p.linked_hospital_id)
    from public.profiles p where p.id = new.requester_id;
  end if;
  return new;
end $$;
revoke all on function private.record_blood_request_review_hospital() from public, anon, authenticated;
create trigger bloodlink_record_blood_request_review_hospital
after insert on public.blood_requests
for each row execute function private.record_blood_request_review_hospital();

create function private.can_review_blood_request(p_hospital_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and
    (coalesce(public.is_admin(), false)
      or (private.bloodlink_session_current() and coalesce(private.platform_admin_role() = 'super_admin', false))
      or (p_hospital_id is not null and
        (public.can_manage_hospital(p_hospital_id) or public.is_active_doctor_for(p_hospital_id))))
$$;
revoke all on function private.can_review_blood_request(uuid) from public, anon, authenticated;

create function private.can_see_blood_request_review(p_request_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select private.can_review_blood_request(coalesce(q.hospital_id, r.hospital_id))
    from public.blood_requests r
    left join private.blood_request_review_hospitals q on q.request_id = r.id
    where r.id = p_request_id), false)
$$;
revoke all on function private.can_see_blood_request_review(uuid) from public, anon, authenticated;
grant execute on function private.can_see_blood_request_review(uuid) to authenticated;

drop policy "Requests visible to requester participants hospital or admin" on public.blood_requests;
create policy "Request status visible to requester assigned hospital or admin"
on public.blood_requests for select to authenticated
using (requester_id = (select auth.uid()) or status = 'approved' or private.can_see_blood_request_review(id));

create function public.list_hospital_blood_reviews(p_hospital_id uuid)
returns table(request_number bigint, blood_group public.blood_group, area text, status public.request_status, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_hospital_id is null or not private.can_review_blood_request(p_hospital_id) then
    raise exception using errcode = '42501', message = 'Only the assigned hospital team or a platform administrator can read this queue.';
  end if;
  return query
    select r.request_number, r.blood_group, r.area, r.status, r.created_at
    from public.blood_requests r
    left join private.blood_request_review_hospitals q on q.request_id = r.id
    where coalesce(q.hospital_id, r.hospital_id) = p_hospital_id
      and r.status in ('pending_review', 'approved')
    order by r.created_at desc, r.request_number desc limit 100;
end $$;
revoke all on function public.list_hospital_blood_reviews(uuid) from public, anon, authenticated;
grant execute on function public.list_hospital_blood_reviews(uuid) to authenticated;

create or replace function public.review_blood_request(
  p_request_number bigint, p_status public.request_status, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.blood_requests%rowtype;
begin
  if p_status is null or p_status not in ('approved', 'fulfilled', 'closed', 'rejected') then
    raise exception using errcode = '22023', message = 'Invalid review status.';
  end if;
  select * into r from public.blood_requests br
    where br.request_number = p_request_number for update;
  if not found or not private.can_see_blood_request_review(r.id) then
    raise exception using errcode = '42501', message = 'Only the assigned hospital team or a platform administrator can review this request.';
  end if;
  if r.status = p_status then return; end if;
  if not ((r.status = 'pending_review' and p_status in ('approved', 'rejected', 'closed'))
    or (r.status = 'approved' and p_status in ('fulfilled', 'closed', 'rejected'))) then
    raise exception using errcode = '22023', message = 'This request cannot move to that status.';
  end if;

  update public.blood_requests
  set status = p_status, updated_at = now(), fulfilled_at = case when p_status = 'fulfilled' then now() else fulfilled_at end
  where id = r.id;

  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values(auth.uid(),'blood_request_reviewed','blood_request',r.id,
    jsonb_build_object('status',p_status,'note',left(p_note,500)));
end $$;

-- The current app and email queues should inform opted-in matching donors once,
-- after the actual pending-to-approved transition rather than on submission.
create or replace function public.notify_matching_blood_donors()
returns trigger language plpgsql security definer set search_path = '' as $$
declare donor record;
begin
  if new.status <> 'approved' or old.status = new.status then return new; end if;
  for donor in
    select p.id, u.email, coalesce(np.email_enabled, true) as email_enabled
    from public.profiles p
    join auth.users u on u.id = p.id
    left join public.notification_preferences np on np.user_id = p.id
    where p.id <> new.requester_id
      and p.activation_status = 'active' and p.is_available and p.blood_group_verified
      and p.contact_opt_in and coalesce(np.request_alerts, true)
      and p.blood_group = new.blood_group
      and (p.donor_visibility = 'all_users' or
        (p.donor_visibility = 'hospitals_only' and p.linked_hospital_id = new.hospital_id))
      and not exists(select 1 from public.user_blocks b
        where (b.blocker_id = p.id and b.blocked_id = new.requester_id)
          or (b.blocker_id = new.requester_id and b.blocked_id = p.id))
  loop
    insert into public.app_notifications(user_id,title,body,event_type,data)
    values (donor.id,'Matching blood request','A hospital-reviewed request matches your registered blood group. Open BloodLink to review it.',
      'matching_blood_request',jsonb_build_object('request_id',new.id,'request_number',new.request_number,'area',new.area,'hospital_id',new.hospital_id));
    if donor.email is not null and donor.email_enabled then
      insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
      values (donor.email,'BloodLink: matching blood request',
        '<p>A hospital-reviewed request matches your registered blood group. Sign in to BloodLink to review it.</p>',
        'A hospital-reviewed request matches your registered blood group. Sign in to BloodLink to review it.',
        'matching_blood_request');
    end if;
  end loop;
  return new;
end $$;
drop trigger blood_request_match_donors on public.blood_requests;
create trigger blood_request_match_donors
after update of status on public.blood_requests
for each row execute function public.notify_matching_blood_donors();

-- Retain the legacy notification queue for older app builds, scoped to the same matching rules.
create or replace function public.enqueue_request_notifications()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare d record;
begin
  if new.status='approved'::public.request_status
    and (
      (tg_op='INSERT')
      or (old.status is distinct from new.status)
      or (new.is_urgent=true and old.is_urgent is distinct from new.is_urgent)
    ) then
    for d in
      select p.id, u.email, p.contact_phone,
        coalesce(np.email_enabled,true) as email_enabled,
        coalesce(np.push_enabled,true) as push_enabled,
        coalesce(np.sms_enabled,false) as sms_enabled,
        coalesce(np.request_alerts,true) as request_alerts
      from public.profiles p
      join auth.users u on u.id=p.id
      left join public.notification_preferences np on np.user_id=p.id
      where p.id<>new.requester_id and p.activation_status='active'
        and p.blood_group_verified=true and p.is_available=true and p.contact_opt_in=true
        and p.blood_group = new.blood_group
        and (p.donor_visibility = 'all_users' or
          (p.donor_visibility = 'hospitals_only' and p.linked_hospital_id = new.hospital_id))
        and not exists(select 1 from public.user_blocks ub where ub.blocker_id=p.id and ub.blocked_id=new.requester_id)
        and not exists(select 1 from public.user_blocks ub where ub.blocker_id=new.requester_id and ub.blocked_id=p.id)
    loop
      if d.request_alerts then
        insert into public.notification_outbox(user_id,event_type,channel,payload)
          values(d.id,case when new.is_urgent then 'urgent_blood_request' else 'blood_request_approved' end,'in_app',
          jsonb_build_object('request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        if d.email_enabled and d.email is not null then
          insert into public.notification_outbox(user_id,event_type,channel,payload)
            values(d.id,case when new.is_urgent then 'urgent_blood_request' else 'blood_request_approved' end,'email',
            jsonb_build_object('email',d.email,'request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        end if;
        if d.push_enabled then
          insert into public.notification_outbox(user_id,event_type,channel,payload)
            values(d.id,case when new.is_urgent then 'urgent_blood_request' else 'blood_request_approved' end,'push',
            jsonb_build_object('request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        end if;
        if d.sms_enabled and d.contact_phone is not null then
          insert into public.notification_outbox(user_id,event_type,channel,payload)
            values(d.id,case when new.is_urgent then 'urgent_blood_request' else 'blood_request_approved' end,'sms',
            jsonb_build_object('phone',d.contact_phone,'request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        end if;
      end if;
    end loop;
  end if;
  return new;
end; $$;

-- A priority change on a pending record is internal; it must not reach donors.
create or replace function public.notify_blood_request_updates()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare em text; recipient uuid;
begin
 if old.status = 'approved' and new.status = 'approved' and new.is_urgent and old.is_urgent is distinct from new.is_urgent then
  for recipient in
   select p.id from public.profiles p left join public.notification_preferences np on np.user_id=p.id where p.id<>new.requester_id and p.activation_status='active' and p.is_available and p.blood_group_verified and p.blood_group=new.blood_group and p.contact_opt_in and coalesce(np.request_alerts,true)
    and not exists(select 1 from public.user_blocks b
      where (b.blocker_id=p.id and b.blocked_id=new.requester_id)
         or (b.blocker_id=new.requester_id and b.blocked_id=p.id))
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
