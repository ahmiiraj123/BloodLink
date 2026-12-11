-- Recovered from applied Supabase migration history.
-- Version: 20261211160619
-- Name: bloodlink_hospital_registration_references

alter table public.hospitals add column if not exists registration_authority text; alter table public.hospitals add column if not exists registration_reference text;
