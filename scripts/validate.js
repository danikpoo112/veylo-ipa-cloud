const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('index.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const schema = fs.readFileSync('supabase/schema.sql', 'utf8');
const migration = fs.readFileSync('supabase/migrations/20261214000000_remove_storage_quota.sql', 'utf8');
const upload = fs.readFileSync('cloudru-upload.js', 'utf8');
const core = fs.readFileSync('supabase/functions/cloudru-files/_shared/cloudru-core.ts', 'utf8');

const ids = [...html.matchAll(/\bid="([^"]+)"/g)].map((match) => match[1]);
const duplicateIds = ids.filter((id, index) => ids.indexOf(id) !== index);
assert.deepEqual(duplicateIds, [], 'HTML contains duplicate IDs');

for (const required of ['authForm', 'passwordForm', 'appPanel', 'picker', 'uploadProgress', 'installerForm', 'cancelUploadBtn', 'profilePage']) {
  assert.ok(ids.includes(required), 'Personal cloud is missing: ' + required);
}
for (const required of ['signInWithPassword', 'auth.signUp', 'resetPasswordForEmail', 'cloudru-upload.js', 'VeyloCloudRu.upload(cloudApi,file']) {
  assert.ok(html.includes(required), 'Required feature is missing: ' + required);
}
assert.match(html, /maxFileSize\s*=\s*300\s*\*\s*1024\s*\*\s*1024/, 'Per-file 300 MiB safety limit is missing');
assert.ok(!/10\s*ГБ|quota_bytes|quota exceeded|личный лимит/i.test(html), 'Fixed storage quota remains in the UI');
assert.ok(!/quota_bytes|quota exceeded/i.test(schema), 'Fixed storage quota remains in the base schema');
assert.ok(migration.includes('drop column if exists quota_bytes'), 'Existing projects need a quota-removal migration');
assert.ok(!/quota_exceeded|quota_bytes\s*[<>=]/i.test(migration), 'Migration still enforces a fixed quota');
assert.ok(!/quota_exceeded|quota\s*:\s*number/i.test(core), 'Cloud.ru API still exposes quota errors');
assert.ok(!/service_role|sb_secret_/i.test(config), 'Privileged key found in frontend config');

new Function(upload);
for (const match of html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)) {
  if (match[1].trim()) new Function(match[1]);
}

console.log('VEYLO validation passed: personal auth, recovery, Cloud.ru IPA upload and installer are present; no fixed storage quota remains.');
