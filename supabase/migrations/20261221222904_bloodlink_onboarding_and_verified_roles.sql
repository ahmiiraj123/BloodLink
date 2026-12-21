-- Private, unique directory identifiers. Never included in general profile reads.
create table private.bloodlink_onboarding (
 user_id uuid primary key references auth.users(id) on delete cascade,
 username text not null unique check(username ~ '^[a-z][a-z0-9_]{2,23}$'),
 completed_at timestamptz not null default now()
);
alter table private.bloodlink_onboarding enable row level security;
revoke all on private.bloodlink_onboarding from public,anon,authenticated;

create function public.my_bloodlink_onboarding()
returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(
  (select jsonb_build_object('complete',true,'username',o.username)
     from private.bloodlink_onboarding o where o.user_id=auth.uid()),
  jsonb_build_object('complete',false))
$$;
revoke all on function public.my_bloodlink_onboarding() from public,anon;
grant execute on function public.my_bloodlink_onboarding() to authenticated;

create function public.complete_my_bloodlink_onboarding(p_full_name text,p_area text,p_username text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare current_id uuid:=auth.uid(); n text:=btrim(coalesce(p_full_name,'')); a text:=btrim(coalesce(p_area,'')); u text:=lower(btrim(coalesce(p_username,'')));
begin
 if current_id is null or not exists(select 1 from auth.users x where x.id=current_id and x.email_confirmed_at is not null and (x.banned_until is null or x.banned_until<=now())) then
  raise exception 'Confirm your email and sign in first.' using errcode='42501';
 end if;
 if char_length(n) not between 2 and 80 or char_length(a) not between 2 and 120 or u !~ '^[a-z][a-z0-9_]{2,23}$' then
  raise exception 'Enter a valid name, area and username.' using errcode='22023';
 end if;
 insert into private.bloodlink_onboarding(user_id,username) values(current_id,u)
 on conflict(user_id) do update set username=private.bloodlink_onboarding.username
 returning username into u;
 if u<>lower(btrim(p_username)) then
  raise exception 'Your username is already set.' using errcode='23514';
 end if;
 update public.profiles set display_name=n,area=a,updated_at=now() where id=current_id and activation_status::text<>'suspended';
 if not found then raise exception 'This account profile is unavailable.' using errcode='42501'; end if;
 return jsonb_build_object('complete',true,'username',u);
exception when unique_violation then
 raise exception 'This username is unavailable. Try a different one.' using errcode='23505';
end
$$;
revoke all on function public.complete_my_bloodlink_onboarding(text,text,text) from public,anon;
grant execute on function public.complete_my_bloodlink_onboarding(text,text,text) to authenticated;

-- Exact handle only. The hospital path never opens an unlinked record.
create function public.lookup_bloodlink_username(p_username text,p_hospital_id uuid default null)
returns table(user_id uuid,username text,display_name text,area text)
language plpgsql stable security definer set search_path='' as $$
declare q text:=lower(btrim(coalesce(p_username,'')));
begin
 if auth.uid() is null or not (coalesce(private.platform_admin_allowed('users.manage'),false)
   or (p_hospital_id is not null and public.can_manage_hospital(p_hospital_id) and exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.status='active'))) then
   raise exception 'This lookup is available to authorised staff only.' using errcode='42501';
 end if;
 if q !~ '^[a-z][a-z0-9_]{2,23}$' then return; end if;
 return query select p.id,o.username,p.display_name,p.area
 from private.bloodlink_onboarding o join public.profiles p on p.id=o.user_id
 where o.username=q and (p_hospital_id is null or p.linked_hospital_id=p_hospital_id);
end
$$;
revoke all on function public.lookup_bloodlink_username(text,uuid) from public,anon;
grant execute on function public.lookup_bloodlink_username(text,uuid) to authenticated;

alter table public.hospitals
 add column facility_altitude_m double precision check(facility_altitude_m between -1500 and 10000),
 add column facility_accuracy_m double precision check(facility_accuracy_m > 0 and facility_accuracy_m <= 100000);

