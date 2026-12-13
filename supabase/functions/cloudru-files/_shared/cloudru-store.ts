import {createClient} from "npm:@supabase/supabase-js@2.45.4";
import {StoreError,type Store,type SessionRow,type FileRow,type Usage} from "./cloudru-core.ts";
const KNOWN=["size_limit","quota_exceeded","too_many_sessions","not_found","not_active","size_mismatch","bad_key"] as const;
export function makeAdmin(){const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");if(!url||!key)throw new Error("missing supabase env");return createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});}
export function makeAuthenticator(admin:ReturnType<typeof makeAdmin>){return async(token:string):Promise<string|null>=>{const {data,error}=await admin.auth.getUser(token);return error||!data.user?null:data.user.id;};}
export function makeStore(admin:ReturnType<typeof makeAdmin>):Store{
 const rpc=async(fn:string,args:Record<string,unknown>)=>{const {data,error}=await admin.rpc(fn,args);if(error){const code=KNOWN.find(c=>error.message?.includes(c));if(code)throw new StoreError(code);throw new Error("db error");}return data;};
 return {reserve:a=>rpc("cloudru_reserve_upload",{p_user:a.userId,p_file_name:a.fileName,p_size:a.size,p_object_key:a.objectKey,p_part_size:a.partSize,p_part_count:a.partCount}),
 async setUploadId(id,uploadId){const {error}=await admin.from("upload_sessions").update({s3_upload_id:uploadId}).eq("id",id);if(error)throw new Error("db error");},
 async getSession(id){const {data,error}=await admin.from("upload_sessions").select("*").eq("id",id).maybeSingle();if(error)throw new Error("db error");return data as SessionRow|null;},
 completeSession:(u,s,n)=>rpc("cloudru_complete_upload",{p_user:u,p_session:s,p_actual:n}),async abortSession(u,s){await rpc("cloudru_abort_upload",{p_user:u,p_session:s});},
 async listFiles(u){const {data,error}=await admin.from("ipa_files").select("*").eq("user_id",u).order("created_at",{ascending:false}).limit(1000);if(error)throw new Error("db error");return(data??[])as FileRow[];},
 async getFile(u,id){if(!/^[0-9a-f-]{36}$/i.test(id))return null;const {data,error}=await admin.from("ipa_files").select("*").eq("id",id).eq("user_id",u).maybeSingle();if(error)throw new Error("db error");return data as FileRow|null;},
 async deleteFile(u,id){await rpc("cloudru_delete_file",{p_user:u,p_file:id});},async usage(u){return(await rpc("cloudru_usage_summary",{p_user:u}))as Usage;}};
}