-- Recovered from applied Supabase migration history.
-- Version: 20261211160536
-- Name: bloodlink_other_hospital_public_location


alter table public.blood_requests add column if not exists other_hospital_address text;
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
 insert into public.blood_requests(requester_id,blood_group,area,hospital_id,hospital_name,details,reason,status,request_latitude,request_longitude,other_hospital_address)
 values(auth.uid(),p_blood_group,trim(p_area),p_hospital_id,nullif(trim(p_hospital_name),''),left(coalesce(p_details,''),1000),left(coalesce(p_reason,''),500),'approved',p_request_latitude,p_request_longitude,case when p_hospital_id is null then nullif(trim(coalesce(p_other_hospital_address,'')),'') else null end)
 returning * into r;
 insert into public.blood_request_private_details(request_id,requester_id,other_hospital_address,other_hospital_latitude,other_hospital_longitude,hospital_contact_phone,requester_contact_phone)
 values(r.id,auth.uid(),nullif(trim(coalesce(p_other_hospital_address,'')),''),p_other_hospital_latitude,p_other_hospital_longitude,nullif(trim(coalesce(p_hospital_contact_phone,'')),''),nullif(trim(coalesce(p_requester_contact_phone,'')),''));
 return r;
end $$;
revoke all on function public.create_blood_request_v2(public.blood_group,text,uuid,text,text,text,double precision,double precision,text,double precision,double precision,text,text) from public,anon;
grant execute on function public.create_blood_request_v2(public.blood_group,text,uuid,text,text,text,double precision,double precision,text,double precision,double precision,text,text) to authenticated;

