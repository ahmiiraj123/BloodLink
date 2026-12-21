-- Prototype only. Do not place this file in the production migration folder.
create table private.bloodlink_record_handoffs (
 id uuid primary key default gen_random_uuid(),
 patient_id uuid not null references auth.users(id) on delete cascade,
 code_digest bytea not null unique,
 scopes text[] not null,
 grant_days integer not null check(grant_days between 1 and 30),
 scan_expires_at timestamptz not null default now()+interval '10 minutes',
 claimed_hospital_id uuid references public.hospitals(id),
 claimed_by uuid references auth.users(id),
 approved_share_id uuid references public.health_record_shares(id),
 cancelled_at timestamptz
);
alter table private.bloodlink_record_handoffs enable row level security;
revoke all on private.bloodlink_record_handoffs from public,anon,authenticated;
create index bloodlink_record_handoffs_patient_idx on private.bloodlink_record_handoffs(patient_id,scan_expires_at);

create function public.create_bloodlink_record_handoff(p_scopes text[],p_days integer)
returns table(handoff_id uuid, code text, scan_expires_at timestamptz)
language plpgsql security definer set search_path='' as $$
declare token text; h private.bloodlink_record_handoffs;
begin
 if not private.bloodlink_session_current() then raise exception using errcode='42501',message='Sign in again.';end if;
 if p_days is null or p_days not between 1 and 30 or coalesce(cardinality(p_scopes),0) not between 1 and 6
  or exists(select 1 from unnest(p_scopes) as x(scope) where x.scope is null or x.scope not in ('summary','allergies','medications','conditions','encounters','test_results'))
 then raise exception using errcode='22023',message='Choose supported record categories and a duration from 1 to 30 days.';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text,831290));
 if (select count(*) from private.bloodlink_record_handoffs q where q.patient_id=auth.uid() and q.scan_expires_at>now() and q.cancelled_at is null and q.approved_share_id is null)>=5 then
   raise exception using errcode='54000',message='Cancel an unused code or let it expire.';end if;
 token:=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');
 insert into private.bloodlink_record_handoffs(patient_id,code_digest,scopes,grant_days)
 values(auth.uid(),sha256(convert_to(token,'UTF8')),p_scopes,p_days) returning * into h;
 return query select h.id,token,h.scan_expires_at;
end $$;

create function public.claim_bloodlink_record_handoff(p_code text,p_hospital_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare h uuid;
begin
 if p_hospital_id is null or (auth.jwt()->>'aal') is distinct from 'aal2' or
 not private.bloodlink_session_current() or not private.bloodlink_manage_role_queue(p_hospital_id) then
  raise exception using errcode='42501',message='Verified hospital staff must sign in with MFA.';end if;
 if p_code is null or p_code !~ '^[a-f0-9]{64}$' then raise exception using errcode='22023',message='This code is not available.';end if;
 update private.bloodlink_record_handoffs q set claimed_hospital_id=p_hospital_id,claimed_by=auth.uid()
 where q.code_digest=sha256(convert_to(p_code,'UTF8')) and q.patient_id<>auth.uid()
  and q.scan_expires_at>now() and q.claimed_hospital_id is null and q.cancelled_at is null
  and exists(select 1 from public.hospitals where id=p_hospital_id and status='active')
 returning q.id into h;
 if h is null then raise exception using errcode='22023',message='This code is not available.';end if;
 return h;
end $$;

create function public.list_my_bloodlink_record_handoffs()
returns table(handoff_id uuid, hospital_name text, scopes text[], grant_days integer,
 scan_expires_at timestamptz, approved_share_id uuid)
language sql stable security definer set search_path='' as $$
 select q.id,h.name,q.scopes,q.grant_days,q.scan_expires_at,q.approved_share_id
 from private.bloodlink_record_handoffs q left join public.hospitals h on h.id=q.claimed_hospital_id
 where private.bloodlink_session_current() and q.patient_id=auth.uid() and q.cancelled_at is null
 and (q.scan_expires_at>now() or q.approved_share_id is not null)
 order by q.scan_expires_at desc limit 50
$$;

create function public.approve_bloodlink_record_handoff(p_handoff_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare q private.bloodlink_record_handoffs; shared_id uuid;
begin
 if not private.bloodlink_session_current() then raise exception using errcode='42501',message='Sign in again.';end if;
 select * into q from private.bloodlink_record_handoffs h where h.id=p_handoff_id
   and h.patient_id=auth.uid() and h.scan_expires_at>now() and h.cancelled_at is null for update;
 if not found or q.claimed_hospital_id is null then raise exception using errcode='22023',message='No valid hospital claim to approve.';end if;
 if q.approved_share_id is not null then return q.approved_share_id;end if;
 -- Recheck current hospital status and the claimant's membership before granting.
 if not exists(select 1 from public.hospitals h where h.id=q.claimed_hospital_id and h.status='active'
   and (h.created_by=q.claimed_by or exists(select 1 from public.hospital_memberships m where m.hospital_id=h.id
      and m.user_id=q.claimed_by and m.membership_role='hospital_admin' and m.status='active'))) then
   raise exception using errcode='42501',message='The claiming hospital is no longer authorised.';end if;
 shared_id:=public.grant_health_record_share(q.claimed_hospital_id,q.scopes,q.grant_days);
 update private.bloodlink_record_handoffs set approved_share_id=shared_id where id=q.id;
 return shared_id;
end $$;

create function public.cancel_bloodlink_record_handoff(p_handoff_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare q private.bloodlink_record_handoffs;
begin
 if not private.bloodlink_session_current() then raise exception using errcode='42501',message='Sign in again.';end if;
 select * into q from private.bloodlink_record_handoffs h where h.id=p_handoff_id and h.patient_id=auth.uid() for update;
 if not found then return false;end if;
 if q.cancelled_at is not null then return true;end if;
 if q.approved_share_id is not null then perform public.revoke_health_record_share(q.approved_share_id);end if;
 update private.bloodlink_record_handoffs set cancelled_at=now() where id=q.id;
 return true;
end $$;

revoke all on function public.create_bloodlink_record_handoff(text[],integer),public.claim_bloodlink_record_handoff(text,uuid),
 public.list_my_bloodlink_record_handoffs(),public.approve_bloodlink_record_handoff(uuid),public.cancel_bloodlink_record_handoff(uuid) from public,anon;
grant execute on function public.create_bloodlink_record_handoff(text[],integer),public.claim_bloodlink_record_handoff(text,uuid),
 public.list_my_bloodlink_record_handoffs(),public.approve_bloodlink_record_handoff(uuid),public.cancel_bloodlink_record_handoff(uuid) to authenticated;
