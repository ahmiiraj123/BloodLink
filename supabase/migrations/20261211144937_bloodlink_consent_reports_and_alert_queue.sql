-- Recovered from the applied Supabase migration history.
-- Version: 20261211144937
-- Name: bloodlink_consent_reports_and_alert_queue


-- Revoke consent when a user changes a previously verified blood group.
create or replace function public.reset_blood_group_verification()
returns trigger language plpgsql set search_path = ''
as $$
begin
  if new.blood_group is distinct from old.blood_group then
    new.blood_group_verified := false;
    new.blood_group_verified_at := null;
    new.blood_group_verified_by := null;
  end if;
  return new;
end; $$;
drop trigger if exists reset_blood_group_verification_trigger on public.profiles;
create trigger reset_blood_group_verification_trigger before update of blood_group on public.profiles
for each row execute function public.reset_blood_group_verification();
revoke execute on function public.reset_blood_group_verification() from public, anon, authenticated;

-- In-app conversations require the donor to have explicitly enabled contact.
drop policy if exists "Users create conversations for requests" on public.conversations;
create policy "Consented participants create conversations for approved requests"
on public.conversations for insert to authenticated
with check (
  (donor_id=(select auth.uid()) or requester_id=(select auth.uid()))
  and donor_id<>requester_id
  and exists(select 1 from public.profiles p where p.id=donor_id and p.allow_in_app_contact=true and p.contact_opt_in=true)
  and exists(select 1 from public.blood_requests br where br.id=request_id and br.status='approved')
);

create table public.user_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reported_user_id uuid references auth.users(id) on delete set null,
  request_id uuid references public.blood_requests(id) on delete set null,
  category text not null check (category in ('fraud','harassment','false_blood_group','spam','safety_concern','other')),
  details text not null check (char_length(details) between 10 and 1500),
  status text not null default 'open' check (status in ('open','under_review','resolved','dismissed')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.user_reports enable row level security;
create policy "Reporters see their own reports and admins see all"
on public.user_reports for select to authenticated using(reporter_id=(select auth.uid()) or public.is_admin());
create policy "Users can report concerns"
on public.user_reports for insert to authenticated with check(reporter_id=(select auth.uid()) and status='open' and reviewed_by is null and reviewed_at is null);
grant select, insert on public.user_reports to authenticated;
revoke update, delete on public.user_reports from anon, authenticated;

create table public.user_blocks (
  blocker_id uuid not null references auth.users(id) on delete cascade,
  blocked_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(blocker_id,blocked_id),
  check(blocker_id<>blocked_id)
);
alter table public.user_blocks enable row level security;
create policy "Users manage their own blocks"
on public.user_blocks for select to authenticated using(blocker_id=(select auth.uid()));
create policy "Users block accounts"
on public.user_blocks for insert to authenticated with check(blocker_id=(select auth.uid()));
create policy "Users unblock accounts"
on public.user_blocks for delete to authenticated using(blocker_id=(select auth.uid()));
grant select, insert, delete on public.user_blocks to authenticated;

-- Queue alerts when a request has been approved by a hospital team. Delivery providers are
-- deliberately decoupled: a worker must send queued email/push/SMS and update delivery status.
create or replace function public.enqueue_request_notifications()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare d record;
begin
  if new.status='approved'::public.request_status
    and (tg_op='INSERT' or old.status is distinct from new.status) then
    for d in
      select p.id, u.email,
        coalesce(np.email_enabled,true) as email_enabled,
        coalesce(np.push_enabled,true) as push_enabled,
        coalesce(np.sms_enabled,false) as sms_enabled,
        coalesce(np.request_alerts,true) as request_alerts
      from public.profiles p
      join auth.users u on u.id=p.id
      left join public.notification_preferences np on np.user_id=p.id
      where p.id<>new.requester_id
        and p.activation_status='active'
        and p.blood_group_verified=true
        and p.is_available=true
        and p.contact_opt_in=true
        and p.donor_visibility<>'hidden'
        and not exists(select 1 from public.user_blocks ub where ub.blocker_id=p.id and ub.blocked_id=new.requester_id)
        and not exists(select 1 from public.user_blocks ub where ub.blocker_id=new.requester_id and ub.blocked_id=p.id)
    loop
      if d.request_alerts then
        insert into public.notification_outbox(user_id,event_type,channel,payload)
          values(d.id,'blood_request_approved','in_app',jsonb_build_object('request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        if d.email_enabled and d.email is not null then
          insert into public.notification_outbox(user_id,event_type,channel,payload)
            values(d.id,'blood_request_approved','email',jsonb_build_object('email',d.email,'request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        end if;
        if d.push_enabled then
          insert into public.notification_outbox(user_id,event_type,channel,payload)
            values(d.id,'blood_request_approved','push',jsonb_build_object('request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        end if;
        if d.sms_enabled then
          insert into public.notification_outbox(user_id,event_type,channel,payload)
            values(d.id,'blood_request_approved','sms',jsonb_build_object('request_number',new.request_number,'blood_group',new.blood_group,'area',new.area,'urgent',new.is_urgent));
        end if;
      end if;
    end loop;
  end if;
  return new;
end; $$;
drop trigger if exists blood_request_notification_trigger on public.blood_requests;
create trigger blood_request_notification_trigger after insert or update of status on public.blood_requests
for each row execute function public.enqueue_request_notifications();
revoke execute on function public.enqueue_request_notifications() from public, anon, authenticated;

