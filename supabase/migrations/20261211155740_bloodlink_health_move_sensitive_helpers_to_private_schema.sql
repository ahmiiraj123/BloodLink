-- Recovered from applied Supabase migration history.
-- Version: 20261211155740
-- Name: bloodlink_health_move_sensitive_helpers_to_private_schema


create schema if not exists private;
revoke all on schema private from public,anon;
grant usage on schema private to authenticated,service_role;

create or replace function private.is_admin_definer()
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$ select exists(select 1 from public.user_roles ur where ur.user_id=(select auth.uid()) and ur.role::text='admin'); $$;
revoke all on function private.is_admin_definer() from public,anon;
grant execute on function private.is_admin_definer() to authenticated,service_role;
create or replace function public.is_admin()
returns boolean language sql stable security invoker set search_path=public,private,pg_temp
as $$ select private.is_admin_definer(); $$;
revoke all on function public.is_admin() from public,anon;
grant execute on function public.is_admin() to authenticated;

create or replace function private.can_manage_hospital_definer(p_hospital_id uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp
as $$
 select private.is_admin_definer()
 or exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.status='active' and h.created_by=(select auth.uid()))
 or exists(select 1 from public.hospital_memberships hm join public.hospitals h on h.id=hm.hospital_id where hm.hospital_id=p_hospital_id and h.status='active' and hm.user_id=(select auth.uid()) and hm.status='active' and hm.membership_role='hospital_admin');
$$;
revoke all on function private.can_manage_hospital_definer(uuid) from public,anon;
grant execute on function private.can_manage_hospital_definer(uuid) to authenticated,service_role;
create or replace function public.can_manage_hospital(p_hospital_id uuid)
returns boolean language sql stable security invoker set search_path=public,private,pg_temp
as $$ select private.can_manage_hospital_definer(p_hospital_id); $$;
revoke all on function public.can_manage_hospital(uuid) from public,anon;
grant execute on function public.can_manage_hospital(uuid) to authenticated;

create or replace function private.can_view_health_record_definer(p_patient_id uuid,p_hospital_id uuid,p_scope text)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select (select auth.uid())=p_patient_id or private.is_admin_definer()
 or (p_hospital_id is not null and private.can_manage_hospital_definer(p_hospital_id) and exists(
  select 1 from public.health_record_shares s where s.patient_id=p_patient_id and s.hospital_id=p_hospital_id and s.revoked_at is null and s.expires_at>now() and p_scope=any(s.scopes)));
$$;
revoke all on function private.can_view_health_record_definer(uuid,uuid,text) from public,anon;
grant execute on function private.can_view_health_record_definer(uuid,uuid,text) to authenticated,service_role;
create or replace function public.can_view_health_record(p_patient_id uuid,p_hospital_id uuid,p_scope text)
returns boolean language sql stable security invoker set search_path=public,private,pg_temp
as $$ select private.can_view_health_record_definer(p_patient_id,p_hospital_id,p_scope); $$;
revoke all on function public.can_view_health_record(uuid,uuid,text) from public,anon;
grant execute on function public.can_view_health_record(uuid,uuid,text) to authenticated;

