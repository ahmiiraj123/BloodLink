-- Recovered from the applied Supabase migration history.
-- Version: 20261211144910
-- Name: bloodlink_admin_and_review_workflows


create or replace function public.admin_set_user_role(p_user_id uuid, p_role public.app_role)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Only an administrator can change account roles.'; end if;
  if p_user_id=(select auth.uid()) and p_role<>'admin'::public.app_role
    and (select count(*) from public.user_roles where role='admin'::public.app_role)<=1 then
    raise exception 'You cannot remove the last administrator.';
  end if;
  insert into public.user_roles(user_id,role,updated_at) values(p_user_id,p_role,now())
  on conflict(user_id) do update set role=excluded.role,updated_at=now();
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values((select auth.uid()),'role_changed','user',p_user_id,jsonb_build_object('role',p_role));
end; $$;

create or replace function public.admin_set_profile_activation(p_user_id uuid, p_status public.profile_activation, p_note text default null)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Only an administrator can change activation status.'; end if;
  update public.profiles set activation_status=p_status,updated_at=now() where id=p_user_id;
  if not found then raise exception 'Profile not found.'; end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values((select auth.uid()),'profile_activation_changed','profile',p_user_id,jsonb_build_object('status',p_status,'note',left(p_note,500)));
end; $$;

create or replace function public.review_blood_request(p_request_number bigint, p_status public.request_status, p_note text default null)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_id uuid; v_hospital uuid; v_requester uuid; v_status public.request_status;
begin
  if p_status not in ('approved'::public.request_status,'fulfilled'::public.request_status,'closed'::public.request_status,'rejected'::public.request_status) then
    raise exception 'Invalid review status.';
  end if;
  select br.id,br.hospital_id,br.requester_id,br.status into v_id,v_hospital,v_requester,v_status
  from public.blood_requests br where br.request_number=p_request_number;
  if v_id is null then raise exception 'Request number not found.'; end if;
  if not public.is_admin() then
    if not exists(select 1 from public.hospital_memberships hm where hm.user_id=(select auth.uid()) and hm.status='active'
      and ((v_hospital is not null and hm.hospital_id=v_hospital) or exists(select 1 from public.profiles p where p.id=v_requester and p.linked_hospital_id=hm.hospital_id))) then
      raise exception 'Only the linked or assigned hospital team can review this request.';
    end if;
  end if;
  update public.blood_requests set status=p_status,updated_at=now(),
    fulfilled_at=case when p_status='fulfilled'::public.request_status then now() else fulfilled_at end
  where id=v_id;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values((select auth.uid()),'blood_request_reviewed','blood_request',v_id,jsonb_build_object('status',p_status,'note',left(p_note,500)));
end; $$;

create or replace function public.verify_donation(p_donation_id uuid, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = ''
as $$
declare v_donor uuid; v_hospital uuid; v_donated_at date; v_old public.donation_status;
begin
  select donor_id,hospital_id,donated_at,status into v_donor,v_hospital,v_donated_at,v_old
  from public.blood_donations where id=p_donation_id;
  if v_donor is null then raise exception 'Donation record not found.'; end if;
  if not public.is_admin() and (v_hospital is null or not public.is_active_doctor_for(v_hospital)) then
    raise exception 'Only an approved hospital doctor or administrator can verify this donation.';
  end if;
  if v_old='hospital_verified'::public.donation_status then raise exception 'This donation has already been verified.'; end if;
  update public.blood_donations set status=case when p_approve then 'hospital_verified'::public.donation_status else 'disputed'::public.donation_status end,
    verified_by=(select auth.uid()),verified_at=now() where id=p_donation_id;
  if p_approve then
    update public.profiles set donation_points=donation_points+100,
      last_donation_at=greatest(coalesce(last_donation_at::date,'0001-01-01'::date),v_donated_at)::timestamptz,
      updated_at=now() where id=v_donor;
    insert into public.points_ledger(user_id,points,reason,donation_id) values(v_donor,100,'Hospital-verified blood donation',p_donation_id);
  end if;
  insert into public.audit_logs(actor_id,action,target_type,target_id,details)
  values((select auth.uid()),case when p_approve then 'donation_verified' else 'donation_disputed' end,'donation',p_donation_id,jsonb_build_object('note',left(p_note,500)));
end; $$;

grant execute on function public.admin_set_user_role(uuid,public.app_role) to authenticated;
grant execute on function public.admin_set_profile_activation(uuid,public.profile_activation,text) to authenticated;
grant execute on function public.review_blood_request(bigint,public.request_status,text) to authenticated;
grant execute on function public.verify_donation(uuid,boolean,text) to authenticated;

