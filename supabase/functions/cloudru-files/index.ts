import { handle } from "./_shared/cloudru-core.ts";
import { makeAdmin, makeAuthenticator, makeStore } from "./_shared/cloudru-store.ts";
import { makeObjectStore } from "./_shared/cloudru-s3.ts";
const allowedOrigins=(Deno.env.get("ALLOWED_ORIGINS")??"https://danikpoo112.github.io").split(",").map(s=>s.trim()).filter(Boolean);
let deps:Parameters<typeof handle>[1]|null=null;
Deno.serve(req=>{if(!deps){const admin=makeAdmin();deps={store:makeStore(admin),objects:makeObjectStore(),authenticate:makeAuthenticator(admin),allowedOrigins};}return handle(req,deps);});