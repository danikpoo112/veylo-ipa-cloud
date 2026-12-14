const fs = require('node:fs');
const assert = require('node:assert/strict');

const html = fs.readFileSync('index.html', 'utf8');
const legacyHtml = fs.readFileSync('legacy-cloud.html', 'utf8');
const config = fs.readFileSync('config.js', 'utf8');
const schema = fs.readFileSync('supabase/schema.sql', 'utf8');
const quotaMigration = fs.readFileSync('supabase/migrations/20261214000000_remove_storage_quota.sql', 'utf8');
const upload = fs.readFileSync('cloudru-upload.js', 'utf8');
const core = fs.readFileSync('supabase/functions/cloudru-files/_shared/cloudru-core.ts', 'utf8');
const catalogMigration = fs.readFileSync('supabase/migrations/20261214192300_veylo_catalog_foundation.sql', 'utf8');
const catalogHardening = fs.readFileSync('supabase/migrations/20261214192607_veylo_catalog_hardening.sql', 'utf8');
const catalogAdmin = fs.readFileSync('supabase/functions/veylo-catalog-admin/index.ts', 'utf8');
const catalogUploadMigration = fs.readFileSync('supabase/migrations/20261214193816_catalog_upload_sessions.sql', 'utf8');
const catalogUploadIndexMigration = fs.readFileSync('supabase/migrations/20261214194124_catalog_upload_session_version_idx.sql', 'utf8');
const catalogUploadPolicyMigration = fs.readFileSync('supabase/migrations/20261214194220_deny_client_catalog_upload_sessions.sql', 'utf8');
const catalogVersions = fs.readFileSync('supabase/functions/veylo-catalog-versions/index.ts', 'utf8');
const privateInstallMigration = fs.readFileSync('supabase/migrations/20261214194355_catalog_private_install_links.sql', 'utf8');
const catalogAccess = fs.readFileSync('supabase/functions/veylo-catalog-access/index.ts', 'utf8');

const ids = [...html.matchAll(/\bid="([^"]+)"/g)].map((match) => match[1]);
const duplicateIds = ids.filter((id, index) => ids.indexOf(id) !== index);
assert.deepEqual(duplicateIds, [], 'Catalog HTML contains duplicate IDs');
for (const required of ['search','cards','resultCount','authModal','detailModal','adminModal','adminOpen','adminVersionTab','versionForm','versionAppSelect','ipaFile','uploadProgress','versionList']) {
  assert.ok(ids.includes(required), 'Catalog is missing element: ' + required);
}
for (const required of ['signInWithPassword','auth.signUp','resetPasswordForEmail','catalog_public_apps','veylo-catalog-admin','veylo-catalog-versions','veylo-catalog-access','create-upload','complete-upload','resolve-install-link']) {
  assert.ok(html.includes(required), 'Catalog feature is missing: ' + required);
}
assert.ok(!/Игры|Музыка и медиа/.test(html), 'Unrequested catalog categories must not appear');
assert.ok(html.includes('Готовим первую подборку'), 'Catalog must show an honest empty state');
assert.ok(!/href=["'][^"']+\.ipa/i.test(html), 'Catalog must not expose raw IPA links');
assert.ok(!/service_role|sb_secret_/i.test(config), 'A privileged Supabase key must never be shipped to the browser');
assert.ok(config.includes('sb_publishable_'), 'Catalog frontend must use a publishable Supabase key');

for (const table of ['catalog_admins','app_categories','app_sources','apps','app_versions','app_rights_records','subscription_plans','plan_entitlements','user_subscriptions']) {
  assert.ok(catalogMigration.includes('public.' + table), 'Catalog migration is missing: ' + table);
}
assert.ok(catalogMigration.includes('security_invoker = true'), 'Public catalog views must use invoker security');
assert.ok(catalogMigration.includes('grant select on public.catalog_public_apps'), 'Public catalog view must be explicitly granted');
assert.ok(!/grant select[^;]*ipa_object_key/i.test(catalogMigration), 'IPA object keys must not be exposed to public clients');
assert.ok(catalogHardening.includes('using (false) with check (false)'), 'Private catalog tables need explicit deny policies');
assert.ok(catalogAdmin.includes('auth.getUser') && catalogAdmin.includes('catalog_admins'), 'Admin API must validate the user and admin role server-side');
assert.ok(catalogAdmin.includes('evidence_reference') && catalogAdmin.includes('rights_status'), 'Admin API must record redistribution rights evidence');
assert.ok(catalogUploadMigration.includes('enable row level security') && catalogUploadMigration.includes('revoke all'), 'Catalog upload sessions must be private');
assert.ok(catalogUploadIndexMigration.includes('catalog_upload_sessions_version_idx'), 'Catalog upload session version reference must be indexed');
assert.ok(catalogUploadPolicyMigration.includes('using (false) with check (false)'), 'Catalog upload sessions must explicitly deny client access');
assert.ok(catalogVersions.includes('auth.getUser') && catalogVersions.includes('catalog_admins'), 'Version API must verify the user and admin role');
assert.ok(catalogVersions.includes('getSignedUrl') && catalogVersions.includes('HeadObjectCommand'), 'IPA uploads must use signed Cloud.ru URLs and server-side size verification');
assert.ok(catalogVersions.includes('MAX_BYTES=314572800') && catalogVersions.includes('signing_status:"unknown"'), 'Upload size and signing state must be explicit');
assert.ok(catalogVersions.includes('requireRights') && catalogVersions.includes('publish-version'), 'Version publication must require approved rights');
assert.ok(privateInstallMigration.includes('revoke select (install_url)'), 'Installation URLs must not be public table columns');
assert.ok(!/install_url/.test(privateInstallMigration.split('create view public.catalog_public_versions')[1].split(';')[0]), 'Public version view must omit installation URLs');
assert.ok(catalogAccess.includes('subscription_required') && catalogAccess.includes('plan_entitlements') && catalogAccess.includes('user_subscriptions'), 'Install-link resolver must enforce subscription entitlements');
assert.ok(html.includes('veylo-catalog-access') && html.includes('data-install-version'), 'Public UI must request install links from the access API');

const legacyIds = [...legacyHtml.matchAll(/\bid="([^"]+)"/g)].map((match) => match[1]);
for (const required of ['authForm','passwordForm','appPanel','picker','uploadProgress','installerForm','cancelUploadBtn']) {
  assert.ok(legacyIds.includes(required), 'Legacy cloud snapshot is missing: ' + required);
}
assert.ok(!/signInWithOAuth\s*\(\s*\{\s*provider\s*:\s*['"]apple/i.test(legacyHtml), 'Apple OAuth must remain disabled');
assert.ok(legacyHtml.includes('cloudru-upload.js'), 'Legacy Cloud.ru client must remain preserved');
assert.match(legacyHtml, /VeyloCloudRu\.upload\(cloudApi,file/, 'Legacy IPA upload must remain available in rollback snapshot');

assert.ok(!/quota_bytes|quota exceeded/i.test(schema), 'Fixed storage quota remains in the base schema');
assert.ok(quotaMigration.includes('drop column if exists quota_bytes'), 'Quota-removal migration must remain present');
assert.ok(!/quota_exceeded|quota\s*:\s*number/i.test(core), 'Cloud.ru API still exposes quota errors');
new Function(upload);
for (const match of html.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/gi)) {
  if (match[1].trim()) new Function(match[1]);
}
console.log('VEYLO validation passed: catalog UI, account flows, secure admin schema, private IPA upload flow and legacy Cloud.ru snapshot are covered.');
