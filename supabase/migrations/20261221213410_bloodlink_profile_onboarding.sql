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
