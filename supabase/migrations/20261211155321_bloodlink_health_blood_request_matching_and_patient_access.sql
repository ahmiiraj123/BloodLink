-- Recovered from the applied Supabase migration history.
-- Version: 20261211155321
-- Name: bloodlink_health_blood_request_matching_and_patient_access


drop policy if exists health_profiles_hospital_linked_read on public.profiles;
create policy health_profiles_hospital_linked_read on public.profiles for select to authenticated
using (
 (linked_hospital_id is not null and public.can_manage_hospital(linked_hospital_id))
 or exists(select 1 from public.appointments a where a.patient_id=profiles.id and public.can_manage_hospital(a.hospital_id))
 or exists(select 1 from public.health_record_shares s where s.patient_id=profiles.id and s.revoked_at is null and s.expires_at>now() and public.can_manage_hospital(s.hospital_id))
);

create or replace function public.notify_matching_blood_donors()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare donor record; requester_name text;
begin
 if new.status <> 'approved' then return new; end if;
 select display_name into requester_name from public.profiles where id=new.requester_id;
 for donor in
  select p.id,u.email,p.display_name
  from public.profiles p join auth.users u on u.id=p.id
  where p.id<>new.requester_id and p.activation_status='active' and p.is_available and p.blood_group_verified
    and p.blood_group=new.blood_group and p.donor_visibility<>'hidden'
    and (p.donor_visibility='all_users' or (p.donor_visibility='hospitals_only' and new.hospital_id is not null and p.linked_hospital_id=new.hospital_id))
    and not exists(select 1 from public.user_blocks b where (b.blocker_id=p.id and b.blocked_id=new.requester_id) or (b.blocker_id=new.requester_id and b.blocked_id=p.id))
 loop
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(donor.id,'Matching blood request','A new request matching your verified blood group is available nearby.','matching_blood_request',jsonb_build_object('request_id',new.id,'request_number',new.request_number,'area',new.area,'hospital_id',new.hospital_id));
  if donor.email is not null then
   insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
   values(donor.email,'BloodLink Health: matching blood request','<p>A new blood request matches your verified blood group.</p><p>Area: '||left(new.area,120)||'</p><p>Open BloodLink to review the request and decide whether to help.</p>','A new blood request matches your verified blood group. Area: '||left(new.area,120)||'. Open BloodLink to review the request.','matching_blood_request');
  end if;
 end loop;
 return new;
end $$;
drop trigger if exists blood_request_match_donors on public.blood_requests;
create trigger blood_request_match_donors after insert on public.blood_requests for each row execute function public.notify_matching_blood_donors();
revoke all on function public.notify_matching_blood_donors() from public,anon,authenticated;

create or replace function public.create_blood_request(p_blood_group public.blood_group,p_area text,p_hospital_id uuid,p_hospital_name text,p_details text,p_reason text default null)
returns public.blood_requests language plpgsql security definer set search_path=public,pg_temp as $$
declare p public.profiles%rowtype; outrow public.blood_requests%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into p from public.profiles where id=auth.uid();
 if not found or p.activation_status<>'active' then raise exception 'Your profile must be approved before making a blood request'; end if;
 if length(trim(coalesce(p_area,'')))<2 then raise exception 'Enter the request location'; end if;
 if p_hospital_id is not null and not exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.status='active') then raise exception 'Choose an active hospital'; end if;
 insert into public.blood_requests(requester_id,blood_group,area,hospital_id,hospital_name,details,reason,status)
 values(auth.uid(),p_blood_group,trim(p_area),p_hospital_id,nullif(trim(p_hospital_name),''),left(coalesce(p_details,''),1000),left(coalesce(p_reason,''),500),'approved')
 returning * into outrow;
 return outrow;
end $$;
revoke all on function public.create_blood_request(public.blood_group,text,uuid,text,text,text) from public,anon;
grant execute on function public.create_blood_request(public.blood_group,text,uuid,text,text,text) to authenticated;

