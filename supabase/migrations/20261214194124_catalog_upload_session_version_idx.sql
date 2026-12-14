create index if not exists catalog_upload_sessions_version_idx on public.catalog_upload_sessions(app_version_id) where app_version_id is not null;
