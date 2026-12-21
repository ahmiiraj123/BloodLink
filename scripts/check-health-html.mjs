import { readFileSync } from 'node:fs';

const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;

function checkPage(path, required) {
  const html = readFileSync(new URL('../' + path, import.meta.url), 'utf8');
  const scripts = [...html.matchAll(/<script type="module">([\s\S]*?)<\/script>/g)];
  if (!scripts.length) throw new Error(path + ' does not contain a module script');
  for (const match of scripts) {
    const moduleSource = match[1].replace(/^\s*import\s+\{[^}]+\}\s+from\s+['"][^'"]+['"];?\s*/gm, '');
    new AsyncFunction(moduleSource);
  }
  for (const marker of required) {
    if (!html.includes(marker)) throw new Error(path + ' is missing expected feature marker: ' + marker);
  }
  console.log(path + ': module syntax and feature markers passed.');
}

checkPage('index.html', ['createClient', 'bindPublicAuth', 'loadAdminDashboard']);
checkPage('health.html', ['hospital_doctors', 'appointment_slots', 'patient_encounters', 'health_record_shares', 'app_notifications']);
checkPage('admin.html', ['platform_admin_bootstrap', 'platform_admin_overview', 'platform_admin_upsert_manager', 'platform_admin_create_task', 'platform_admin_review_hospital', 'platform_admin_recent_audit', 'platform_admin_list_users', 'platform_admin_set_user_status', 'challengeAndVerify']);

checkPage('reset.html', ['bindPasswordReset', 'changePassword']);
