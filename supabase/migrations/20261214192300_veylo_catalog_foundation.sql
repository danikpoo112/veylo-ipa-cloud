-- VEYLO catalog foundation. Additive only: preserves legacy cloud tables, buckets and files.
create extension if not exists pgcrypto;

create table if not exists public.catalog_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'editor' check (role in ('owner','editor','reviewer')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id) on delete set null
);
create table if not exists public.app_categories (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'),
  title text not null check (length(trim(title)) between 1 and 60),
  description text,
  sort_order integer not null default 100,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.app_sources (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 160),
  source_type text not null check (source_type in ('original','partner','open_source','community')),
  developer_name text,
  website_url text,
  rights_status text not null default 'pending' check (rights_status in ('pending','verified','rejected','expired')),
  rights_notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.apps (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'),
  name text not null check (length(trim(name)) between 1 and 100),
  tagline text,
  description text not null default '',
  developer_name text,
  category_id uuid references public.app_categories(id) on delete set null,
  source_id uuid references public.app_sources(id) on delete restrict,
  icon_url text,
  screenshots jsonb not null default '[]'::jsonb check (jsonb_typeof(screenshots) = 'array'),
  min_ios_version text,
  status text not null default 'draft' check (status in ('draft','pending_review','published','suspended','archived')),
  is_featured boolean not null default false,
  sort_order integer not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  published_at timestamptz
);
create index if not exists apps_public_catalog_idx on public.apps (status, is_featured desc, sort_order, name);
create index if not exists apps_category_idx on public.apps (category_id, status);

create table if not exists public.app_versions (
  id uuid primary key default gen_random_uuid(),
  app_id uuid not null references public.apps(id) on delete cascade,
  version text not null check (length(trim(version)) between 1 and 40),
  build_number text,
  release_notes text,
  min_ios_version text,
  max_ios_version text,
  bundle_id text,
  ipa_object_key text,
  ipa_size_bytes bigint check (ipa_size_bytes is null or ipa_size_bytes > 0),
  sha256 text check (sha256 is null or sha256 ~ '^[a-fA-F0-9]{64}$'),
  signing_status text not null default 'unknown' check (signing_status in ('unknown','verified','rejected','expired')),
  distribution_channel text not null default 'not_available' check (distribution_channel in ('app_store','testflight','alternative_marketplace','web_distribution','external_link','not_available')),
  install_url text,
  status text not null default 'draft' check (status in ('draft','published','withdrawn')),
  released_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (app_id, version, build_number)
);
create index if not exists app_versions_public_idx on public.app_versions (app_id, status, released_at desc);

create table if not exists public.app_rights_records (
  id uuid primary key default gen_random_uuid(),
  app_id uuid not null references public.apps(id) on delete cascade,
  source_id uuid references public.app_sources(id) on delete set null,
  rights_basis text not null check (rights_basis in ('owned','written_permission','open_source_license','official_distribution','other')),
  license_identifier text,
  evidence_reference text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','expired')),
  reviewed_by uuid references auth.users(id) on delete set null,
  reviewed_at timestamptz,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);
create table if not exists public.subscription_plans (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  description text,
  price_minor integer check (price_minor is null or price_minor >= 0),
  currency text not null default 'EUR' check (currency ~ '^[A-Z]{3}$'),
  billing_interval text not null default 'month' check (billing_interval in ('month','year','one_time')),
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.plan_entitlements (
  plan_id uuid not null references public.subscription_plans(id) on delete cascade,
  app_id uuid not null references public.apps(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (plan_id, app_id)
);
create table if not exists public.user_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  plan_id uuid not null references public.subscription_plans(id) on delete restrict,
  status text not null default 'pending' check (status in ('pending','active','past_due','cancelled','expired','refunded')),
  starts_at timestamptz,
  current_period_end timestamptz,
  provider text,
  provider_subscription_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists user_subscriptions_user_status_idx on public.user_subscriptions (user_id, status, current_period_end desc);

create table if not exists public.catalog_install_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  app_id uuid not null references public.apps(id) on delete cascade,
  app_version_id uuid references public.app_versions(id) on delete set null,
  distribution_channel text not null,
  event_type text not null check (event_type in ('install_link_created','install_started','install_reported','download_link_created')),
  created_at timestamptz not null default now()
);
create table if not exists public.catalog_audit_events (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.catalog_touch_updated_at()
returns trigger language plpgsql set search_path = ''
as $$ begin new.updated_at = now(); return new; end; $$;
revoke all on function public.catalog_touch_updated_at() from public, anon, authenticated;

do $$
declare t text;
begin
  foreach t in array array['app_categories','app_sources','apps','app_versions','subscription_plans','user_subscriptions'] loop
    execute format('drop trigger if exists %I on public.%I', 'catalog_touch_'||t, t);
    execute format('create trigger %I before update on public.%I for each row execute function public.catalog_touch_updated_at()', 'catalog_touch_'||t, t);
  end loop;
end;
$$;

alter table public.catalog_admins enable row level security;
alter table public.app_categories enable row level security;
alter table public.app_sources enable row level security;
alter table public.apps enable row level security;
alter table public.app_versions enable row level security;
alter table public.app_rights_records enable row level security;
alter table public.subscription_plans enable row level security;
alter table public.plan_entitlements enable row level security;
alter table public.user_subscriptions enable row level security;
alter table public.catalog_install_events enable row level security;
alter table public.catalog_audit_events enable row level security;

drop policy if exists "catalog admins read own role" on public.catalog_admins;
create policy "catalog admins read own role" on public.catalog_admins for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "active categories are public" on public.app_categories;
create policy "active categories are public" on public.app_categories for select to anon, authenticated using (is_active = true);
drop policy if exists "published apps are public" on public.apps;
create policy "published apps are public" on public.apps for select to anon, authenticated using (status = 'published');
drop policy if exists "published versions of published apps are public" on public.app_versions;
create policy "published versions of published apps are public" on public.app_versions for select to anon, authenticated using (
  status = 'published' and exists (select 1 from public.apps a where a.id = app_versions.app_id and a.status = 'published')
);
drop policy if exists "active plans are public" on public.subscription_plans;
create policy "active plans are public" on public.subscription_plans for select to anon, authenticated using (is_active = true);
drop policy if exists "entitlements of active plans are public" on public.plan_entitlements;
create policy "entitlements of active plans are public" on public.plan_entitlements for select to anon, authenticated using (
  exists (select 1 from public.subscription_plans p where p.id = plan_entitlements.plan_id and p.is_active = true)
  and exists (select 1 from public.apps a where a.id = plan_entitlements.app_id and a.status = 'published')
);
drop policy if exists "users read own subscriptions" on public.user_subscriptions;
create policy "users read own subscriptions" on public.user_subscriptions for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "users read own install events" on public.catalog_install_events;
create policy "users read own install events" on public.catalog_install_events for select to authenticated using ((select auth.uid()) = user_id);

create or replace view public.catalog_public_apps with (security_invoker = true) as
select a.id,a.slug,a.name,a.tagline,a.description,a.developer_name,a.icon_url,a.screenshots,a.min_ios_version,a.is_featured,a.created_at,a.published_at,c.slug as category_slug,c.title as category_title
from public.apps a left join public.app_categories c on c.id=a.category_id
where a.status='published' and (c.id is null or c.is_active=true);

create or replace view public.catalog_public_versions with (security_invoker = true) as
select v.id,v.app_id,v.version,v.build_number,v.release_notes,v.min_ios_version,v.max_ios_version,v.bundle_id,v.ipa_size_bytes,v.signing_status,v.distribution_channel,
case when v.distribution_channel in ('app_store','testflight','alternative_marketplace','web_distribution','external_link') then v.install_url else null end as install_url,
v.released_at
from public.app_versions v join public.apps a on a.id=v.app_id
where v.status='published' and a.status='published';

-- Explicit grants are required for new public-schema objects in current Supabase projects.
grant select (id,slug,title,description,sort_order,is_active) on public.app_categories to anon,authenticated;
grant select (id,slug,name,tagline,description,developer_name,category_id,icon_url,screenshots,min_ios_version,status,is_featured,sort_order,created_at,updated_at,published_at) on public.apps to anon,authenticated;
grant select (id,app_id,version,build_number,release_notes,min_ios_version,max_ios_version,bundle_id,ipa_size_bytes,signing_status,distribution_channel,install_url,status,released_at,created_at,updated_at) on public.app_versions to anon,authenticated;
grant select (id,code,name,description,price_minor,currency,billing_interval,is_active) on public.subscription_plans to anon,authenticated;
grant select (plan_id,app_id,created_at) on public.plan_entitlements to anon,authenticated;
grant select (user_id,role,created_at) on public.catalog_admins to authenticated;
grant select (id,user_id,plan_id,status,starts_at,current_period_end,provider,created_at,updated_at) on public.user_subscriptions to authenticated;
grant select (id,user_id,app_id,app_version_id,distribution_channel,event_type,created_at) on public.catalog_install_events to authenticated;
grant select on public.catalog_public_apps,public.catalog_public_versions to anon,authenticated;
grant all on public.catalog_admins,public.app_categories,public.app_sources,public.apps,public.app_versions,public.app_rights_records,public.subscription_plans,public.plan_entitlements,public.user_subscriptions,public.catalog_install_events,public.catalog_audit_events to service_role;
grant usage,select on all sequences in schema public to service_role;
