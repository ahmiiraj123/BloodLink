-- Recovered from the applied Supabase migration history.
-- Version: 20261211135601
-- Name: bloodlink_least_privilege_grants

revoke all on table public.profiles from anon, authenticated;
revoke all on table public.blood_requests from anon, authenticated;
grant select, insert, update on table public.profiles to authenticated;
grant select, insert, update on table public.blood_requests to authenticated;

drop policy if exists "Donor directory is visible to signed-in users" on public.profiles;
create policy "Donor directory is visible to signed-in users"
on public.profiles for select to authenticated
using ((contact_opt_in = true and is_available = true) or id = (select auth.uid()));
