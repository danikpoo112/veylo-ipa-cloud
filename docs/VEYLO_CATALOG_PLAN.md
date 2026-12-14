# VEYLO app catalog: implementation plan

## Product direction
VEYLO is changing from a personal IPA file locker into a public iPhone-app catalog with subscriptions. Users browse one catalog; VEYLO centrally manages catalog metadata and approved IPA assets. The old personal cloud-storage product is not part of the new experience.

## Content model
- **VEYLO Original** — applications owned by VEYLO.
- **VEYLO Partners** — third-party applications with documented permission to distribute.
- **VEYLO Community** — open-source or modified builds only when the license and redistribution rights explicitly allow it.
- No unauthorized, stolen, cracked, or DRM-bypassing binaries. A catalog listing is not permission to redistribute an IPA.

## Confirmed technical direction
- GitHub Pages: static public website.
- Supabase Auth: user accounts.
- Supabase Postgres: catalog, categories, versions, sources, rights records, admin roles, subscriptions and audit events.
- Cloud.ru S3: central private IPA object store, reusing the existing Cloud.ru S3 integration. Do not switch to Google Drive without an explicit decision.
- Supabase Edge Functions: privileged admin operations, upload orchestration, subscription checks and short-lived download/installation handoff.
- Apple distribution: choose and validate a supported distribution channel per app before exposing an installation action.

## Database foundation status
Migration `20261214192300_veylo_catalog_foundation` has been applied to the active Supabase project and stored in the implementation branch. It is additive only. It creates:
- `catalog_admins`, `app_categories`, `app_sources`, `apps`, `app_versions`.
- `app_rights_records`, `catalog_install_events`, `catalog_audit_events`.
- `subscription_plans`, `plan_entitlements`, `user_subscriptions`.
- Public metadata-only views `catalog_public_apps` and `catalog_public_versions`.

All new tables have RLS enabled. Public roles can read only published catalog metadata; IPA object keys and private rights/audit data are not granted to public clients. Administrator writes must go through a server-side function that validates the caller against `catalog_admins`.

## Current implementation status (14 December 2026)
- The catalog-first UI now connects to the Supabase public views and category table.
- Email sign-in/sign-up and password recovery are present; Apple OAuth is not enabled.
- App detail modal reads published version metadata.
- Admin panel supports category creation, app drafts, rights review and publication through `veylo-catalog-admin`.
- The additive database migrations are applied to the active Supabase project. Public grants and RLS were checked; anonymous access to private source records and IPA object keys is denied.
- Edge Function `veylo-catalog-admin` is active with JWT verification. No catalog administrator has been assigned yet.
- No IPA upload or installation is advertised. Cloud.ru ingestion and version upload are next.

## Implementation stages
1. Public catalog UI: fetch categories and published apps, search/filter, app detail and versions.
2. Admin tools: authenticate existing email account, check admin role, create/edit apps and categories, manage sources and rights evidence.
3. Catalog ingestion: adapt Cloud.ru multipart upload for administrator-owned app assets; inspect IPA metadata, calculate SHA-256, quarantine invalid files, and store private object keys.
4. Subscriptions: define plans, payment provider, webhook verification and server-side entitlements. Never let a browser update its own subscription status.
5. Distribution: validate App Store, TestFlight, alternative marketplace, web distribution or another supported route per app. Do not expose an install button until the route has been tested on a real iPhone.

## Safety and release
- Do not delete legacy user data, Supabase tables, buckets, functions or secrets.
- Keep Cloud.ru credentials and Supabase service-role keys server-side.
- Do not expose private IPA objects directly or publish long-lived storage URLs.
- Do not invent catalog listings, versions, checksums, rights approvals or installability.
- Keep work on `feature/veylo-catalog-foundation`; production `main` remains unchanged until review and explicit release approval.
