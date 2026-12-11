-- Recovered from the applied Supabase migration history.
-- Version: 20261211135000
-- Name: bloodlink_security_hardening

-- Harden BloodLink's exposed schema and optimize auth checks.
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;

drop policy if exists "Donor directory is visible to signed-in users" on public.profiles;
create policy "Donor directory is visible to signed-in users"
on public.profiles for select to authenticated
using (contact_opt_in = true or id = (select auth.uid()));

drop policy if exists "Users create own profile" on public.profiles;
create policy "Users create own profile"
on public.profiles for insert to authenticated
with check (id = (select auth.uid()));

drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile"
on public.profiles for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

drop policy if exists "View own or approved requests" on public.blood_requests;
create policy "View own or approved requests"
on public.blood_requests for select to authenticated
using (requester_id = (select auth.uid()) or status = 'approved');

drop policy if exists "Users create own requests for review" on public.blood_requests;
create policy "Users create own requests for review"
on public.blood_requests for insert to authenticated
with check (requester_id = (select auth.uid()) and status = 'pending_review');

drop policy if exists "Owners update own pending requests" on public.blood_requests;
create policy "Owners update own pending requests"
on public.blood_requests for update to authenticated
using (requester_id = (select auth.uid()) and status = 'pending_review')
with check (requester_id = (select auth.uid()) and status = 'pending_review');
