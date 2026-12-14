# VEYLO AI Collaboration

## Product direction (confirmed 2026-12-14)
VEYLO is being redesigned from a personal IPA cloud locker into an iPhone app catalog.

## Repository
- Repository: https://github.com/danikpoo112/veylo-ipa-cloud
- Production site: https://danikpoo112.github.io/veylo-ipa-cloud/
- Production branch: main
- Current redesign branch: feature/veylo-app-catalog

## Confirmed scope
- Remove the personal user cloud-storage product experience.
- Build a public app catalog with search, categories and app detail pages.
- Keep an IPA ingestion/upload workflow, but repurpose it for administrator-managed catalog uploads.
- Google Drive is the intended central IPA store.
- Keep Supabase available for catalog metadata, authentication, administrator roles and later subscription entitlements.
- Subscription/payment integration is a later stage.
- A valid iOS signing/distribution route must be selected before promising one-tap or two-tap installation.

## Current branch status
- `index.html`: catalog-first responsive UI shell with working local search/category navigation and an honest empty state.
- `legacy-cloud.html`: snapshot of the previous cloud-storage interface for rollback/reference.
- `docs/VEYLO_CATALOG_PLAN.md`: backend, Drive, ingestion, security and release plan.
- Google Drive is not connected.
- Real catalog entries and IPA assets are not yet populated.
- Admin upload backend, subscription checks and IPA installation are not yet implemented.
- No changes have been made to production `main`; no production deployment is claimed.

## Rules
- Do not delete old Supabase buckets, tables, Edge Functions, secrets or user data during the redesign.
- Never put Google Drive credentials, refresh tokens, Supabase service-role keys or other secrets in frontend code or Git.
- Admin permissions must be enforced server-side, not by hiding a button.
- Never claim a file is uploaded, signed, downloadable or installable without a real end-to-end test.
- Keep changes on a feature branch and open/review a PR before changing production.
- Before enabling paid subscriptions, confirm provider availability, legal requirements, fees and payment flow for the target market.

## Handoff format
Record changed files, commit/PR links, actual tests and results, remaining manual steps, risks and rollback path.
