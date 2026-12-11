-- Recovered from the applied Supabase migration history.
-- Version: 20261211144921
-- Name: bloodlink_lock_down_rpc_permissions


revoke execute on function public.current_app_role() from public, anon;
revoke execute on function public.is_admin() from public, anon;
revoke execute on function public.is_active_doctor_for(uuid) from public, anon;
revoke execute on function public.is_fully_activated() from public, anon;
revoke execute on function public.link_my_hospital(uuid) from public, anon;
revoke execute on function public.approve_hospital(uuid,boolean,text) from public, anon;
revoke execute on function public.review_hospital_membership(uuid,boolean,text) from public, anon;
revoke execute on function public.verify_donor_blood_group(uuid,public.blood_group) from public, anon;
revoke execute on function public.escalate_blood_request(bigint,text) from public, anon;
revoke execute on function public.activate_my_profile() from public, anon;
revoke execute on function public.set_hospital_test_service(uuid,boolean,boolean,integer,text,text) from public, anon;
revoke execute on function public.admin_set_user_role(uuid,public.app_role) from public, anon;
revoke execute on function public.admin_set_profile_activation(uuid,public.profile_activation,text) from public, anon;
revoke execute on function public.review_blood_request(bigint,public.request_status,text) from public, anon;
revoke execute on function public.verify_donation(uuid,boolean,text) from public, anon;
revoke execute on function public.set_updated_at() from public, anon, authenticated;

