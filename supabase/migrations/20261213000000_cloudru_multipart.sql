-- VEYLO IPA CLOUD: Cloud.ru S3 multipart storage.
-- Applied to Supabase project hsebrtllstatcztmdpxe.
create table if not exists public.cloudru_usage (
  user_id uuid primary key references auth.users(id) on delete cascade,
  used_bytes bigint not null default 0 check (used_bytes >= 0),
  reserved_bytes bigint not null default 0 check (reserved_bytes >= 0),
  updated_at timestamptz not null default now()
);
create table if not exists public.upload_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  object_key text not null unique,
  s3_upload_id text,
  file_name text not null,
  declared_size bigint not null check (declared_size > 0 and declared_size <= 314572800),
  part_size integer not null check (part_size >= 5242880),
  part_count integer not null check (part_count between 1 and 10000),
  status text not null default 'active' check (status in ('active','completed','aborted','expired')),
  s3_cleaned boolean not null default false,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '24 hours',
  completed_at timestamptz,
  check (object_key like 'users/' || user_id::text || '/%')
);
create index if not exists upload_sessions_user_status_idx on public.upload_sessions(user_id,status);
create index if not exists upload_sessions_expiry_idx on public.upload_sessions(status,expires_at);
create table if not exists public.ipa_files (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  object_key text not null unique,
  file_name text not null,
  size_bytes bigint not null check (size_bytes > 0 and size_bytes <= 314572800),
  created_at timestamptz not null default now(),
  check (object_key like 'users/' || user_id::text || '/%')
);
create index if not exists ipa_files_user_created_idx on public.ipa_files(user_id,created_at desc);

alter table public.cloudru_usage enable row level security;
alter table public.upload_sessions enable row level security;
alter table public.ipa_files enable row level security;
drop policy if exists cloudru_usage_select_own on public.cloudru_usage;
create policy cloudru_usage_select_own on public.cloudru_usage for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists ipa_files_select_own on public.ipa_files;
create policy ipa_files_select_own on public.ipa_files for select to authenticated using (user_id = (select auth.uid()));
revoke all on public.cloudru_usage,public.upload_sessions,public.ipa_files from anon,authenticated;
grant select on public.cloudru_usage,public.ipa_files to authenticated;

