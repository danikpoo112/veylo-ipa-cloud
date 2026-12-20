// Only same-origin static resources. No account data, external requests or query URLs.
const version='veylo-shell-20',media='veylo-previews-1';
const base=self.registration.scope;
const shell=['./','./index.html','./news.json','./veylo-model.json','./logos.webp','./store-icons.css','./store-marks.css','./card-icons.css','./app.webmanifest','./veylo-192.png','./veylo-512.png'].map(p=>new URL(p,base).href);
const allowedMedia=new RegExp('^previews/(set[0-9]{1,4}\\.json|[a-z0-9._-]+\\.webp)$');
self.addEventListener('install',e=>e.waitUntil((async()=>{
 const c=await caches.open(version);
 await c.addAll(shell.map(url=>new Request(url,{cache:'reload'})));
 await self.skipWaiting();
})()));
self.addEventListener('activate',e=>e.waitUntil((async()=>{
 for(const key of await caches.keys()){
  if(key.startsWith('veylo-shell-')&&key!==version)await caches.delete(key);
 }
 await self.clients.claim();
})()));
async function cached(request,key,preview){
 let response;
 try{response=await fetch(request)}catch{}
 const ok=response?.ok&&!response.redirected&&response.type==='basic';
 try{
  const c=await caches.open(preview?media:version);
  if(!response||response.status>=500)return await c.match(key)||response||Response.error();
  if(ok&&request.url===key){
   await c.put(key,response.clone());
   if(preview){
    const files=await c.keys();
    for(const f of files.slice(0,Math.max(0,files.length-24)))await c.delete(f);
   }
  }
 }catch{} // A full cache must not break online navigation.
 return response||Response.error();
}
self.addEventListener('fetch',e=>{
 const r=e.request;
 if(r.method!=='GET'||!r.url.startsWith(base)||r.headers.has('authorization'))return;
 const url=new URL(r.url);
 if((['#find','#saved','#news'].includes(url.hash)||url.hash.startsWith('#news/'))&&r.mode==='navigate')url.hash='';
 if(url.search){
  if(r.mode!=='navigate'||[...url.searchParams.keys()].some(k=>!['app','list','cover','ref'].includes(k)))return;
  url.search='';
 }
 const preview=allowedMedia.test(url.href.slice(base.length));
 if(!preview&&!shell.includes(url.href))return;
 // A release installs the complete public shell before changing controllers.
 // Keep news and navigations fresh. Never persist URLs with query strings.
 if(!preview&&r.mode!=='navigate'&&!url.pathname.endsWith('/news.json')){
  e.respondWith(caches.open(version).then(async c=>await c.match(url.href)||cached(r,url.href,false)));return;
 }
 if(r.mode==='navigate'){
  const refresh=cached(r,url.href,false);
  e.waitUntil(refresh.then(()=>{},()=>{}));
  e.respondWith((async()=>{
   const stored=await (await caches.open(version)).match(url.href);
   if(!stored)return refresh;
   return Promise.race([refresh,new Promise(res=>setTimeout(()=>res(stored),650))]);
  })());return;
 }
 e.respondWith(cached(r,url.href,preview));
});

self.addEventListener('message',e=>{if(e.data==='activate-update')e.waitUntil(self.skipWaiting())});
self.addEventListener('push',event=>{
 let msg={};
 try{msg=event.data.json()}catch{}
 const route=msg.route==='#saved'?'#saved':'#news';
 event.waitUntil(self.registration.showNotification('VEYLO',{
  body:typeof msg.body==='string'?msg.body.slice(0,160):'Есть обновления в VEYLO.',
  icon:base+'veylo-192.png',tag:'veylo-'+route,data:{route}
 }));
});
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 const route=event.notification.data?.route==='#saved'?'#saved':'#news';
 event.waitUntil(self.clients.openWindow(base+route));
});
