import assert from "node:assert/strict";
import { generateKeyPairSync, verify } from "node:crypto";
import { listDriveIpas } from "../supabase/functions/veylo-catalog-admin/drive-inventory.mjs";
const {privateKey, publicKey} = generateKeyPairSync("rsa", {modulusLength:2048});
const folderId = "testFolder1";
const keyJson = JSON.stringify({type:"service_account",client_email:"test@veylo-project.iam.gserviceaccount.com",private_key:privateKey.export({type:"pkcs8",format:"pem"})});
let hits=0;
const fetcher=async (input, init)=>{
 const url=new URL(input); hits++;
 if(hits===1){
  assert.equal(url.href,"https://oauth2.googleapis.com/token");
  const [header, claims, sig]=init.body.get("assertion").split(".");
  assert.ok(verify("sha256", Buffer.from(header+"."+claims), publicKey, Buffer.from(sig,"base64url")));
  assert.match(JSON.parse(Buffer.from(claims,"base64url")).scope,/drive.metadata.readonly$/);
  return Response.json({access_token:"test-only"});
 }
 assert.equal(init.headers.Authorization,"Bearer test-only");
 if(hits===2) return Response.json({id:folderId,mimeType:"application/vnd.google-apps.folder"});
 assert.equal(url.searchParams.get("pageToken"),"page-two");
 assert.match(url.searchParams.get("q"), /testFolder1.*in parents/);
 return Response.json({nextPageToken:"page-three",files:[
  {id:"testFileOne",name:"App.IPA",size:"42",mimeType:"application/octet-stream"},
  {id:"testFileTwo",name:"fake.ipa",size:"42",mimeType:"application/vnd.google-apps.shortcut"},
  {id:"testFileThree",name:"notes.txt",size:"1",mimeType:"text/plain"}
 ]});
};
const out=await listDriveIpas({keyJson,folderId,pageToken:"page-two",fetcher});
assert.equal(hits,3);
assert.equal(out.next_page_token,"page-three");
assert.deepEqual(out.files.map(x=>x.name), ["App.IPA"]);
await assert.rejects(listDriveIpas({keyJson,folderId:"' or 'true'",fetcher}), /не настроена/);
await assert.rejects(listDriveIpas({keyJson,folderId,fetcher:async()=>new Response("SECRET UPSTREAM BODY",{status:403})}), e=>e.message.includes("403")&&!e.message.includes("SECRET"));
console.log("Drive inventory: signed metadata scope, folder boundary, filtering, pagination and safe errors passed.");
