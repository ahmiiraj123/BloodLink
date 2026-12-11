import React, { useMemo, useState } from 'react';
import { SafeAreaView, ScrollView, StatusBar, StyleSheet, Text, TextInput, TouchableOpacity, View } from 'react-native';
import { StatusBar as ExpoStatusBar } from 'expo-status-bar';

type Tab = 'Home' | 'Find donors' | 'Requests' | 'Profile';
type Donor = { name: string; group: string; area: string; available: boolean };

const demoDonors: Donor[] = [
  { name: 'Aisha K.', group: 'O−', area: 'Ilford', available: true },
  { name: 'Daniel R.', group: 'A+', area: 'Barking', available: true },
  { name: 'Sam M.', group: 'B+', area: 'Redbridge', available: false },
  { name: 'Priya S.', group: 'O+', area: 'Newham', available: true },
];

const bloodGroups = ['A+', 'A−', 'B+', 'B−', 'AB+', 'AB−', 'O+', 'O−'];

export default function App() {
  const [tab, setTab] = useState<Tab>('Home');
  const [query, setQuery] = useState('');
  const [group, setGroup] = useState('All');
  const [requestGroup, setRequestGroup] = useState('O−');
  const [requestArea, setRequestArea] = useState('');
  const [requestHospital, setRequestHospital] = useState('');
  const [requestSubmitted, setRequestSubmitted] = useState(false);
  const [profileGroup, setProfileGroup] = useState('O+');
  const [profileArea, setProfileArea] = useState('Ilford');
  const [available, setAvailable] = useState(true);

  const filteredDonors = useMemo(() => demoDonors.filter((donor) => {
    const search = query.trim().toLowerCase();
    return (group === 'All' || donor.group === group)
      && (!search || donor.area.toLowerCase().includes(search) || donor.group.toLowerCase().includes(search))
      && donor.available;
  }), [query, group]);

  const Header = ({ eyebrow, title, subtitle }: { eyebrow: string; title: string; subtitle: string }) => (
    <View style={styles.header}>
      <Text style={styles.eyebrow}>{eyebrow.toUpperCase()}</Text>
      <Text style={styles.title}>{title}</Text>
      <Text style={styles.subtitle}>{subtitle}</Text>
    </View>
  );

  const PrimaryButton = ({ label, onPress }: { label: string; onPress: () => void }) => (
    <TouchableOpacity accessibilityRole="button" style={styles.primaryButton} onPress={onPress}>
      <Text style={styles.primaryButtonText}>{label}</Text>
    </TouchableOpacity>
  );

  const renderHome = () => (
    <>
      <View style={styles.hero}>
        <View style={styles.logoMark}><Text style={styles.logoMarkText}>B</Text></View>
        <Text style={styles.heroKicker}>GIVE BLOOD. HELP SOMEONE.</Text>
        <Text style={styles.heroTitle}>One community.{ '\n' }Many lives.</Text>
        <Text style={styles.heroText}>Connect with blood donors and people coordinating a blood request near you.</Text>
        <PrimaryButton label="Find blood donors" onPress={() => setTab('Find donors')} />
      </View>
      <View style={styles.notice}>
        <Text style={styles.noticeTitle}>Need blood urgently?</Text>
        <Text style={styles.noticeText}>Contact the hospital team or call 999 in a life-threatening emergency. BloodLink is not an emergency service.</Text>
      </View>
      <Text style={styles.sectionTitle}>What would you like to do?</Text>
      <View style={styles.actionGrid}>
        <TouchableOpacity style={styles.actionCard} onPress={() => setTab('Find donors')}>
          <Text style={styles.actionIcon}>＋</Text><Text style={styles.actionTitle}>Find donors</Text><Text style={styles.actionText}>Search by blood group and area.</Text>
        </TouchableOpacity>
        <TouchableOpacity style={styles.actionCard} onPress={() => { setRequestSubmitted(false); setTab('Requests'); }}>
          <Text style={styles.actionIcon}>♡</Text><Text style={styles.actionTitle}>Request blood</Text><Text style={styles.actionText}>Share a request for review.</Text>
        </TouchableOpacity>
      </View>
      <Text style={styles.sectionTitle}>How BloodLink works</Text>
      <View style={styles.stepRow}><Text style={styles.stepNumber}>01</Text><View style={styles.stepCopy}><Text style={styles.cardTitle}>Create a profile</Text><Text style={styles.muted}>Choose your blood group and general area.</Text></View></View>
      <View style={styles.stepRow}><Text style={styles.stepNumber}>02</Text><View style={styles.stepCopy}><Text style={styles.cardTitle}>Connect responsibly</Text><Text style={styles.muted}>Share only the information you choose to share.</Text></View></View>
    </>
  );

  const renderFindDonors = () => (
    <>
      <Header eyebrow="Community directory" title="Find donors" subtitle="Search available donors by blood group or nearby area." />
      <TextInput style={styles.input} placeholder="Search area (e.g. Ilford)" placeholderTextColor="#8B939F" value={query} onChangeText={setQuery} />
      <Text style={styles.fieldLabel}>Blood group</Text>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={styles.chipRow}>
        {['All', ...bloodGroups].map((item) => <TouchableOpacity key={item} onPress={() => setGroup(item)} style={[styles.chip, group === item && styles.chipSelected]}><Text style={[styles.chipText, group === item && styles.chipTextSelected]}>{item}</Text></TouchableOpacity>)}
      </ScrollView>
      <View style={styles.privacyNote}><Text style={styles.privacyNoteText}>Demo directory only. These sample profiles are fictional and are not real donors.</Text></View>
      {filteredDonors.length ? filteredDonors.map((donor) => (
        <View key={donor.name} style={styles.donorCard}>
          <View style={styles.bloodBadge}><Text style={styles.bloodBadgeText}>{donor.group}</Text></View>
          <View style={styles.donorInfo}><Text style={styles.cardTitle}>{donor.name}</Text><Text style={styles.muted}>{donor.area} area</Text><Text style={styles.availableText}>Available to be contacted</Text></View>
          <TouchableOpacity accessibilityRole="button" style={styles.outlineButton} onPress={() => setTab('Requests')}><Text style={styles.outlineButtonText}>Request</Text></TouchableOpacity>
        </View>
      )) : <View style={styles.emptyState}><Text style={styles.cardTitle}>No matching demo profiles</Text><Text style={styles.muted}>Try another blood group or area.</Text></View>}
    </>
  );

  const renderRequests = () => (
    <>
      <Header eyebrow="Help coordinate care" title="Blood request" subtitle="Enter basic details to prepare a request. Real requests will need verification before they are published." />
      {requestSubmitted ? (
        <View style={styles.successCard}><Text style={styles.successTitle}>Request saved on this device</Text><Text style={styles.muted}>This is a prototype confirmation only. Nothing has been sent to donors or a server.</Text><PrimaryButton label="Create another request" onPress={() => setRequestSubmitted(false)} /></View>
      ) : (
        <View style={styles.formCard}>
          <Text style={styles.fieldLabel}>Blood group needed</Text>
          <View style={styles.bloodGrid}>{bloodGroups.map((item) => <TouchableOpacity key={item} onPress={() => setRequestGroup(item)} style={[styles.bloodOption, requestGroup === item && styles.bloodOptionSelected]}><Text style={[styles.bloodOptionText, requestGroup === item && styles.bloodOptionTextSelected]}>{item}</Text></TouchableOpacity>)}</View>
          <Text style={styles.fieldLabel}>Area or postcode</Text>
          <TextInput style={styles.input} placeholder="e.g. Ilford IG1" placeholderTextColor="#8B939F" value={requestArea} onChangeText={setRequestArea} />
          <Text style={styles.fieldLabel}>Hospital or donation centre (optional)</Text>
          <TextInput style={styles.input} placeholder="Hospital name" placeholderTextColor="#8B939F" value={requestHospital} onChangeText={setRequestHospital} />
          <Text style={styles.formHint}>Do not enter patient names, NHS numbers, or other sensitive medical information here.</Text>
          <PrimaryButton label="Prepare request" onPress={() => setRequestSubmitted(true)} />
        </View>
      )}
      <View style={styles.notice}><Text style={styles.noticeTitle}>Verification is essential</Text><Text style={styles.noticeText}>Before public launch, requests must be checked and privacy controls must be in place. Donors should follow NHS and hospital guidance.</Text></View>
    </>
  );

  const renderProfile = () => (
    <>
      <Header eyebrow="Your account" title="Donor profile" subtitle="Set your preferred blood group, general area and availability." />
      <View style={styles.formCard}>
        <Text style={styles.fieldLabel}>Blood group</Text>
        <View style={styles.bloodGrid}>{bloodGroups.map((item) => <TouchableOpacity key={item} onPress={() => setProfileGroup(item)} style={[styles.bloodOption, profileGroup === item && styles.bloodOptionSelected]}><Text style={[styles.bloodOptionText, profileGroup === item && styles.bloodOptionTextSelected]}>{item}</Text></TouchableOpacity>)}</View>
        <Text style={styles.fieldLabel}>General area</Text>
        <TextInput style={styles.input} value={profileArea} onChangeText={setProfileArea} placeholder="Your area" placeholderTextColor="#8B939F" />
        <View style={styles.availabilityRow}><View style={{ flex: 1 }}><Text style={styles.cardTitle}>Available to donate</Text><Text style={styles.muted}>You can change this at any time.</Text></View><TouchableOpacity onPress={() => setAvailable(!available)} style={[styles.toggle, available && styles.toggleOn]}><View style={[styles.toggleKnob, available && styles.toggleKnobOn]} /></TouchableOpacity></View>
        <View style={styles.privacyNote}><Text style={styles.privacyNoteText}>Profile changes are currently local demo state only. Account creation and secure saving will be connected with the backend.</Text></View>
      </View>
      <View style={styles.notice}><Text style={styles.noticeTitle}>Donor eligibility</Text><Text style={styles.noticeText}>Registering here does not confirm eligibility to donate. Please use NHS Blood and Transplant guidance and follow clinical advice.</Text></View>
    </>
  );

  return (
    <SafeAreaView style={styles.safeArea}>
      <StatusBar barStyle="dark-content" />
      <ExpoStatusBar style="dark" />
      <View style={styles.topBar}><View style={styles.brand}><View style={styles.brandDot} /><Text style={styles.brandName}>BloodLink</Text></View><Text style={styles.ukLabel}>UK COMMUNITY</Text></View>
      <ScrollView style={styles.scroll} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
        {tab === 'Home' && renderHome()}
        {tab === 'Find donors' && renderFindDonors()}
        {tab === 'Requests' && renderRequests()}
        {tab === 'Profile' && renderProfile()}
        <Text style={styles.footer}>BloodLink is a community coordination prototype, not medical advice or an emergency service.</Text>
      </ScrollView>
      <View style={styles.tabBar}>{([
        ['Home', 'Home'],
        ['Find donors', 'Find'],
        ['Requests', 'Requests'],
        ['Profile', 'Profile'],
      ] as [Tab, string][]).map(([value, label]) => (
        <TouchableOpacity key={value} style={styles.tabItem} onPress={() => setTab(value)} accessibilityRole="button" accessibilityState={{ selected: tab === value }}>
          <View style={[styles.tabIndicator, tab === value && styles.tabIndicatorActive]} />
          <Text style={[styles.tabLabel, tab === value && styles.tabLabelActive]}>{label}</Text>
        </TouchableOpacity>
      ))}</View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safeArea: { flex: 1, backgroundColor: '#FFFFFF' },
  topBar: { height: 58, paddingHorizontal: 22, borderBottomWidth: 1, borderBottomColor: '#F0E7E8', flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between' },
  brand: { flexDirection: 'row', alignItems: 'center', gap: 9 },
  brandDot: { width: 13, height: 13, borderRadius: 7, backgroundColor: '#C9293B' },
  brandName: { color: '#19212B', fontSize: 18, fontWeight: '800', letterSpacing: -0.5 },
  ukLabel: { color: '#737B86', fontSize: 10, fontWeight: '800', letterSpacing: 1.2 },
  scroll: { flex: 1 },
  content: { padding: 22, paddingBottom: 34 },
  hero: { backgroundColor: '#FFF5F5', borderRadius: 25, padding: 24, borderWidth: 1, borderColor: '#F8E2E4', marginBottom: 18 },
  logoMark: { width: 42, height: 42, borderRadius: 14, backgroundColor: '#C9293B', alignItems: 'center', justifyContent: 'center', marginBottom: 24 },
  logoMarkText: { color: '#FFFFFF', fontSize: 23, fontWeight: '900' },
  heroKicker: { color: '#B32133', fontSize: 10, fontWeight: '900', letterSpacing: 1.5, marginBottom: 10 },
  heroTitle: { color: '#19212B', fontSize: 36, fontWeight: '900', letterSpacing: -1.2, lineHeight: 40, marginBottom: 12 },
  heroText: { color: '#5F6875', fontSize: 14, lineHeight: 21, marginBottom: 22 },
  primaryButton: { minHeight: 50, borderRadius: 14, backgroundColor: '#C9293B', alignItems: 'center', justifyContent: 'center', paddingHorizontal: 18 },
  primaryButtonText: { color: '#FFFFFF', fontSize: 14, fontWeight: '800' },
  notice: { backgroundColor: '#F8F9FB', borderWidth: 1, borderColor: '#E8EBF0', borderRadius: 17, padding: 16, marginBottom: 25 },
  noticeTitle: { color: '#242D39', fontSize: 14, fontWeight: '800', marginBottom: 5 },
  noticeText: { color: '#626D7A', fontSize: 12, lineHeight: 18 },
  sectionTitle: { color: '#19212B', fontSize: 18, fontWeight: '800', marginBottom: 13, marginTop: 2 },
  actionGrid: { flexDirection: 'row', gap: 12, marginBottom: 27 },
  actionCard: { flex: 1, padding: 16, borderWidth: 1, borderColor: '#ECEEF2', borderRadius: 17, backgroundColor: '#FFFFFF', minHeight: 150 },
  actionIcon: { color: '#C9293B', fontSize: 27, fontWeight: '700', marginBottom: 12 },
  actionTitle: { color: '#202936', fontSize: 14, fontWeight: '800', marginBottom: 5 },
  actionText: { color: '#737D89', fontSize: 12, lineHeight: 17 },
  stepRow: { flexDirection: 'row', gap: 14, paddingVertical: 14, borderBottomWidth: 1, borderBottomColor: '#F0F1F4' },
  stepNumber: { color: '#C9293B', fontSize: 13, fontWeight: '900', paddingTop: 2 },
  stepCopy: { flex: 1 },
  cardTitle: { color: '#202936', fontSize: 14, fontWeight: '800', marginBottom: 4 },
  muted: { color: '#737D89', fontSize: 12, lineHeight: 18 },
  header: { marginTop: 10, marginBottom: 22 },
  eyebrow: { color: '#C9293B', fontSize: 10, fontWeight: '900', letterSpacing: 1.4, marginBottom: 9 },
  title: { color: '#19212B', fontSize: 30, fontWeight: '900', letterSpacing: -0.8, marginBottom: 8 },
  subtitle: { color: '#68727F', fontSize: 13, lineHeight: 20 },
  input: { minHeight: 50, borderWidth: 1, borderColor: '#E2E6EB', borderRadius: 13, paddingHorizontal: 14, color: '#202936', fontSize: 14, marginBottom: 18, backgroundColor: '#FFFFFF' },
  fieldLabel: { color: '#2A3340', fontSize: 12, fontWeight: '800', marginBottom: 10, marginTop: 3 },
  chipRow: { gap: 8, paddingBottom: 15 },
  chip: { paddingHorizontal: 15, paddingVertical: 10, borderRadius: 20, borderWidth: 1, borderColor: '#E2E6EB', backgroundColor: '#FFFFFF' },
  chipSelected: { backgroundColor: '#C9293B', borderColor: '#C9293B' },
  chipText: { color: '#4F5966', fontSize: 12, fontWeight: '700' },
  chipTextSelected: { color: '#FFFFFF' },
  privacyNote: { backgroundColor: '#FFF8F0', borderRadius: 12, padding: 12, marginBottom: 15 },
  privacyNoteText: { color: '#85603C', fontSize: 11, lineHeight: 17 },
  donorCard: { flexDirection: 'row', alignItems: 'center', gap: 12, padding: 14, borderRadius: 16, borderWidth: 1, borderColor: '#ECEEF2', marginBottom: 10 },
  bloodBadge: { width: 48, height: 48, borderRadius: 15, backgroundColor: '#FFF0F1', alignItems: 'center', justifyContent: 'center' },
  bloodBadgeText: { color: '#C9293B', fontSize: 14, fontWeight: '900' },
  donorInfo: { flex: 1 },
  availableText: { color: '#27815C', fontSize: 10, fontWeight: '700', marginTop: 5 },
  outlineButton: { borderWidth: 1, borderColor: '#E8B8BE', borderRadius: 10, paddingHorizontal: 12, paddingVertical: 9 },
  outlineButtonText: { color: '#B32133', fontSize: 11, fontWeight: '800' },
  emptyState: { padding: 24, borderRadius: 16, backgroundColor: '#F8F9FB', alignItems: 'center', gap: 5 },
  formCard: { borderWidth: 1, borderColor: '#ECEEF2', borderRadius: 18, padding: 17, marginBottom: 20 },
  bloodGrid: { flexDirection: 'row', flexWrap: 'wrap', gap: 8, marginBottom: 20 },
  bloodOption: { width: '22%', minHeight: 42, borderRadius: 11, borderWidth: 1, borderColor: '#E2E6EB', alignItems: 'center', justifyContent: 'center' },
  bloodOptionSelected: { backgroundColor: '#C9293B', borderColor: '#C9293B' },
  bloodOptionText: { color: '#515B68', fontSize: 12, fontWeight: '800' },
  bloodOptionTextSelected: { color: '#FFFFFF' },
  formHint: { color: '#747E8A', fontSize: 11, lineHeight: 17, marginBottom: 18 },
  successCard: { backgroundColor: '#F1FAF5', borderWidth: 1, borderColor: '#D6F0E1', borderRadius: 18, padding: 18, gap: 10, marginBottom: 20 },
  successTitle: { color: '#176842', fontSize: 16, fontWeight: '800' },
  availabilityRow: { flexDirection: 'row', alignItems: 'center', paddingVertical: 12, marginBottom: 10 },
  toggle: { width: 46, height: 27, borderRadius: 14, backgroundColor: '#D8DDE4', padding: 3, justifyContent: 'center' },
  toggleOn: { backgroundColor: '#C9293B' },
  toggleKnob: { width: 21, height: 21, borderRadius: 11, backgroundColor: '#FFFFFF' },
  toggleKnobOn: { alignSelf: 'flex-end' },
  footer: { color: '#9AA1AA', fontSize: 10, lineHeight: 15, textAlign: 'center', marginTop: 22, paddingHorizontal: 10 },
  tabBar: { height: 68, borderTopWidth: 1, borderTopColor: '#ECEEF2', flexDirection: 'row', alignItems: 'stretch', paddingHorizontal: 8, backgroundColor: '#FFFFFF' },
  tabItem: { flex: 1, alignItems: 'center', justifyContent: 'center', gap: 7 },
  tabIndicator: { width: 22, height: 3, borderRadius: 2, backgroundColor: 'transparent' },
  tabIndicatorActive: { backgroundColor: '#C9293B' },
  tabLabel: { color: '#7B8490', fontSize: 10, fontWeight: '700' },
  tabLabelActive: { color: '#C9293B' }
});
