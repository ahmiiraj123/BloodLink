-- Recovered from applied Supabase migration history.
-- Version: 20261211160422
-- Name: bloodlink_daily_limits_count_completed_appointments


create or replace function public.book_appointment(p_slot_id uuid,p_reason text,p_patient_notes text default null)
returns public.appointments language plpgsql security definer set search_path=public,pg_temp as $$
declare s public.appointment_slots%rowtype; d public.hospital_doctors%rowtype; n int; day_count int; outrow public.appointments%rowtype; window_days int;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if length(trim(coalesce(p_reason,'')))<3 then raise exception 'Enter the reason for the appointment'; end if;
 select * into s from public.appointment_slots where id=p_slot_id for update;
 if not found or not s.is_open or s.starts_at<=now() then raise exception 'Slot is not available'; end if;
 select * into d from public.hospital_doctors where id=s.doctor_id for update;
 if not found or d.status<>'active' then raise exception 'Doctor is not active'; end if;
 select appointment_booking_days into window_days from public.hospitals where id=s.hospital_id and status='active';
 if not found then raise exception 'Hospital is not active'; end if;
 if s.starts_at>now()+make_interval(days=>window_days) then raise exception 'This date is outside the hospital booking window'; end if;
 select count(*) into n from public.appointments a where a.slot_id=p_slot_id and a.status in ('pending','approved');
 if n>=s.capacity then raise exception 'All appointments for this slot are booked'; end if;
 select count(*) into day_count from public.appointments a join public.appointment_slots sl on sl.id=a.slot_id
 where a.doctor_id=s.doctor_id and (sl.starts_at at time zone 'Europe/London')::date=(s.starts_at at time zone 'Europe/London')::date
 and a.status in ('pending','approved','completed','no_show');
 if day_count>=d.daily_appointment_limit then raise exception 'This doctor has reached the daily appointment limit'; end if;
 insert into public.appointments(slot_id,patient_id,hospital_id,doctor_id,reason,patient_notes)
 values(s.id,auth.uid(),s.hospital_id,s.doctor_id,trim(p_reason),nullif(trim(p_patient_notes),'')) returning * into outrow;
 insert into public.app_notifications(user_id,title,body,event_type,data)
 select h.created_by,'New appointment booking','A patient booked an appointment requiring review.','appointment_new',jsonb_build_object('appointment_id',outrow.id,'hospital_id',s.hospital_id) from public.hospitals h where h.id=s.hospital_id;
 return outrow;
end $$;
revoke all on function public.book_appointment(uuid,text,text) from public,anon;
grant execute on function public.book_appointment(uuid,text,text) to authenticated;

create or replace function public.get_available_appointment_slots()
returns table(id uuid,hospital_id uuid,doctor_id uuid,starts_at timestamptz,ends_at timestamptz,capacity integer,booked_count integer,available_count integer)
language sql stable security definer set search_path=public,pg_temp as $$
 select s.id,s.hospital_id,s.doctor_id,s.starts_at,s.ends_at,s.capacity,
        count(a.id)::integer as booked_count,
        greatest(0,least(s.capacity-count(a.id)::integer,d.daily_appointment_limit-coalesce(dayc.daily_booked,0)))::integer as available_count
 from public.appointment_slots s
 join public.hospitals h on h.id=s.hospital_id and h.status='active'
 join public.hospital_doctors d on d.id=s.doctor_id and d.status='active'
 left join public.appointments a on a.slot_id=s.id and a.status in ('pending','approved')
 left join lateral (
   select count(*)::integer as daily_booked
   from public.appointments a2 join public.appointment_slots s2 on s2.id=a2.slot_id
   where a2.doctor_id=s.doctor_id
     and (s2.starts_at at time zone 'Europe/London')::date=(s.starts_at at time zone 'Europe/London')::date
     and a2.status in ('pending','approved','completed','no_show')
 ) dayc on true
 where s.is_open and s.starts_at>now()
   and s.starts_at<=now()+make_interval(days=>h.appointment_booking_days)
 group by s.id,d.daily_appointment_limit,dayc.daily_booked
 having greatest(0,least(s.capacity-count(a.id)::integer,d.daily_appointment_limit-coalesce(dayc.daily_booked,0)))>0
 order by s.starts_at;
$$;
revoke all on function public.get_available_appointment_slots() from public,anon;
grant execute on function public.get_available_appointment_slots() to authenticated;

