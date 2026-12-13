/* VEYLO Cloud.ru S3 multipart client. Credentials never reach the browser. */
(function(){
 'use strict';
 const MAX_BYTES=300*1024*1024, PART_BYTES=8*1024*1024, CONCURRENCY=3;
 function makeError(data,fallback){return new Error(data?.message||data?.error||fallback||'Ошибка Cloud.ru');}
 async function call(client,action,payload={}){
  const {data,error}=await client.functions.invoke('cloudru-files',{body:{action,...payload}});
  if(error)throw makeError(data,error.message);
  if(!data?.ok)throw makeError(data,'Не удалось выполнить операцию с облаком.');
  return data;
 }
 function putPart(url,blob,signal,onProgress){
  return new Promise((resolve,reject)=>{
   const xhr=new XMLHttpRequest();xhr.open('PUT',url,true);xhr.timeout=600000;
   xhr.setRequestHeader('Content-Type','application/octet-stream');
   xhr.upload.onprogress=e=>{if(e.lengthComputable)onProgress(e.loaded);};
   xhr.onload=()=>{if(xhr.status>=200&&xhr.status<300){const etag=xhr.getResponseHeader('ETag')||xhr.getResponseHeader('etag');if(!etag){reject(new Error('Cloud.ru не вернул ETag части файла. Проверь CORS Expose Headers: ETag.'));return;}resolve(etag);}else reject(new Error('Cloud.ru отклонил часть файла (HTTP '+xhr.status+').'));};
   xhr.onerror=()=>reject(new Error('Ошибка соединения с Cloud.ru.'));
   xhr.ontimeout=()=>reject(new Error('Истекло время ожидания Cloud.ru.'));
   xhr.onabort=()=>reject(new DOMException('Загрузка отменена.','AbortError'));
   if(signal){if(signal.aborted){xhr.abort();return;}signal.addEventListener('abort',()=>xhr.abort(),{once:true});}
   xhr.send(blob);
  });
 }
 async function upload(api,file,{signal,onProgress=()=>{}}={}){
  if(!file||!file.size)throw new Error('Выбран пустой файл.');
  if(!/\.ipa$/i.test(file.name))throw new Error('Можно загружать только файлы .ipa.');
  if(file.size>MAX_BYTES)throw new Error('Файл больше 300 МБ.');
  let sessionId=null,completed=false;
  try{
   if(signal?.aborted)throw new DOMException('Загрузка отменена.','AbortError');
   const init=await call(api.client,'init',{fileName:file.name,size:file.size});sessionId=init.sessionId;
   const count=init.partCount,partSize=init.partSize;
   const uploaded=new Array(count).fill(0),inFlight=new Array(count).fill(0),done=new Array(count).fill(false),parts=new Array(count);
   const report=()=>{const sent=uploaded.reduce((a,b)=>a+b,0)+inFlight.reduce((a,b)=>a+b,0);onProgress(Math.min(file.size,sent),file.size);};
   let cursor=0,firstError=null;
   async function worker(){
    while(!firstError){
     const idx=cursor++;if(idx>=count)return;
     const start=idx*partSize,end=Math.min(file.size,start+partSize),blob=file.slice(start,end);
     for(let attempt=0;attempt<4;attempt++){
      try{
       if(signal?.aborted)throw new DOMException('Загрузка отменена.','AbortError');
       const signed=await call(api.client,'sign-parts',{sessionId,partNumbers:[idx+1]});
       const url=signed.urls[String(idx+1)];
       if(!url)throw new Error('Не получена ссылка для части файла.');
       inFlight[idx]=0;report();
       const etag=await putPart(url,blob,signal,n=>{inFlight[idx]=Math.min(blob.size,n);report();});
       parts[idx]={partNumber:idx+1,size:blob.size,etag};
       uploaded[idx]=blob.size;inFlight[idx]=0;done[idx]=true;report();break;
      }catch(e){
       inFlight[idx]=0;report();
       if(signal?.aborted||e?.name==='AbortError'){firstError=e;return;}
       if(attempt===3){firstError=e;return;}
       await new Promise(r=>setTimeout(r,500*(attempt+1)));
      }
     }
    }
   }
   await Promise.all(Array.from({length:Math.min(CONCURRENCY,count)},worker));
   if(firstError)throw firstError;
   if(!done.every(Boolean))throw new Error('Не все части файла были переданы.');
   // Completion is idempotent on the server: if S3 completed the multipart
   // upload but the response was lost, retrying returns the already-created file.
   // The S3 parts are already uploaded. Keep the multipart session alive
   // while retrying finalization: aborting here would destroy the uploaded parts
   // if the Edge Function response is temporarily lost.
   let completionError=null;
   const delays=[1500,3000,5000,8000,10000,12000,15000];
   for(let attempt=0;attempt<8;attempt++){
    try{
     await call(api.client,'complete',{sessionId,parts});
     completionError=null;completed=true;break;
    }catch(error){
     completionError=error;
     if(attempt===delays.length)break;
     await new Promise(r=>setTimeout(r,delays[attempt]));
    }
   }
   if(completionError){
    const wrapped=new Error('Все части файла переданы. Не удалось подтвердить завершение в Cloud.ru. Сессия сохранена для безопасного повторного завершения. '+(completionError.message||''));
    wrapped.name='CompletionPendingError';throw wrapped;
   }
   onProgress(file.size,file.size);
   return {ok:true};
  }catch(error){
   // Abort only uploads that failed before all parts reached S3.
   // A completion failure must not discard a potentially complete object.
   if(sessionId&&!completed&&!/CompletionPendingError/.test(error?.name||'')){
    try{await call(api.client,'abort',{sessionId});}catch(_){}
   }
   throw error;
  }
 }
 window.VeyloCloudRu={
  createApi(client){if(!client)throw new Error('Не передан клиент Supabase.');return {client};},
  upload,list:api=>call(api.client,'list'),
  downloadUrl:async(api,fileId)=>(await call(api.client,'download-url',{fileId})).url,
  remove:(api,fileId)=>call(api.client,'delete',{fileId})
 };
})();