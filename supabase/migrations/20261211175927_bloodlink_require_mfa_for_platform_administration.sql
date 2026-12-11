create or replace function private.platform_admin_role()
returns text language sql stable security definer set search_path = ''
as $$ select case when auth.jwt() ->> 'aal' = 'aal2' then par.role else null end
  from public.platform_admin_roles par where par.user_id = auth.uid() $$;
revoke all on function private.platform_admin_role() from public, anon, authenticated;

create or replace function private.platform_admin_allowed(p_permission text default null)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce((select auth.jwt() ->> 'aal' = 'aal2'
    and (par.role = 'super_admin' or (p_permission is not null and coalesce((par.permissions ->> p_permission)::boolean, false)))
    from public.platform_admin_roles par where par.user_id = auth.uid()), false)
$$;
revoke all on function private.platform_admin_allowed(text) from public, anon, authenticated;

create or replace function public.platform_admin_bootstrap()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_uid uuid := auth.uid(); v_email text;
begin
  if v_uid is null then raise exception 'Sign in first.' using errcode='28000'; end if;
  if auth.jwt() ->> 'aal' is distinct from 'aal2' then raise exception 'Multi-factor authentication is required for platform administration.' using errcode='42501'; end if;
  select lower(u.email) into v_email from auth.users u where u.id=v_uid;
  if exists(select 1 from public.platform_admin_roles where user_id=v_uid and role='super_admin') then return jsonb_build_object('ok',true,'role','super_admin','already_admin',true); end if;
  if exists(select 1 from public.platform_admin_roles where role='super_admin') then raise exception 'Initial platform setup is already complete.' using errcode='42501'; end if;
  if v_email is null or not exists(select 1 from private.platform_bootstrap_allowlist a where a.email=v_email) then raise exception 'This email is not authorised to initialise platform administration.' using errcode='42501'; end if;
  insert into public.platform_admin_roles(user_id,role,permissions,created_by) values(v_uid,'super_admin','{"*":true}'::jsonb,v_uid);
  perform private.platform_admin_audit_write('bootstrap_super_admin',v_uid::text,jsonb_build_object('email',v_email));
  return jsonb_build_object('ok',true,'role','super_admin','already_admin',false);
end
$$;
revoke all on function public.platform_admin_bootstrap() from public, anon;
grant execute on function public.platform_admin_bootstrap() to authenticated;