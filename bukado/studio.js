/* Cahaya studio dan pemuat model, dipakai oleh index.html */
window.Studio=function(R,scene){
 const T=THREE,C=c=>new T.Color(c).convertSRGBToLinear();
 R.outputEncoding=T.sRGBEncoding;R.toneMapping=T.ACESFilmicToneMapping;R.shadowMap.enabled=true;R.shadowMap.type=T.PCFSoftShadowMap;
 // ruang studio: kotak lampu lembut di atas, kiri, dan kanan
 const s=new T.Scene,b=(c,i,p,z)=>{const m=new T.Mesh(new T.BoxGeometry(...z),new T.MeshBasicMaterial({color:C(c).multiplyScalar(i)}));m.position.set(...p);s.add(m)};
 s.add(new T.Mesh(new T.BoxGeometry(20,20,20),new T.MeshBasicMaterial({color:C('#6d6a68'),side:T.BackSide})));
 b('#ffffff',5.5,[-4,8,3],[7,.4,6]);b('#eaf2ff',4,[9,2,2],[.4,8,3]);b('#fff1e0',2.4,[-9,1,3],[.4,8,3]);b('#ffffff',2,[0,3,9.5],[5,2.5,.3]);b('#3a3836',1,[0,-9,0],[18,.4,18]);
 const pm=new T.PMREMGenerator(R);scene.environment=pm.fromScene(s,.025).texture;pm.dispose();
 const sun=new T.DirectionalLight('#fff',1.25);sun.position.set(-3,7,5);sun.castShadow=true;sun.shadow.mapSize.set(1024,1024);Object.assign(sun.shadow.camera,{left:-4,right:4,top:4,bottom:-4,near:.5,far:30});sun.shadow.radius=6;sun.shadow.bias=-.0006;sun.shadow.normalBias=.02;scene.add(sun,sun.target);
 window.createImageBitmap=undefined; // gambar dimuat lewat <img>, bukan fetch
 const loader=new T.GLTFLoader,cache={};
 // model disimpan sebagai teks base64 di m/<id>.json supaya bisa dibuka semua pengunjung
 const ambil=async(id,prog)=>{const r=await fetch('m/'+id+'.json');if(!r.ok)throw Error('gagal '+r.status);const rd=r.body.getReader(),bag=[];let n=0;for(;;){const{done,value}=await rd.read();if(done)break;bag.push(value);n+=value.length;prog&&prog(n)}
  const b=atob(JSON.parse(await new Blob(bag).text()).glb),u=new Uint8Array(b.length);for(let i=0;i<b.length;i++)u[i]=b.charCodeAt(i);return u.buffer};
 const load=(id,prog)=>cache[id]=cache[id]||ambil(id,prog).then(buf=>new Promise((ok,no)=>loader.parse(buf,'',g=>{
  const o=g.scene;o.traverse(m=>{if(m.isLight)m.intensity=0;if(!m.isMesh)return;m.castShadow=m.receiveShadow=true});
  g.parser.getDependencies('material').then(ms=>{ms.forEach(m=>{const n=m.name||'';m.envMapIntensity=.95;
    if(/^lens_/.test(n)){m.transmission=0;m.color.set('#0b1822');m.transparent=true;m.opacity=/ext/.test(n)?.62:.5;m.iridescence=.35;m.roughness=.04;m.depthWrite=false}
    else if(m.transmission>0){m.transmission=0;m.transparent=true;m.opacity=.2;m.roughness=.03;m.metalness=0;m.depthWrite=false;m.userData.kaca=1}});
   const M={};(g.parser.json.extensions?.KHR_materials_variants?.variants||[]).forEach((v,i)=>M[v.name]=i);
   o.traverse(m=>{if(m.isMesh&&m.material.transparent)m.castShadow=false});ok({o,V:M,ms})}).catch(no)
 },no))).catch(e=>{delete cache[id];throw e});
 // salinan siap pakai: di tengah, ukuran terpanjang 2.1
 const make=async(id,variant,prog)=>{const {o,V,ms}=await load(id,prog),c=o.clone(true),n=new T.Group,h=new T.Group;
  if(variant in V)c.traverse(m=>{const x=m.userData.gltfExtensions?.KHR_materials_variants;if(!x)return;const f=x.mappings.find(q=>q.variants.includes(V[variant]));if(f)m.material=ms[f.material]});
  const bx=new T.Box3().setFromObject(c),z=bx.getSize(new T.Vector3),k=2.1/Math.max(z.x,z.y*1.05,z.z);c.position.sub(bx.getCenter(new T.Vector3));n.add(c);n.scale.setScalar(k);h.add(n);h.userData={hh:z.y*k/2};return h};
 const floor=new T.Mesh(new T.PlaneGeometry(30,30),new T.ShadowMaterial({opacity:.26}));floor.receiveShadow=true;scene.add(floor);
 return{sun,make,floor,C};
};
