-- Keep OTA manifests out of the user's IPA quota and allow their XML MIME type.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('ipa-manifests', 'ipa-manifests', false, 1048576, array['application/xml','text/xml'])
on conflict (id) do update
set public = false,
    file_size_limit = 1048576,
    allowed_mime_types = array['application/xml','text/xml'];
