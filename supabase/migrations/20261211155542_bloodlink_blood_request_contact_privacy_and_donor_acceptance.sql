-- Recovered from the applied Supabase migration history.
-- Version: 20261211155542
-- Name: bloodlink_blood_request_contact_privacy_and_donor_acceptance


alter table public.blood_requests add column if not exists request_latitude double precision;
alter table public.blood_requests add column if not exists request_longitude double precision;
create table if not exists public.blood_request_private_details (
 request_id uuid primary key references public.blood_requests(id) on delete cascade,
 requester_id uuid not null references auth.users(id) on delete cascade,
 other_hospital_address text, other_hospital_latitude double precision, other_hospital_longitude double precision,
 hospital_contact_phone text, requester_contact_phone text,
 created_at timestamptz not null default now()
);
alter table public.blood_request_private_details enable row level security;
revoke all on public.blood_request_private_details from anon,authenticated;
grant select on public.blood_request_private_details to authenticated;
drop policy if exists blood_request_private_access on public.blood_request_private_details;
create policy blood_request_private_access on public.blood_request_private_details for select to authenticated
using(requester_id=(select auth.uid()) or exists(select 1 from public.request_responses rr where rr.request_id=blood_request_private_details.request_id and rr.donor_id=(select auth.uid()) and rr.status='accepted'));

create or replace function public.create_blood_request_v2(
 p_blood_group public.blood_group,p_area text,p_hospital_id uuid,p_hospital_name text,p_details text,p_reason text,
 p_request_latitude double precision,p_request_longitude double precision,p_other_hospital_address text,
 p_other_hospital_latitude double precision,p_other_hospital_longitude double precision,p_hospital_contact_phone text,p_requester_contact_phone text
) returns public.blood_requests language plpgsql security definer set search_path=public,pg_temp as $$
declare p public.profiles%rowtype; r public.blood_requests%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into p from public.profiles where id=auth.uid();
 if not found or p.activation_status<>'active' then raise exception 'Your profile must be approved before making a blood request'; end if;
 if length(trim(coalesce(p_area,'')))<2 then raise exception 'Enter the request location'; end if;
 if p_hospital_id is not null and not exists(select 1 from public.hospitals h where h.id=p_hospital_id and h.status='active') then raise exception 'Choose an active hospital'; end if;
 if p_hospital_id is null and length(trim(coalesce(p_hospital_name,'')))<2 then raise exception 'Enter the other hospital name'; end if;
 insert into public.blood_requests(requester_id,blood_group,area,hospital_id,hospital_name,details,reason,status,request_latitude,request_longitude)
 values(auth.uid(),p_blood_group,trim(p_area),p_hospital_id,nullif(trim(p_hospital_name),''),left(coalesce(p_details,''),1000),left(coalesce(p_reason,''),500),'approved',p_request_latitude,p_request_longitude)
 returning * into r;
 insert into public.blood_request_private_details(request_id,requester_id,other_hospital_address,other_hospital_latitude,other_hospital_longitude,hospital_contact_phone,requester_contact_phone)
 values(r.id,auth.uid(),nullif(trim(coalesce(p_other_hospital_address,'')),''),p_other_hospital_latitude,p_other_hospital_longitude,nullif(trim(coalesce(p_hospital_contact_phone,'')),''),nullif(trim(coalesce(p_requester_contact_phone,'')),''));
 return r;
end $$;
revoke all on function public.create_blood_request_v2(public.blood_group,text,uuid,text,text,text,double precision,double precision,text,double precision,double precision,text,text) from public,anon;
grant execute on function public.create_blood_request_v2(public.blood_group,text,uuid,text,text,text,double precision,double precision,text,double precision,double precision,text,text) to authenticated;

create or replace function public.respond_to_blood_request(p_request_id uuid,p_accept boolean,p_message text default null)
returns public.request_responses language plpgsql security definer set search_path=public,pg_temp as $$
declare p public.profiles%rowtype; r public.blood_requests%rowtype; outrow public.request_responses%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 select * into p from public.profiles where id=auth.uid();
 select * into r from public.blood_requests where id=p_request_id;
 if not found or r.status<>'approved' then raise exception 'This request is no longer active'; end if;
 if p.activation_status<>'active' or not p.is_available or not p.blood_group_verified or p.blood_group<>r.blood_group or p.donor_visibility='hidden' then raise exception 'Your profile is not eligible for this request'; end if;
 if p.donor_visibility='hospitals_only' and (r.hospital_id is null or p.linked_hospital_id is distinct from r.hospital_id) then raise exception 'Your visibility settings do not allow this request'; end if;
 insert into public.request_responses(request_id,donor_id,status,message)
 values(p_request_id,auth.uid(),case when p_accept then 'accepted'::public.request_response_status else 'declined'::public.request_response_status end,left(coalesce(p_message,''),500))
 on conflict(request_id,donor_id) do update set status=excluded.status,message=excluded.message,updated_at=now()
 returning * into outrow;
 if p_accept then
  insert into public.app_notifications(user_id,title,body,event_type,data) values(r.requester_id,'A donor accepted your request','A matching donor has accepted request #'||r.request_number||'. You can now view the permitted contact details and chat.','blood_request_accepted',jsonb_build_object('request_id',r.id,'donor_id',auth.uid()));
  insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
  select u.email,'BloodLink Health: donor accepted your request','<p>A matching donor accepted blood request <strong>#'||r.request_number||'</strong>.</p><p>Sign in to view permitted contact details and chat.</p>','A matching donor accepted blood request #'||r.request_number||'. Sign in to view permitted contact details and chat.','blood_request_accepted'
  from auth.users u where u.id=r.requester_id and u.email is not null;
 end if;
 return outrow;
end $$;
revoke all on function public.respond_to_blood_request(uuid,boolean,text) from public,anon;
grant execute on function public.respond_to_blood_request(uuid,boolean,text) to authenticated;

