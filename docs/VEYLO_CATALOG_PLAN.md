# VEYLO app catalog: implementation plan

## Product direction
VEYLO is changing from a personal IPA file locker into a public iPhone-app discovery catalog. The personal cloud-storage experience is not part of the new product.

## Confirmed first-stage scope
- Public catalog landing page with search and category navigation.
- Catalog records will eventually include app name, icon, description, category, version, compatibility notes, source/provenance, IPA availability and last verification date.
- IPA files are centrally managed by VEYLO, not uploaded into individual user accounts.
- Google Drive is the intended IPA object store. The website must never receive or expose Google OAuth refresh tokens or service credentials.
- Existing Supabase project remains available for authentication/database until the replacement schema and policies are reviewed.
- Existing IPA upload capability is to be repurposed as an administrator-only catalog ingestion workflow, not exposed as personal user storage.
- Subscription and user entitlement checks are a later stage; no payment or subscription is represented as active in this first UI.

## Current implementation status
- The catalog-first visual shell is implemented in `index.html` on branch `feature/veylo-app-catalog`.
- The previous cloud interface is preserved in `legacy-cloud.html` on that branch for rollback/reference.
- The catalog is intentionally empty until a trusted app metadata source and approved IPA inventory are configured.
- Google Drive is NOT connected yet. No live IPA download or install action is advertised.
- The current interface does not claim that an IPA is signed or installable.

## Required backend before real catalog ingestion
1. Define a Supabase catalog schema (apps, app_versions, app_assets, ingestion_jobs, audit_events).
2. Add server-side Google Drive integration using a service account or OAuth flow supported by the selected Drive ownership model. Keep credentials in a server-side secret store.
3. Restrict ingestion to administrators using server-verified roles; never rely on a hidden frontend button.
4. Upload IPA from an admin interface to Drive, record the Drive file ID, checksum, size, version and provenance in Supabase.
5. Validate file type and inspect IPA metadata; quarantine unverified or malformed files.
6. Generate short-lived download access or proxy downloads through a controlled backend. Do not publish Drive service credentials or unrestricted folder access.
7. Add catalog search/filter APIs and cache metadata separately from binary IPA files.
8. Add an explicit subscription/entitlement model and payment integration only after provider, legal and billing requirements are confirmed.
9. Choose a legally supported iOS distribution/signing route. A web page cannot install arbitrary IPA files on every iPhone merely by linking to a file.

## Do not remove yet
- Do not delete Supabase tables, buckets, Edge Functions, secrets or old upload code as part of the visual redesign.
- Do not delete existing user files or metadata.
- Keep the legacy interface and existing production branch intact until the new branch passes review and deployment is explicitly approved.

## Acceptance criteria for this first UI
- Responsive layout for iPhone and desktop.
- Search field and category navigation work without a backend.
- Empty state clearly explains that catalog content is not yet connected.
- No false download/install buttons, fake progress, fake app listings or claims of a live Google Drive connection.
- Existing production site remains unchanged until merge/deployment.
