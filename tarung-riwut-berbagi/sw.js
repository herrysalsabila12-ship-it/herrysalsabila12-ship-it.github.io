// Service worker Tarung Riwut Berbagi v2 (26 Des 2026) — tampilan baru langsung masuk.
// HTML: network-first TANPA cache HTTP (no-store), cache hanya cadangan offline.
// Aset shell: cache-first. Database/API & situs lain: tidak disentuh.
var CACHE='tarung-riwut-berbagi-v2-20261226';
var SHELL=['./manifest.webmanifest?v=20261226','./icon.svg','./icon-maskable.svg'];
self.addEventListener('install',function(e){
  e.waitUntil(caches.open(CACHE).then(function(c){
    return Promise.all(SHELL.map(function(u){
      return fetch(u,{cache:'no-store'}).then(function(r){if(r.ok)return c.put(u,r)}).catch(function(){});
    })).then(function(){
      return fetch('./index.html',{cache:'no-store'}).then(function(r){if(r.ok)return c.put('./index.html',r)}).catch(function(){});
    });
  }).then(function(){return self.skipWaiting()}));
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
  if(url.origin!==self.location.origin)return;
  if(url.pathname.indexOf('/tarung-riwut-berbagi/')!==0)return;
  var isHTML=req.mode==='navigate'||url.pathname.endsWith('/')||url.pathname.endsWith('/index.html');
  if(isHTML){
    e.respondWith(fetch(req.url,{cache:'no-store'}).then(function(res){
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
