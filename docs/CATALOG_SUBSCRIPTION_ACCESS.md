# VEYLO: subscription-gated installation access

Public catalog metadata never includes an installation URL. `catalog_public_versions` intentionally omits `install_url`, and anon/authenticated roles no longer have column-level SELECT permission for that field on `app_versions`.

The `veylo-catalog-access` Edge Function requires a valid Supabase user session and checks:
- published app and published version;
- current approved redistribution record and verified source;
- active subscription whose plan is active and includes the app in `plan_entitlements`;
- valid HTTPS installation URL and available distribution channel.

Only after all checks does the function return the external installation URL and record an `install_link_created` event. A missing subscription returns HTTP 402 with `subscription_required`.

Payment checkout/webhooks are not connected yet. Subscription records must not be created from the browser; the eventual payment provider webhook or trusted server workflow must update `user_subscriptions`.
