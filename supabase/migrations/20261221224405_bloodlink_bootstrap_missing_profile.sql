create or replace function public.complete_my_bloodlink_onboarding(p_full_name text,p_area text,p_username text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare current_id uuid:=auth.uid(); n text:=btrim(coalesce(p_full_name,'')); a text:=btrim(coalesce(p_area,'')); u text:=lower(btrim(coalesce(p_username,'')));
begin
 if current_id is null or not exists(select 1 from auth.users x where x.id=current_id and x.email_confirmed_at is not null and (x.banned_until is null or x.banned_until<=now())) then
  raise exception 'Confirm your email and sign in first.' using errcode='42501';
 end if;
 if char_length(n) not between 2 and 80 or char_length(a) not between 2 and 120 or u !~ '^[a-z][a-z0-9_]{2,23}$' then
  raise exception 'Enter a valid name, area and username.' using errcode='22023';
 end if;
 insert into private.bloodlink_onboarding(user_id,username) values(current_id,u)
 on conflict(user_id) do update set username=private.bloodlink_onboarding.username
 returning username into u;
 if u<>lower(btrim(p_username)) then
  raise exception 'Your username is already set.' using errcode='23514';
 end if;
 insert into public.profiles(id,display_name,area) values(current_id,n,a)
 on conflict(id) do nothing;
 update public.profiles set display_name=n,area=a,updated_at=now() where id=current_id and activation_status::text<>'suspended';
 if not found then raise exception 'This account profile is unavailable.' using errcode='42501'; end if;
 return jsonb_build_object('complete',true,'username',u);
exception when unique_violation then
 raise exception 'This username is unavailable. Try a different one.' using errcode='23505';
end
$$;
revoke all on function public.complete_my_bloodlink_onboarding(text,text,text) from public,anon;
grant execute on function public.complete_my_bloodlink_onboarding(text,text,text) to authenticated;

