// DagangFlow: Cloudflare Worker ESM. Never expose the Supabase key in browser code.
let keysCache = new Map();
const json=(data,status=200)=>new Response(JSON.stringify(data),{status,headers:{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store','X-Content-Type-Options':'nosniff'}});
const err=(message,status=400)=>json({error:message},status);
const decode=s=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/').padEnd(Math.ceil(s.length/4)*4,'=')),c=>c.charCodeAt(0));
async function accessIdentity(request,env){
 const team=(env.ACCESS_TEAM_DOMAIN||'').replace(/\/$/,'');
 if(!/^https:\/\/[a-z0-9-]+\.cloudflareaccess\.com$/.test(team)||!env.ACCESS_AUD)return null;
 const token=request.headers.get('Cf-Access-Jwt-Assertion');
 if(!token||token.length>16000)return null;
 try{
  const parts=token.split('.');if(parts.length!==3)return null;
  const header=JSON.parse(new TextDecoder().decode(decode(parts[0]))),claims=JSON.parse(new TextDecoder().decode(decode(parts[1])));
  const now=Date.now()/1000;
  if(header.alg!=='RS256'||typeof header.kid!=='string'||claims.iss!==team||!Array.isArray(claims.aud)||!claims.aud.includes(env.ACCESS_AUD)||!Number.isFinite(claims.exp)||claims.exp<=now||(claims.nbf!=null&&(!Number.isFinite(claims.nbf)||claims.nbf>now+30))||(claims.iat!=null&&(!Number.isFinite(claims.iat)||claims.iat>now+30))||typeof claims.sub!=='string'||!claims.sub)return null;
  let cache=keysCache.get(team);
  if(!cache||cache.exp<Date.now()||!cache.keys.some(k=>k.kid===header.kid)){
   const r=await fetch(team+'/cdn-cgi/access/certs',{redirect:'error'});
   if(!r.ok)return null;
   const data=await r.json();if(!Array.isArray(data.keys))return null;
   cache={keys:data.keys,exp:Date.now()+5*60*1000};keysCache.set(team,cache);
  }
  const jwk=cache.keys.find(k=>k.kid===header.kid&&k.kty==='RSA');if(!jwk)return null;
  const key=await crypto.subtle.importKey('jwk',jwk,{name:'RSASSA-PKCS1-v1_5',hash:'SHA-256'},false,['verify']);
  return await crypto.subtle.verify('RSASSA-PKCS1-v1_5',key,decode(parts[2]),new TextEncoder().encode(parts[0]+'.'+parts[1]))?claims.sub:null;
 }catch{return null}
}
const fail=message=>{throw new Error(message)};
const uuid=x=>typeof x==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(x);
const text=(x,max=500)=>typeof x==='string'&&x.length<=max;
const numeric=(x,min=0,max=1e12)=>typeof x==='number'&&Number.isFinite(x)&&x>=min&&x<=max;
const rp=(x,min=0)=>numeric(x,min)&&Number.isInteger(x);
const quantity=(x,min=0)=>numeric(x,min,1e8)&&Math.abs(x*1000-Math.round(x*1000))<0.0001;
const date=x=>{if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(x)||x>new Date(Date.now()+25200000).toISOString().slice(0,10))return false;try{return new Date(x+'T00:00:00Z').toISOString().slice(0,10)===x}catch{return false}};
const stringArray=x=>Array.isArray(x)&&x.length>0&&x.length<=100&&x.every(v=>text(v,100)&&v.trim()===v&&v.length>0)&&new Set(x).size===x.length;
function validate(body){
 if(!body||!Number.isSafeInteger(body.revision)||body.revision<0||!body.state||typeof body.state!=='object')fail('Format permintaan tidak valid.');
 const s=body.state,b=s.settings;
 if(!b||!text(b.name,100)||!b.name.trim()||!text(b.address,500)||!text(b.phone,40)||!text(b.logo,450000)||b.logo&&!/^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(b.logo)||!quantity(b.minStock)||typeof b.compact!=='boolean'||!['units','categories','expenseCategories'].every(k=>stringArray(b[k])))fail('Pengaturan tidak valid.');
 for(const k of ['products','sales','movements','purchases','expenses','closings']){
  if(!Array.isArray(s[k])||s[k].length>20000||s[k].some(x=>!x||!uuid(x.id))||new Set(s[k].map(x=>x.id)).size!==s[k].length)fail('Format '+k+' tidak valid.');
 }
 const products=new Map(s.products.map(p=>[p.id,p]));
 for(const p of s.products)if(!text(p.name,100)||!p.name.trim()||!b.categories.includes(p.category)||!b.units.includes(p.unit)||!rp(p.price)||!rp(p.cost)||!quantity(p.min)||typeof p.active!=='boolean'||typeof p.track!=='boolean'||!text(p.notes))fail('Produk tidak valid.');
 for(const sale of s.sales){
  delete sale._acc;
  if(!text(sale.number,60)||!sale.number||!date(sale.date)||!/^([01]\d|2[0-3]):[0-5]\d$/.test(sale.time)||!['active','cancelled'].includes(sale.status)||!rp(sale.cash)||!rp(sale.qris)||!text(sale.note)||!Array.isArray(sale.items)||!sale.items.length||sale.items.length>100)fail('Transaksi tidak valid.');
  let total=0;for(const item of sale.items){if(!products.has(item.productId)||!text(item.name,100)||!text(item.unit,100)||!quantity(item.qty,.001)||!rp(item.total,1))fail('Item penjualan tidak valid.');total+=item.total;}
  if(total!==sale.cash+sale.qris)fail('Jumlah pembayaran tidak sama dengan total.');
 }
 for(const m of s.movements)if(!products.has(m.productId)||!date(m.date)||!['opening','purchase','sale','adjustment'].includes(m.type)||!quantity(Math.abs(m.delta),.001)||typeof m.delta!=='number'||m.ref!=null&&!uuid(m.ref)||(['sale','purchase'].includes(m.type)&&!uuid(m.ref))||!text(m.note,500))fail('Mutasi stok tidak valid.');
 for(const p of s.purchases)if(!products.has(p.productId)||!date(p.date)||!quantity(p.qty,.001)||!rp(p.cost)||!rp(p.total)||p.total!==Math.round(p.qty*p.cost)||!text(p.supplier)||!text(p.note)||typeof p.paid!=='boolean'||!['Cash','QRIS','Belum dibayar'].includes(p.method)||p.paid===(p.method==='Belum dibayar'))fail('Pembelian stok tidak valid.');
 for(const e of s.expenses)if(!date(e.date)||!b.expenseCategories.includes(e.category)||!rp(e.amount,1)||!['Cash','QRIS'].includes(e.method)||!text(e.note))fail('Pengeluaran tidak valid.');
 for(const c of s.closings)if(!date(c.date)||!['closed','reopened'].includes(c.status)||!rp(c.opening)||!rp(c.actual)||!Number.isSafeInteger(c.expected)||!Number.isSafeInteger(c.difference)||c.difference!==c.actual-c.expected||!c.snapshot||!text(c.note))fail('Tutup buku tidak valid.');
 return s;
}
async function rpc(env,name,body={}){
 const url=(env.SUPABASE_URL||'').replace(/\/$/,'');
 if(!/^https:\/\/[a-z0-9-]+\.supabase\.co$/.test(url)||!env.SUPABASE_SERVICE_ROLE_KEY)throw new Error('CONFIG');
 let r=await fetch(url+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:env.SUPABASE_SERVICE_ROLE_KEY,Authorization:'Bearer '+env.SUPABASE_SERVICE_ROLE_KEY,'Content-Type':'application/json'},body:JSON.stringify(body),redirect:'error'});
 let data=await r.json().catch(()=>null);
 if(!r.ok){if(data?.code==='40001'||data?.message==='REVISION_CONFLICT')return err('Data telah diperbarui perangkat lain. Cadangkan input jika perlu, muat ulang halaman, lalu coba lagi.',409);if(data?.code==='P0001')return err('Validasi database: '+String(data.message).slice(0,180));if(['23503','23505','23514','23502','22P02','22007','22003'].includes(data?.code))return err('Data tidak sesuai aturan database. Periksa produk, stok, dan nominal.');console.warn('RPC error',r.status,data?.code);return err('Database gagal memproses data.',502)}
 return json(data);
}
export default {async fetch(request,env){
 const url=new URL(request.url);
 const identity=await accessIdentity(request,env);if(!identity)return err('Akses ditolak. Hubungi pengelola Cloudflare Access.',403);
 if(!url.pathname.startsWith('/api/')){
  if(!['GET','HEAD'].includes(request.method))return err('Metode tidak diizinkan.',405);
  const r=await env.ASSETS.fetch(request);let h=new Headers(r.headers);
  h.set('Cache-Control','private, no-store');h.set('X-Content-Type-Options','nosniff');h.set('Referrer-Policy','no-referrer');h.set('X-Frame-Options','DENY');
  h.set('Content-Security-Policy',"default-src 'self'; script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net https://unpkg.com https://cdn.tailwindcss.com; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src 'self' https://fonts.gstatic.com; img-src 'self' data: blob:; connect-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'");
  return new Response(r.body,{status:r.status,headers:h});
 }
 if(!env.API_LIMITER)return err('Pembatasan akses belum dikonfigurasi.',503);
 if(!(await env.API_LIMITER.limit({key:identity})).success)return err('Terlalu banyak permintaan. Coba beberapa saat lagi.',429);
 if(url.pathname!=='/api/state')return err('Endpoint tidak ditemukan.',404);
 try{
  if(request.method==='GET')return await rpc(env,'dagangflow_state');
  if(request.method!=='POST')return err('Metode tidak diizinkan.',405);
  if(request.headers.get('Origin')!==url.origin||!request.headers.get('Content-Type')?.startsWith('application/json'))return err('Origin atau format permintaan tidak valid.',403);
  const max=4_000_000;let length=Number(request.headers.get('Content-Length')||0);if(length>max)return err('Data terlalu besar untuk satu permintaan.',413);
  if(!request.body)return err('Permintaan kosong.');
  let chunks=[],size=0,reader=request.body.getReader();while(true){let {done,value}=await reader.read();if(done)break;size+=value.length;if(size>max){await reader.cancel();return err('Data terlalu besar untuk satu permintaan.',413)}chunks.push(value)}
  let bytes=new Uint8Array(size),off=0;for(const chunk of chunks){bytes.set(chunk,off);off+=chunk.length}
  let payload;try{payload=JSON.parse(new TextDecoder().decode(bytes));validate(payload)}catch(e){return err(e instanceof SyntaxError?'JSON tidak valid.':e.message)}
  return await rpc(env,'dagangflow_save',{p_revision:payload.revision,p_state:payload.state});
 }catch(e){console.error('DagangFlow request failed',e?.message==='CONFIG'?'CONFIG':'backend failure');return err('Server atau konfigurasi database tidak tersedia.',503)}
}};
