-- Recovered from applied Supabase migration history.
-- Version: 20261211160443
-- Name: bloodlink_patient_document_storage_and_sharing


insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('health-records','health-records',false,20971520,array['application/pdf','image/jpeg','image/png'])
on conflict(id) do update set public=false,file_size_limit=20971520,allowed_mime_types=array['application/pdf','image/jpeg','image/png'];

create table if not exists public.patient_documents (
 id uuid primary key default gen_random_uuid(), patient_id uuid not null references auth.users(id) on delete cascade,
 object_path text not null unique, file_name text not null, content_type text not null,
 file_size_bytes bigint not null check(file_size_bytes between 1 and 20971520),
 category text not null default 'medical_report' check(category in ('medical_report','referral','discharge_summary','scan','prescription','vaccination','other')),
 source_type text not null default 'patient_reported' check(source_type in ('patient_reported','clinician_recorded','imported')),
 uploaded_by uuid not null references auth.users(id), created_at timestamptz not null default now()
);
alter table public.patient_documents enable row level security;
drop policy if exists patient_documents_read on public.patient_documents;
create policy patient_documents_read on public.patient_documents for select to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false) or exists(select 1 from public.health_record_shares s where s.patient_id=patient_documents.patient_id and s.revoked_at is null and s.expires_at>now() and 'documents'=any(s.scopes) and public.can_manage_hospital(s.hospital_id)));
drop policy if exists patient_documents_insert on public.patient_documents;
create policy patient_documents_insert on public.patient_documents for insert to authenticated with check(patient_id=(select auth.uid()) and uploaded_by=(select auth.uid()));
drop policy if exists patient_documents_delete on public.patient_documents;
create policy patient_documents_delete on public.patient_documents for delete to authenticated using(patient_id=(select auth.uid()) or coalesce(public.is_admin(),false));
grant select,insert,delete on public.patient_documents to authenticated;

drop policy if exists health_records_storage_read on storage.objects;
create policy health_records_storage_read on storage.objects for select to authenticated
using(bucket_id='health-records' and (
 split_part(name,'/',1)=(select auth.uid())::text
 or coalesce(public.is_admin(),false)
 or exists(select 1 from public.health_record_shares s where s.patient_id::text=split_part(name,'/',1) and s.revoked_at is null and s.expires_at>now() and 'documents'=any(s.scopes) and public.can_manage_hospital(s.hospital_id))
));
drop policy if exists health_records_storage_insert on storage.objects;
create policy health_records_storage_insert on storage.objects for insert to authenticated
with check(bucket_id='health-records' and split_part(name,'/',1)=(select auth.uid())::text);
drop policy if exists health_records_storage_delete on storage.objects;
create policy health_records_storage_delete on storage.objects for delete to authenticated
using(bucket_id='health-records' and (split_part(name,'/',1)=(select auth.uid())::text or coalesce(public.is_admin(),false)));

alter table public.health_record_shares alter column scopes set default array['summary','allergies','medications','conditions','encounters','test_results','documents']::text[];
create or replace function public.grant_health_record_share(p_hospital_id uuid,p_scopes text[],p_days int default 30)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare sid uuid; daysv int;
begin
 if auth.uid() is null then raise exception 'Sign in required'; end if;
 if not exists(select 1 from public.hospitals where id=p_hospital_id and status='active') then raise exception 'Choose an active hospital'; end if;
 if coalesce(array_length(p_scopes,1),0)=0 or exists(select 1 from unnest(p_scopes) x where x not in ('summary','conditions','allergies','medications','encounters','test_results','documents')) then raise exception 'Invalid sharing scope'; end if;
 daysv:=greatest(1,least(coalesce(p_days,30),365));
 insert into public.health_record_shares(patient_id,hospital_id,scopes,expires_at,granted_by) values(auth.uid(),p_hospital_id,p_scopes,now()+make_interval(days=>daysv),auth.uid()) returning id into sid;
 insert into public.health_access_audit(patient_id,actor_id,hospital_id,action,reason) values(auth.uid(),auth.uid(),p_hospital_id,'share_granted','Patient granted time-limited access');
 return sid;
end $$;
revoke all on function public.grant_health_record_share(uuid,text[],int) from public,anon;
grant execute on function public.grant_health_record_share(uuid,text[],int) to authenticated;

