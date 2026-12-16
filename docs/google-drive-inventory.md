# Private Google Drive inventory (stage 1)

- Use a dedicated Google Cloud service account. Enable Google Drive API on its project. Grant no project-wide IAM role for Drive reads; grant Viewer on the one private IPA folder in Drive.
- Set `VEYLO_DRIVE_FOLDER_ID` and `VEYLO_DRIVE_SERVICE_ACCOUNT_JSON` in Supabase Edge Function Secrets. Never put credentials or the private folder URL in public source, frontend, CI logs, or chat. Use the private Dashboard and keep the JSON key there only. Revoke the key when no longer needed.
- The admin function action `list-drive-ipas` (optional `page_token`) returns just file metadata to existing owner/editor roles. The function verifies the user and administrator role before contacting Google. No download URLs, automatic publication, file access for subscribers, or database writes.
- Staging acceptance: a regular signed-in user gets 403, an admin sees a successful empty inventory after sharing the folder, and one authorized test IPA is listed after upload. Verify that neither the folder nor the file has “Anyone with the link” access.
- Next: attach a file to a reviewed draft/version and verify its supported Apple distribution channel with the rights holder. Do not equate signed IPA with a supported install path. Keep subscription checks and controlled delivery separate from this metadata inventory.

Mock test: `node --test scripts/test_drive_inventory.mjs`.
