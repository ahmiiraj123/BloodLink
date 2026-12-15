create table private.doctor_account_bindings(
 doctor_id uuid primary key references public.hospital_doctors(id) on delete cascade,
 doctor_user_id uuid not null references auth.users(id) on delete cascade,
 bound_by uuid references auth.users(id) on delete set null,
 bound_at timestamptz not null default now()
);
alter table private.doctor_account_bindings enable row level security;
revoke all on private.doctor_account_bindings from public,anon,authenticated;
create index bloodlink_doctor_binding_user_idx on private.doctor_account_bindings(doctor_user_id);
create index if not exists bloodlink_appt_slot_status_idx on public.appointments(slot_id,status);
create index if not exists bloodlink_appt_doctor_slot_idx on public.appointments(doctor_id,slot_id);
alter table public.hospital_doctors
 add column accepting_appointments boolean not null default true,
 add column public_bio text not null default '' check(char_length(public_bio)<=400),
 add column self_schedule_set boolean not null default false;

create function private.bloodlink_session_current()
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from auth.sessions x join auth.users u on u.id=x.user_id
  where x.user_id=auth.uid() and x.id::text=(auth.jwt()->>'session_id')
   and (x.not_after is null or x.not_after>now()) and (u.banned_until is null or u.banned_until<=now()))
$$;

create function public.set_doctor_account_binding(p_doctor_id uuid,p_doctor_user_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not private.bloodlink_session_current() or private.platform_admin_role() is distinct from 'super_admin'
 then raise exception using errcode='42501',message='An MFA-authenticated Super Admin must verify this account link.'; end if;
 if p_doctor_user_id is null then
  delete from private.doctor_account_bindings where doctor_id=p_doctor_id;
 else
  if not exists(select 1 from public.hospital_doctors d join public.hospitals h on h.id=d.hospital_id where d.id=p_doctor_id and d.status='active' and h.status='active')
  then raise exception using errcode='22023',message='Doctor and hospital must both be active.'; end if;
  if not exists(select 1 from auth.users u where u.id=p_doctor_user_id and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now()))
  then raise exception using errcode='22023',message='Link only a confirmed active sign-in account.'; end if;
  insert into private.doctor_account_bindings(doctor_id,doctor_user_id,bound_by) values(p_doctor_id,p_doctor_user_id,auth.uid())
   on conflict(doctor_id) do update set doctor_user_id=excluded.doctor_user_id,bound_by=excluded.bound_by,bound_at=now();
 end if;
 perform private.platform_admin_audit_write('doctor_account_binding',p_doctor_id::text,jsonb_build_object('linked',p_doctor_user_id is not null));
 return true;
end $$;

create function public.list_my_doctor_profiles()
returns table(doctor_id uuid,doctor_name text,hospital_id uuid,hospital_name text)
language sql stable security definer set search_path='' as $$
 select d.id,d.full_name,d.hospital_id,h.name
 from private.doctor_account_bindings b join public.hospital_doctors d on d.id=b.doctor_id and d.status='active'
 join public.hospitals h on h.id=d.hospital_id and h.status='active'
 where b.doctor_user_id=auth.uid() and private.bloodlink_session_current()
$$;

create function public.list_my_doctor_appointments(p_doctor_id uuid,p_from date default null,p_limit integer default 50)
returns table(appointment_id uuid,booking_reference text,status text,doctor_id uuid,doctor_name text,hospital_id uuid,hospital_name text,starts_at timestamptz,ends_at timestamptz)
language sql stable security definer set search_path='' as $$
 select a.id,a.booking_reference,a.status,d.doctor_id,d.doctor_name,d.hospital_id,d.hospital_name,s.starts_at,s.ends_at
 from public.list_my_doctor_profiles() d
 join public.appointments a on a.doctor_id=d.doctor_id and a.hospital_id=d.hospital_id
 join public.appointment_slots s on s.id=a.slot_id and s.doctor_id=a.doctor_id and s.hospital_id=a.hospital_id
 where d.doctor_id=p_doctor_id and s.starts_at>=(coalesce(p_from,(now() at time zone 'Europe/London')::date)::timestamp at time zone 'Europe/London')
 order by s.starts_at,a.id limit greatest(1,least(coalesce(p_limit,50),100))
