drop function if exists public.platform_admin_list_users();
create function public.platform_admin_list_users()
returns table(user_id uuid,email text,display_name text,activation_status text,created_at timestamptz,is_platform_admin boolean)
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.platform_admin_allowed('users.manage') then raise exception 'User-management permission required.' using errcode='42501'; end if;
  return query select u.id,u.email,coalesce(p.display_name,''),coalesce(p.activation_status::text,'incomplete'),u.created_at,
      exists(select 1 from public.platform_admin_roles par where par.user_id=u.id)
    from auth.users u left join public.profiles p on p.id=u.id order by u.created_at desc limit 500;
end
$$;
revoke all on function public.platform_admin_list_users() from public, anon;
grant execute on function public.platform_admin_list_users() to authenticated;

create or replace function public.platform_admin_set_user_status(p_user_id uuid,p_status text,p_note text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_old text;
begin
  if not private.platform_admin_allowed('users.manage') then raise exception 'User-management permission required.' using errcode='42501'; end if;
  if p_status not in ('active','suspended') then raise exception 'Status must be active or suspended.'; end if;
  if p_user_id=auth.uid() then raise exception 'You cannot change your own platform access through this action.'; end if;
  if exists(select 1 from public.platform_admin_roles where user_id=p_user_id) then raise exception 'Platform administrator accounts must be managed through platform role controls.' using errcode='42501'; end if;
  select p.activation_status::text into v_old from public.profiles p where p.id=p_user_id;
  if not found then raise exception 'Profile not found. The account may not have completed profile setup.'; end if;
  update public.profiles set activation_status=p_status::public.profile_activation,updated_at=now() where id=p_user_id;
  perform private.platform_admin_audit_write('user_activation_changed',p_user_id::text,jsonb_build_object('from',v_old,'to',p_status,'note',left(coalesce(p_note,''),500)));
  return jsonb_build_object('ok',true,'status',p_status);
end
$$;
revoke all on function public.platform_admin_set_user_status(uuid,text,text) from public, anon;
grant execute on function public.platform_admin_set_user_status(uuid,text,text) to authenticated;