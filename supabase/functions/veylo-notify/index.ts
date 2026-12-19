// The cron and Russian measurement agent use separate, non-interchangeable Vault tokens.
import webpush from 'npm:web-push@3.6.7';
const root='https://danikpoo112.github.io/veylo-ipa-cloud/';
const server=Deno.env.get('SUPABASE_URL')!;
const key=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
type Device={endpoint:string;keys:{auth:string;p256dh:string};cursor_at:string;restored:boolean};
Deno.serve(async req=>{
 const ru=new URL(req.url).pathname.endsWith('/ru');
 const token=req.headers.get('x-worker')||'';
 if(req.method!=='POST'||!/^[a-f0-9]{64}$/.test(token))return new Response('Forbidden',{status:403});
 async function rpc(op:string,payload:unknown={}){
  const res=await fetch(server+'/rest/v1/rpc/veylo_worker',{method:'POST',
    headers:{apikey:key,Authorization:'Bearer '+key,'Content-Type':'application/json'},
    body:JSON.stringify({op,token,payload}),signal:AbortSignal.timeout(10000)});
  if(!res.ok)throw new Error('RPC failed');
  return res.json();
 }
 try{
  if(ru){
   if(Number(req.headers.get('content-length')||0)>100000)return new Response('Too large',{status:413});
   const data=await req.json();
   if(!data||typeof data!=='object'||Array.isArray(data)||Object.keys(data).length>1000)return new Response('Invalid',{status:400});
   await rpc('ru',data);return Response.json({received:true});
  }
  const {key:pair,time,jobs}=await rpc('take');
  if(!pair){await rpc('init',webpush.generateVAPIDKeys());return Response.json({initialized:true})}
  if(!jobs.length)return Response.json({pending:0});
  webpush.setVapidDetails(root,pair.publicKey,pair.privateKey);
  let latest=0,newsOK=false;
  try{
   const res=await fetch(root+'news.json',{redirect:'error',signal:AbortSignal.timeout(7000)});
   if(res.ok){
    const articles=await res.json();
    for(const a of articles){
     const ms=Date.parse(a.publishedAt||a.date+'T00:00:00+03:00');
     if(ms<=Date.parse(time)&&ms>latest)latest=ms;
    }
    newsOK=true;
   }
  }catch{/* Retry at the next tick. */}
  const done:string[]=[],gone:string[]=[],retry:string[]=[];
  async function notify(job:Device){
   const {endpoint,keys,restored}=job;
   if(!newsOK&&!restored)return;
   const news=latest>Date.parse(job.cursor_at);
   if(!news&&!restored){done.push(endpoint);return}
   const payload={title:'VEYLO',body:restored?'Сервис из избранного снова отвечает.':'В ленте есть новые публикации.',route:restored?'#saved':'#news'};
   try{
    await webpush.sendNotification({endpoint,keys},JSON.stringify(payload),{TTL:3600,timeout:6000});
    done.push(endpoint);
   }catch(err){
    const code=(err as {statusCode?:number}).statusCode;
    if(code===404||code===410)gone.push(endpoint);else retry.push(endpoint);
   }
  }
  for(let i=0;i<jobs.length;i+=10)await Promise.all(jobs.slice(i,i+10).map(notify));
  await rpc('finish',{done,retry,gone,time});
  return Response.json({processed:done.length,expired:gone.length,retry:retry.length});
 }catch{return new Response('Rejected',{status:403})}
});
