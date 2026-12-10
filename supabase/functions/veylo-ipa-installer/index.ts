import { createClient } from "npm:@supabase/supabase-js@2.120.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const IPA_BUCKET = "ipa-files";
const MANIFEST_BUCKET = "ipa-manifests";
const LINK_TTL_SECONDS = 3600;
const MANIFEST_RETENTION_MS = 2 * 60 * 60 * 1000;

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json; charset=utf-8" },
  });
}

function xmlEscape(value: string) {
  return value.replaceAll("&", "&amp;").replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;").replaceAll('"', "&quot;").replaceAll("'", "&apos;");
}

function envKey(jsonName: string, legacyName: string) {
  const legacy = Deno.env.get(legacyName);
  if (legacy) return legacy;
  const raw = Deno.env.get(jsonName);
  if (!raw) return "";
  try {
    const parsed = JSON.parse(raw);
    if (typeof parsed === "string") return parsed;
    return parsed.default ?? Object.values(parsed)[0] ?? "";
  } catch {
    return raw;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const anonKey = envKey("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
    const serviceKey = envKey("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
    if (!supabaseUrl || !anonKey || !serviceKey) return json({ error: "Server configuration is incomplete" }, 500);

    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) return json({ error: "Authentication required" }, 401);
    const token = authHeader.slice(7).trim();
    if (!token) return json({ error: "Authentication required" }, 401);

    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: userData, error: userError } = await userClient.auth.getUser(token);
    if (userError || !userData.user) return json({ error: "Invalid or expired session" }, 401);
    const user = userData.user;

    const body = await req.json();
    if (!body || typeof body !== "object" || Array.isArray(body)) return json({ error: "Invalid request body" }, 400);

    const path = typeof body.path === "string" ? body.path : "";
    const title = typeof body.title === "string" ? body.title.trim() : "";
    const bundleId = typeof body.bundleId === "string" ? body.bundleId.trim() : "";
    const version = typeof body.version === "string" ? body.version.trim() : "";

    const pathParts = path.split("/");
    const fileName = pathParts[1] ?? "";
    if (
      pathParts.length !== 2 ||
      pathParts[0] !== user.id ||
      !fileName.toLowerCase().endsWith(".ipa") ||
      fileName === "." ||
      fileName === ".." ||
      fileName.includes("\\")
    ) return json({ error: "You can only install IPA files from your own account" }, 403);

    // Verify ownership using the user's JWT before any service-role operation.
    const { data: ownedFiles, error: ownedFilesError } = await userClient.storage
      .from(IPA_BUCKET)
      .list(user.id, { limit: 1000 });
    if (ownedFilesError || !ownedFiles?.some((file) => file.id && file.name === fileName)) {
      return json({ error: "The selected IPA file was not found in your account" }, 404);
    }

    if (
      !title || title.length > 80 ||
      !/^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/.test(bundleId) ||
      bundleId.length > 200 ||
      !version || version.length > 40
    ) return json({ error: "Invalid app title, bundle identifier, or version" }, 400);

    const admin = createClient(supabaseUrl, serviceKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: ipaSigned, error: ipaError } = await admin.storage
      .from(IPA_BUCKET)
      .createSignedUrl(path, LINK_TTL_SECONDS);
    if (ipaError || !ipaSigned?.signedUrl) return json({ error: "Could not create a temporary IPA download link" }, 400);

    const plist = [
      '<?xml version="1.0" encoding="UTF-8"?>',
      '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
      '<plist version="1.0"><dict><key>items</key><array><dict><key>assets</key><array><dict>',
      '<key>kind</key><string>software-package</string><key>url</key><string>' + xmlEscape(ipaSigned.signedUrl) + '</string>',
      '</dict></array><key>metadata</key><dict><key>bundle-identifier</key><string>' + xmlEscape(bundleId) + '</string>',
      '<key>bundle-version</key><string>' + xmlEscape(version) + '</string>',
      '<key>kind</key><string>software</string><key>title</key><string>' + xmlEscape(title) + '</string>',
      '</dict></dict></array></dict></plist>',
    ].join("\n");

    const manifestFolder = user.id + "/install-manifests";
    const manifestPath = manifestFolder + "/" + crypto.randomUUID() + ".plist";
    const { error: uploadError } = await admin.storage.from(MANIFEST_BUCKET).upload(
      manifestPath,
      new Blob([plist], { type: "application/xml" }),
      { contentType: "application/xml", cacheControl: "3600", upsert: false },
    );
    if (uploadError) return json({ error: "Could not save installation manifest", details: uploadError.message }, 500);

    const { data: manifestSigned, error: manifestError } = await admin.storage
      .from(MANIFEST_BUCKET)
      .createSignedUrl(manifestPath, LINK_TTL_SECONDS);
    if (manifestError || !manifestSigned?.signedUrl) {
      await admin.storage.from(MANIFEST_BUCKET).remove([manifestPath]);
      return json({ error: "Could not create a temporary manifest link" }, 500);
    }

    // Only delete manifests older than the signed-link lifetime plus a safety margin.
    // Fresh manifests survive concurrent requests and cleanup failures are non-fatal.
    try {
      const { data: oldManifests } = await admin.storage.from(MANIFEST_BUCKET)
        .list(manifestFolder, { limit: 1000, sortBy: { column: "created_at", order: "asc" } });
      const cutoff = Date.now() - MANIFEST_RETENTION_MS;
      const stalePaths = (oldManifests ?? [])
        .filter((file) => file.id && file.name && file.name.endsWith(".plist"))
        .filter((file) => {
          const createdAt = Date.parse(file.created_at ?? "");
          return Number.isFinite(createdAt) && createdAt < cutoff;
        })
        .map((file) => manifestFolder + "/" + file.name);
      if (stalePaths.length) await admin.storage.from(MANIFEST_BUCKET).remove(stalePaths);
    } catch {
      // Signed URLs expire independently; cleanup failures do not break installation.
    }

    const installUrl = "itms-services://?action=download-manifest&url=" + encodeURIComponent(manifestSigned.signedUrl);
    return json({
      installUrl,
      expiresIn: LINK_TTL_SECONDS,
      message: "Manifest generated. The IPA still needs a valid Apple distribution signature and matching provisioning profile.",
    });
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : "Unexpected error" }, 500);
  }
});