create or replace function public._cloudru_release_expired(p_user uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare v_released bigint;
begin
  perform 1 from cloudru_usage where user_id=p_user for update;
  with expired as (
    update upload_sessions set status='expired'
    where user_id=p_user and status='active' and expires_at<now()
    returning declared_size
  ) select coalesce(sum(declared_size),0) into v_released from expired;
  if v_released>0 then
    update cloudru_usage set reserved_bytes=greatest(0,reserved_bytes-v_released),updated_at=now()
    where user_id=p_user;
  end if;
end $$;

create or replace function public.cloudru_reserve_upload(p_user uuid,p_file_name text,p_size bigint,p_object_key text,p_part_size int,p_part_count int)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_quota bigint;v_legacy bigint;v_used bigint;v_reserved bigint;v_active int;v_id uuid;
begin
  if p_size is null or p_size<=0 or p_size>314572800 then raise exception 'size_limit'; end if;
  if p_object_key is null or p_object_key not like 'users/'||p_user::text||'/%' then raise exception 'bad_key'; end if;
  insert into cloudru_usage(user_id) values(p_user) on conflict(user_id) do nothing;
  perform 1 from cloudru_usage where user_id=p_user for update;
  perform _cloudru_release_expired(p_user);
  select used_bytes,reserved_bytes into v_used,v_reserved from cloudru_usage where user_id=p_user;
  select quota_bytes,used_bytes into v_quota,v_legacy from profiles where id=p_user;
  v_quota:=coalesce(v_quota,10737418240);v_legacy:=coalesce(v_legacy,0);
  select count(*) into v_active from upload_sessions where user_id=p_user and status='active';
  if v_active>=3 then raise exception 'too_many_sessions'; end if;
  if v_legacy+v_used+v_reserved+p_size>v_quota then raise exception 'quota_exceeded'; end if;
  insert into upload_sessions(user_id,object_key,file_name,declared_size,part_size,part_count)
  values(p_user,p_object_key,p_file_name,p_size,p_part_size,p_part_count) returning id into v_id;
  update cloudru_usage set reserved_bytes=reserved_bytes+p_size,updated_at=now() where user_id=p_user;
  return v_id;
end $$;

create or replace function public.cloudru_complete_upload(p_user uuid,p_session uuid,p_actual bigint)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare s upload_sessions;v_file uuid;
begin
  insert into cloudru_usage(user_id) values(p_user) on conflict(user_id) do nothing;
  perform 1 from cloudru_usage where user_id=p_user for update;
  select * into s from upload_sessions where id=p_session and user_id=p_user for update;
  if not found then raise exception 'not_found'; end if;
  if s.status='completed' then select id into v_file from ipa_files where object_key=s.object_key;return v_file;end if;
  if s.status<>'active' then raise exception 'not_active';end if;
  if p_actual is distinct from s.declared_size then raise exception 'size_mismatch';end if;
  insert into ipa_files(user_id,object_key,file_name,size_bytes)
  values(p_user,s.object_key,s.file_name,p_actual) returning id into v_file;
  update upload_sessions set status='completed',completed_at=now() where id=s.id;
  update cloudru_usage set reserved_bytes=greatest(0,reserved_bytes-s.declared_size),used_bytes=used_bytes+p_actual,updated_at=now() where user_id=p_user;
  return v_file;
end $$;

create or replace function public.cloudru_abort_upload(p_user uuid,p_session uuid)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
declare s upload_sessions;
begin
  perform 1 from cloudru_usage where user_id=p_user for update;
  select * into s from upload_sessions where id=p_session and user_id=p_user for update;
  if not found then raise exception 'not_found';end if;
  if s.status='active' then
    update upload_sessions set status='aborted' where id=s.id;
    update cloudru_usage set reserved_bytes=greatest(0,reserved_bytes-s.declared_size),updated_at=now() where user_id=p_user;
  end if;
end $$;

create or replace function public.cloudru_delete_file(p_user uuid,p_file uuid)
returns text language plpgsql security definer set search_path=public,pg_temp as $$
declare f ipa_files;
begin
  perform 1 from cloudru_usage where user_id=p_user for update;
  select * into f from ipa_files where id=p_file and user_id=p_user for update;
  if not found then raise exception 'not_found';end if;
  delete from ipa_files where id=f.id;
  update cloudru_usage set used_bytes=greatest(0,used_bytes-f.size_bytes),updated_at=now() where user_id=p_user;
  return f.object_key;
end $$;

create or replace function public.cloudru_usage_summary(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_used bigint:=0;v_res bigint:=0;v_quota bigint;v_legacy bigint;
begin
  select used_bytes,reserved_bytes into v_used,v_res from cloudru_usage where user_id=p_user;
  select quota_bytes,used_bytes into v_quota,v_legacy from profiles where id=p_user;
  return jsonb_build_object('used',coalesce(v_used,0),'reserved',coalesce(v_res,0),'legacy',coalesce(v_legacy,0),'quota',coalesce(v_quota,10737418240));
end $$;

create or replace function public.cloudru_expire_sessions()
returns table(id uuid,object_key text,s3_upload_id text)
language plpgsql security definer set search_path=public,pg_temp as $$
declare r record;
begin
  for r in select distinct user_id from upload_sessions where status='active' and expires_at<now() loop
    perform _cloudru_release_expired(r.user_id);
  end loop;
  return query select s.id,s.object_key,s.s3_upload_id from upload_sessions s
    where s.status='expired' and not s.s3_cleaned and s.s3_upload_id is not null limit 200;
end $$;

create or replace function public.cloudru_mark_cleaned(p_ids uuid[])
returns void language sql security definer set search_path=public,pg_temp as $$
  update upload_sessions set s3_cleaned=true where id=any(p_ids);
$$;

revoke all on function public._cloudru_release_expired(uuid),public.cloudru_reserve_upload(uuid,text,bigint,text,int,int),public.cloudru_complete_upload(uuid,uuid,bigint),public.cloudru_abort_upload(uuid,uuid),public.cloudru_delete_file(uuid,uuid),public.cloudru_usage_summary(uuid),public.cloudru_expire_sessions(),public.cloudru_mark_cleaned(uuid[]) from public,anon,authenticated;
grant execute on function public.cloudru_reserve_upload(uuid,text,bigint,text,int,int),public.cloudru_complete_upload(uuid,uuid,bigint),public.cloudru_abort_upload(uuid,uuid),public.cloudru_delete_file(uuid,uuid),public.cloudru_usage_summary(uuid),public.cloudru_expire_sessions(),public.cloudru_mark_cleaned(uuid[]) to service_role;
