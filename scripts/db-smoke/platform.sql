-- Minimal local equivalents of the Supabase-owned primitives BloodLink uses.
-- Never apply this fixture to a hosted or existing database.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create schema storage;
grant usage on schema auth, storage to anon, authenticated, service_role;
create table auth.users (
  id uuid primary key,
  email text not null unique,
  email_confirmed_at timestamptz,
  banned_until timestamptz,
  created_at timestamptz not null default now()
);
create table auth.sessions (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  not_after timestamptz
);
create function auth.jwt() returns jsonb language sql stable
  as $$ select coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,'{}'::jsonb) $$;
create function auth.uid() returns uuid language sql stable
  as $$ select (auth.jwt()->>'sub')::uuid $$;
create table storage.buckets (id text primary key, name text not null, public boolean, file_size_limit bigint, allowed_mime_types text[]);
create table storage.objects (id uuid primary key default gen_random_uuid(), bucket_id text references storage.buckets(id), name text not null);
alter table storage.objects enable row level security;
grant select, insert, delete on storage.objects to authenticated;
-- Hosted Supabase's platform helper is referenced by a historical REVOKE.
create function public.rls_auto_enable() returns event_trigger language plpgsql as $$ begin end $$;
