-- Recovered from the applied Supabase migration history.
-- Version: 20261211134936
-- Name: bloodlink_initial_schema

-- BloodLink initial database schema
create extension if not exists pgcrypto;

create type public.blood_group as enum ('A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-');
create type public.request_status as enum ('pending_review', 'approved', 'fulfilled', 'closed', 'rejected');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 80),
  blood_group public.blood_group,
  area text not null check (char_length(area) between 1 and 120),
  is_available boolean not null default false,
  contact_opt_in boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.blood_requests (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references auth.users(id) on delete cascade,
  blood_group public.blood_group not null,
  area text not null check (char_length(area) between 1 and 120),
  hospital_name text check (hospital_name is null or char_length(hospital_name) <= 160),
  details text check (details is null or char_length(details) <= 1000),
  status public.request_status not null default 'pending_review',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index profiles_donor_search_idx on public.profiles (blood_group, area) where is_available = true and contact_opt_in = true;
create index blood_requests_status_created_idx on public.blood_requests (status, created_at desc);
create index blood_requests_requester_created_idx on public.blood_requests (requester_id, created_at desc);

alter table public.profiles enable row level security;
alter table public.blood_requests enable row level security;

create policy "Donor directory is visible to signed-in users"
on public.profiles for select to authenticated
using (contact_opt_in = true or id = auth.uid());

create policy "Users create own profile"
on public.profiles for insert to authenticated
with check (id = auth.uid());

create policy "Users update own profile"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (id = auth.uid());

create policy "View own or approved requests"
on public.blood_requests for select to authenticated
using (requester_id = auth.uid() or status = 'approved');

create policy "Users create own requests for review"
on public.blood_requests for insert to authenticated
with check (requester_id = auth.uid() and status = 'pending_review');

create policy "Owners update own pending requests"
on public.blood_requests for update to authenticated
using (requester_id = auth.uid() and status = 'pending_review')
with check (requester_id = auth.uid() and status = 'pending_review');

-- Only trusted server/admin operations should change moderation status.
