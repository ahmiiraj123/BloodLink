import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const html = readFileSync(new URL('../health.html', import.meta.url), 'utf8');
const code = html.match(/<script type="module">([\s\S]*?)<\/script>/)[1];
const helpers = code.slice(code.indexOf('const esc='), code.indexOf('async function sendEmails()'));

test('hospital and admin action identifiers retain the entire UUID', () => {
  const fixtures = [
    ['appt-approve', 'approve'], ['appt-completed', 'completed'],
    ['hospital-suspended', 'suspended'], ['doctor-active', 'active'], ['user-active', 'active']
  ];
  const id = '9f02881d-2339-4e74-a220-dbc8f5202358';
  const read = vm.runInNewContext(helpers + ';typeof parseAction === "function" ? parseAction : () => null');
  for (const [action, status] of fixtures) assert.deepEqual(Array.from(read(action+'-'+id) ?? []), [status,id]);
  assert.equal(read('appt-approve-incomplete'), null);
});

test('helper-generated controls inside forms do not submit them', () => {
  const button = vm.runInNewContext(helpers + ';btn');
  assert.match(button('Capture GPS location','rhLocation'), /type="button"/);
});

test('health workspace provides landmarks, a status region and keyboard-visible focus', () => {
  assert.match(html, /class="skip-link"[^>]*href="#main"/);
  assert.match(html, /<main[^>]*id="main"/);
  assert.match(html, /id="toast"[^>]*role="status"/);
  assert.match(html, /<nav[^>]*aria-label="Health sections"/);
  const skin = readFileSync(new URL('../bloodlink-health.css', import.meta.url), 'utf8');
  assert.match(skin, /:focus-visible/);
  assert.match(skin, /prefers-reduced-motion/);
});

test('hospital requests use the existing review workflow before booking', () => {
  assert.ok(html.includes("db.rpc('request_hospital_link'"), 'patient can request a hospital link');
  assert.ok(html.includes("db.rpc('review_hospital_link_request'"), 'hospital can review a hospital link');
  assert.ok(html.includes("db.rpc('activate_my_profile'"), 'linked patient can activate before booking');
  assert.ok(html.includes('appt-approved-'), 'approval uses the database enum');
  assert.ok(html.includes('appt-rejected-'), 'rejection uses the database enum');
});

test('hospital review is visible as its own section and uses the existing review RPC', () => {
  assert.ok(html.includes("'Blood requests','Patient records'"));
  assert.ok(html.includes("db.rpc('review_blood_request'"));
  assert.ok(html.includes("db.rpc('list_hospital_blood_reviews'"));
});