$$;

create function public.get_my_doctor_schedule(p_doctor_id uuid)
returns table(working_days integer[],working_hours jsonb,accepting_appointments boolean,public_bio text)
language sql stable security definer set search_path='' as $$
 select d.working_days::integer[],d.working_hours,d.accepting_appointments,d.public_bio
 from public.hospital_doctors d join public.list_my_doctor_profiles() m on m.doctor_id=d.id
 where d.id=p_doctor_id
$$;

create function public.update_my_doctor_schedule(p_doctor_id uuid,p_working_days integer[],p_start time,p_end time,p_accepting_appointments boolean,p_public_bio text)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.list_my_doctor_profiles() m where m.doctor_id=p_doctor_id)
 then raise exception using errcode='42501',message='Only the verified doctor for this profile can edit it.'; end if;
 if coalesce(cardinality(p_working_days),0) not between 1 and 7
  or exists(select 1 from unnest(p_working_days) x where x is null or x<0 or x>6)
  or (select count(distinct x) from unnest(p_working_days) x)<>cardinality(p_working_days)
  or p_start is null or p_end is null or p_end<=p_start or p_end>=time '24:00'
  or extract(second from p_start)<>0 or extract(second from p_end)<>0
  or p_accepting_appointments is null or char_length(coalesce(p_public_bio,''))>400
 then raise exception using errcode='22023',message='Enter valid days, same-day hours and a bio up to 400 characters.'; end if;
 perform 1 from private.doctor_account_bindings b where b.doctor_id=p_doctor_id and b.doctor_user_id=auth.uid() for share;
 if not found then raise exception using errcode='42501',message='Doctor access changed.'; end if;
 update public.hospital_doctors d
 set working_days=p_working_days::smallint[],working_hours=coalesce(d.working_hours,'{}'::jsonb)||jsonb_build_object('start',left(p_start::text,5),'end',left(p_end::text,5)),
  accepting_appointments=p_accepting_appointments,public_bio=trim(coalesce(p_public_bio,'')),self_schedule_set=true,updated_at=now()
 where d.id=p_doctor_id and d.status='active' and exists(select 1 from public.hospitals h where h.id=d.hospital_id and h.status='active');
 return found;
end $$;

create function private.bloodlink_slot_within_schedule(d public.hospital_doctors, p_start timestamptz,p_end timestamptz)
returns boolean language sql stable set search_path='' as $$
 select d.accepting_appointments and (not d.self_schedule_set or coalesce(
  extract(dow from p_start at time zone 'Europe/London')::smallint=any(d.working_days)
  and (p_start at time zone 'Europe/London')::date=(p_end at time zone 'Europe/London')::date
  and (p_start at time zone 'Europe/London')::time >= nullif(d.working_hours->>'start','')::time
  and (p_end at time zone 'Europe/London')::time <= nullif(d.working_hours->>'end','')::time,false))
$$;

create function private.guard_linked_hospital_appointment()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.patient_id is distinct from auth.uid() or not private.bloodlink_session_current()
 then raise exception using errcode='42501',message='Sign in to request your own appointment.'; end if;
 perform 1 from public.profiles p where p.id=new.patient_id and p.activation_status='active' and p.linked_hospital_id=new.hospital_id for share;
 if not found then raise exception using errcode='42501',message='Book only at your active linked hospital.'; end if;
 perform 1 from public.hospital_doctors d join public.appointment_slots s on s.id=new.slot_id and s.doctor_id=d.id and s.hospital_id=d.hospital_id
 where d.id=new.doctor_id and d.hospital_id=new.hospital_id and d.status='active'
  and private.bloodlink_slot_within_schedule(d,s.starts_at,s.ends_at) for share of d;
 if not found then raise exception using errcode='22023',message='This doctor is not accepting bookings at that time.'; end if;
 return new;
