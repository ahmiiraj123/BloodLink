create function public.platform_list_doctor_reviews(p_limit integer default 100)
returns table(doctor_id uuid, doctor_name text,specialty text,registration_reference text,hospital_name text,hospital_status text,doctor_status text,linked_user_id uuid)
language plpgsql stable security definer set search_path='' as $$
begin
 if not private.bloodlink_session_current() or private.platform_admin_role() is distinct from 'super_admin' then
  raise exception using errcode='42501',message='Sign in as a verified Super Admin.';
 end if;
 return query select d.id,d.full_name,d.specialty,d.professional_registration_number,h.name,h.status::text,d.status,b.doctor_user_id
 from public.hospital_doctors d join public.hospitals h on h.id=d.hospital_id
 left join private.doctor_account_bindings b on b.doctor_id=d.id
 order by (d.status='pending_review') desc,d.created_at desc,d.id
 limit greatest(1,least(coalesce(p_limit,100),100));
end $$;

create function public.platform_review_doctor(p_doctor_id uuid,p_next_status text)
returns boolean language plpgsql security definer set search_path='' as $$
declare current_status text;
begin
 if not private.bloodlink_session_current() or private.platform_admin_role() is distinct from 'super_admin' then
  raise exception using errcode='42501',message='Sign in as a verified Super Admin.';
 end if;
 select d.status into current_status from public.hospital_doctors d where d.id=p_doctor_id for update;
 if not found then return false; end if;
 if p_next_status is null or not ((current_status='pending_review' and p_next_status in ('active','rejected')) or (current_status='active' and p_next_status='suspended') or (current_status='suspended' and p_next_status='active')) then
  raise exception using errcode='22023',message='This review action is not available.';
 end if;
 if p_next_status='active' and not exists(
  select 1 from public.hospital_doctors d join public.hospitals h on h.id=d.hospital_id and h.status='active'
  where d.id=p_doctor_id and length(trim(coalesce(d.professional_registration_number,'')))>0
 ) then raise exception using errcode='22023',message='Approve the hospital and verify the doctor registration reference first.'; end if;
 update public.hospital_doctors set status=p_next_status,updated_at=now(),
  approved_by=case when p_next_status='active' then auth.uid() else approved_by end,
  approved_at=case when p_next_status='active' then now() else approved_at end
 where id=p_doctor_id;
 perform private.platform_admin_audit_write('doctor_status_review',p_doctor_id::text,jsonb_build_object('previous',current_status,'status',p_next_status));
 return true;
end $$;
revoke all on function public.platform_list_doctor_reviews(integer),public.platform_review_doctor(uuid,text) from public,anon,authenticated;
grant execute on function public.platform_list_doctor_reviews(integer),public.platform_review_doctor(uuid,text) to authenticated;
