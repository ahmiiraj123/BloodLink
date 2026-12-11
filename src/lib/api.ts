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
  activation_status?: 'incomplete' | 'pending_verification' | 'active' | 'suspended';
  blood_group_verified?: boolean;
  linked_hospital_id?: string | null;
  donor_visibility?: 'hidden' | 'hospitals_only' | 'all_users';
  allow_in_app_contact?: boolean;
};
export type Hospital = { id: string; name: string; address: string; postcode: string; area: string; status: string; };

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

async function flushNotificationQueues() {
  try {
    const client = requireBackend();
    const { data: { session } } = await client.auth.getSession();
    if (!session) return;
    for (let batch = 0; batch < 10; batch += 1) {
      const [emailResult, pushResult] = await Promise.all([
        client.functions.invoke('bloodlink-email-dispatcher', { body: { limit: 10 } }),
        client.functions.invoke('bloodlink-push-dispatcher', { body: { limit: 10 } }),
      ]);
      if ((Number(emailResult.data?.claimed) || 0) < 10 && (Number(pushResult.data?.claimed) || 0) < 10) break;
    }
  } catch (error) {
    // The primary action should succeed even if an external notification provider is not configured.
    console.warn('BloodLink notification dispatch is pending configuration or retry.', error);
  }
}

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
    .select('id, display_name, blood_group, area, is_available, contact_opt_in, activation_status, blood_group_verified, linked_hospital_id, donor_visibility, allow_in_app_contact')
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
  donor_visibility?: 'hidden' | 'hospitals_only' | 'all_users';
  allow_in_app_contact?: boolean;
}) {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in to save your donor profile.');
  const payload = { ...profile, donor_visibility: profile.donor_visibility ?? (profile.contact_opt_in ? 'all_users' : 'hidden'), allow_in_app_contact: profile.allow_in_app_contact ?? true, updated_at: new Date().toISOString() };
  const { data: existing, error: readError } = await client.from('profiles')
    .select('id').eq('id', authData.user.id).maybeSingle();
  if (readError) throw readError;
  const write = existing
    ? await client.from('profiles').update(payload).eq('id', authData.user.id)
    : await client.from('profiles').insert({ id: authData.user.id, ...payload });
  if (write.error) throw write.error;
  const { data, error } = await client.from('profiles')
    .select('id, display_name, blood_group, area, is_available, contact_opt_in, activation_status, blood_group_verified, linked_hospital_id, donor_visibility, allow_in_app_contact')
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
  const { data: profile, error: profileError } = await client.from('profiles').select('linked_hospital_id').eq('id', authData.user.id).maybeSingle();
  if (profileError) throw profileError;
  const { data: activated, error: activationError } = await client.rpc('is_fully_activated');
  if (activationError) throw activationError;
  if (!activated) throw new Error('Activate your account and link an active hospital before submitting a blood request.');
  const { data, error } = await client.rpc('create_blood_request', {
    p_blood_group: input.blood_group,
    p_area: input.area.trim(),
    p_hospital_id: profile?.linked_hospital_id ?? null,
    p_hospital_name: input.hospital_name?.trim() || null,
    p_details: input.details?.trim() || null,
    p_reason: input.details?.trim() || null,
  });
  if (error) throw error;
  await flushNotificationQueues();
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
 
export async function getActiveHospitals(): Promise<Hospital[]> {
  const { data, error } = await requireBackend().from('hospitals')
    .select('id,name,address,postcode,area,status').eq('status','active').order('name').limit(100);
  if (error) throw error;
  return (data ?? []) as Hospital[];
}
export async function linkMyHospital(hospitalId: string) {
  const { error } = await requireBackend().rpc('link_my_hospital', { p_hospital_id: hospitalId });
  if (error) throw error;
}
export async function activateMyProfile() {
  const { error } = await requireBackend().rpc('activate_my_profile');
  if (error) throw error;
}
export async function registerHospital(input: {name:string;address:string;postcode:string;area:string;phone?:string;email?:string;professional_registration_number:string}) {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in first.');
  const { data: hospital, error } = await client.from('hospitals').insert({
    name: input.name.trim(), address: input.address.trim(), postcode: input.postcode.trim(),
    area: input.area.trim(), phone: input.phone?.trim() || null, email: input.email?.trim() || null,
    created_by: authData.user.id, status: 'pending_review',
  }).select('id').single();
  if (error) throw error;
  const { error: membershipError } = await client.from('hospital_memberships').insert({
    hospital_id: hospital.id, user_id: authData.user.id,
    professional_registration_number: input.professional_registration_number.trim(),
    membership_role: 'doctor', status: 'pending_review',
  });
  if (membershipError) throw membershipError;
  return hospital.id as string;
}
export async function requestDoctorAccess(hospitalId: string, registrationNumber: string) {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in first.');
  const { error } = await client.from('hospital_memberships').insert({
    hospital_id: hospitalId, user_id: authData.user.id,
    professional_registration_number: registrationNumber.trim(),
    membership_role: 'doctor', status: 'pending_review',
  });
  if (error) throw error;
}

export async function registerPushDeviceToken(expoPushToken: string, deviceLabel?: string) {
  const client = requireBackend();
  const { data: authData, error: authError } = await client.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in before registering push notifications.');
  const { error } = await client.from('push_device_tokens').upsert({
    user_id: authData.user.id,
    expo_push_token: expoPushToken,
    device_label: deviceLabel ?? 'mobile device',
    enabled: true,
    updated_at: new Date().toISOString(),
  }, { onConflict: 'expo_push_token' });
  if (error) throw error;
}
