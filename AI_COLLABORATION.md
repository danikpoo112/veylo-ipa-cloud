# VEYLO AI Collaboration

## Product direction (confirmed 2026-12-14)
VEYLO IPA CLOUD is a personal iPhone IPA cloud. Every user has an individual account. There is no fixed 10 GB or other aggregate storage quota. The per-file upload ceiling is 300 MiB.

## Repository
- Repository: https://github.com/danikpoo112/veylo-ipa-cloud
- Production site: https://danikpoo112.github.io/veylo-ipa-cloud/
- Production branch: `main`
- Restoration branch: `feature/veylo-account-no-quota`

## Confirmed scope
- Restore email registration, login, password recovery and account profile.
- Keep per-user private file storage and iPhone-first UI.
- Keep Cloud.ru multipart IPA uploads, up to 300 MiB per file.
- Keep file listing, download, delete and OTA installer.
- Do not impose a fixed total storage quota.
- Do not enable Apple OAuth.

## Safety
- Preserve existing user files and accounts.
- Never expose service-role or Cloud.ru secrets in frontend code.
- Keep ownership checks server-side and in Storage RLS.
- Do not claim live auth, upload or OTA installation has passed until tested against the deployed Supabase and Cloud.ru services.
- Keep changes on a feature branch and review a PR before changing production.

## Handoff format
Record changed files, commit/PR links, actual tests and results, remaining manual steps, risks and rollback path.
