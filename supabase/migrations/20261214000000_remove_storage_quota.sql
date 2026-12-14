-- VEYLO: remove the former fixed per-user storage quota without deleting user files.
alter table public.profiles drop column if exists quota_bytes;

create or replace function public.veylo_track_storage_usage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare old_user uuid; new_user uuid; old_size bigint:=0; new_size bigint:=0; affected integer;
begin
 if tg_op='INSERT' then
  if new.bucket_id<>'ipa-files' then return new; end if;
  new_user:=((storage.foldername(new.name))[1])::uuid;
  new_size:=coalesce(nullif(new.metadata->>'size','')::bigint,0);
  update public.profiles set used_bytes=used_bytes+new_size where id=new_user;
  get diagnostics affected=row_count;
  if affected=0 then raise exception 'VEYLO profile missing'; end if;
  return new;
 elsif tg_op='DELETE' then
  if old.bucket_id<>'ipa-files' then return old; end if;
  old_user:=((storage.foldername(old.name))[1])::uuid;
  old_size:=coalesce(nullif(old.metadata->>'size','')::bigint,0);
  update public.profiles set used_bytes=greatest(0,used_bytes-old_size) where id=old_user;
  return old;
 elsif tg_op='UPDATE' then
  if old.bucket_id='ipa-files' then old_user:=((storage.foldername(old.name))[1])::uuid;old_size:=coalesce(nullif(old.metadata->>'size','')::bigint,0);end if;
  if new.bucket_id='ipa-files' then new_user:=((storage.foldername(new.name))[1])::uuid;new_size:=coalesce(nullif(new.metadata->>'size','')::bigint,0);end if;
  if old_user is not null and old_user=new_user then
   update public.profiles set used_bytes=greatest(0,used_bytes-old_size)+new_size where id=new_user;
  else
   if old_user is not null then update public.profiles set used_bytes=greatest(0,used_bytes-old_size) where id=old_user;end if;
   if new_user is not null then update public.profiles set used_bytes=used_bytes+new_size where id=new_user;end if;
  end if;
  return new;
 end if;
 return null;
end; $$;
revoke all on function public.veylo_track_storage_usage() from public,anon,authenticated;

create or replace function public.cloudru_reserve_upload(p_user uuid,p_file_name text,p_size bigint,p_object_key text,p_part_size int,p_part_count int)
returns uuid language plpgsql security definer set search_path=public,pg_temp as $$
declare v_active int;v_id uuid;
begin
 if p_size is null or p_size<=0 or p_size>314572800 then raise exception 'size_limit';end if;
 if p_object_key is null or p_object_key not like 'users/'||p_user::text||'/%' then raise exception 'bad_key';end if;
 insert into cloudru_usage(user_id) values(p_user) on conflict(user_id) do nothing;
 perform 1 from cloudru_usage where user_id=p_user for update;
 perform _cloudru_release_expired(p_user);
 select count(*) into v_active from upload_sessions where user_id=p_user and status='active';
 if v_active>=3 then raise exception 'too_many_sessions';end if;
 insert into upload_sessions(user_id,object_key,file_name,declared_size,part_size,part_count)
 values(p_user,p_object_key,p_file_name,p_size,p_part_size,p_part_count) returning id into v_id;
 update cloudru_usage set reserved_bytes=reserved_bytes+p_size,updated_at=now() where user_id=p_user;
 return v_id;
end; $$;

create or replace function public.cloudru_usage_summary(p_user uuid)
returns jsonb language plpgsql stable security definer set search_path=public,pg_temp as $$
declare v_used bigint:=0;v_res bigint:=0;v_legacy bigint:=0;
begin
 select used_bytes,reserved_bytes into v_used,v_res from cloudru_usage where user_id=p_user;
 select used_bytes into v_legacy from profiles where id=p_user;
 return jsonb_build_object('used',coalesce(v_used,0),'reserved',coalesce(v_res,0),'legacy',coalesce(v_legacy,0));
end; $$;
revoke all on function public.cloudru_reserve_upload(uuid,text,bigint,text,int,int),public.cloudru_usage_summary(uuid) from public,anon,authenticated;
grant execute on function public.cloudru_reserve_upload(uuid,text,bigint,text,int,int),public.cloudru_usage_summary(uuid) to service_role;
