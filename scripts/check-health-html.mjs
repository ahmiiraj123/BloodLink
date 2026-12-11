import { readFileSync } from 'node:fs';

const html = readFileSync(new URL('../health.html', import.meta.url), 'utf8');
const match = html.match(/<script type="module">([\\s\\S]*?)<\\/script>/);
if (!match) throw new Error('health.html does not contain its module script');
new Function(match[1]);
for (const required of ['hospital_doctors', 'appointment_slots', 'patient_encounters', 'bloodlink-email-dispatcher', 'bloodlink-push-dispatcher']) {
  if (!html.includes(required)) throw new Error(`health.html is missing expected feature marker: ${required}`);
}
console.log('BloodLink Health browser script syntax passed.');
