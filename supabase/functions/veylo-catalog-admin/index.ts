import { listDriveIpas } from "./drive-inventory.mjs";
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const ALLOWED_ORIGINS = (Deno.env.get("ALLOWED_ORIGINS") ??
  "https://danikpoo112.github.io,http://localhost:3000").split(",").map((v) => v.trim()).filter(Boolean);

function cors(req: Request) {
  const origin = req.headers.get("origin") ?? "";
  const headers: Record<string, string> = {
    "Vary": "Origin",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Max-Age": "600",
  };
  if (origin && ALLOWED_ORIGINS.includes(origin)) headers["Access-Control-Allow-Origin"] = origin;
  return headers;
}
function json(body: unknown, status: number, headers: Record<string, string>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...headers, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });
}
function text(value: unknown, max = 5000) {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}
function slug(value: unknown) {
  const s = text(value, 120).toLowerCase();
  if (!/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(s)) throw new Error("Некорректный slug.");
  return s;
}
function validHttps(value: string) {
  if (!value) return null;
  let u: URL;
  try { u = new URL(value); } catch { throw new Error("Укажи корректный URL."); }
  if (u.protocol !== "https:") throw new Error("Разрешены только HTTPS-ссылки.");
  return u.toString();
}
async function audit(actor: string, action: string, entityType: string, entityId: string | null, details = {}) {
  const { error } = await admin.from("catalog_audit_events").insert({
    actor_user_id: actor, action, entity_type: entityType, entity_id: entityId, details,
  });
  if (error) console.error("catalog audit insert failed", error.message);
}

