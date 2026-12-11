-- Recovered from applied Supabase migration history.
-- Version: 20261211161403
-- Name: bloodlink_urgent_escalation_requires_approved_doctor


drop function if exists public.escalate_blood_request(bigint,text);
create or replace function public.escalate_blood_request(p_request_number bigint,p_note text,p_doctor_id uuid default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare v_id uuid; v_hospital_id uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select id,hospital_id into v_id,v_hospital_id from public.blood_requests where request_number=p_request_number;
 if v_id is null then raise exception 'Request number not found.'; end if;
 if not coalesce(public.is_admin(),false) then
  if p_doctor_id is null then raise exception 'Select an approved doctor to authorise this urgency escalation.'; end if;
  if not exists(select 1 from public.hospital_doctors d where d.id=p_doctor_id and d.status='active' and public.can_manage_hospital(d.hospital_id)) then
   raise exception 'Only an approved doctor at your hospital can be selected.';
  end if;
 end if;
 if length(trim(coalesce(p_note,'')))<5 then raise exception 'Enter a clear urgency reason.'; end if;
 update public.blood_requests set is_urgent=true,urgency_note=left(p_note,500),escalated_by=(select auth.uid()),escalated_at=now(),updated_at=now() where id=v_id;
 insert into public.audit_logs(actor_id,action,target_type,target_id,details)
 values((select auth.uid()),'request_escalated','blood_request',v_id,jsonb_build_object('request_number',p_request_number,'note',left(p_note,500),'doctor_id',p_doctor_id,'admin_override',coalesce(public.is_admin(),false)));
end $$;
revoke all on function public.escalate_blood_request(bigint,text,uuid) from public,anon;
grant execute on function public.escalate_blood_request(bigint,text,uuid) to authenticated;

