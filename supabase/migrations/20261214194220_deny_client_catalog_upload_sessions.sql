drop policy if exists deny_client_all_catalog_upload_sessions on public.catalog_upload_sessions;
create policy deny_client_all_catalog_upload_sessions on public.catalog_upload_sessions for all to anon, authenticated using (false) with check (false);