-- Existing active facilities cannot replace an approved pin without staff review.
create function private.guard_bloodlink_facility_pin()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is not null and not coalesce(private.platform_admin_allowed('hospitals.review'),false)
 and not coalesce(public.is_admin(),false) and
 row(new.latitude,new.longitude,new.facility_altitude_m,new.facility_accuracy_m,new.location_status)
 is distinct from row(old.latitude,old.longitude,old.facility_altitude_m,old.facility_accuracy_m,old.location_status) then
   raise exception 'Hospital location changes require administrator review.' using errcode='42501';
 end if;
 return new;
end
$$;
revoke all on function private.guard_bloodlink_facility_pin() from public,anon,authenticated;
create trigger bloodlink_hold_approved_facility_pin before update on public.hospitals
for each row execute function private.guard_bloodlink_facility_pin();

create function public.platform_admin_list_hospital_pins()
returns table(id uuid,latitude double precision,longitude double precision,accuracy_m double precision,altitude_m double precision,location_status text)
language plpgsql stable security definer set search_path='' as $$
begin
 if not private.platform_admin_allowed('hospitals.review') then raise exception 'Hospital review permission required.' using errcode='42501'; end if;
 return query select h.id,h.latitude,h.longitude,h.facility_accuracy_m,h.facility_altitude_m,h.location_status
 from public.hospitals h where h.status in ('pending_review','active') and h.latitude is not null and h.longitude is not null;
end
$$;
revoke all on function public.platform_admin_list_hospital_pins() from public,anon;
grant execute on function public.platform_admin_list_hospital_pins() to authenticated;

-- Hospital invitations are separate from patient linkage and from staff privileges.
drop policy if exists "Doctor requests membership" on public.hospital_memberships;
revoke insert on public.hospital_memberships from authenticated;

