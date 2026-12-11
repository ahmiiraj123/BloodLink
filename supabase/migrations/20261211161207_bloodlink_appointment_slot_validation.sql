-- Recovered from applied Supabase migration history.
-- Version: 20261211161207
-- Name: bloodlink_appointment_slot_validation


create or replace function public.guard_appointment_slot_write()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare d public.hospital_doctors%rowtype; h public.hospitals%rowtype; conflict_exists boolean;
begin
 if coalesce(public.is_admin(),false) then return new; end if;
 if not public.can_manage_hospital(new.hospital_id) then raise exception 'Only an approved hospital can manage appointment slots'; end if;
 select * into h from public.hospitals where id=new.hospital_id and status='active';
 if not found then raise exception 'Hospital is not active'; end if;
 select * into d from public.hospital_doctors where id=new.doctor_id and hospital_id=new.hospital_id and status='active';
 if not found then raise exception 'Choose an approved doctor at this hospital'; end if;
 if new.starts_at<=now() or new.ends_at<=new.starts_at then raise exception 'Appointment slot must be in the future and have a valid duration'; end if;
 if new.starts_at>now()+interval '365 days' then raise exception 'Slots cannot be created more than a year ahead'; end if;
 if extract(dow from (new.starts_at at time zone 'Europe/London'))::smallint <> all(d.working_days) then raise exception 'Doctor does not work on this day'; end if;
 if d.working_hours ? 'start' and (new.starts_at at time zone 'Europe/London')::time < (d.working_hours->>'start')::time then raise exception 'Slot starts before doctor working hours'; end if;
 if d.working_hours ? 'end' and (new.ends_at at time zone 'Europe/London')::time > (d.working_hours->>'end')::time then raise exception 'Slot ends after doctor working hours'; end if;
 if new.capacity<1 or new.capacity>100 then raise exception 'Slot capacity must be between 1 and 100'; end if;
 select exists(select 1 from public.appointment_slots s where s.doctor_id=new.doctor_id and s.id is distinct from new.id and tstzrange(s.starts_at,s.ends_at,'[)') && tstzrange(new.starts_at,new.ends_at,'[)')) into conflict_exists;
 if conflict_exists then raise exception 'This slot overlaps another slot for the doctor'; end if;
 return new;
end $$;
drop trigger if exists appointment_slot_write_guard on public.appointment_slots;
create trigger appointment_slot_write_guard before insert or update on public.appointment_slots for each row execute function public.guard_appointment_slot_write();
revoke all on function public.guard_appointment_slot_write() from public,anon,authenticated;

