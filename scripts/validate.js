const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('index.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const schema = fs.readFileSync('supabase/schema.sql', 'utf8');
const ids = [...html.matchAll(/\bid="([^"]+)"/g)].map((match) => match[1]);
const duplicateIds = ids.filter((id, index) => ids.indexOf(id) !== index);
assert.deepEqual(duplicateIds, [], 'HTML contains duplicate IDs');

const scripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)]
  .map((match) => match[1])
  .filter((source) => source.trim().length > 0);
assert.ok(scripts.length > 0, 'No inline application script found');
for (const source of scripts) new Function(source);

const refs = scripts.flatMap((source) => [...source.matchAll(/\$\(['"]([^'"]+)['"]\)/g)].map((match) => match[1]));
const missing = [...new Set(refs.filter((id) => !ids.includes(id)))];
assert.deepEqual(missing, [], 'JavaScript references missing HTML IDs');

for (const requiredId of ['authForm','passwordForm','appPanel','picker','uploadProgress','installerForm']) {
  assert.ok(ids.includes(requiredId), 'Missing required element: ' + requiredId);
}
assert.ok(!/signInWithOAuth\s*\(\s*\{\s*provider\s*:\s*['"]apple/i.test(html), 'Apple OAuth must remain disabled');
assert.ok(!/service_role|sb_secret_/i.test(config), 'A privileged Supabase key must never be shipped to the browser');

const picker = html.match(/<input[^>]*id="picker"[^>]*>/i)?.[0] || '';
assert.match(picker, /\bmultiple\b/, 'IPA picker must support selecting multiple files');
assert.ok(ids.includes('cancelUploadBtn'), 'Upload cancellation control is missing');

assert.ok(html.includes('.cloud-ring:after'), 'Storage ring must be drawn on a pseudo-element so its mask cannot clip the center label');
assert.ok(html.includes('padding-bottom:calc(190px + env(safe-area-inset-bottom))'), 'iPhone app shell must reserve space below content for the fixed navigation');
assert.ok(html.includes('white-space:nowrap'), 'Storage usage value must not wrap inside the ring');
assert.ok(html.includes('var(--usage-deg,0deg)'), 'Storage ring must reflect the actual used quota');

assert.match(html, /activeUploadXhr\.abort\(\)/, 'Upload cancellation must abort the active request');
const uploadClient = fs.readFileSync('cloudru-upload.js', 'utf8');
assert.match(uploadClient, /xhr\.timeout\s*=\s*600000/, 'Cloud.ru part upload must have a finite timeout');
new Function(uploadClient);
assert.match(uploadClient, /partNumbers:\\[idx\\+1\\]/, 'Multipart client must refresh presigned URLs for each part attempt');
assert.ok(html.includes('cloudru-upload.js'), 'Cloud.ru browser client must be loaded');
assert.match(html, /VeyloCloudRu\.createApi\(client\)/, 'Cloud.ru client must be initialized after Supabase');
assert.match(html, /VeyloCloudRu\.upload\(cloudApi,file/, 'IPA upload must use Cloud.ru multipart storage');
assert.match(html, /maxFileSize\s*=\s*300\s*\*\s*1024\s*\*\s*1024/, 'Frontend must enforce the 300 MiB limit');
assert.ok(!/DOMSubtreeModified/.test(html), 'Deprecated DOM mutation event listener must not be used');



const installerSource = fs.readFileSync('supabase/functions/veylo-ipa-installer/index.ts', 'utf8');
assert.ok(installerSource.includes('cloudFileId') && installerSource.includes('CLOUDRU_S3_BUCKET'), 'Installer must resolve owned Cloud.ru IPA files');
assert.ok(schema.includes("'ipa-manifests'") && schema.includes("application/xml"), 'Schema must create the private XML manifest bucket');
assert.ok(installerSource.includes('MANIFEST_BUCKET = "ipa-manifests"'), 'Installer must use the dedicated manifest bucket');
assert.ok(installerSource.includes('auth.getUser(token)'), 'Installer must validate the user session');
assert.ok(installerSource.includes('.list(user.id'), 'Installer must verify IPA ownership before signing');
assert.ok(installerSource.includes('created_at') && installerSource.includes('MANIFEST_RETENTION_MS'), 'Manifest cleanup must retain fresh manifests for concurrent requests');
assert.ok(installerSource.includes('contentType: "application/xml"'), 'Manifest upload must use the allowed XML MIME type');

console.log('VEYLO validation passed: inline JavaScript parses, IDs are unique, selectors resolve, and public config has no privileged key.');
