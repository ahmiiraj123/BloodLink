create or replace function public.platform_admin_upsert_manager(p_email text,p_permissions jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_target uuid; v_perms jsonb;
begin
  if private.platform_admin_role() <> 'super_admin' then raise exception 'Super Admin access required.' using errcode='42501'; end if;
  if p_email is null or length(trim(p_email)) < 5 then raise exception 'A valid email is required.'; end if;
  v_perms := coalesce(p_permissions,'{}'::jsonb);
  if jsonb_typeof(v_perms) <> 'object' then raise exception 'Permissions must be an object.'; end if;
  if exists(select 1 from jsonb_each(v_perms) e where jsonb_typeof(e.value) <> 'boolean') then raise exception 'Each permission must be true or false.'; end if;
  select u.id into v_target from auth.users u where lower(u.email)=lower(trim(p_email)) limit 1;
  if v_target is null then raise exception 'No registered account found for this email. The person must register first.'; end if;
  if v_target=auth.uid() then raise exception 'Do not change the Super Admin account into a Manager.'; end if;
  if exists(select 1 from public.platform_admin_roles where user_id=v_target and role='super_admin') then raise exception 'A Super Admin cannot be demoted through manager assignment.' using errcode='42501'; end if;
  insert into public.platform_admin_roles(user_id,role,permissions,created_by,updated_at)
  values(v_target,'manager',v_perms,auth.uid(),now())
  on conflict(user_id) do update set role='manager',permissions=excluded.permissions,updated_at=now(),created_by=auth.uid();
  perform private.platform_admin_audit_write('manager_permissions_updated',v_target::text,jsonb_build_object('email',lower(trim(p_email)),'permissions',v_perms));
  return jsonb_build_object('ok',true,'user_id',v_target);
end
$$;
revoke all on function public.platform_admin_upsert_manager(text,jsonb) from public, anon;
grant execute on function public.platform_admin_upsert_manager(text,jsonb) to authenticated;

create or replace function public.platform_admin_recent_audit()
returns table(id bigint,actor_email text,action text,target_id text,details jsonb,created_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.platform_admin_allowed('audit.view') then raise exception 'Audit-view permission required.' using errcode='42501'; end if;
  return query select a.id,u.email,a.action,a.target_id,a.details,a.created_at
    from public.platform_admin_audit a left join auth.users u on u.id=a.actor_id order by a.created_at desc limit 100;
end
$$;
revoke all on function public.platform_admin_recent_audit() from public, anon;
grant execute on function public.platform_admin_recent_audit() to authenticated;