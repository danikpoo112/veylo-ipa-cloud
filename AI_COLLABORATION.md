# VEYLO AI Collaboration

This file is the shared handoff point for ChatGPT and Claude when working on VEYLO IPA CLOUD.

## Project
- Repository: https://github.com/danikpoo112/veylo-ipa-cloud
- Production site: https://danikpoo112.github.io/veylo-ipa-cloud/
- Main branch: main
- Current documented stack: HTML/CSS/JavaScript, Supabase Auth, Postgres and Storage, GitHub Pages, and the veylo-ipa-installer Supabase Edge Function.
- Current documented per-file frontend limit on Supabase Free: 50 MiB. A separate object-storage upload path is required for 300 MiB files.

## Working agreement
### ChatGPT
- Help plan architecture, clarify requirements, review changes, reason about bugs, and prepare implementation tasks.
- Review Claude's proposed changes and test evidence before recommending deployment.
- Keep this document and the project notes accurate when confirmed decisions change.

### Claude
- Inspect the repository before editing; do not assume undocumented code or infrastructure exists.
- Implement narrowly scoped changes and explain files changed, migration/deployment steps, and test results.
- Prefer a feature branch and pull request for risky or broad changes. Do not silently overwrite production configuration.
- Never commit credentials, access tokens, private keys, service-role keys, or .env files.

### Human owner
- Approve account connections, billing, production deployments, destructive actions, data migrations, and changes to access policies.
- Enter secrets directly into the provider's secure dashboard or secret manager. Do not paste secrets into chat or commit them.

## Handoff format
For each task, record: goal and acceptance criteria; relevant files and infrastructure; changes made (commit or pull request URL); tests actually run and results; remaining risks, manual steps, and rollback plan.

## Cloud storage migration guardrails
- Keep Supabase Auth and user identity as the source of truth unless a separately approved architecture decision changes this.
- Keep object storage private. Do not make user IPA files public.
- Enforce per-user object ownership on the server, not only in browser JavaScript.
- Use short-lived signed upload/download URLs or a server-mediated upload flow; never expose storage secret keys in frontend code.
- Support multipart/resumable uploads for large IPA files and report progress only from actual transfer events; report success only after server confirmation.
- Preserve existing files and metadata during migration. Do not delete the current Supabase bucket or data until a verified migration and rollback plan exist.
- Confirm provider limits, region, pricing, billing method, and overage behavior from current official documentation before enabling resources.
- A per-user application quota is not the same as the provider account's billing limit.

## Current status (update after verification)
- Supabase remains the documented authentication/database provider.
- The repository README documents Supabase Storage as the current file store.
- The owner has created a Cloud.ru Object Storage bucket named veylo-ipa-cloud in the provider console, but API credentials, endpoint, permissions, upload integration, and a successful 300 MiB test have not yet been verified.
- Do not claim Cloud.ru is connected to the website until a real authenticated upload and download test succeeds.
- Evolution cMCP setup is not yet verified. Do not claim this ChatGPT conversation is directly connected to Claude or Cloud.ru. Use this repository document and GitHub commits/PRs as the shared handoff mechanism.

## Next implementation task
Design and review a secure Cloud.ru S3-compatible storage integration for Supabase-backed VEYLO:
- verify Cloud.ru's current S3 API endpoint, credentials model, multipart support, and billing/limits;
- add server-side upload initiation/completion and signed download operations;
- retain Supabase Auth and enforce each user's 10 GiB application quota;
- test a file around 300 MiB, interrupted upload recovery, unauthorized access, download, and deletion;
- keep the existing Supabase Storage path available until migration is verified.