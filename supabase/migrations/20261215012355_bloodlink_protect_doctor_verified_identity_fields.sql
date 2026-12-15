CREATE OR REPLACE FUNCTION public.guard_health_critical_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
begin
 if tg_table_name='hospital_doctors' then
  if tg_op='INSERT' then
   if new.status<>'pending_review' and not coalesce(public.is_admin(),false) and not (coalesce(private.platform_admin_role()='super_admin',false) and private.bloodlink_session_current()) then
    raise exception 'Only a platform administrator can approve a doctor';
   end if;
  elsif tg_op='UPDATE' then
   if (new.hospital_id is distinct from old.hospital_id or new.full_name is distinct from old.full_name
       or new.specialty is distinct from old.specialty or new.professional_registration_number is distinct from old.professional_registration_number)
      and not (coalesce(private.platform_admin_role()='super_admin',false) and private.bloodlink_session_current()) then
    raise exception using errcode='42501',message='Verified identity fields require Super Admin review.';
   end if;
   if new.status is distinct from old.status and not coalesce(public.is_admin(),false) and not (coalesce(private.platform_admin_role()='super_admin',false) and private.bloodlink_session_current()) then
    raise exception 'Only a platform administrator can approve or change a doctor verification status';
   end if;
  end if;
 elsif tg_table_name='profiles' then
  if tg_op='UPDATE' and old.blood_group_verified and new.blood_group is distinct from old.blood_group and not coalesce(public.is_admin(),false) then
   raise exception 'A verified blood group cannot be changed directly. Submit a correction request for review.';
  end if;
 end if;
 return new;
end $function$;
