-- Release expired multipart reservations whenever the authenticated app refreshes storage usage.
-- Actual S3 multipart cleanup is handled by the bucket Lifecycle AbortIncompleteMultipartUpload rule.
create or replace function public.cloudru_usage_summary(p_user uuid)
returns jsonb language plpgsql security definer set search_path=public,pg_temp as $$
declare v_used bigint:=0;v_res bigint:=0;v_quota bigint;v_legacy bigint;
begin
  perform _cloudru_release_expired(p_user);
  select used_bytes,reserved_bytes into v_used,v_res from cloudru_usage where user_id=p_user;
  select quota_bytes,used_bytes into v_quota,v_legacy from profiles where id=p_user;
  return jsonb_build_object('used',coalesce(v_used,0),'reserved',coalesce(v_res,0),'legacy',coalesce(v_legacy,0),'quota',coalesce(v_quota,10737418240));
end $$;
revoke all on function public.cloudru_usage_summary(uuid) from public,anon,authenticated;
grant execute on function public.cloudru_usage_summary(uuid) to service_role;
