-- Recovered from applied Supabase migration history.
-- Version: 20261211160109
-- Name: bloodlink_appointment_daily_limits_and_hospital_booking_windows


alter table public.hospital_doctors add column if not exists daily_appointment_limit integer not null default 5 check(daily_appointment_limit between 1 and 100);
alter table public.hospitals add column if not exists appointment_booking_days integer not null default 30 check(appointment_booking_days between 1 and 365);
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
 select count(*) into day_count from public.appointments a
 where a.doctor_id=s.doctor_id and (a.slot_id is not null)
 and (select sl.starts_at from public.appointment_slots sl where sl.id=a.slot_id at time zone 'Europe/London')::date=(s.starts_at at time zone 'Europe/London')::date
 and a.status in ('pending','approved');
 if day_count>=d.daily_appointment_limit then raise exception 'This doctor has reached the daily appointment limit'; end if;
 insert into public.appointments(slot_id,patient_id,hospital_id,doctor_id,reason,patient_notes)
 values(s.id,auth.uid(),s.hospital_id,s.doctor_id,trim(p_reason),nullif(trim(p_patient_notes),'')) returning * into outrow;
 insert into public.app_notifications(user_id,title,body,event_type,data)
 select h.created_by,'New appointment booking','A patient booked an appointment requiring review.','appointment_new',jsonb_build_object('appointment_id',outrow.id,'hospital_id',s.hospital_id) from public.hospitals h where h.id=s.hospital_id;
 return outrow;
end $$;
revoke all on function public.book_appointment(uuid,text,text) from public,anon;
grant execute on function public.book_appointment(uuid,text,text) to authenticated;

