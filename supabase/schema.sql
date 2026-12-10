-- VEYLO IPA CLOUD: profiles, private bucket, per-user quota enforcement
-- Run this entire file in Supabase SQL Editor.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  used_bytes bigint not null default 0 check (used_bytes >= 0),
  quota_bytes bigint not null default 10737418240 check (quota_bytes > 0),
  created_at timestamptz not null default now()
);

grant select on table public.profiles to authenticated;

alter table public.profiles enable row level security;

drop policy if exists "Users read own profile" on public.profiles;
create policy "Users read own profile"
on public.profiles for select to authenticated
using ((select auth.uid()) = id);

create or replace function public.veylo_create_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id) values (new.id)
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists veylo_auth_user_created on auth.users;
create trigger veylo_auth_user_created
after insert on auth.users
for each row execute function public.veylo_create_profile();

revoke all on function public.veylo_create_profile() from public, anon, authenticated;

insert into public.profiles (id)
select id from auth.users
on conflict (id) do nothing;

insert into storage.buckets
(id, name, public, file_size_limit, allowed_mime_types)
values (
  'ipa-files',
  'ipa-files',
  false,
  1073741824,
  array['application/octet-stream','application/zip']
)
on conflict (id) do update
set public = false,
    file_size_limit = 1073741824,
    allowed_mime_types = array['application/octet-stream','application/zip'];

-- Installation manifests are isolated from user IPA files and quota accounting.
-- No client RLS policies are added: only the Edge Function service role accesses this private bucket.
insert into storage.buckets
(id, name, public, file_size_limit, allowed_mime_types)
values (
  'ipa-manifests',
  'ipa-manifests',
  false,
  1048576,
  array['application/xml','text/xml']
)
on conflict (id) do update
set public = false,
    file_size_limit = 1048576,
    allowed_mime_types = array['application/xml','text/xml'];

drop policy if exists "VEYLO read own files" on storage.objects;
create policy "VEYLO read own files"
on storage.objects for select to authenticated
using (
  bucket_id = 'ipa-files'
  and (storage.foldername(name))[1] = (select auth.uid())::text
);

drop policy if exists "VEYLO upload own files" on storage.objects;
create policy "VEYLO upload own files"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'ipa-files'
  and (storage.foldername(name))[1] = auth.uid()::text
);

drop policy if exists "VEYLO delete own files" on storage.objects;
create policy "VEYLO delete own files"
on storage.objects for delete to authenticated
using (
  bucket_id = 'ipa-files'
  and (storage.foldername(name))[1] = auth.uid()::text
);

-- Keep the per-user usage counter in sync with actual objects.
-- The trigger runs in the same transaction as the Storage write, so an over-quota
-- upload is rejected and the object is not committed.
create or replace function public.veylo_track_storage_usage()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_user uuid;
  new_user uuid;
  old_size bigint := 0;
  new_size bigint := 0;
  affected integer;
begin
  if tg_op = 'INSERT' then
    if new.bucket_id <> 'ipa-files' then
      return new;
    end if;
    new_user := ((storage.foldername(new.name))[1])::uuid;
    new_size := coalesce(nullif(new.metadata->>'size', '')::bigint, 0);
    update public.profiles
      set used_bytes = used_bytes + new_size
      where id = new_user
        and used_bytes + new_size <= quota_bytes;
    get diagnostics affected = row_count;
    if affected = 0 then
      raise exception 'VEYLO storage quota exceeded or profile missing';
    end if;
    return new;

  elsif tg_op = 'DELETE' then
    if old.bucket_id <> 'ipa-files' then
      return old;
    end if;
    old_user := ((storage.foldername(old.name))[1])::uuid;
    old_size := coalesce(nullif(old.metadata->>'size', '')::bigint, 0);
    update public.profiles
      set used_bytes = greatest(0, used_bytes - old_size)
      where id = old_user;
    return old;

  elsif tg_op = 'UPDATE' then
    if old.bucket_id = 'ipa-files' then
      old_user := ((storage.foldername(old.name))[1])::uuid;
      old_size := coalesce(nullif(old.metadata->>'size', '')::bigint, 0);
    end if;
    if new.bucket_id = 'ipa-files' then
      new_user := ((storage.foldername(new.name))[1])::uuid;
      new_size := coalesce(nullif(new.metadata->>'size', '')::bigint, 0);
    end if;

    if old_user is not null and old_user = new_user then
      update public.profiles
        set used_bytes = used_bytes - old_size + new_size
        where id = new_user
          and used_bytes - old_size + new_size >= 0
          and used_bytes - old_size + new_size <= quota_bytes;
      get diagnostics affected = row_count;
      if affected = 0 then
        raise exception 'VEYLO storage quota exceeded or profile missing';
      end if;
    else
      if old_user is not null then
        update public.profiles
          set used_bytes = greatest(0, used_bytes - old_size)
          where id = old_user;
      end if;
      if new_user is not null then
        update public.profiles
          set used_bytes = used_bytes + new_size
          where id = new_user
            and used_bytes + new_size <= quota_bytes;
        get diagnostics affected = row_count;
        if affected = 0 then
          raise exception 'VEYLO storage quota exceeded or profile missing';
        end if;
      end if;
    end if;
    return new;
  end if;

  return null;
end;
$$;

drop trigger if exists veylo_storage_usage on storage.objects;
create trigger veylo_storage_usage
after insert or update or delete on storage.objects
for each row execute function public.veylo_track_storage_usage();

revoke all on function public.veylo_track_storage_usage() from public, anon, authenticated;

-- Recalculate counters when this schema is applied again.
update public.profiles p
set used_bytes = coalesce((
  select sum(coalesce(nullif(o.metadata->>'size', '')::bigint, 0))
  from storage.objects o
  where o.bucket_id = 'ipa-files'
    and (storage.foldername(o.name))[1] = p.id::text
), 0);
