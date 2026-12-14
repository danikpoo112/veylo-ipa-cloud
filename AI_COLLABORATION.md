# VEYLO AI Collaboration

## Product direction (confirmed 2026-12-14)
VEYLO is being redesigned from a personal IPA cloud locker into a mixed-source iPhone app catalog with subscriptions. The public product is a catalog; IPA ingestion and storage are administrator-managed.

## Repository
- Repository: https://github.com/danikpoo112/veylo-ipa-cloud
- Production site: https://danikpoo112.github.io/veylo-ipa-cloud/
- Production branch: `main`
- Original catalog branch: `feature/veylo-app-catalog`
- Current implementation branch: `feature/veylo-catalog-ipa-upload` (PR #8 pending review)

## Confirmed scope
- Public catalog with search, categories, app detail pages and app versions.
- Mixed sources: VEYLO Original, partners with permission, and community/open-source builds only where redistribution rights are documented.
- Administrator-managed IPA ingestion; never personal user cloud storage.
- Supabase Auth/Postgres/Edge Functions for accounts, catalog, server-side roles and future subscription entitlements.
- Cloud.ru S3 is the intended central IPA object store, reusing the existing Cloud.ru integration; do not silently switch to Google Drive.
- Subscription/payment integration follows after catalog and access-control foundations.
- Select a valid Apple distribution route before promising one-tap installation.

## Current implementation status
- `feature/veylo-app-catalog` contains the first catalog visual shell and `legacy-cloud.html` reference.
- `feature/veylo-catalog-release` adds the catalog database migration.
- Supabase project has the additive catalog schema applied. Existing tables, storage, Cloud.ru upload records, users and Edge Functions remain intact.
- Catalog tables are empty; no fake apps or IPA files have been inserted.
- No production website deployment is claimed.
- Catalog UI, email account modal, category/search filtering, app details and administrator controls for catalog metadata and IPA versions are implemented across the current feature branches.
- Catalog schema and hardening migrations are applied to Supabase; the public view and private-column grants were verified.
- Edge Function `veylo-catalog-admin` is deployed ACTIVE v2 with `verify_jwt=true`; the project owner has been assigned in `catalog_admins`.
- Cloud.ru catalog IPA ingestion and app-version upload UI are implemented in `feature/veylo-catalog-ipa-upload`; first real-file/CORS end-to-end validation remains pending.
- `veylo-catalog-versions` is deployed ACTIVE v1 with `verify_jwt=true`; it uses the existing Cloud.ru S3 secrets and writes to private `catalog/` object keys.
- `catalog_upload_sessions` is applied in Supabase with RLS enabled, explicit deny policy and no anon/authenticated table grants.
- `catalog_public_versions` no longer exposes `install_url`; direct column SELECT is revoked for anon/authenticated.
- `veylo-catalog-access` is deployed ACTIVE v1 with `verify_jwt=true`; it checks active subscription and app entitlement before returning an installation URL.
- Subscription payments and production-verified installation routing are not yet completed.

## Security and release rules
- Do not delete old Supabase tables, buckets, Edge Functions, secrets, accounts or user data during the redesign.
- Never put service-role keys or Cloud.ru secrets in frontend code or Git.
- Admin permissions must be checked server-side using `catalog_admins`; never trust hidden buttons or user-editable metadata.
- Do not expose `ipa_object_key`, signed storage URLs, private rights evidence or audit records in public catalog queries.
- Do not publish a binary unless rights to redistribute it are documented and approved.
- Never claim an IPA is signed, downloadable or installable without an end-to-end test.
- Keep changes on feature branches and review a PR before changing production `main`.

## Handoff format
Record changed files, migration status, commit/PR links, actual tests and results, remaining manual steps, risks and rollback path.