create table private.bloodlink_doctor_invites (
 id uuid primary key default gen_random_uuid(),
 hospital_id uuid not null references public.hospitals(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 invited_by uuid not null references auth.users(id) on delete cascade,
 expires_at timestamptz not null,
 accepted_at timestamptz,
 doctor_id uuid references public.hospital_doctors(id) on delete set null,
 unique(hospital_id,user_id)
);
alter table private.bloodlink_doctor_invites enable row level security;
revoke all on private.bloodlink_doctor_invites from public,anon,authenticated;
create index bloodlink_doctor_invites_user_idx on private.bloodlink_doctor_invites(user_id);

create function private.bloodlink_manage_role_queue(p_hospital_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
  select private.bloodlink_session_current() and (
    coalesce(private.platform_admin_role()='super_admin',false)
    or exists(select 1 from public.hospitals h
      where h.id=p_hospital_id and h.status='active' and
        (h.created_by=auth.uid() or exists(
          select 1 from public.hospital_memberships m where m.hospital_id=h.id
            and m.user_id=auth.uid() and m.membership_role='hospital_admin' and m.status='active'))))

$$;
revoke all on function private.bloodlink_manage_role_queue(uuid) from public,anon,authenticated;

create function private.bloodlink_clinical_donor_review(p_hospital_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select private.bloodlink_session_current() and (
   coalesce(private.platform_admin_role()='super_admin',false) or exists(
     select 1 from private.doctor_account_bindings b
     join public.hospital_doctors d on d.id=b.doctor_id and d.status='active'
     join public.hospitals h on h.id=d.hospital_id and h.status='active'
     where h.id=p_hospital_id and b.doctor_user_id=auth.uid()))
$$;
revoke all on function private.bloodlink_clinical_donor_review(uuid) from public,anon,authenticated;


create function public.invite_doctor_by_username(p_hospital_id uuid,p_username text)
returns boolean language plpgsql security definer set search_path='' as $$
declare v_target uuid; v_username text:=lower(btrim(coalesce(p_username,''))); v_count integer;
begin
 if not private.bloodlink_manage_role_queue(p_hospital_id)
      or not exists(select 1 from public.hospitals where id=p_hospital_id and status='active')
 then raise exception using errcode='42501',message='Only an authorised hospital manager can invite a doctor.'; end if;
 if v_username !~ '^[a-z][a-z0-9_]{2,23}$' then
   raise exception using errcode='22023',message='Enter the exact BloodLink username.';
 end if;
 -- Serialize per acting account and budget attempts without disclosing a lookup match.
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,280713));
 select count(*) into v_count from public.audit_logs a
 where a.actor_id=auth.uid() and a.action='doctor_invite_attempt' and a.created_at>now()-interval '1 hour';
 if v_count>=30 then raise exception using errcode='54000',message='Too many invitation attempts. Try later.'; end if;
 insert into public.audit_logs(actor_id,action,target_type,target_id)
 values(auth.uid(),'doctor_invite_attempt','hospital',p_hospital_id);
 select o.user_id into v_target from private.bloodlink_onboarding o join auth.users u on u.id=o.user_id
 where o.username=v_username and u.id<>auth.uid() and u.email_confirmed_at is not null
 and (u.banned_until is null or u.banned_until<=now());
 if v_target is not null then
   insert into private.bloodlink_doctor_invites(hospital_id,user_id,invited_by,expires_at)
   values(p_hospital_id,v_target,auth.uid(),now()+interval '14 days')
   on conflict(hospital_id,user_id) do update
   set invited_by=excluded.invited_by,expires_at=excluded.expires_at
   where bloodlink_doctor_invites.accepted_at is null and bloodlink_doctor_invites.expires_at<=now();
 end if;
 return true;
end $$;

create function public.list_my_doctor_invites()
returns table(invite_id uuid,hospital_id uuid,hospital_name text,expires_at timestamptz)
language sql stable security definer set search_path='' as $$
 select i.id,i.hospital_id,h.name,i.expires_at from private.bloodlink_doctor_invites i
 join public.hospitals h on h.id=i.hospital_id and h.status='active'
 where private.bloodlink_session_current() and i.user_id=auth.uid()
 and i.accepted_at is null and i.expires_at>now()
 order by i.expires_at limit 30
$$;

create function public.accept_doctor_invite(p_invite_id uuid,p_full_name text,p_registration_number text,p_specialty text)
returns uuid language plpgsql security definer set search_path='' as $$
declare invitation private.bloodlink_doctor_invites; v_doctor uuid;
begin
 if not private.bloodlink_session_current() then raise exception using errcode='42501',message='Sign in again.'; end if;
 select i.* into invitation from private.bloodlink_doctor_invites i join public.hospitals h
 on h.id=i.hospital_id and h.status='active' where i.id=p_invite_id and i.user_id=auth.uid()
 and i.expires_at>now() for update of i;
 if not found then raise exception using errcode='42501',message='This invitation is not available.'; end if;
 if invitation.accepted_at is not null then return invitation.doctor_id; end if;
 if coalesce(length(btrim(p_full_name)),0) not between 2 and 120
     or coalesce(length(btrim(p_registration_number)),0) not between 2 and 60
     or coalesce(length(btrim(p_specialty)),0) not between 2 and 100
 then raise exception using errcode='22023',message='Enter a name, professional registration number and specialty.'; end if;
 insert into public.hospital_doctors(hospital_id,full_name,specialty,professional_registration_number,status,created_by)
 values(invitation.hospital_id,btrim(p_full_name),btrim(p_specialty),btrim(p_registration_number),'pending_review',auth.uid())
 returning id into v_doctor;
 -- The existing doctor workspace checks an active doctor and active hospital on every read.
 insert into private.doctor_account_bindings(doctor_id,doctor_user_id,bound_by)
 values(v_doctor,auth.uid(),invitation.invited_by);
 update private.bloodlink_doctor_invites set accepted_at=now(),doctor_id=v_doctor where id=p_invite_id;
 insert into public.audit_logs(actor_id,action,target_type,target_id)
 values(auth.uid(),'doctor_invite_accepted','hospital_doctor',v_doctor);
 return v_doctor;
end $$;

create table private.bloodlink_donor_applications (
 user_id uuid primary key references auth.users(id) on delete cascade,
 hospital_id uuid not null references public.hospitals(id) on delete cascade,
 submitted_at timestamptz not null default now(),
 identity_verified_at timestamptz,
 identity_verified_by uuid references auth.users(id) on delete set null,
 group_verified_at timestamptz,
 group_verified_by uuid references auth.users(id) on delete set null,
 status text not null default 'pending_review' check(status in ('pending_review','approved','rejected')),
 reviewed_at timestamptz,
 reviewed_by uuid references auth.users(id) on delete set null
);
alter table private.bloodlink_donor_applications enable row level security;
revoke all on private.bloodlink_donor_applications from public,anon,authenticated;
create index bloodlink_donor_app_hospital_idx on private.bloodlink_donor_applications(hospital_id,status,submitted_at);

create function public.apply_to_be_donor()
returns boolean language plpgsql security definer set search_path='' as $$
declare v_hospital uuid;
begin
 if not private.bloodlink_session_current() then raise exception using errcode='42501',message='Sign in again.'; end if;
 select p.linked_hospital_id into v_hospital from public.profiles p join public.hospitals h
 on h.id=p.linked_hospital_id and h.status='active' where p.id=auth.uid() for share of p,h;
 if v_hospital is null then raise exception using errcode='22023',message='Link an approved hospital first.'; end if;
 insert into private.bloodlink_donor_applications as d(user_id,hospital_id)
 values(auth.uid(),v_hospital)
 on conflict(user_id) do update set hospital_id=excluded.hospital_id,submitted_at=now(),status='pending_review',
 identity_verified_at=null,identity_verified_by=null,group_verified_at=null,group_verified_by=null,reviewed_at=null,reviewed_by=null
 where d.hospital_id<>excluded.hospital_id;
 return true;
end $$;

create function public.my_donor_application()
returns table(hospital_id uuid,hospital_name text,status text,submitted_at timestamptz,identity_verified boolean,blood_group_verified boolean)
language sql stable security definer set search_path='' as $$
 select a.hospital_id,h.name,a.status,a.submitted_at,a.identity_verified_at is not null,a.group_verified_at is not null
 from private.bloodlink_donor_applications a join public.hospitals h on h.id=a.hospital_id
 join public.profiles p on p.id=a.user_id and p.linked_hospital_id=a.hospital_id
 where private.bloodlink_session_current() and a.user_id=auth.uid()
$$;

create function public.list_donor_applications(p_hospital_id uuid)
returns table(user_id uuid,username text,display_name text,status text,submitted_at timestamptz,identity_verified boolean)
language plpgsql stable security definer set search_path='' as $$
begin
 if not (private.bloodlink_manage_role_queue(p_hospital_id) or private.bloodlink_clinical_donor_review(p_hospital_id)) then
   raise exception using errcode='42501',message='Only authorised hospital or platform staff can see donor applications.';
 end if;
 return query select a.user_id,o.username,p.display_name,a.status,a.submitted_at,a.identity_verified_at is not null
 from private.bloodlink_donor_applications a join public.profiles p on p.id=a.user_id and p.linked_hospital_id=a.hospital_id
 join public.hospitals h on h.id=a.hospital_id and h.status='active'
 left join private.bloodlink_onboarding o on o.user_id=a.user_id
 where a.hospital_id=p_hospital_id or (p_hospital_id is null and private.platform_admin_role()='super_admin')
 order by (a.status<>'pending_review'),a.submitted_at desc limit 100;
end $$;

create function public.review_donor_application(p_user_id uuid,p_identity_verified boolean,p_blood_group public.blood_group,p_reject boolean default false)
returns boolean language plpgsql security definer set search_path='' as $$
declare candidate private.bloodlink_donor_applications; v_hospital uuid; v_manage boolean; v_clinical boolean;
begin
 if not private.bloodlink_session_current() or p_user_id is null or p_user_id=auth.uid() then
   raise exception using errcode='42501',message='Only authorised staff can review another account.';
 end if;
 -- Always lock profile before application, matching the order used by the applicant.
 select p.linked_hospital_id into v_hospital from public.profiles p join public.hospitals h
 on h.id=p.linked_hospital_id and h.status='active' where p.id=p_user_id for update of p;
 v_manage:=private.bloodlink_manage_role_queue(v_hospital);
 v_clinical:=private.bloodlink_clinical_donor_review(v_hospital);
 if v_hospital is null or not (v_manage or v_clinical) or (p_reject is true and not v_manage)
    or (p_blood_group is not null and not v_clinical) then
   raise exception using errcode='42501',message='This action requires authorised staff at the linked hospital.';
 end if;
 select * into candidate from private.bloodlink_donor_applications a
 where a.user_id=p_user_id and a.hospital_id=v_hospital for update;
 if not found or candidate.status<>'pending_review' then
   raise exception using errcode='22023',message='There is no pending donor application.';
 end if;
 if p_reject is true then
   update private.bloodlink_donor_applications set status='rejected',reviewed_at=now(),reviewed_by=auth.uid() where user_id=p_user_id;
 elsif p_blood_group is not null then
   if candidate.identity_verified_at is null then
     raise exception using errcode='22023',message='Record the donor identity check before verifying the blood group.';
   end if;
   update private.bloodlink_donor_applications
   set status='approved',identity_verified_at=coalesce(identity_verified_at,now()),identity_verified_by=coalesce(identity_verified_by,auth.uid()),
     group_verified_at=now(),group_verified_by=auth.uid(),reviewed_at=now(),reviewed_by=auth.uid()
   where user_id=p_user_id;
   -- Changing the group invokes the existing automatic verification reset trigger.
   -- Persist verification in a second statement under the same profile row lock.
   update public.profiles set blood_group=p_blood_group where id=p_user_id and blood_group is distinct from p_blood_group;
   update public.profiles set blood_group_verified=true,
     blood_group_verified_by=auth.uid(),blood_group_verified_at=now(),updated_at=now() where id=p_user_id;
 elsif p_identity_verified is true then
   update private.bloodlink_donor_applications set identity_verified_at=coalesce(identity_verified_at,now()),
     identity_verified_by=coalesce(identity_verified_by,auth.uid()) where user_id=p_user_id;
 else
   raise exception using errcode='22023',message='Choose a review action.';
 end if;
 insert into public.audit_logs(actor_id,action,target_type,target_id)
 values(auth.uid(),case when p_reject is true then 'donor_application_rejected'
   when p_blood_group is not null then 'donor_application_verified' else 'donor_identity_checked' end,'profile',p_user_id);
 return true;
end $$;

-- Donor review belongs to the hospital that performed it.
create function private.bloodlink_reset_donor_review_on_hospital_change()
returns trigger language plpgsql set search_path='' as $$
begin
 if old.linked_hospital_id is distinct from new.linked_hospital_id then
   new.blood_group_verified=false;
   new.blood_group_verified_by=null;
   new.blood_group_verified_at=null;
 end if;
 return new;
end $$;
revoke all on function private.bloodlink_reset_donor_review_on_hospital_change() from public,anon,authenticated;
create trigger bloodlink_reset_donor_review_on_hospital_change
 before update of linked_hospital_id on public.profiles for each row
 execute function private.bloodlink_reset_donor_review_on_hospital_change();

-- The legacy endpoint may no longer activate a donor from just a group value.
create or replace function public.verify_donor_blood_group(p_user_id uuid,p_group public.blood_group)
returns void language plpgsql security definer set search_path='' as $$
begin
 perform public.review_donor_application(p_user_id,false,p_group,false);
end $$;

revoke all on function public.invite_doctor_by_username(uuid,text),public.list_my_doctor_invites(),
 public.accept_doctor_invite(uuid,text,text,text),
 public.apply_to_be_donor(),public.my_donor_application(),public.list_donor_applications(uuid),
 public.review_donor_application(uuid,boolean,public.blood_group,boolean) from public,anon,authenticated;
grant execute on function public.invite_doctor_by_username(uuid,text),public.list_my_doctor_invites(),
 public.accept_doctor_invite(uuid,text,text,text),
 public.apply_to_be_donor(),public.my_donor_application(),public.list_donor_applications(uuid),
 public.review_donor_application(uuid,boolean,public.blood_group,boolean) to authenticated;
