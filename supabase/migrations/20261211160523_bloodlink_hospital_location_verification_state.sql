-- Recovered from applied Supabase migration history.
-- Version: 20261211160523
-- Name: bloodlink_hospital_location_verification_state


alter table public.hospitals add column if not exists location_status text not null default 'pending_location'
check(location_status in ('pending_location','submitted','verified','rejected'));
create or replace function public.set_hospital_location_status()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.status='rejected' then new.location_status:='rejected';
 elsif new.status='active' and new.latitude is not null and new.longitude is not null then new.location_status:='verified';
 elsif new.latitude is null or new.longitude is null then new.location_status:='pending_location';
 else new.location_status:='submitted';
 end if;
 return new;
end $$;
drop trigger if exists hospital_location_status on public.hospitals;
create trigger hospital_location_status before insert or update of latitude,longitude,status on public.hospitals for each row execute function public.set_hospital_location_status();
revoke all on function public.set_hospital_location_status() from public,anon,authenticated;

