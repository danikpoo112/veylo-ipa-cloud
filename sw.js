// Cache only public, static files. Never store accounts, API calls or external sites.
const cacheName='veylo-shell-4';
const shell=['./','./index.html','./logos.webp','./store-icons.css','./store-marks.css','./app.webmanifest','./veylo-192.png','./veylo-512.png'].map(p=>new URL(p,self.registration.scope).href);
self.addEventListener('install',e=>e.waitUntil(caches.open(cacheName).then(c=>c.addAll(shell))));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('veylo-shell-')&&k!==cacheName).map(k=>caches.delete(k))))));
self.addEventListener('fetch',e=>{
 if(e.request.method!=='GET'||!shell.includes(e.request.url))return;
 e.respondWith((async()=>{
  const cache=await caches.open(cacheName);
  try{
   const response=await fetch(e.request);
   if(response.ok&&!response.redirected)await cache.put(e.request,response.clone());
   return response;
  }catch(err){return (await cache.match(e.request))||Response.error()}
 })());
});
