import React, { useCallback, useEffect, useState } from 'react';
import { ActivityIndicator, Linking, Platform, SafeAreaView, ScrollView, StatusBar, StyleSheet, Switch, Text, TextInput, TouchableOpacity, View } from 'react-native';
import { StatusBar as ExpoStatusBar } from 'expo-status-bar';
import type { User } from '@supabase/supabase-js';
import * as Notifications from 'expo-notifications';
import { WebView } from 'react-native-webview';
import {
  BloodGroup, BloodRequest, DonorProfile, createBloodRequest, findAvailableDonors,
  activateMyProfile, getActiveHospitals, getCurrentUser, getMyBloodRequests, getMyProfile, Hospital, linkMyHospital, registerHospital, registerWithEmail, saveDonorProfile,
  signInWithEmail, signOut, registerPushDeviceToken,
} from './src/lib/api';

type Tab = 'Home' | 'Find donors' | 'Requests' | 'Profile' | 'Hospitals' | 'Health';
const bloodGroups: BloodGroup[] = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

export default function App() {
  const [tab, setTab] = useState<Tab>('Home');
  const [user, setUser] = useState<User | null>(null);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');
  const [errorMessage, setErrorMessage] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [authMode, setAuthMode] = useState<'signIn' | 'register'>('register');
  const [query, setQuery] = useState('');
  const [group, setGroup] = useState<BloodGroup | 'All'>('All');
  const [donors, setDonors] = useState<DonorProfile[]>([]);
  const [requests, setRequests] = useState<BloodRequest[]>([]);
  const [profileName, setProfileName] = useState('');
  const [profileGroup, setProfileGroup] = useState<BloodGroup | ''>('');
  const [profileArea, setProfileArea] = useState('');
  const [available, setAvailable] = useState(false);
  const [contactOptIn, setContactOptIn] = useState(false);
  const [requestGroup, setRequestGroup] = useState<BloodGroup>('O-');
  const [requestArea, setRequestArea] = useState('');
  const [requestHospital, setRequestHospital] = useState('');
  const [requestDetails, setRequestDetails] = useState('');
  const [hospitals, setHospitals] = useState<Hospital[]>([]);
  const [selectedHospitalId, setSelectedHospitalId] = useState('');
  const [linkedHospitalId, setLinkedHospitalId] = useState<string | null>(null);
  const [activationStatus, setActivationStatus] = useState('incomplete');
  const [bloodGroupVerified, setBloodGroupVerified] = useState(false);
  const [hospitalName, setHospitalName] = useState('');
  const [hospitalAddress, setHospitalAddress] = useState('');
  const [hospitalPostcode, setHospitalPostcode] = useState('');
  const [hospitalArea, setHospitalArea] = useState('');
  const [doctorRegistration, setDoctorRegistration] = useState('');
  const [visibility, setVisibility] = useState<'hidden' | 'hospitals_only' | 'all_users'>('hidden');
  const [allowInAppContact, setAllowInAppContact] = useState(true);

  const notify = (text: string, isError = false) => {
    setMessage(isError ? '' : text);
    setErrorMessage(isError ? text : '');
  };

  const loadProfile = useCallback(async () => {
    const profile = await getMyProfile();
    if (profile) {
      setProfileName(profile.display_name);
      setProfileGroup(profile.blood_group ?? '');
      setProfileArea(profile.area);
      setAvailable(profile.is_available);
      setContactOptIn(profile.contact_opt_in);
      setLinkedHospitalId(profile.linked_hospital_id ?? null);
      setActivationStatus(profile.activation_status ?? 'incomplete');
      setBloodGroupVerified(!!profile.blood_group_verified);
      setVisibility(profile.donor_visibility ?? (profile.contact_opt_in ? 'all_users' : 'hidden'));
      setAllowInAppContact(profile.allow_in_app_contact !== false);
    }
  }, []);
  const loadHospitals = useCallback(async () => {
    setHospitals(await getActiveHospitals());
  }, []);

  const loadDonors = useCallback(async () => {
    if (!user) { setDonors([]); return; }
    try {
      setDonors(await findAvailableDonors({
        ...(group !== 'All' ? { blood_group: group } : {}),
        area: query,
      }));
    } catch (e) { notify(e instanceof Error ? e.message : 'Could not load donors.', true); }
  }, [user, group, query]);

  const loadRequests = useCallback(async () => {
    if (!user) { setRequests([]); return; }
    try { setRequests(await getMyBloodRequests()); }
    catch (e) { notify(e instanceof Error ? e.message : 'Could not load requests.', true); }
  }, [user]);

  useEffect(() => {
    let active = true;
    (async () => {
      try {
        const current = await getCurrentUser();
        if (!active) return;
        setUser(current);
        if (current) {
          try {
            const profile = await getMyProfile();
            if (profile && active) {
              setProfileName(profile.display_name);
              setProfileGroup(profile.blood_group ?? '');
              setProfileArea(profile.area);
              setAvailable(profile.is_available);
              setContactOptIn(profile.contact_opt_in);
              setLinkedHospitalId(profile.linked_hospital_id ?? null);
              setActivationStatus(profile.activation_status ?? 'incomplete');
              setBloodGroupVerified(!!profile.blood_group_verified);
              setVisibility(profile.donor_visibility ?? (profile.contact_opt_in ? 'all_users' : 'hidden'));
              setAllowInAppContact(profile.allow_in_app_contact !== false);
            }
            if (active) await loadHospitals();
          } catch (e) { if (active) notify(e instanceof Error ? e.message : 'Could not load your profile or hospitals.', true); }
        }
      } catch (e) {
        if (active) notify(e instanceof Error ? e.message : 'Could not connect to the backend.', true);
      } finally { if (active) setLoading(false); }
    })();
    return () => { active = false; };
  }, [loadHospitals]);

  useEffect(() => {
    if (!user || Platform.OS === 'web') return;
    let cancelled = false;
    (async () => {
      try {
        const current = await Notifications.getPermissionsAsync();
        let status = current.status;
        if (status !== 'granted') status = (await Notifications.requestPermissionsAsync()).status;
        if (status !== 'granted' || cancelled) return;
        const token = await Notifications.getExpoPushTokenAsync();
        if (!cancelled) await registerPushDeviceToken(token.data, Platform.OS);
      } catch (e) {
        // Push registration is best-effort; app use must not be blocked by OS/EAS push setup.
        console.warn('Push notification registration unavailable', e);
      }
    })();
    return () => { cancelled = true; };
  }, [user]);

  useEffect(() => { if (user && tab === 'Find donors') void loadDonors(); }, [user, tab, loadDonors]);
  useEffect(() => { if (user && tab === 'Hospitals') void loadHospitals(); }, [user, tab, loadHospitals]);
  useEffect(() => { if (user && tab === 'Requests') void loadRequests(); }, [user, tab, loadRequests]);

  const runAction = async (action: () => Promise<void>) => {
    setBusy(true); notify('');
    try { await action(); }
    catch (e) { notify(e instanceof Error ? e.message : 'Something went wrong. Please try again.', true); }
    finally { setBusy(false); }
  };

  const handleAuth = () => runAction(async () => {
    if (!email.trim() || !password) throw new Error('Enter your email and password.');
    if (password.length < 6) throw new Error('Use a password with at least 6 characters.');
    if (authMode === 'register') {
      const result = await registerWithEmail(email, password);
      if (result.user && !result.session) {
        notify('Account created. Check your email to confirm your address, then sign in.');
        setAuthMode('signIn');
        return;
      }
      setUser(result.user);
      notify('Your account is ready. Complete your donor profile when you are comfortable.');
    } else {
      const result = await signInWithEmail(email, password);
      setUser(result.user);
      await loadProfile();
      await loadHospitals();
      notify('Signed in successfully.');
    }
  });

  const handleSaveProfile = () => runAction(async () => {
    if (!profileName.trim() || !profileArea.trim()) throw new Error('Enter your display name and general area.');
    const saved = await saveDonorProfile({
      display_name: profileName.trim(),
      blood_group: profileGroup || null,
      area: profileArea.trim(),
      is_available: available,
      contact_opt_in: contactOptIn,
      donor_visibility: contactOptIn ? visibility : 'hidden',
      allow_in_app_contact: allowInAppContact,
    });
    setProfileName(saved.display_name);
    setActivationStatus(saved.activation_status ?? activationStatus);
    setBloodGroupVerified(!!saved.blood_group_verified);
    notify('Profile saved. Your blood group is not searchable until an approved hospital verifies it.');
  });

  const handleCreateRequest = () => runAction(async () => {
    if (!requestArea.trim()) throw new Error('Enter the area or postcode for this request.');
    await createBloodRequest({
      blood_group: requestGroup,
      area: requestArea.trim(),
      hospital_name: requestHospital.trim() || undefined,
      details: requestDetails.trim() || undefined,
    });
    setRequestArea(''); setRequestHospital(''); setRequestDetails('');
    await loadRequests();
    notify('Request submitted for review. It is not an emergency service.');
  });


  const handleLinkHospital = (hospitalId: string) => runAction(async () => {
    await linkMyHospital(hospitalId);
    setLinkedHospitalId(hospitalId);
    await loadProfile();
    notify('Hospital linked. Activate your account to submit blood requests.');
  });
  const handleActivateProfile = () => runAction(async () => {
    await activateMyProfile();
    await loadProfile();
    notify('Your account is active. Donor blood-group verification is a separate step.');
  });
  const handleRegisterHospital = () => runAction(async () => {
    if (!hospitalName.trim() || !hospitalAddress.trim() || !hospitalPostcode.trim() || !hospitalArea.trim() || !doctorRegistration.trim()) {
      throw new Error('Enter hospital details and your professional registration number.');
    }
    await registerHospital({ name: hospitalName, address: hospitalAddress, postcode: hospitalPostcode, area: hospitalArea, professional_registration_number: doctorRegistration });
    setHospitalName(''); setHospitalAddress(''); setHospitalPostcode(''); setHospitalArea(''); setDoctorRegistration('');
    await loadHospitals();
    notify('Hospital and doctor application submitted. Both require administrator verification.');
  });
  const Header = ({ eyebrow, title, subtitle }: { eyebrow: string; title: string; subtitle: string }) => (
    <View style={styles.header}><Text style={styles.eyebrow}>{eyebrow.toUpperCase()}</Text><Text style={styles.title}>{title}</Text><Text style={styles.subtitle}>{subtitle}</Text></View>
  );
  const PrimaryButton = ({ label, onPress }: { label: string; onPress: () => void }) => (
    <TouchableOpacity accessibilityRole="button" disabled={busy} style={[styles.primaryButton, busy && styles.disabled]} onPress={onPress}>
      {busy ? <ActivityIndicator color="#FFFFFF" /> : <Text style={styles.primaryButtonText}>{label}</Text>}
    </TouchableOpacity>
  );
  const Notice = ({ title, children }: { title: string; children: string }) => (
    <View style={styles.notice}><Text style={styles.noticeTitle}>{title}</Text><Text style={styles.noticeText}>{children}</Text></View>
  );
  const AuthCard = () => (
    <View style={styles.formCard}>
      <Text style={styles.cardTitle}>{authMode === 'register' ? 'Create your account' : 'Welcome back'}</Text>
      <Text style={styles.muted}>Your account protects your profile and blood requests.</Text>
      <Text style={styles.fieldLabel}>Email address</Text>
      <TextInput style={styles.input} autoCapitalize="none" keyboardType="email-address" autoComplete="email" value={email} onChangeText={setEmail} placeholder="you@example.com" placeholderTextColor="#8B939F" />
      <Text style={styles.fieldLabel}>Password</Text>
      <TextInput style={styles.input} secureTextEntry autoComplete={authMode === 'register' ? 'new-password' : 'current-password'} value={password} onChangeText={setPassword} placeholder="At least 6 characters" placeholderTextColor="#8B939F" />
      <PrimaryButton label={authMode === 'register' ? 'Create account' : 'Sign in'} onPress={handleAuth} />
      <TouchableOpacity style={styles.textButton} onPress={() => { setAuthMode(authMode === 'register' ? 'signIn' : 'register'); notify(''); }}>
        <Text style={styles.textButtonText}>{authMode === 'register' ? 'Already registered? Sign in' : 'New to BloodLink? Create an account'}</Text>
      </TouchableOpacity>
    </View>
  );

  const renderHome = () => (
    <>
      <View style={styles.hero}>
        <View style={styles.logoMark}><Text style={styles.logoMarkText}>B</Text></View>
        <Text style={styles.heroKicker}>GIVE BLOOD. HELP SOMEONE.</Text>
        <Text style={styles.heroTitle}>One community.{'\n'}Many lives.</Text>
        <Text style={styles.heroText}>Connect with donors and people coordinating a blood request in your area.</Text>
        <PrimaryButton label={user ? 'Find blood donors' : 'Get started'} onPress={() => setTab(user ? 'Find donors' : 'Profile')} />
      </View>
      <Notice title="Need blood urgently?">Contact your hospital team or call 999 in a life-threatening emergency. BloodLink is not an emergency service.</Notice>
      <Text style={styles.sectionTitle}>What would you like to do?</Text>
      <View style={styles.actionGrid}>
        <TouchableOpacity style={styles.actionCard} onPress={() => setTab(user ? 'Find donors' : 'Profile')}><Text style={styles.actionIcon}>＋</Text><Text style={styles.actionTitle}>Find donors</Text><Text style={styles.actionText}>Search opted-in donors by blood group and area.</Text></TouchableOpacity>
        <TouchableOpacity style={styles.actionCard} onPress={() => setTab(user ? 'Requests' : 'Profile')}><Text style={styles.actionIcon}>♡</Text><Text style={styles.actionTitle}>Request blood</Text><Text style={styles.actionText}>Submit a request for review.</Text></TouchableOpacity>
      </View>
      <Notice title="Use BloodLink responsibly">Donor availability does not guarantee eligibility or compatibility. Always follow NHS Blood and Transplant and hospital guidance.</Notice>
    </>
  );

  const renderFindDonors = () => (
    <>
      <Header eyebrow="Community directory" title="Find donors" subtitle="Search profiles shared by registered donors who have opted in to appear in the directory." />
      {!user ? <AuthCard /> : <>
        <TextInput style={styles.input} placeholder="Search area (e.g. Ilford)" placeholderTextColor="#8B939F" value={query} onChangeText={setQuery} />
        <Text style={styles.fieldLabel}>Blood group</Text>
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.chipRow}>
          {(['All', ...bloodGroups] as const).map((item) => <TouchableOpacity key={item} onPress={() => setGroup(item)} style={[styles.chip, group === item && styles.chipSelected]}><Text style={[styles.chipText, group === item && styles.chipTextSelected]}>{item}</Text></TouchableOpacity>)}
        </ScrollView>
        <TouchableOpacity style={styles.refreshButton} onPress={() => void loadDonors()}><Text style={styles.textButtonText}>Refresh donor results</Text></TouchableOpacity>
        {donors.length ? donors.map((donor) => <View key={donor.id} style={styles.donorCard}><View style={styles.bloodBadge}><Text style={styles.bloodBadgeText}>{donor.blood_group ?? '?'}</Text></View><View style={styles.donorInfo}><Text style={styles.cardTitle}>{donor.display_name}</Text><Text style={styles.muted}>{donor.area} area</Text><Text style={styles.availableText}>Opted in · available</Text></View></View>)
          : <View style={styles.emptyState}><Text style={styles.cardTitle}>No matching donors yet</Text><Text style={styles.muted}>Only registered, available donors who opted in appear here. Try another area or blood group.</Text></View>}
        <Notice title="Privacy">Personal phone numbers are not exposed in the donor directory. Contact donors only through a future verified contact workflow.</Notice>
      </>}
    </>
  );

  const renderRequests = () => (
    <>
      <Header eyebrow="Help coordinate care" title="Blood requests" subtitle="Submit a request for review and see your previous submissions." />
      {!user ? <AuthCard /> : <>
        <View style={styles.formCard}>
          <Text style={styles.fieldLabel}>Blood group needed</Text>
          <View style={styles.bloodGrid}>{bloodGroups.map((item) => <TouchableOpacity key={item} onPress={() => setRequestGroup(item)} style={[styles.bloodOption, requestGroup === item && styles.bloodOptionSelected]}><Text style={[styles.bloodOptionText, requestGroup === item && styles.bloodOptionTextSelected]}>{item}</Text></TouchableOpacity>)}</View>
          <Text style={styles.fieldLabel}>Area or postcode</Text><TextInput style={styles.input} placeholder="e.g. Ilford IG1" placeholderTextColor="#8B939F" value={requestArea} onChangeText={setRequestArea} />
          <Text style={styles.fieldLabel}>Hospital (optional)</Text><TextInput style={styles.input} placeholder="Hospital or donation centre" placeholderTextColor="#8B939F" value={requestHospital} onChangeText={setRequestHospital} />
          <Text style={styles.fieldLabel}>Additional details (optional)</Text><TextInput style={[styles.input, styles.multiline]} multiline value={requestDetails} onChangeText={setRequestDetails} placeholder="Do not include patient names, NHS numbers or sensitive medical information." placeholderTextColor="#8B939F" />
          <PrimaryButton label="Submit for review" onPress={handleCreateRequest} />
        </View>
        <Text style={styles.sectionTitle}>Your requests</Text>
        {requests.length ? requests.map((item) => <View key={item.id} style={styles.requestCard}><View style={styles.requestHeading}><Text style={styles.cardTitle}>{item.blood_group} · {item.area}</Text><Text style={styles.status}>{item.status.replace('_', ' ')}</Text></View>{!!item.hospital_name && <Text style={styles.muted}>{item.hospital_name}</Text>}<Text style={styles.muted}>{new Date(item.created_at).toLocaleDateString()}</Text></View>)
          : <View style={styles.emptyState}><Text style={styles.cardTitle}>No requests submitted</Text><Text style={styles.muted}>Requests you submit will appear here.</Text></View>}
        <Notice title="Urgent needs">This app cannot source blood in emergencies. Contact the hospital team or call 999 for a life-threatening emergency.</Notice>
      </>}
    </>
  );


  const renderHospitals = () => (
    <>
      <Header eyebrow="Hospital network" title="Hospitals & activation" subtitle="Link your account to an approved hospital. Only active accounts can submit blood requests." />
      {!user ? <AuthCard /> : <>
        <Notice title="Account status">{'Status: ' + activationStatus + '. ' + (bloodGroupVerified ? 'Your blood group is hospital verified.' : 'Your blood group is not yet verified for donor search.')}</Notice>
        <Text style={styles.sectionTitle}>Verified hospitals</Text>
        {hospitals.length ? hospitals.map((hospital) => (
          <View key={hospital.id} style={styles.requestCard}>
            <Text style={styles.cardTitle}>{hospital.name}</Text>
            <Text style={styles.muted}>{hospital.address}, {hospital.postcode} · {hospital.area}</Text>
            <TouchableOpacity style={styles.refreshButton} onPress={() => { setSelectedHospitalId(hospital.id); void handleLinkHospital(hospital.id); }}>
              <Text style={styles.textButtonText}>{linkedHospitalId === hospital.id ? 'Linked hospital' : 'Link this hospital'}</Text>
            </TouchableOpacity>
          </View>
        )) : <View style={styles.emptyState}><Text style={styles.cardTitle}>No verified hospitals listed yet</Text><Text style={styles.muted}>Hospital listings must be submitted and approved by an administrator.</Text></View>}
        <View style={styles.formCard}>
          <Text style={styles.cardTitle}>Activate your account</Text>
          <Text style={styles.muted}>Complete your profile, link an active hospital, then activate. Your own blood group does not need to be verified to request blood for someone else.</Text>
          <PrimaryButton label="Activate my account" onPress={handleActivateProfile} />
        </View>
        <View style={styles.formCard}>
          <Text style={styles.cardTitle}>Register a hospital / apply as a doctor</Text>
          <Text style={styles.muted}>Use official hospital details and your professional registration. The listing and doctor access remain pending until reviewed.</Text>
          <Text style={styles.fieldLabel}>Hospital name</Text><TextInput style={styles.input} value={hospitalName} onChangeText={setHospitalName} placeholder="Official hospital name" placeholderTextColor="#8B939F" />
          <Text style={styles.fieldLabel}>Full address</Text><TextInput style={styles.input} value={hospitalAddress} onChangeText={setHospitalAddress} placeholder="Street and town" placeholderTextColor="#8B939F" />
          <Text style={styles.fieldLabel}>Postcode</Text><TextInput style={styles.input} value={hospitalPostcode} onChangeText={setHospitalPostcode} placeholder="IG1 1AA" placeholderTextColor="#8B939F" autoCapitalize="characters" />
          <Text style={styles.fieldLabel}>Area</Text><TextInput style={styles.input} value={hospitalArea} onChangeText={setHospitalArea} placeholder="Ilford" placeholderTextColor="#8B939F" />
          <Text style={styles.fieldLabel}>Professional registration number</Text><TextInput style={styles.input} value={doctorRegistration} onChangeText={setDoctorRegistration} placeholder="GMC or relevant registration" placeholderTextColor="#8B939F" />
          <PrimaryButton label="Submit hospital and doctor application" onPress={handleRegisterHospital} />
        </View>
      </>}
    </>
  );

  const renderProfile = () => (
    <>
      <Header eyebrow="Your account" title="Donor profile" subtitle="Manage your account and decide whether your donor profile appears in the directory." />
      {!user ? <AuthCard /> : <>
        <View style={styles.accountRow}><View style={styles.avatar}><Text style={styles.avatarText}>{(user.email?.[0] ?? 'U').toUpperCase()}</Text></View><View style={{ flex: 1 }}><Text style={styles.cardTitle}>{user.email}</Text><Text style={styles.muted}>Signed in</Text></View><TouchableOpacity onPress={() => void runAction(async () => { await signOut(); setUser(null); setDonors([]); setRequests([]); notify('You have signed out.'); })}><Text style={styles.textButtonText}>Sign out</Text></TouchableOpacity></View>
        <View style={styles.formCard}>
          <Text style={styles.fieldLabel}>Display name</Text><TextInput style={styles.input} value={profileName} onChangeText={setProfileName} placeholder="Name shown to other users" placeholderTextColor="#8B939F" />
          <Text style={styles.fieldLabel}>Blood group (optional)</Text>
          <View style={styles.bloodGrid}>{bloodGroups.map((item) => <TouchableOpacity key={item} onPress={() => setProfileGroup(profileGroup === item ? '' : item)} style={[styles.bloodOption, profileGroup === item && styles.bloodOptionSelected]}><Text style={[styles.bloodOptionText, profileGroup === item && styles.bloodOptionTextSelected]}>{item}</Text></TouchableOpacity>)}</View>
          <Text style={styles.fieldLabel}>General area</Text><TextInput style={styles.input} value={profileArea} onChangeText={setProfileArea} placeholder="e.g. Ilford" placeholderTextColor="#8B939F" />
          <View style={styles.settingRow}><View style={styles.settingCopy}><Text style={styles.cardTitle}>Available to donate</Text><Text style={styles.muted}>This is not a medical eligibility assessment.</Text></View><Switch value={available} onValueChange={setAvailable} trackColor={{ false: '#D8DDE4', true: '#E7A2AA' }} thumbColor={available ? '#C9293B' : '#FFFFFF'} /></View>
          <View style={styles.settingRow}><View style={styles.settingCopy}><Text style={styles.cardTitle}>Show me in donor search</Text><Text style={styles.muted}>Only hospital-verified blood groups are shown to other users.</Text></View><Switch value={contactOptIn} onValueChange={(v) => { setContactOptIn(v); setVisibility(v ? 'all_users' : 'hidden'); }} trackColor={{ false: '#D8DDE4', true: '#E7A2AA' }} thumbColor={contactOptIn ? '#C9293B' : '#FFFFFF'} /></View>
          <View style={styles.settingRow}><View style={styles.settingCopy}><Text style={styles.cardTitle}>Allow in-app contact</Text><Text style={styles.muted}>Let requesters message you about a blood request.</Text></View><Switch value={allowInAppContact} onValueChange={setAllowInAppContact} trackColor={{ false: '#D8DDE4', true: '#E7A2AA' }} thumbColor={allowInAppContact ? '#C9293B' : '#FFFFFF'} /></View>
          <Text style={styles.muted}>Blood group status: {bloodGroupVerified ? 'Verified by hospital' : 'Not verified'} · Account status: {activationStatus}</Text>
          <PrimaryButton label="Save donor profile" onPress={handleSaveProfile} />
        </View>
        <Notice title="Your privacy">Only your chosen display name, blood group and general area are shown in the donor directory when you opt in and mark yourself available. Do not enter patient details.</Notice>
      </>}
    </>
  );

  return (
    <SafeAreaView style={styles.safeArea}>
      <StatusBar barStyle="dark-content" /><ExpoStatusBar style="dark" />
      <View style={styles.topBar}><View style={styles.brand}><View style={styles.brandDot} /><Text style={styles.brandName}>BloodLink</Text></View><Text style={styles.ukLabel}>{user ? 'SIGNED IN' : 'UK COMMUNITY'}</Text></View>
      {!!message && <View style={styles.message}><Text style={styles.messageText}>{message}</Text></View>}
      {!!errorMessage && <View style={styles.errorMessage}><Text style={styles.errorText}>{errorMessage}</Text></View>}
      {loading ? <View style={styles.loading}><ActivityIndicator size="large" color="#C9293B" /><Text style={styles.muted}>Connecting securely…</Text></View> : <>
        {tab === 'Health' ? (
          <View style={{ flex: 1 }}>
            {Platform.OS === 'web' ? (
              <View style={[styles.content, { flex: 1, justifyContent: 'center' }]}>
                <Text style={styles.sectionTitle}>BloodLink Health</Text>
                <Text style={styles.muted}>Open the complete personal health and hospital workspace.</Text>
                <PrimaryButton label="Open Health workspace" onPress={() => Linking.openURL('https://ahmiiraj123.github.io/BloodLink/health.html')} />
              </View>
            ) : (
              <WebView
                source={{ uri: 'https://ahmiiraj123.github.io/BloodLink/health.html' }}
                startInLoadingState
                renderLoading={() => <View style={styles.loading}><ActivityIndicator size="large" color="#C9293B" /></View>}
                onShouldStartLoadWithRequest={(request) => {
                  if (request.url.startsWith('https://www.google.com/maps')) { void Linking.openURL(request.url); return false; }
                  return true;
                }}
              />
            )}
          </View>
        ) : (
          <ScrollView style={styles.scroll} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
            {tab === 'Home' && renderHome()}{tab === 'Find donors' && renderFindDonors()}{tab === 'Requests' && renderRequests()}{tab === 'Profile' && renderProfile()}{tab === 'Hospitals' && renderHospitals()}
            <Text style={styles.footer}>BloodLink is a community coordination prototype, not medical advice or an emergency service.</Text>
          </ScrollView>
        )}
        <View style={styles.tabBar}>{([['Home', 'Home'], ['Find donors', 'Find'], ['Requests', 'Requests'], ['Hospitals', 'Hospitals'], ['Health', 'Health'], ['Profile', 'Profile']] as [Tab, string][]).map(([value, label]) => (
          <TouchableOpacity key={value} style={styles.tabItem} onPress={() => { setTab(value); notify(''); }} accessibilityRole="button" accessibilityState={{ selected: tab === value }}>
            <View style={[styles.tabIndicator, tab === value && styles.tabIndicatorActive]} /><Text style={[styles.tabLabel, tab === value && styles.tabLabelActive]}>{label}</Text>
          </TouchableOpacity>
        ))}</View>
      </>}
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safeArea: { flex: 1, backgroundColor: '#FFFFFF' },
  topBar: { height: 58, paddingHorizontal: 22, borderBottomWidth: 1, borderBottomColor: '#F0E7E8', flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  brand: { flexDirection: 'row', alignItems: 'center', gap: 9 }, brandDot: { width: 13, height: 13, borderRadius: 7, backgroundColor: '#C9293B' },
  brandName: { color: '#19212B', fontSize: 18, fontWeight: '800', letterSpacing: -0.5 }, ukLabel: { color: '#737B86', fontSize: 10, fontWeight: '800', letterSpacing: 1.2 },
  scroll: { flex: 1 }, content: { padding: 22, paddingBottom: 34 },
  hero: { backgroundColor: '#FFF5F5', borderRadius: 25, padding: 24, borderWidth: 1, borderColor: '#F8E2E4', marginBottom: 18 },
  logoMark: { width: 42, height: 42, borderRadius: 14, backgroundColor: '#C9293B', alignItems: 'center', justifyContent: 'center', marginBottom: 24 }, logoMarkText: { color: '#FFFFFF', fontSize: 23, fontWeight: '900' },
  heroKicker: { color: '#B32133', fontSize: 10, fontWeight: '900', letterSpacing: 1.5, marginBottom: 10 }, heroTitle: { color: '#19212B', fontSize: 36, fontWeight: '900', letterSpacing: -1.2, lineHeight: 40, marginBottom: 12 },
  heroText: { color: '#5F6875', fontSize: 14, lineHeight: 21, marginBottom: 22 }, primaryButton: { minHeight: 50, borderRadius: 14, backgroundColor: '#C9293B', alignItems: 'center', justifyContent: 'center', paddingHorizontal: 18 },
  primaryButtonText: { color: '#FFFFFF', fontSize: 14, fontWeight: '800' }, disabled: { opacity: 0.65 },
  notice: { backgroundColor: '#F8F9FB', borderWidth: 1, borderColor: '#E8EBF0', borderRadius: 17, padding: 16, marginBottom: 25 }, noticeTitle: { color: '#242D39', fontSize: 14, fontWeight: '800', marginBottom: 5 }, noticeText: { color: '#626D7A', fontSize: 12, lineHeight: 18 },
  sectionTitle: { color: '#19212B', fontSize: 18, fontWeight: '800', marginBottom: 13, marginTop: 2 }, actionGrid: { flexDirection: 'row', gap: 12, marginBottom: 27 },
  actionCard: { flex: 1, padding: 16, borderWidth: 1, borderColor: '#ECEEF2', borderRadius: 17, backgroundColor: '#FFFFFF', minHeight: 150 }, actionIcon: { color: '#C9293B', fontSize: 27, fontWeight: '700', marginBottom: 12 },
  actionTitle: { color: '#202936', fontSize: 14, fontWeight: '800', marginBottom: 5 }, actionText: { color: '#737D89', fontSize: 12, lineHeight: 17 },
  cardTitle: { color: '#202936', fontSize: 14, fontWeight: '800', marginBottom: 4 }, muted: { color: '#737D89', fontSize: 12, lineHeight: 18 },
  header: { marginTop: 10, marginBottom: 22 }, eyebrow: { color: '#C9293B', fontSize: 10, fontWeight: '900', letterSpacing: 1.4, marginBottom: 9 }, title: { color: '#19212B', fontSize: 30, fontWeight: '900', letterSpacing: -0.8, marginBottom: 8 }, subtitle: { color: '#68727F', fontSize: 13, lineHeight: 20 },
  input: { minHeight: 50, borderWidth: 1, borderColor: '#E2E6EB', borderRadius: 13, paddingHorizontal: 14, color: '#202936', fontSize: 14, marginBottom: 18, backgroundColor: '#FFFFFF' }, multiline: { minHeight: 90, paddingTop: 13, textAlignVertical: 'top' },
  fieldLabel: { color: '#2A3340', fontSize: 12, fontWeight: '800', marginBottom: 10, marginTop: 3 }, chipRow: { gap: 8, paddingBottom: 15 },
  chip: { paddingHorizontal: 15, paddingVertical: 10, borderRadius: 20, borderWidth: 1, borderColor: '#E2E6EB', backgroundColor: '#FFFFFF' }, chipSelected: { backgroundColor: '#C9293B', borderColor: '#C9293B' },
  chipText: { color: '#4F5966', fontSize: 12, fontWeight: '700' }, chipTextSelected: { color: '#FFFFFF' }, textButton: { alignItems: 'center', padding: 14 }, textButtonText: { color: '#B32133', fontSize: 12, fontWeight: '800' },
  formCard: { borderWidth: 1, borderColor: '#ECEEF2', borderRadius: 18, padding: 17, marginBottom: 20 }, bloodGrid: { flexDirection: 'row', flexWrap: 'wrap', gap: 8, marginBottom: 20 },
  bloodOption: { width: '22%', minHeight: 42, borderRadius: 11, borderWidth: 1, borderColor: '#E2E6EB', alignItems: 'center', justifyContent: 'center' }, bloodOptionSelected: { backgroundColor: '#C9293B', borderColor: '#C9293B' },
  bloodOptionText: { color: '#515B68', fontSize: 12, fontWeight: '800' }, bloodOptionTextSelected: { color: '#FFFFFF' },
  donorCard: { flexDirection: 'row', alignItems: 'center', gap: 12, padding: 14, borderRadius: 16, borderWidth: 1, borderColor: '#ECEEF2', marginBottom: 10 },
  bloodBadge: { width: 48, height: 48, borderRadius: 15, backgroundColor: '#FFF0F1', alignItems: 'center', justifyContent: 'center' }, bloodBadgeText: { color: '#C9293B', fontSize: 14, fontWeight: '900' }, donorInfo: { flex: 1 }, availableText: { color: '#27815C', fontSize: 10, fontWeight: '700', marginTop: 5 },
  emptyState: { padding: 24, borderRadius: 16, backgroundColor: '#F8F9FB', alignItems: 'center', gap: 5, marginBottom: 18 }, requestCard: { padding: 15, borderRadius: 15, borderWidth: 1, borderColor: '#ECEEF2', marginBottom: 10 },
  requestHeading: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: 8 }, status: { color: '#8B4D17', backgroundColor: '#FFF4E5', overflow: 'hidden', borderRadius: 9, paddingHorizontal: 8, paddingVertical: 4, fontSize: 10, fontWeight: '800', textTransform: 'capitalize' },
  accountRow: { flexDirection: 'row', alignItems: 'center', gap: 12, marginBottom: 18, padding: 14, borderWidth: 1, borderColor: '#ECEEF2', borderRadius: 15 }, avatar: { width: 42, height: 42, borderRadius: 21, backgroundColor: '#FFF0F1', alignItems: 'center', justifyContent: 'center' }, avatarText: { color: '#C9293B', fontWeight: '900', fontSize: 17 },
  settingRow: { flexDirection: 'row', alignItems: 'center', gap: 10, paddingVertical: 13, borderBottomWidth: 1, borderBottomColor: '#F0F1F4', marginBottom: 12 }, settingCopy: { flex: 1 }, refreshButton: { alignSelf: 'flex-start', paddingVertical: 10, paddingHorizontal: 3 },
  message: { paddingHorizontal: 18, paddingVertical: 10, backgroundColor: '#F0FAF4' }, messageText: { color: '#176842', fontSize: 12 }, errorMessage: { paddingHorizontal: 18, paddingVertical: 10, backgroundColor: '#FFF1F1' }, errorText: { color: '#A71F2D', fontSize: 12 },
  loading: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 12 }, footer: { color: '#9AA1AA', fontSize: 10, lineHeight: 15, textAlign: 'center', marginTop: 22, paddingHorizontal: 10 },
  tabBar: { height: 68, borderTopWidth: 1, borderTopColor: '#ECEEF2', flexDirection: 'row', alignItems: 'stretch', paddingHorizontal: 8, backgroundColor: '#FFFFFF' }, tabItem: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 7 },
  tabIndicator: { width: 22, height: 3, borderRadius: 2, backgroundColor: 'transparent' }, tabIndicatorActive: { backgroundColor: '#C9293B' }, tabLabel: { color: '#7B8490', fontSize: 10, fontWeight: '700' }, tabLabelActive: { color: '#C9293B' },
});
