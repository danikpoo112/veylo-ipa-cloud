const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('index.html', 'utf8');
const legacyHtml = fs.readFileSync('legacy-cloud.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const schema = fs.readFileSync('supabase/schema.sql', 'utf8');
const catalogMigration = fs.readFileSync('supabase/migrations/20261214192300_veylo_catalog_foundation.sql', 'utf8');
const catalogHardening = fs.readFileSync('supabase/migrations/20261214192607_veylo_catalog_hardening.sql', 'utf8');
const catalogAdmin = fs.readFileSync('supabase/functions/veylo-catalog-admin/index.ts', 'utf8');

// Catalog-first homepage.
const ids = [...html.matchAll(/\bid="([^"]+)"/g)].map((match) => match[1]);
const duplicateIds = ids.filter((id, index) => ids.indexOf(id) !== index);
assert.deepEqual(duplicateIds, [], 'Catalog HTML contains duplicate IDs');
const scripts = [...html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)]
  .map((match) => match[1]).filter((source) => source.trim().length > 0);
assert.ok(scripts.length > 0, 'Catalog has no inline application script');
for (const source of scripts) new Function(source);
for (const required of ['search','cards','resultCount','authModal','detailModal','adminModal','adminOpen']) {
  assert.ok(ids.includes(required), 'Catalog is missing element: ' + required);
}
assert.ok(!/Игры|Музыка и медиа/.test(html), 'Unrequested catalog categories must not appear');
assert.ok(html.includes('Готовим первую подборку'), 'Catalog must show an honest empty state');

assert.ok(!/href=["'][^"']+\.ipa/i.test(html), 'Catalog must not expose unverified IPA download links');
assert.ok(!/service_role|sb_secret_/i.test(config), 'A privileged Supabase key must never be shipped to the browser');
assert.ok(config.includes('sb_publishable_'), 'Catalog frontend must use a Supabase publishable key');
for (const table of ['catalog_admins','app_categories','app_sources','apps','app_versions','app_rights_records','subscription_plans','plan_entitlements','user_subscriptions']) {
  assert.ok(catalogMigration.includes('public.' + table), 'Catalog migration is missing: ' + table);
}
assert.ok(catalogMigration.includes('security_invoker = true'), 'Public catalog views must use invoker security');
assert.ok(catalogMigration.includes('grant select on public.catalog_public_apps'), 'Public catalog view must be explicitly granted');
assert.ok(!/grant select[^;]*ipa_object_key/i.test(catalogMigration), 'IPA object keys must not be exposed to public clients');
assert.ok(catalogHardening.includes('using (false) with check (false)'), 'Private catalog tables need explicit deny policies');
assert.ok(catalogAdmin.includes('auth.getUser') && catalogAdmin.includes('catalog_admins'), 'Admin API must validate the user and admin role server-side');
assert.ok(catalogAdmin.includes('evidence_reference') && catalogAdmin.includes('rights_status'), 'Admin API must record redistribution rights evidence');

// Legacy cloud functionality remains intact as a rollback/reference snapshot.
const legacyIds = [...legacyHtml.matchAll(/\bid="([^"]+)"/g)].map((match) => match[1]);
for (const required of ['authForm','passwordForm','appPanel','picker','uploadProgress','installerForm','cancelUploadBtn']) {
  assert.ok(legacyIds.includes(required), 'Legacy interface is missing required element: ' + required);
}
assert.ok(!/signInWithOAuth\s*\(\s*\{\s*provider\s*:\s*['"]apple/i.test(legacyHtml), 'Apple OAuth must remain disabled');
const picker = legacyHtml.match(/<input[^>]*id="picker"[^>]*>/i)?.[0] || '';
assert.match(picker, /\bmultiple\b/, 'Legacy IPA picker must support multiple files');
assert.ok(legacyHtml.includes('.cloud-ring:after'), 'Legacy storage ring pseudo-element is missing');
assert.ok(legacyHtml.includes('padding-bottom:calc(190px + env(safe-area-inset-bottom))'), 'Legacy iPhone shell bottom spacing is missing');
assert.ok(legacyHtml.includes('white-space:nowrap'), 'Legacy storage usage value must not wrap');
assert.ok(legacyHtml.includes('var(--usage-deg,0deg)'), 'Legacy storage ring must reflect quota');
assert.match(legacyHtml, /activeUploadXhr\.abort\(\)/, 'Legacy upload cancellation must abort the request');
assert.ok(legacyHtml.includes('cloudru-upload.js'), 'Legacy Cloud.ru browser client must be loaded');
assert.match(legacyHtml, /VeyloCloudRu\.createApi\(client\)/, 'Legacy Cloud.ru client initialization is missing');
assert.match(legacyHtml, /VeyloCloudRu\.upload\(cloudApi,file/, 'Legacy IPA upload must use Cloud.ru multipart storage');
assert.match(legacyHtml, /maxFileSize\s*=\s*300\s*\*\s*1024\s*\*\s*1024/, 'Legacy frontend must enforce the 300 MiB limit');
assert.ok(!/DOMSubtreeModified/.test(legacyHtml), 'Deprecated DOM mutation event listener must not be used');

const uploadClient = fs.readFileSync('cloudru-upload.js', 'utf8');
assert.match(uploadClient, /xhr\.timeout\s*=\s*600000/, 'Cloud.ru part upload must have a finite timeout');
new Function(uploadClient);
assert.match(uploadClient, /partNumbers:\[idx\+1\]/, 'Multipart client must refresh presigned URLs for each part attempt');

const installerSource = fs.readFileSync('supabase/functions/veylo-ipa-installer/index.ts', 'utf8');
assert.ok(installerSource.includes('cloudFileId') && installerSource.includes('CLOUDRU_S3_BUCKET'), 'Installer must resolve owned Cloud.ru IPA files');
assert.ok(schema.includes("'ipa-manifests'") && schema.includes("application/xml"), 'Schema must create the private XML manifest bucket');
assert.ok(installerSource.includes('MANIFEST_BUCKET = "ipa-manifests"'), 'Installer must use the dedicated manifest bucket');
assert.ok(installerSource.includes('auth.getUser(token)'), 'Installer must validate the user session');
assert.ok(installerSource.includes('.list(user.id'), 'Installer must verify IPA ownership before signing');
assert.ok(installerSource.includes('created_at') && installerSource.includes('MANIFEST_RETENTION_MS'), 'Manifest cleanup must retain fresh manifests for concurrent requests');
assert.ok(installerSource.includes('contentType: "application/xml"'), 'Manifest upload must use the allowed XML MIME type');

console.log('VEYLO validation passed: catalog JavaScript parses, catalog selectors are unique, and legacy upload/installer checks remain covered.');
