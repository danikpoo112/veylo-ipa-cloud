// Read-only inventory of a single, private Drive folder. Never returns download links.
const tokenUrl = "https://oauth2.googleapis.com/token";
const scope = "https://www.googleapis.com/auth/drive.metadata.readonly";
const folderMime = "application/vnd.google-apps.folder";
const idPattern = /^[A-Za-z0-9_-]{10,150}$/;
const enc = new TextEncoder();
const encode = (bytes) => btoa(String.fromCharCode(...bytes)).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
const json64 = (value) => encode(enc.encode(JSON.stringify(value)));

async function google(fetcher, url, init, stage) {
  let res;
  try {
    res = await fetcher(url, { ...init, redirect: "error", signal: AbortSignal.timeout(8000) });
  } catch {
    throw new Error("Google Drive: " + stage + " недоступен.");
  }
  if (!res.ok) throw new Error("Google Drive: " + stage + " (HTTP " + res.status + ").");
  return await res.json();
}

export async function listDriveIpas({ keyJson, folderId, pageToken, fetcher = fetch }) {
  if (!keyJson || !idPattern.test(folderId ?? "")) throw new Error("Папка Google Drive не настроена.");
  let service;
  let key;
  try {
    service = JSON.parse(keyJson);
    if (service.type !== "service_account" || !/^[^\s@]+@[^\s@]+\.gserviceaccount\.com$/.test(service.client_email)) throw new Error();
    const pem = service.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
    key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(pem), x => x.charCodeAt(0)), { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  } catch {
    throw new Error("Учётные данные Google Drive настроены неверно.");
  }
  const iat = Math.floor(Date.now() / 1000);
  const claims = json64({ alg: "RS256", typ: "JWT" }) + "." + json64({ iss: service.client_email, scope, aud: tokenUrl, iat, exp: iat + 300 });
  const signature = new Uint8Array(await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, enc.encode(claims)));
  const auth = await google(fetcher, tokenUrl, {
    method: "POST",
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: claims + "." + encode(signature) }),
  }, "получение токена");
  if (typeof auth.access_token !== "string" || !auth.access_token) throw new Error("Google Drive не вернул токен.");
  const headers = { Authorization: "Bearer " + auth.access_token };
  // An empty files.list alone does not establish access to a folder.
  const folder = await google(fetcher, "https://www.googleapis.com/drive/v3/files/" + folderId + "?fields=id,mimeType,trashed", { headers }, "проверка папки");
  if (folder.id !== folderId || folder.mimeType !== folderMime || folder.trashed) {
    throw new Error("Указанный ресурс Drive не является доступной папкой.");
  }
  const url = new URL("https://www.googleapis.com/drive/v3/files");
  url.search = new URLSearchParams({
    q: "'" + folderId + "' in parents and trashed = false and mimeType != 'application/vnd.google-apps.folder' and mimeType != 'application/vnd.google-apps.shortcut'",
    fields: "nextPageToken,files(id,name,mimeType,size,modifiedTime,md5Checksum)",
    orderBy: "name", pageSize: "100",
  }).toString();
  if (pageToken) url.searchParams.set("pageToken", pageToken);
  const result = await google(fetcher, url, { headers }, "чтение папки");
  return {
    next_page_token: result.nextPageToken ?? null,
    files: (result.files ?? []).filter(file => idPattern.test(file.id ?? "") &&
      typeof file.name === "string" && /\.ipa$/i.test(file.name) &&
      typeof file.mimeType === "string" && !file.mimeType.startsWith("application/vnd.google-apps.") &&
      /^\d+$/.test(file.size ?? "") && Number(file.size) > 0).map(file => ({
      id: file.id, name: file.name, size_bytes: file.size, modified_at: file.modifiedTime ?? null,
      md5: file.md5Checksum ?? null,
    })),
  };
}
