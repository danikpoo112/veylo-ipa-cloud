# Private Google Drive inventory (stage 1)

- Use a dedicated Google Cloud service account. Enable Google Drive API on its project. Grant no project-wide IAM role for Drive reads; grant Viewer on the one private IPA folder in Drive.
- Set `VEYLO_DRIVE_FOLDER_ID` and `VEYLO_DRIVE_SERVICE_ACCOUNT_JSON` in Supabase Edge Function Secrets. Never put credentials or the private folder URL in public source, frontend, CI logs, or chat. Use the private Dashboard and keep the JSON key there only. Revoke the key when no longer needed.
- The admin function action `list-drive-ipas` (optional `page_token`) returns just file metadata to existing owner/editor roles. The function verifies the user and administrator role before contacting Google. No download URLs, automatic publication, file access for subscribers, or database writes.
- Staging acceptance: a regular signed-in user gets 403, an admin sees a successful empty inventory after sharing the folder, and one authorized test IPA is listed after upload. Verify that neither the folder nor the file has “Anyone with the link” access.
- Next: attach a file to a reviewed draft/version and verify its supported Apple distribution channel with the rights holder. Do not equate signed IPA with a supported install path. Keep subscription checks and controlled delivery separate from this metadata inventory.

Mock test: `node --test scripts/test_drive_inventory.mjs`.

## Staging checks

Use a separate test Supabase project with the catalog schema and test identities.
Deploy the branch version of veylo-catalog-admin there with JWT verification enabled.
Point the test frontend at that project using a staging-only config.js and allow
the test origin. The repository config targets the existing site. Do not use it
for staging acceptance or commit a replacement containing private credentials.

- In the test project only, set both secrets in Edge Functions → Secrets. The
  service account value is the complete JSON, preserving escaped PEM newlines.
- Under Управление → Google Drive, refresh as owner/editor. A 503 indicates
  missing configuration. A 502 indicates the service could not read Drive.
  Check the API, key, folder ID and Viewer grant privately. An empty page can
  still have a continuation token because filtering happens after listing.
- Verify HTTP 403 for a signed-in non-admin calling list-drive-ipas directly,
  then verify a successful empty response as an admin. Upload only an approved
  test build privately and compare its filename and byte count after refresh.
  The tab lists metadata only. It never creates a catalog app or installation.
- Offline checks: node --experimental-strip-types --test scripts/test_drive_inventory.mjs scripts/test_drive_access.mjs
  (Node 22.15+), then python3 scripts/test_catalog.py with Playwright Chromium.
  These checks do not establish Google or Supabase connectivity.