end $$;
create trigger bloodlink_guard_linked_hospital_appointment before insert on public.appointments for each row execute function private.guard_linked_hospital_appointment();

create function public.list_available_appointment_slots(p_hospital_id uuid,p_doctor_id uuid,p_start_after timestamptz default null,p_after_id uuid default null,p_limit integer default 50)
returns table(id uuid,hospital_id uuid,doctor_id uuid,starts_at timestamptz,ends_at timestamptz,capacity integer,booked_count integer,available_count integer)
language sql stable security definer set search_path='' as $$
 with wanted as materialized(
  select s.id,s.hospital_id,s.doctor_id,s.starts_at,s.ends_at,s.capacity,d.daily_appointment_limit
  from public.appointment_slots s
  join public.hospitals h on h.id=s.hospital_id and h.status='active'
  join public.hospital_doctors d on d.id=s.doctor_id and d.hospital_id=s.hospital_id and d.status='active'
  join public.profiles p on p.id=auth.uid() and p.linked_hospital_id=h.id and p.activation_status='active'
  where private.bloodlink_session_current() and s.hospital_id=p_hospital_id and s.doctor_id=p_doctor_id and s.is_open and s.starts_at>now()
   and s.starts_at<=now()+make_interval(days=>h.appointment_booking_days)
   and private.bloodlink_slot_within_schedule(d,s.starts_at,s.ends_at)
   and ((p_start_after is null and p_after_id is null) or (s.starts_at,s.id)>(p_start_after,p_after_id))
  order by s.starts_at,s.id limit greatest(1,least(coalesce(p_limit,50),100))
 )
 select s.id,s.hospital_id,s.doctor_id,s.starts_at,s.ends_at,s.capacity,sc.booked,
  greatest(0,least(s.capacity-sc.booked,s.daily_appointment_limit-dc.booked))
 from wanted s
 cross join lateral(select count(*)::integer booked from public.appointments a where a.slot_id=s.id and a.status in ('pending','approved')) sc
 cross join lateral(select count(*)::integer booked from public.appointment_slots ss join public.appointments a on a.slot_id=ss.id and a.doctor_id=ss.doctor_id
   where ss.doctor_id=s.doctor_id
    and ss.starts_at>=((s.starts_at at time zone 'Europe/London')::date::timestamp at time zone 'Europe/London')
    and ss.starts_at<(((s.starts_at at time zone 'Europe/London')::date+1)::timestamp at time zone 'Europe/London')
    and a.status in ('pending','approved','completed','no_show')) dc
 order by s.starts_at,s.id
$$;

revoke all on function private.bloodlink_session_current(),private.bloodlink_slot_within_schedule(public.hospital_doctors,timestamptz,timestamptz),private.guard_linked_hospital_appointment() from public,anon,authenticated;
revoke all on function public.set_doctor_account_binding(uuid,uuid),public.list_my_doctor_profiles(),public.list_my_doctor_appointments(uuid,date,integer),
 public.get_my_doctor_schedule(uuid),public.update_my_doctor_schedule(uuid,integer[],time,time,boolean,text),public.list_available_appointment_slots(uuid,uuid,timestamptz,uuid,integer)
 from public,anon,authenticated;
grant execute on function public.set_doctor_account_binding(uuid,uuid),public.list_my_doctor_profiles(),public.list_my_doctor_appointments(uuid,date,integer),
 public.get_my_doctor_schedule(uuid),public.update_my_doctor_schedule(uuid,integer[],time,time,boolean,text),public.list_available_appointment_slots(uuid,uuid,timestamptz,uuid,integer)
 to authenticated;
