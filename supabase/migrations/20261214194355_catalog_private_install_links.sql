drop view if exists public.catalog_public_versions;
create view public.catalog_public_versions with (security_invoker = true) as
select v.id,v.app_id,v.version,v.build_number,v.release_notes,v.min_ios_version,v.max_ios_version,v.bundle_id,v.ipa_size_bytes,v.signing_status,v.distribution_channel,v.released_at
from public.app_versions v
join public.apps a on a.id=v.app_id
where v.status='published' and a.status='published';
revoke select (install_url) on public.app_versions from anon, authenticated;
grant select on public.catalog_public_versions to anon, authenticated;
