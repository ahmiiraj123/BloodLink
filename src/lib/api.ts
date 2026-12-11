import type { User } from '@supabase/supabase-js';
import { isSupabaseConfigured, supabase } from './supabase';

export type BloodGroup = 'A+' | 'A-' | 'B+' | 'B-' | 'AB+' | 'AB-' | 'O+' | 'O-';
export type RequestStatus = 'pending_review' | 'approved' | 'fulfilled' | 'closed' | 'rejected';

export type DonorProfile = {
  id: string;
  display_name: string;
  blood_group: BloodGroup | null;
  area: string;
  is_available: boolean;
  contact_opt_in: boolean;
};

export type BloodRequest = {
  id: string;
  requester_id: string;
  blood_group: BloodGroup;
  area: string;
  hospital_name: string | null;
  details: string | null;
  status: RequestStatus;
  created_at: string;
};

function requireBackend() {
  if (!isSupabaseConfigured || !supabase) throw new Error('The secure backend has not been configured yet.');
  return supabase;
}

export async function getCurrentUser(): Promise<User | null> {
  const client = requireBackend();
  const { data, error } = await client.auth.getUser();
  if (error && error.name !== 'AuthSessionMissingError') throw error;
  return data.user;
}

export async function signInWithEmail(email: string, password: string) {
  const { data, error } = await requireBackend().auth.signInWithPassword({ email: email.trim(), password });
  if (error) throw error;
  return data;
}

export async function registerWithEmail(email: string, password: string) {
  const { data, error } = await requireBackend().auth.signUp({ email: email.trim(), password, options: { emailRedirectTo: 'https://ahmiiraj123.github.io/BloodLink/' } });
  if (error) throw error;
  return data;
}

export async function signOut() {
  const { error } = await requireBackend().auth.signOut();
  if (error) throw error;
}

export async function getMyProfile(): Promise<DonorProfile | null> {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) return null;
  const { data, error } = await client.from('profiles')
    .select('id, display_name, blood_group, area, is_available, contact_opt_in')
    .eq('id', authData.user.id).maybeSingle();
  if (error) throw error;
  return data as DonorProfile | null;
}

export async function saveDonorProfile(profile: {
  display_name: string;
  blood_group: BloodGroup | null;
  area: string;
  is_available: boolean;
  contact_opt_in: boolean;
}) {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in to save your donor profile.');
  const payload = { ...profile, updated_at: new Date().toISOString() };
  const { data: existing, error: readError } = await client.from('profiles')
    .select('id').eq('id', authData.user.id).maybeSingle();
  if (readError) throw readError;
  const write = existing
    ? await client.from('profiles').update(payload).eq('id', authData.user.id)
    : await client.from('profiles').insert({ id: authData.user.id, ...payload });
  if (write.error) throw write.error;
  const { data, error } = await client.from('profiles')
    .select('id, display_name, blood_group, area, is_available, contact_opt_in')
    .eq('id', authData.user.id).single();
  if (error) throw error;
  return data as DonorProfile;
}

export async function findAvailableDonors(filters: { blood_group?: BloodGroup; area?: string }) {
  const client = requireBackend();
  let query = client.from('profiles')
    .select('id, display_name, blood_group, area, is_available, contact_opt_in')
    .eq('contact_opt_in', true).eq('is_available', true);
  if (filters.blood_group) query = query.eq('blood_group', filters.blood_group);
  if (filters.area?.trim()) query = query.ilike('area', `%${filters.area.trim().replace(/[%_]/g, '')}%`);
  const { data, error } = await query.order('area').limit(50);
  if (error) throw error;
  return (data ?? []) as DonorProfile[];
}

export async function createBloodRequest(input: {
  blood_group: BloodGroup;
  area: string;
  hospital_name?: string;
  details?: string;
}) {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in before submitting a blood request.');
  const { data, error } = await client.from('blood_requests').insert({
    requester_id: authData.user.id,
    blood_group: input.blood_group,
    area: input.area.trim(),
    hospital_name: input.hospital_name?.trim() || null,
    details: input.details?.trim() || null,
  }).select('id, requester_id, blood_group, area, hospital_name, details, status, created_at').single();
  if (error) throw error;
  return data as BloodRequest;
}

export async function getMyBloodRequests() {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) return [];
  const { data, error } = await client.from('blood_requests')
    .select('id, requester_id, blood_group, area, hospital_name, details, status, created_at')
    .eq('requester_id', authData.user.id).order('created_at', { ascending: false }).limit(50);
  if (error) throw error;
  return (data ?? []) as BloodRequest[];
}
