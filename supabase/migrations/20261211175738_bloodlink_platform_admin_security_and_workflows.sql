-- Separate platform administration from healthcare application roles.
create schema if not exists private;

create table if not exists private.platform_bootstrap_allowlist (
  email text primary key check (email = lower(email)),
  created_at timestamptz not null default now()
);
revoke all on private.platform_bootstrap_allowlist from public, anon, authenticated;
insert into private.platform_bootstrap_allowlist(email) values ('ahmarmanzoor321@gmail.com') on conflict (email) do nothing;

create table if not exists public.platform_admin_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('super_admin','manager')),
  permissions jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.platform_admin_roles enable row level security;
revoke all on public.platform_admin_roles from public, anon, authenticated;

create table if not exists public.platform_tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 3 and 160),
  description text not null default '' check (char_length(description) <= 4000),
  status text not null default 'open' check (status in ('open','in_progress','blocked','completed','cancelled')),
  assigned_to uuid references public.platform_admin_roles(user_id) on delete set null,
  due_at timestamptz,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.platform_tasks enable row level security;
revoke all on public.platform_tasks from public, anon, authenticated;

create table if not exists public.platform_admin_audit (
  id bigint generated always as identity primary key,
  actor_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
alter table public.platform_admin_audit enable row level security;
revoke all on public.platform_admin_audit from public, anon, authenticated;

create or replace function private.platform_admin_role()
returns text language sql stable security definer set search_path = ''
as $$ select par.role from public.platform_admin_roles par where par.user_id = auth.uid() $$;
revoke all on function private.platform_admin_role() from public, anon, authenticated;

create or replace function private.platform_admin_allowed(p_permission text default null)
returns boolean language sql stable security definer set search_path = ''
as $$
  select coalesce((select par.role = 'super_admin'
    or (p_permission is not null and coalesce((par.permissions ->> p_permission)::boolean, false))
    from public.platform_admin_roles par where par.user_id = auth.uid()), false)
$$;
revoke all on function private.platform_admin_allowed(text) from public, anon, authenticated;

create or replace function private.platform_admin_audit_write(p_action text, p_target text default null, p_details jsonb default '{}'::jsonb)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.platform_admin_audit(actor_id,action,target_id,details)
  values(auth.uid(),p_action,p_target,coalesce(p_details,'{}'::jsonb));
end
$$;
revoke all on function private.platform_admin_audit_write(text,text,jsonb) from public, anon, authenticated;

create or replace function public.platform_admin_bootstrap()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_uid uuid := auth.uid(); v_email text;
begin
  if v_uid is null then raise exception 'Sign in first.' using errcode='28000'; end if;
  select lower(u.email) into v_email from auth.users u where u.id=v_uid;
  if exists(select 1 from public.platform_admin_roles where user_id=v_uid and role='super_admin') then
    return jsonb_build_object('ok',true,'role','super_admin','already_admin',true);
  end if;
  if exists(select 1 from public.platform_admin_roles where role='super_admin') then
    raise exception 'Initial platform setup is already complete.' using errcode='42501';
  end if;
  if v_email is null or not exists(select 1 from private.platform_bootstrap_allowlist a where a.email=v_email) then
    raise exception 'This email is not authorised to initialise platform administration.' using errcode='42501';
  end if;
  insert into public.platform_admin_roles(user_id,role,permissions,created_by)
  values(v_uid,'super_admin','{"*":true}'::jsonb,v_uid);
  perform private.platform_admin_audit_write('bootstrap_super_admin',v_uid::text,jsonb_build_object('email',v_email));
  return jsonb_build_object('ok',true,'role','super_admin','already_admin',false);
end
$$;
revoke all on function public.platform_admin_bootstrap() from public, anon;
grant execute on function public.platform_admin_bootstrap() to authenticated;

create or replace function public.platform_admin_overview()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_role text;
begin
  v_role := private.platform_admin_role();
  if v_role is null then raise exception 'Platform administrator access required.' using errcode='42501'; end if;
  return jsonb_build_object('role',v_role,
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

create or replace function public.platform_admin_list_managers()
returns table(user_id uuid,email text,permissions jsonb,created_at timestamptz,updated_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.platform_admin_allowed(null) or private.platform_admin_role() <> 'super_admin' then
    raise exception 'Super Admin access required.' using errcode='42501';
  end if;
  return query select par.user_id,u.email,par.permissions,par.created_at,par.updated_at
    from public.platform_admin_roles par join auth.users u on u.id=par.user_id
    where par.role='manager' order by par.created_at desc;
end
$$;
revoke all on function public.platform_admin_list_managers() from public, anon;
grant execute on function public.platform_admin_list_managers() to authenticated;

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
  insert into public.platform_admin_roles(user_id,role,permissions,created_by,updated_at)
  values(v_target,'manager',v_perms,auth.uid(),now())
  on conflict(user_id) do update set role='manager',permissions=excluded.permissions,updated_at=now(),created_by=auth.uid();
  perform private.platform_admin_audit_write('manager_permissions_updated',v_target::text,jsonb_build_object('email',lower(trim(p_email)),'permissions',v_perms));
  return jsonb_build_object('ok',true,'user_id',v_target);
end
$$;
revoke all on function public.platform_admin_upsert_manager(text,jsonb) from public, anon;
grant execute on function public.platform_admin_upsert_manager(text,jsonb) to authenticated;

create or replace function public.platform_admin_remove_manager(p_user_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $$
begin
  if private.platform_admin_role() <> 'super_admin' then raise exception 'Super Admin access required.' using errcode='42501'; end if;
  delete from public.platform_admin_roles where user_id=p_user_id and role='manager';
  perform private.platform_admin_audit_write('manager_removed',p_user_id::text,'{}'::jsonb);
  return jsonb_build_object('ok',true);
end
$$;
revoke all on function public.platform_admin_remove_manager(uuid) from public, anon;
grant execute on function public.platform_admin_remove_manager(uuid) to authenticated;

create or replace function public.platform_admin_list_tasks()
returns table(id uuid,title text,description text,status text,assigned_to uuid,assignee_email text,due_at timestamptz,created_by uuid,created_at timestamptz,updated_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  if private.platform_admin_role() is null then raise exception 'Platform administrator access required.' using errcode='42501'; end if;
  return query select t.id,t.title,t.description,t.status,t.assigned_to,u.email,t.due_at,t.created_by,t.created_at,t.updated_at
    from public.platform_tasks t left join auth.users u on u.id=t.assigned_to
    where private.platform_admin_role()='super_admin' or private.platform_admin_allowed('tasks.view') or t.assigned_to=auth.uid()
    order by case when t.status='completed' then 1 else 0 end,t.due_at nulls last,t.created_at desc;
end
$$;
revoke all on function public.platform_admin_list_tasks() from public, anon;
grant execute on function public.platform_admin_list_tasks() to authenticated;

create or replace function public.platform_admin_create_task(p_title text,p_description text default '',p_assigned_to uuid default null,p_due_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  if not private.platform_admin_allowed('tasks.manage') then raise exception 'Task-management permission required.' using errcode='42501'; end if;
  if p_title is null or char_length(trim(p_title)) not between 3 and 160 then raise exception 'Task title must be 3–160 characters.'; end if;
  if p_description is not null and char_length(p_description)>4000 then raise exception 'Task description is too long.'; end if;
  if p_assigned_to is not null and not exists(select 1 from public.platform_admin_roles where user_id=p_assigned_to) then raise exception 'Tasks can only be assigned to platform administrators.'; end if;
  insert into public.platform_tasks(title,description,assigned_to,due_at,created_by)
  values(trim(p_title),coalesce(p_description,''),p_assigned_to,p_due_at,auth.uid()) returning id into v_id;
  perform private.platform_admin_audit_write('task_created',v_id::text,jsonb_build_object('title',trim(p_title),'assigned_to',p_assigned_to));
  return jsonb_build_object('ok',true,'id',v_id);
end
$$;
revoke all on function public.platform_admin_create_task(text,text,uuid,timestamptz) from public, anon;
grant execute on function public.platform_admin_create_task(text,text,uuid,timestamptz) to authenticated;

create or replace function public.platform_admin_update_task(p_task_id uuid,p_status text)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_assignee uuid;
begin
  if p_status not in ('open','in_progress','blocked','completed','cancelled') then raise exception 'Invalid task status.'; end if;
  select assigned_to into v_assignee from public.platform_tasks where id=p_task_id;
  if not found then raise exception 'Task not found.'; end if;
  if not (private.platform_admin_allowed('tasks.manage') or v_assignee=auth.uid()) then raise exception 'You cannot update this task.' using errcode='42501'; end if;
  update public.platform_tasks set status=p_status,updated_at=now() where id=p_task_id;
  perform private.platform_admin_audit_write('task_status_updated',p_task_id::text,jsonb_build_object('status',p_status));
  return jsonb_build_object('ok',true);
end
$$;
revoke all on function public.platform_admin_update_task(uuid,text) from public, anon;
grant execute on function public.platform_admin_update_task(uuid,text) to authenticated;

create or replace function public.platform_admin_list_hospitals()
returns table(id uuid,name text,address text,postcode text,area text,email text,status text,verification_notes text,created_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  if not private.platform_admin_allowed('hospitals.review') then raise exception 'Hospital-review permission required.' using errcode='42501'; end if;
  return query select h.id,h.name,h.address,h.postcode,h.area,h.email,h.status::text,h.verification_notes,h.created_at
    from public.hospitals h order by case when h.status::text='pending_review' then 0 else 1 end,h.created_at desc;
end
$$;
revoke all on function public.platform_admin_list_hospitals() from public, anon;
grant execute on function public.platform_admin_list_hospitals() to authenticated;

create or replace function public.platform_admin_review_hospital(p_hospital_id uuid,p_status text,p_notes text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
begin
  if not private.platform_admin_allowed('hospitals.review') then raise exception 'Hospital-review permission required.' using errcode='42501'; end if;
  if p_status not in ('active','rejected','suspended') then raise exception 'Invalid hospital review status.'; end if;
  update public.hospitals set status=p_status::public.hospital_status,verification_notes=left(coalesce(p_notes,''),4000),
    verified_by=auth.uid(),verified_at=now() where id=p_hospital_id;
  if not found then raise exception 'Hospital not found.'; end if;
  perform private.platform_admin_audit_write('hospital_reviewed',p_hospital_id::text,jsonb_build_object('status',p_status,'notes',left(coalesce(p_notes,''),500)));
  return jsonb_build_object('ok',true);
end
$$;
revoke all on function public.platform_admin_review_hospital(uuid,text,text) from public, anon;
grant execute on function public.platform_admin_review_hospital(uuid,text,text) to authenticated;

create or replace function public.platform_admin_recent_audit()
returns table(id bigint,actor_email text,action text,target_id text,details jsonb,created_at timestamptz)
language plpgsql security definer set search_path = ''
as $$
begin
  if private.platform_admin_role() is null then raise exception 'Platform administrator access required.' using errcode='42501'; end if;
  return query select a.id,u.email,a.action,a.target_id,a.details,a.created_at
    from public.platform_admin_audit a left join auth.users u on u.id=a.actor_id order by a.created_at desc limit 100;
end
$$;
revoke all on function public.platform_admin_recent_audit() from public, anon;
grant execute on function public.platform_admin_recent_audit() to authenticated;