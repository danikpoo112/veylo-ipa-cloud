# Cloud.ru Object Storage setup for VEYLO

Bucket: `veylo-ipa-cloud`  
Endpoint: `https://s3.cloud.ru`  
Region: `ru-central-1`  
Website origin: `https://danikpoo112.github.io`

## Required CORS rule

In Cloud.ru Console open **Хранение данных → Object Storage → veylo-ipa-cloud → Безопасность → Правила CORS → Добавить правило**.

Set:

- Источник: `https://danikpoo112.github.io`
- HTTP method: `PUT`
- Request headers: `*`
- Response headers: leave empty
- Preflight cache: `3600` seconds

Only the browser's direct multipart PUT requests need this CORS rule. Presigned GET URLs are opened as normal downloads and do not require browser CORS access.

## Recommended lifecycle rule

Open the bucket's **Lifecycle** settings and add an enabled rule with action **AbortIncompleteMultipartUpload**, `DaysAfterInitiation = 1`, applying to the whole bucket. This removes abandoned multipart parts; it does not delete completed IPA objects.

## Verify

After saving CORS, wait for the rule to take effect, then test a small IPA upload from the live VEYLO site. Follow with a file larger than 50 MiB to confirm that the upload is really using Cloud.ru rather than the old Supabase Storage path.

Official Cloud.ru documentation:
- CORS: https://cloud.ru/docs/s3e/ug/topics/guides__cors
- Lifecycle actions: https://cloud.ru/docs/s3e/ug/topics/concepts__lifecycle__action
- Multipart uploads: https://cloud.ru/docs/s3e/ug/topics/concepts__multipart
