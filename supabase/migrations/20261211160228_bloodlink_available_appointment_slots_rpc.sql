-- Recovered from applied Supabase migration history.
-- Version: 20261211160228
-- Name: bloodlink_available_appointment_slots_rpc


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
     and a2.status in ('pending','approved')
 ) dayc on true
 where s.is_open and s.starts_at>now()
   and s.starts_at<=now()+make_interval(days=>h.appointment_booking_days)
 group by s.id,d.daily_appointment_limit,dayc.daily_booked
 having greatest(0,least(s.capacity-count(a.id)::integer,d.daily_appointment_limit-coalesce(dayc.daily_booked,0)))>0
 order by s.starts_at;
$$;
revoke all on function public.get_available_appointment_slots() from public,anon;
grant execute on function public.get_available_appointment_slots() to authenticated;

