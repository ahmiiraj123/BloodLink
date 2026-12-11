-- Recovered from applied Supabase migration history.
-- Version: 20261211161637
-- Name: bloodlink_private_chat_and_message_notifications


create or replace function public.start_bloodlink_conversation(p_other_user_id uuid,p_request_id uuid default null)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare my_profile public.profiles%rowtype; other_profile public.profiles%rowtype; req public.blood_requests%rowtype; donor_id uuid; requester_id uuid; cid uuid;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if p_other_user_id=auth.uid() then raise exception 'Cannot message yourself'; end if;
 select * into my_profile from public.profiles where id=auth.uid();
 select * into other_profile from public.profiles where id=p_other_user_id;
 if not found or other_profile.activation_status<>'active' then raise exception 'User is not available for messaging'; end if;
 if exists(select 1 from public.user_blocks b where (b.blocker_id=auth.uid() and b.blocked_id=p_other_user_id) or (b.blocker_id=p_other_user_id and b.blocked_id=auth.uid())) then raise exception 'Messaging is blocked between these accounts'; end if;
 if p_request_id is not null then
  select * into req from public.blood_requests where id=p_request_id;
  if not found then raise exception 'Blood request not found'; end if;
  if req.requester_id=p_other_user_id and exists(select 1 from public.request_responses rr where rr.request_id=req.id and rr.donor_id=auth.uid() and rr.status='accepted') then
   donor_id:=auth.uid();requester_id:=req.requester_id;
  elsif req.requester_id=auth.uid() and exists(select 1 from public.request_responses rr where rr.request_id=req.id and rr.donor_id=p_other_user_id and rr.status='accepted') then
   donor_id:=p_other_user_id;requester_id:=auth.uid();
  else raise exception 'A donor must have accepted this request before chat is available'; end if;
 else
  if my_profile.activation_status<>'active' then raise exception 'Your profile must be active to message'; end if;
  if not other_profile.is_available or not other_profile.blood_group_verified or other_profile.donor_visibility='hidden' then raise exception 'This donor is not available for messaging'; end if;
  if other_profile.donor_visibility='hospitals_only' and (my_profile.linked_hospital_id is null or my_profile.linked_hospital_id is distinct from other_profile.linked_hospital_id) then raise exception 'This donor only allows messages from their linked hospital'; end if;
  donor_id:=p_other_user_id;requester_id:=auth.uid();
 end if;
 select id into cid from public.conversations where request_id is not distinct from p_request_id and donor_id=donor_id and requester_id=requester_id limit 1;
 if cid is not null then return cid; end if;
 insert into public.conversations(request_id,donor_id,requester_id) values(p_request_id,donor_id,requester_id) returning id into cid;
 return cid;
end $$;
revoke all on function public.start_bloodlink_conversation(uuid,uuid) from public,anon;
grant execute on function public.start_bloodlink_conversation(uuid,uuid) to authenticated;

create or replace function public.notify_new_chat_message()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
declare recipient uuid; em text;
begin
 select case when c.donor_id=new.sender_id then c.requester_id else c.donor_id end into recipient from public.conversations c where c.id=new.conversation_id;
 if recipient is not null then
  update public.conversations set last_message_at=new.created_at where id=new.conversation_id;
  insert into public.app_notifications(user_id,title,body,event_type,data)
  values(recipient,'New BloodLink message','You have a new message. Sign in to read it.','chat_message',jsonb_build_object('conversation_id',new.conversation_id,'message_id',new.id));
  select email into em from auth.users where id=recipient;
  if em is not null then insert into public.email_outbox(recipient_email,subject,html_body,text_body,event_type)
   values(em,'BloodLink Health: new message','<p>You have a new private message in BloodLink Health.</p><p>Sign in to read and reply.</p>','You have a new private message in BloodLink Health. Sign in to read and reply.','chat_message'); end if;
 end if;
 return new;
end $$;
drop trigger if exists new_chat_message_notice on public.messages;
create trigger new_chat_message_notice after insert on public.messages for each row execute function public.notify_new_chat_message();
revoke all on function public.notify_new_chat_message() from public,anon,authenticated;

