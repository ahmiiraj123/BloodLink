-- Recovered from the applied Supabase migration history.
-- Version: 20261211145153
-- Name: bloodlink_notification_and_blocking_fixes


-- Let an approved doctor verify users linked to any of their hospitals, not only the first membership.
create or replace function public.verify_donor_blood_group(p_user_id uuid, p_group public.blood_group)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_hospital uuid;
begin
  select p.linked_hospital_id into v_hospital from public.profiles p where p.id=p_user_id;
  if not public.is_admin() and (v_hospital is null or not public.is_active_doctor_for(v_hospital)) then
    raise exception 'Only an approved doctor at the linked hospital or an administrator can verify this blood group.';
  end if;
  update public.profiles set blood_group=p_group,blood_group_verified=true,
    blood_group_verified_by=(select auth.uid()),blood_group_verified_at=now(),updated_at=now()
  where id=p_user_id;
  if not found then raise exception 'Profile not found.'; end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values ((select auth.uid()),'blood_group_verified','profile',p_user_id,jsonb_build_object('hospital_id',v_hospital,'blood_group',p_group));
end; $$;
revoke execute on function public.verify_donor_blood_group(uuid,public.blood_group) from public, anon;
grant execute on function public.verify_donor_blood_group(uuid,public.blood_group) to authenticated;

-- Apply block relationships to donor-directory visibility, but retain owner/admin access.
drop policy if exists "Profiles visible to owner admin verified opted-in directory or linked hospital" on public.profiles;
create policy "Profiles visible to owner admin verified opted-in directory or linked hospital"
on public.profiles for select to authenticated using (
  id=(select auth.uid()) or public.is_admin()
  or (
    not exists(select 1 from public.user_blocks ub where
      (ub.blocker_id=(select auth.uid()) and ub.blocked_id=profiles.id)
      or (ub.blocker_id=profiles.id and ub.blocked_id=(select auth.uid())))
    and (
      (is_available=true and contact_opt_in=true and blood_group_verified=true and activation_status='active' and donor_visibility='all_users')
      or (is_available=true and contact_opt_in=true and blood_group_verified=true and activation_status='active'
          and donor_visibility='hospitals_only'
          and exists(select 1 from public.hospital_memberships hm where hm.user_id=(select auth.uid()) and hm.status='active' and hm.hospital_id=profiles.linked_hospital_id))
      or exists(select 1 from public.hospital_memberships hm where hm.user_id=(select auth.uid()) and hm.status='active' and hm.hospital_id=profiles.linked_hospital_id)
    )
  )
);

-- Enqueue alerts for newly approved requests and subsequent urgent escalations.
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
        and p.donor_visibility<>'hidden'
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
drop trigger if exists blood_request_notification_trigger on public.blood_requests;
create trigger blood_request_notification_trigger after insert or update of status,is_urgent on public.blood_requests
for each row execute function public.enqueue_request_notifications();
revoke execute on function public.enqueue_request_notifications() from public, anon, authenticated;

create table if not exists public.device_push_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  provider text not null default 'expo' check (provider in ('expo')),
  push_token text not null unique,
  device_label text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.device_push_tokens enable row level security;
create policy "Users manage their own push tokens"
on public.device_push_tokens for select to authenticated using(user_id=(select auth.uid()));
create policy "Users register their own push tokens"
on public.device_push_tokens for insert to authenticated with check(user_id=(select auth.uid()));
create policy "Users update their own push tokens"
on public.device_push_tokens for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy "Users remove their own push tokens"
on public.device_push_tokens for delete to authenticated using(user_id=(select auth.uid()));
grant select,insert,update,delete on public.device_push_tokens to authenticated;