Deno.serve(async (req: Request) => {
  const headers = cors(req);
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (req.method !== "POST") return json({ ok: false, message: "Метод не поддерживается." }, 405, headers);
  const origin = req.headers.get("origin") ?? "";
  if (origin && !ALLOWED_ORIGINS.includes(origin)) return json({ ok: false, message: "Источник запроса не разрешён." }, 403, headers);

  try {
    const match = /^Bearer\s+(\S+)$/i.exec(req.headers.get("authorization") ?? "");
    if (!match) return json({ ok: false, message: "Требуется вход в аккаунт." }, 401, headers);
    const { data: authData, error: authError } = await admin.auth.getUser(match[1]);
    if (authError || !authData.user) return json({ ok: false, message: "Сессия недействительна." }, 401, headers);
    const actor = authData.user.id;
    const { data: adminRow, error: roleError } = await admin.from("catalog_admins")
      .select("role").eq("user_id", actor).maybeSingle();
    if (roleError || !adminRow) return json({ ok: false, message: "Нет прав администратора VEYLO." }, 403, headers);
    const role = adminRow.role as string;
    const raw = await req.text();
    if (raw.length > 20000) return json({ ok: false, message: "Слишком большой запрос." }, 413, headers);
    const body = JSON.parse(raw || "{}") as Record<string, unknown>;
    const action = text(body.action, 60);

    if (action === "list-drive-ipas") {
      if (![ "owner", "editor" ].includes(role)) return json({ ok: false, message: "Недостаточно прав." }, 403, headers);
      const pageToken = typeof body.page_token === "string" ? body.page_token : undefined;
      if (pageToken && pageToken.length > 2000) return json({ ok: false, message: "Некорректная страница." }, 400, headers);
      const keyJson = Deno.env.get("VEYLO_DRIVE_SERVICE_ACCOUNT_JSON");
      const folderId = Deno.env.get("VEYLO_DRIVE_FOLDER_ID");
      if (!keyJson || !folderId) {
        return json({ ok: false, code: "drive_not_configured" }, 503, headers);
      }
      try {
        const result = await listDriveIpas({ keyJson, folderId, pageToken });
        return json({ ok: true, ...result }, 200, headers);
      } catch {
        // Never forward Google response bodies or key parsing errors to logs or clients.
        return json({ ok: false, code: "drive_unavailable" }, 502, headers);
      }
    }

    if (action === "list-admin") {
      const [{ data: apps, error: appsError }, { data: rights, error: rightsError }] = await Promise.all([
        admin.from("apps").select("id,slug,name,status,created_at,source_id").order("created_at", { ascending: false }).limit(300),
        admin.from("app_rights_records").select("id,app_id,status,rights_basis").order("created_at", { ascending: false }).limit(500),
      ]);
      if (appsError || rightsError) throw new Error("Не удалось загрузить каталог.");
      const sourceIds = [...new Set((apps ?? []).map((a) => a.source_id).filter(Boolean))];
      const { data: sources, error: sourcesError } = sourceIds.length
        ? await admin.from("app_sources").select("id,name,rights_status").in("id", sourceIds)
        : { data: [], error: null };
      if (sourcesError) throw new Error("Не удалось загрузить источники.");
      const sourceMap = new Map((sources ?? []).map((s) => [s.id, s]));
      const rightsMap = new Map((rights ?? []).map((r) => [r.app_id, r]));
      return json({ ok: true, apps: (apps ?? []).map((a) => ({
        ...a,
        rights_record_id: rightsMap.get(a.id)?.id ?? null,
        rights_status: sourceMap.get(a.source_id)?.rights_status ?? "pending",
        rights_basis: rightsMap.get(a.id)?.rights_basis ?? null,
      })) }, 200, headers);
    }

    if (action === "create-category") {
      if (!["owner", "editor"].includes(role)) return json({ ok: false, message: "Недостаточно прав." }, 403, headers);
      const title = text(body.title, 60);
      if (!title) throw new Error("Название категории обязательно.");
      const { data, error } = await admin.from("app_categories").insert({
        title, slug: slug(body.slug), description: text(body.description, 300),
      }).select("id,slug,title").single();
      if (error) throw new Error(error.code === "23505" ? "Категория с таким slug уже существует." : "Не удалось создать категорию.");
      await audit(actor, "category.create", "category", data.id);
      return json({ ok: true, category: data }, 200, headers);
    }

    if (action === "create-app") {
      if (!["owner", "editor"].includes(role)) return json({ ok: false, message: "Недостаточно прав." }, 403, headers);
      const name = text(body.name, 100);
      const sourceName = text(body.source_name, 160);
      if (!name || !sourceName) throw new Error("Название приложения и правообладатель обязательны.");
      const sourceType = text(body.source_type, 30);
      if (!["original", "partner", "open_source", "community"].includes(sourceType)) throw new Error("Некорректный тип источника.");
      const rightsBasis = text(body.rights_basis, 40);
      if (!["owned", "written_permission", "open_source_license", "official_distribution", "other"].includes(rightsBasis)) throw new Error("Укажи основание распространения.");
      const evidence = text(body.evidence_reference, 1000);
      if (rightsBasis !== "owned" && !evidence) throw new Error("Добавь ссылку или идентификатор документа, подтверждающего право распространения.");
      const iconUrl = validHttps(text(body.icon_url, 1000));
      const { data: source, error: sourceError } = await admin.from("app_sources").insert({
        name: sourceName,
        source_type: sourceType,
        developer_name: text(body.developer_name, 160) || null,
        rights_status: "pending",
      }).select("id").single();
      if (sourceError) throw new Error("Не удалось создать запись источника.");
      const appPayload = {
        name, slug: slug(body.slug), tagline: text(body.tagline, 160),
        description: text(body.description, 5000),
        developer_name: text(body.developer_name, 160) || null,
        category_id: text(body.category_id, 50) || null,
        source_id: source.id,
        icon_url: iconUrl,
        min_ios_version: text(body.min_ios_version, 20) || null,
        status: "draft",
      };
      const { data: app, error: appError } = await admin.from("apps").insert(appPayload).select("id,slug,name,status").single();
      if (appError) {
        await admin.from("app_sources").delete().eq("id", source.id);
        throw new Error(appError.code === "23505" ? "Приложение с таким slug уже существует." : "Не удалось создать карточку.");
      }
      const { data: rights, error: rightsError } = await admin.from("app_rights_records").insert({
        app_id: app.id, source_id: source.id, rights_basis: rightsBasis,
        evidence_reference: evidence || null, status: "pending",
      }).select("id").single();
      if (rightsError) {
        await admin.from("apps").delete().eq("id", app.id);
        await admin.from("app_sources").delete().eq("id", source.id);
        throw new Error("Не удалось создать запись проверки прав.");
      }
      await audit(actor, "app.create", "app", app.id, { source_type: sourceType });
      return json({ ok: true, app, rights_record_id: rights.id }, 200, headers);
    }

    if (action === "review-rights") {
      if (!["owner", "reviewer"].includes(role)) return json({ ok: false, message: "Подтверждать права может только владелец или проверяющий." }, 403, headers);
      const id = text(body.rights_record_id, 50);
      const status = text(body.status, 20);
      if (!id || !["approved", "rejected"].includes(status)) throw new Error("Некорректная проверка прав.");
      const { data: record, error: recordError } = await admin.from("app_rights_records")
        .update({ status, reviewed_by: actor, reviewed_at: new Date().toISOString() })
        .eq("id", id).select("id,app_id,source_id").single();
      if (recordError || !record) throw new Error("Запись проверки прав не найдена.");
      if (record.source_id) {
        const { error } = await admin.from("app_sources").update({ rights_status: status === "approved" ? "verified" : "rejected" }).eq("id", record.source_id);
        if (error) throw new Error("Не удалось обновить статус источника.");
      }
      await audit(actor, "rights.review", "app_rights_record", record.id, { status });
      return json({ ok: true }, 200, headers);
    }

    if (action === "publish-app") {
      if (!["owner", "editor"].includes(role)) return json({ ok: false, message: "Недостаточно прав." }, 403, headers);
      const id = text(body.app_id, 50);
      const { data: app, error: appError } = await admin.from("apps").select("id,source_id").eq("id", id).single();
      if (appError || !app) throw new Error("Карточка не найдена.");
      const [{ data: rights }, { data: source }] = await Promise.all([
        admin.from("app_rights_records").select("status,expires_at").eq("app_id", id).order("created_at", { ascending: false }).limit(1).maybeSingle(),
        admin.from("app_sources").select("rights_status").eq("id", app.source_id).single(),
      ]);
      if (rights?.status !== "approved" || (rights.expires_at && Date.parse(rights.expires_at) < Date.now()) || source?.rights_status !== "verified") {
        throw new Error("Публикация запрещена: сначала проверь и подтверди права на распространение.");
      }
      const { error } = await admin.from("apps").update({ status: "published", published_at: new Date().toISOString() }).eq("id", id);
      if (error) throw new Error("Не удалось опубликовать карточку.");
      await audit(actor, "app.publish", "app", id);
      return json({ ok: true }, 200, headers);
    }

    if (action === "archive-app") {
      if (!["owner", "editor"].includes(role)) return json({ ok: false, message: "Недостаточно прав." }, 403, headers);
      const id = text(body.app_id, 50);
      const { error } = await admin.from("apps").update({ status: "archived" }).eq("id", id);
      if (error) throw new Error("Не удалось архивировать карточку.");
      await audit(actor, "app.archive", "app", id);
      return json({ ok: true }, 200, headers);
    }

    return json({ ok: false, message: "Неизвестное действие." }, 400, headers);
  } catch (error) {
    const message = error instanceof Error ? error.message : "Внутренняя ошибка.";
    console.error("veylo-catalog-admin:", message);
    return json({ ok: false, message }, 400, headers);
  }
});
