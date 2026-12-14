create table if not exists public.catalog_upload_sessions (
  id uuid primary key default gen_random_uuid(),
  app_id uuid not null references public.apps(id) on delete cascade,
  actor_user_id uuid not null references auth.users(id) on delete cascade,
  object_key text not null unique,
  file_name text not null,
  declared_size bigint not null check (declared_size > 0 and declared_size <= 314572800),
  status text not null default 'pending' check (status in ('pending','completed','aborted','expired')),
  expires_at timestamptz not null default (now() + interval '30 minutes'),
  app_version_id uuid references public.app_versions(id) on delete set null,
  created_at timestamptz not null default now(),
  completed_at timestamptz
);
create index if not exists catalog_upload_sessions_actor_status_idx
  on public.catalog_upload_sessions(actor_user_id,status,expires_at);
create index if not exists catalog_upload_sessions_app_idx
  on public.catalog_upload_sessions(app_id,created_at desc);
alter table public.catalog_upload_sessions enable row level security;
revoke all on public.catalog_upload_sessions from anon, authenticated;
grant all on public.catalog_upload_sessions to service_role;
