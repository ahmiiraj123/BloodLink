create or replace function public.platform_admin_update_task(p_task_id uuid,p_status text)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare v_assignee uuid;
begin
  if p_status not in ('open','in_progress','blocked','completed','cancelled') then raise exception 'Invalid task status.'; end if;
  select assigned_to into v_assignee from public.platform_tasks where id=p_task_id;
  if not found then raise exception 'Task not found.'; end if;
  if not (private.platform_admin_allowed('tasks.manage') or (v_assignee is not null and v_assignee=auth.uid())) then
    raise exception 'You cannot update this task.' using errcode='42501';
  end if;
  update public.platform_tasks set status=p_status,updated_at=now() where id=p_task_id;
  perform private.platform_admin_audit_write('task_status_updated',p_task_id::text,jsonb_build_object('status',p_status));
  return jsonb_build_object('ok',true);
end
$$;
revoke all on function public.platform_admin_update_task(uuid,text) from public, anon;
grant execute on function public.platform_admin_update_task(uuid,text) to authenticated;