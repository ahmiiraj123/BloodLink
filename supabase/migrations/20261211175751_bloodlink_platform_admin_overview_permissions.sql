create or replace function public.platform_admin_overview()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_role text; v_permissions jsonb;
begin
  v_role := private.platform_admin_role();
  if v_role is null then raise exception 'Platform administrator access required.' using errcode='42501'; end if;
  select par.permissions into v_permissions from public.platform_admin_roles par where par.user_id=auth.uid();
  return jsonb_build_object('role',v_role,'permissions',coalesce(v_permissions,'{}'::jsonb),
    'users',(select count(*) from auth.users),
    'hospitals_pending',(select count(*) from public.hospitals where status::text='pending_review'),
    'hospitals_active',(select count(*) from public.hospitals where status::text='active'),
    'open_tasks',(select count(*) from public.platform_tasks where status in ('open','in_progress','blocked')),
    'managers',(select count(*) from public.platform_admin_roles where role='manager'),
    'recent_audit',(select count(*) from public.platform_admin_audit where created_at > now()-interval '24 hours'));
end
$$;
revoke all on function public.platform_admin_overview() from public, anon;
grant execute on function public.platform_admin_overview() to authenticated;