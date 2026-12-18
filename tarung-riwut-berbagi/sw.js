// Service worker Tarung Riwut Berbagi — aman & selalu segar.
// HTML: network-first (update portal langsung masuk, cache hanya cadangan offline).
// Aset shell (manifest/ikon): cache-first. Database/API & situs lain: tidak disentuh.
var CACHE='tarung-riwut-berbagi-v1';
var SHELL=['./','./index.html','./manifest.webmanifest','./icon.svg','./icon-maskable.svg'];
self.addEventListener('install',function(e){
  e.waitUntil(caches.open(CACHE).then(function(c){return c.addAll(SHELL)}).then(function(){return self.skipWaiting()}));
});
self.addEventListener('activate',function(e){
  e.waitUntil(caches.keys().then(function(keys){
    return Promise.all(keys.filter(function(k){return k!==CACHE}).map(function(k){return caches.delete(k)}));
  }).then(function(){return self.clients.claim()}));
});
self.addEventListener('fetch',function(e){
  var req=e.request;
  if(req.method!=='GET')return;
  var url=new URL(req.url);
  // Jangan cache database Apps Script, API, atau origin lain.
  if(url.origin!==self.location.origin)return;
  // Hanya tangani scope portal ini.
  if(url.pathname.indexOf('/tarung-riwut-berbagi/')!==0)return;
  var isHTML=req.mode==='navigate'||url.pathname.endsWith('/')||url.pathname.endsWith('/index.html');
  if(isHTML){
    e.respondWith(fetch(req).then(function(res){
      var copy=res.clone();
      caches.open(CACHE).then(function(c){c.put('./index.html',copy)});
      return res;
    }).catch(function(){return caches.match('./index.html')}));
    return;
  }
  e.respondWith(caches.match(req).then(function(hit){
    return hit||fetch(req).then(function(res){
      if(res.ok){var copy=res.clone();caches.open(CACHE).then(function(c){c.put(req,copy)});}
      return res;
    });
  }));
});
