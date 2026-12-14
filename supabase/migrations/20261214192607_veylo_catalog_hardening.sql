-- Tighten private catalog tables and index catalog foreign keys.
drop policy if exists "deny public access to app sources" on public.app_sources;
create policy "deny public access to app sources" on public.app_sources
  for all to anon, authenticated using (false) with check (false);
drop policy if exists "deny public access to app rights records" on public.app_rights_records;
create policy "deny public access to app rights records" on public.app_rights_records
  for all to anon, authenticated using (false) with check (false);
drop policy if exists "deny public access to catalog audit events" on public.catalog_audit_events;
create policy "deny public access to catalog audit events" on public.catalog_audit_events
  for all to anon, authenticated using (false) with check (false);

create index if not exists catalog_admins_created_by_idx on public.catalog_admins(created_by);
create index if not exists apps_source_id_idx on public.apps(source_id);
create index if not exists app_rights_records_app_id_idx on public.app_rights_records(app_id);
create index if not exists app_rights_records_source_id_idx on public.app_rights_records(source_id);
create index if not exists app_rights_records_reviewed_by_idx on public.app_rights_records(reviewed_by);
create index if not exists catalog_install_events_user_id_idx on public.catalog_install_events(user_id);
create index if not exists catalog_install_events_app_id_idx on public.catalog_install_events(app_id);
create index if not exists catalog_install_events_version_id_idx on public.catalog_install_events(app_version_id);
create index if not exists catalog_audit_events_actor_user_id_idx on public.catalog_audit_events(actor_user_id);
create index if not exists plan_entitlements_app_id_idx on public.plan_entitlements(app_id);
create index if not exists user_subscriptions_plan_id_idx on public.user_subscriptions(plan_id);
