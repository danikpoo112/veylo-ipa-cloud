const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('index.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const ids = [...html.matchAll(/\\bid="([^"]+)"/g)].map((match) => match[1]);
const duplicateIds = ids.filter((id, index) => ids.indexOf(id) !== index);
assert.deepEqual(duplicateIds, [], 'HTML contains duplicate IDs');

const scripts = [...html.matchAll(/<script(?:\\s[^>]*)?>([\\s\\S]*?)<\\/script>/gi)]
  .map((match) => match[1])
  .filter((source) => source.trim().length > 0);
assert.ok(scripts.length > 0, 'No inline application script found');
for (const source of scripts) new Function(source);

const refs = scripts.flatMap((source) => [...source.matchAll(/\\$\\(['"]([^'"]+)['"]\\)/g)].map((match) => match[1]));
const missing = [...new Set(refs.filter((id) => !ids.includes(id)))];
assert.deepEqual(missing, [], 'JavaScript references missing HTML IDs');

for (const requiredId of ['authForm','passwordForm','appPanel','picker','uploadProgress','installerForm']) {
  assert.ok(ids.includes(requiredId), 'Missing required element: ' + requiredId);
}
assert.ok(!/signInWithOAuth\\s*\\(\\s*\\{\\s*provider\\s*:\\s*['"]apple/i.test(html), 'Apple OAuth must remain disabled');
assert.ok(!/service_role|sb_secret_/i.test(config), 'A privileged Supabase key must never be shipped to the browser');

console.log('VEYLO validation passed: inline JavaScript parses, IDs are unique, selectors resolve, and public config has no privileged key.');
