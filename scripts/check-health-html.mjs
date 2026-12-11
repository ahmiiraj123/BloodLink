import { readFileSync } from 'node:fs';

const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
const openTag = '<script type="module">';
const start = html.indexOf(openTag);
if (start < 0) throw new Error('index.html does not contain its module script');
const scriptStart = start + openTag.length;
const end = html.indexOf('</script>', scriptStart);
if (end < 0) throw new Error('index.html module script is not closed');
const moduleSource = html.slice(scriptStart, end).replace(/^\s*import\s+\{\s*createClient\s*\}\s+from\s+['"][^'"]+['"];?\s*/, '');
new Function(moduleSource);
for (const required of ['hospital_doctors', 'appointment_slots', 'patient_encounters', 'bloodlink-email-dispatcher', 'bloodlink-push-dispatcher']) {
  if (!html.includes(required)) throw new Error(`index.html is missing expected feature marker: ${required}`);
}
console.log('BloodLink unified browser script syntax passed.');
