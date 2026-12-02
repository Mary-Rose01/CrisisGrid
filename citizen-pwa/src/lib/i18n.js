export const INCIDENT_TYPES = [
  { value: 'flood', en: 'Flood', fil: 'Baha' },
  { value: 'typhoon', en: 'Typhoon', fil: 'Bagyo' },
  { value: 'fire', en: 'Fire', fil: 'Sunog' },
  { value: 'earthquake', en: 'Earthquake', fil: 'Lindol' },
  { value: 'landslide', en: 'Landslide', fil: 'Pagguho ng lupa' },
  { value: 'medical', en: 'Medical', fil: 'Medikal' },
  { value: 'other', en: 'Other', fil: 'Iba pa' },
];

const DICT = {
  en: {
    brand: 'CrisisGrid Citizen',
    tabMap: 'Public Map',
    tabReport: 'Report Incident',
    online: 'Online',
    offline: 'Offline Mode',
    banner: 'Verified active incidents and open evacuation centers only (zero reporter PII).',
    findEvac: 'Tap map or use GPS to find nearest open evacuation centers',
    useLocation: 'Use my location',
    locating: 'Locating…',
    nearestTitle: 'Nearest open evacuation centers',
    reportHeading: 'Report an incident',
    type: 'Hazard type',
    title: 'Title',
    description: 'Description',
    severity: 'Severity',
    affected: 'People affected',
    vulnerable: 'Vulnerable people present (children, elderly, PWD)',
    barangay: 'Barangay',
    location: 'Location (tap map or use GPS)',
    submit: 'Submit report',
    submitting: 'Submitting…',
    queuedSaved: 'Offline detected — report saved locally and will auto-sync when connection returns.',
    syncedMsg: 'Synced queued offline report(s) to CrisisGrid.',
    signInPrompt: 'Sign in or create a citizen account to submit reports (offline queue supported once signed in).',
    signIn: 'Sign in',
    register: 'Create account',
    signOut: 'Sign out',
    myReports: 'My reports',
  },
  fil: {
    brand: 'CrisisGrid Mamamayan',
    tabMap: 'Pampublikong Mapa',
    tabReport: 'Mag-ulat ng Insidente',
    online: 'Online',
    offline: 'Offline Mode',
    banner: 'Beripikadong aktibong insidente at bukas na evacuation center lamang.',
    findEvac: 'Pindutin ang mapa o gamitin ang GPS para makita ang pinakamalapit na evacuation center',
    useLocation: 'Gamitin ang lokasyon ko',
    locating: 'Hinahanap…',
    nearestTitle: 'Pinakamalapit na bukas na evacuation center',
    reportHeading: 'Mag-ulat ng insidente',
    type: 'Uri ng sakuna',
    title: 'Pamagat',
    description: 'Detalye',
    severity: 'Tindi',
    affected: 'Bilang ng apektado',
    vulnerable: 'May mga bata, matanda, o PWD',
    barangay: 'Barangay',
    location: 'Lokasyon (pindutin ang mapa o GPS)',
    submit: 'Ipadala ang ulat',
    submitting: 'Ipinapadala…',
    queuedSaved: 'Walang internet — naka-save ang ulat at kusang ipapadala kapag bumalik ang koneksyon.',
    syncedMsg: 'Naipadala na ang mga naka-queue na offline na ulat.',
    signInPrompt: 'Mag-sign in o gumawa ng citizen account para makapag-ulat.',
    signIn: 'Mag-sign in',
    register: 'Gumawa ng account',
    signOut: 'Mag-sign out',
    myReports: 'Mga ulat ko',
  },
};

export function t(lang, key) {
  return DICT[lang]?.[key] ?? DICT.en[key] ?? key;
}

export function titleCase(s) {
  const clean = String(s ?? '').replace(/_/g, ' ').trim();
  return clean ? clean[0].toUpperCase() + clean.slice(1) : '';
}
