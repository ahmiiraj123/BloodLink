-- SECURITY DEFINER RPCs must not inherit a mutable public search_path.
alter function public.book_appointment(uuid,text,text) set search_path = '';
alter function public.create_blood_request(public.blood_group,text,uuid,text,text,text) set search_path = '';
alter function public.create_blood_request_v2(public.blood_group,text,uuid,text,text,text,double precision,double precision,text,double precision,double precision,text,text) set search_path = '';
alter function public.decide_appointment(uuid,text,text) set search_path = '';
alter function public.escalate_blood_request(bigint,text,uuid) set search_path = '';
alter function public.get_available_appointment_slots() set search_path = '';
alter function public.grant_health_record_share(uuid,text[],integer) set search_path = '';
alter function public.hospital_review_user_profile(uuid,boolean,text) set search_path = '';
alter function public.record_health_access(uuid,uuid,text,text) set search_path = '';
alter function public.request_hospital_link(uuid) set search_path = '';
alter function public.respond_to_blood_request(uuid,boolean,text) set search_path = '';
alter function public.review_hospital_link_request(uuid,boolean,text) set search_path = '';
alter function public.revoke_health_record_share(uuid) set search_path = '';
alter function public.start_bloodlink_conversation(uuid,uuid) set search_path = '';