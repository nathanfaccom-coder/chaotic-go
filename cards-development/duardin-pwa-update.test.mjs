// Run with Node and Chromium. Pass the deployed 0.1.133 Git revision and optionally slow-worker, late-cache or activation-gate.
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {EventEmitter, once} from 'node:events';
import {existsSync, mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';

const [deployedRef,mode]=process.argv.slice(2);
assert.ok(deployedRef,'Pass the deployed 0.1.133 Git revision.');
assert.ok(!mode||['slow-worker','late-cache','activation-gate'].includes(mode),'Unknown PWA fixture mode.');
const slowWorker=mode==='slow-worker';
const lateCache=mode==='late-cache';
const activationGate=mode==='activation-gate';
const repo=fileURLToPath(new URL('..',import.meta.url));
const scope='/chaotic-go/';
const cache133='chaotic-go-release-20261116-133';
const candidate=readFileSync(join(repo,'index.html'),'utf8').match(/VERSÃO 0\.1\.(\d+)/)?.[1];
const candidateCache=readFileSync(join(repo,'sw.js'),'utf8').match(/chaotic-go-release-\d{8}-\d+/)?.[0];
assert.ok(candidate&&candidateCache?.endsWith('-'+candidate));
assert.notEqual(candidate,'133','The upgrade needs a new release');
// The public verification workflow checks this entry chain after Pages publishes.
const publicPaths=[
 'index.html','login-completo.html','scanner.html','scanner-completo.html','login-auth.js','auth-client.js',
 'supabase-config.js','full-game-bootstrap.js','supabase-game-bridge.js','script.js','batalha.js','cartas.js',
 'efeitos.js','entrada-drome.js','chaotic-lobby.js','sw.js','style.css','entrada-drome.css','manifest.json','logo.png'
];
const files=[...publicPaths,'card-stats-alignment.js',
 'cards-development/duardin-priority.mjs','cards-development/duardin-local.mjs','cards-development/duardin.mjs',
 'cards-development/duardin-client.mjs'
];
const old=new Map(files.filter(path=>!path.startsWith('cards-development/')).map(path=>[
 path,execFileSync('git',['show',`${deployedRef}:${path}`],{cwd:repo})
]));
const mime={html:'text/html',css:'text/css',png:'image/png',json:'application/json',js:'text/javascript',mjs:'text/javascript'};
const offlinePaths=new Set(['logo.png','manifest.json','style.css']);
let deployed=false;
let delayedWorkerAsset=false;
let releaseHeldAsset;
let holdRecoveryActivation=false;
let releaseHeldActivation;
let stylesheetOffline=false;
const transitions=[];
const transitionEvents=new EventEmitter();
function recordTransition(event,details){
 const entry={ms:Math.round(performance.now()),event,...details};
 transitions.push(entry);
 if(transitions.length>40)transitions.shift();
 transitionEvents.emit(event,entry);
 return entry;
}
const server=createServer((req,res)=>{
 const {pathname}=new URL(req.url,'http://127.0.0.1');
 const path=pathname.slice(scope.length);
 if(holdRecoveryActivation&&pathname===scope+'__activation_gate'){
  releaseHeldActivation=()=>{releaseHeldActivation=null;res.writeHead(204).end();};
  server.emit('held-fixture-activation');
  return;
 }
 if(!pathname.startsWith(scope)||!files.includes(path))return res.writeHead(404).end();
 if(offlinePaths.has(path)&&req.url===pathname&&!req.headers.authorization){
  const startedMs=Math.round(performance.now());
  res.once('close',()=>recordTransition('public asset response',{path,startedMs,finished:res.writableFinished}));
 }
 if(stylesheetOffline&&req.url===scope+'style.css')return res.destroy();
 const local=join(repo,path);
 const body=deployed?existsSync(local)&&readFileSync(local):old.get(path);
 if(!body)return res.writeHead(404).end();
 if(path==='sw.js'&&req.url.includes('?v=release-'))
  recordTransition('worker response',{request:req.url,release:deployed?candidate:'133'});
 const extension=path.split('.').pop();
 res.setHeader('Content-Type',mime[extension]);
 res.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:");
 res.setHeader('X-Fixture-Release',deployed?candidate:'133');
 res.setHeader('Cache-Control',['js','mjs'].includes(extension)&&path!=='sw.js'?'public, max-age=3600':'no-store');
 if(req.headers.authorization)return res.end('/* authorized response */');
 if(lateCache&&path==='logo.png'&&req.headers['x-fixture-hold']==='previous-worker'){
  releaseHeldAsset=()=>{releaseHeldAsset=null;res.end(body);};
  server.emit('held-fixture-asset');
  return;
 }
 // Delay the install-time cache fill without delaying the page's versioned stylesheet.
 if(slowWorker&&deployed&&!delayedWorkerAsset&&req.url===scope+'style.css'&&req.headers['sec-fetch-dest']==='empty'){
  delayedWorkerAsset=true;
  setTimeout(()=>res.end(body),12000);
  return;
 }
 if(holdRecoveryActivation&&req.url===scope+'sw.js?v=release-'+candidate){
  return res.end(body.toString()+`
self.addEventListener('activate', event => {
 event.waitUntil(fetch(new URL('__activation_gate', self.registration.scope)));
});`);
 }
 return res.end(body);
});
server.listen(0,'127.0.0.1');
await once(server,'listening');
const securityOrigin=`http://127.0.0.1:${server.address().port}`;
const origin=securityOrigin+scope;
const profile=mkdtempSync(join(tmpdir(),'duardin-pwa-'));
const chrome=spawn(process.env.DUARDIN_TEST_CHROMIUM||'chromium',[
 '--headless','--disable-gpu','--disable-background-networking','--no-first-run','--no-sandbox','--no-proxy-server',
 '--remote-debugging-pipe','--user-data-dir='+profile
],{stdio:['ignore','ignore','ignore','pipe','pipe']});
let buffer='',seq=0,sessionId;
const pending=new Map();
chrome.stdio[4].setEncoding('utf8').on('data',chunk=>{
 buffer+=chunk;
 while(buffer.includes('\0')){
  const end=buffer.indexOf('\0'),message=JSON.parse(buffer.slice(0,end));
  buffer=buffer.slice(end+1);
  pending.get(message.id)?.(message);
  if(message.sessionId!==sessionId)continue;
  if(message.method==='ServiceWorker.workerVersionUpdated'){
   for(const worker of message.params.versions){
    if(worker.scriptURL.startsWith(origin+'sw.js'))
     recordTransition('worker lifecycle',{
      script:worker.scriptURL,version:worker.versionId,state:worker.status,running:worker.runningStatus
     });
   }
  }
  if(message.method==='Storage.cacheStorageListUpdated'&&message.params.origin===securityOrigin){
   const change=recordTransition('cache list changed',{});
   void send('CacheStorage.requestCacheNames',{securityOrigin}).then(({caches})=>{
    change.caches=caches.map(cache=>cache.cacheName);
   },error=>{change.error=error.message;});
  }
 }
});
function send(method,params={},target=sessionId){
 return new Promise((resolve,reject)=>{
  const id=++seq,timer=setTimeout(()=>reject(Error('CDP '+method)),6000);
  pending.set(id,m=>{clearTimeout(timer);pending.delete(id);if(m.error)reject(Error(m.error.message));else resolve(m.result);});
  chrome.stdio[3].write(JSON.stringify({id,method,params,sessionId:target})+'\0');
 });
}
async function evaluate(expression){
 const result=await send('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
 if(result.exceptionDetails)throw Error(result.exceptionDetails.exception?.description||result.exceptionDetails.text);
 return result.result.value;
}
async function until(expression,timeoutMs=10000){
 const deadline=performance.now()+timeoutMs;
 while(performance.now()<deadline){
  if(await evaluate(expression))return;
  await delay(100);
 }
 throw Error('Timed out waiting for '+expression);
}
function readWorkerState(){
 return evaluate(`(async()=>{
  const registration=await navigator.serviceWorker.getRegistration();
  return {
   controller:navigator.serviceWorker.controller?.scriptURL,
   active:registration?.active?.scriptURL,
   activeState:registration?.active?.state,
   waiting:registration?.waiting?.scriptURL,
   installing:registration?.installing?.scriptURL,
   caches:await caches.keys()
  };
 })()`).catch(()=>null);
}
async function waitForReleaseWorker(release,cacheName,previousCache=null,{timeoutMs=30000,handoffMs=5000}={}){
 const workerUrl=origin+'sw.js?v=release-'+release;
 const expected=JSON.stringify(workerUrl);
 const currentCache=JSON.stringify(cacheName);
 const obsoleteCache=JSON.stringify(previousCache);
 const ready=`navigator.serviceWorker.controller?.scriptURL===${expected}&&
   navigator.serviceWorker.controller.state==='activated'&&
   caches.keys().then(keys=>keys.includes(${currentCache})&&!keys.includes(${obsoleteCache}))`;
 try{
  await until(ready,timeoutMs);
 }catch(cause){
  let state=await readWorkerState();
  // Chromium can first stop the previous worker around the original deadline.
  if(handoffMs>0&&cause.message.startsWith('Timed out waiting for ')&&
     (state?.waiting===workerUrl||state?.active===workerUrl)){
   recordTransition('handoff wait',{
    release,timeoutMs,handoffMs,activeState:state.activeState,waiting:state.waiting===workerUrl
   });
   try{
    await until(ready,handoffMs);
    console.log(`PASS: service worker 0.1.${release} completed the cache handoff after the initial ${timeoutMs} ms.`);
    return;
   }catch(handoffError){
    cause=handoffError;
    state=await readWorkerState();
   }
  }
  throw Error(`Service worker 0.1.${release} did not control the page with cache ${cacheName}.\n`+
   `Browser state: ${JSON.stringify(state)}\nWorker and cache transitions: ${JSON.stringify(transitions)}`,{cause});
 }
}
async function visit(path){
 await send('Page.navigate',{url:origin+path});
 await until(`location.href===${JSON.stringify(origin+path)} && document.readyState==='complete'`);
}
const bootstrap="document.querySelector('script[type=module][src*=full-game-bootstrap]').src";
const fromServer=expression=>evaluate(`fetch(${expression}).then(r=>r.headers.get('X-Fixture-Release'))`);
async function verifyPublication(release,cacheName){
 const content=Object.fromEntries(await Promise.all(publicPaths.map(async path=>{
  const response=await fetch(origin+path+'?chaotic_check=0.1.'+release);
  assert.equal(response.status,200,`${path} missing in 0.1.${release}`);
  assert.equal(response.headers.get('X-Fixture-Release'),release,path);
  return [path,await response.text()];
 })));
 assert.match(content['index.html'],new RegExp('VERSÃO 0\\.1\\.'+release+'\\b'));
 assert.ok(content['index.html'].includes('href="login-completo.html"'));
 for(const module of ['login-auth.js','auth-client.js'])assert.ok(content['login-completo.html'].includes(module));
 assert.ok(content['scanner-completo.html'].includes('full-game-bootstrap.js?v=release-'+release));
 assert.ok(content['full-game-bootstrap.js'].includes('chaotic-lobby.js?v=release-'+release));
 assert.ok(content['chaotic-lobby.js'].includes('chaotic_ping_preview_3x3_player'));
 assert.ok(content['sw.js'].includes(cacheName));
}
try{
 const {targetId}=await send('Target.createTarget',{url:'about:blank'});
 ({sessionId}=await send('Target.attachToTarget',{targetId,flatten:true}));
 await send('ServiceWorker.enable');
 await send('Storage.trackCacheStorageForOrigin',{origin:securityOrigin});
 await visit('index.html');
 await waitForReleaseWorker('133',cache133);
 await evaluate("caches.open('other-application').then(()=>true)");
 await visit('scanner-completo.html');
 assert.match(await evaluate(bootstrap),/v=release-133$/);
 assert.equal(await fromServer(bootstrap),'133');
 assert.equal(await fromServer("'supabase-game-bridge.js?v=release-7'"),'133');

 deployed=true;
 await verifyPublication(candidate,candidateCache);
 await visit('scanner-completo.html');
 assert.equal(await fromServer(bootstrap),candidate,'A direct scanner update reused the cached 0.1.133 bootstrap');
 assert.equal(new URL(await evaluate(bootstrap)).search,'?v=release-'+candidate);
 for(const asset of ['style.css','entrada-drome.js','card-stats-alignment.js']){
  const tags=await evaluate(`[...document.querySelectorAll('script[src],link[href]')].map(el=>el.src||el.href)
   .filter(url=>new URL(url).pathname.endsWith(${JSON.stringify('/'+asset)}))`);
  assert.deepEqual(tags,[origin+asset+'?v=release-'+candidate]);
 }
 await waitForReleaseWorker(candidate,candidateCache,cache133);
 const imports=await evaluate(`(async()=>{
  const base=location.href;
  async function follow(source,name,parent=base){
   const match=source.match(new RegExp('\\\\./([^" ]*'+name+'\\\\?v=release-\\\\d+)'));
   if(!match)throw Error('Unversioned import '+name);
   const url=new URL(match[1],parent);
   const response=await fetch(url);
   return {url:url.href,text:await response.text(),release:response.headers.get('X-Fixture-Release')};
  }
  const boot=await (await fetch(${bootstrap})).text();
  const capability=await follow(boot,'duardin-client.mjs');
  const script=await follow(boot,'script.js');
  const lobby=await follow(boot,'chaotic-lobby.js');
  const battle=await follow(boot,'batalha.js');
  const bridge=await follow(script.text,'supabase-game-bridge.js');
  const local=await follow(battle.text,'duardin-local.mjs');
  const rules=await follow(local.text,'duardin.mjs',local.url);
  const priority=await follow(lobby.text,'duardin-priority.mjs');
  return [script,lobby,battle,bridge,local,rules,priority,capability].map(({url,release})=>[url.split('?')[1],release]);
 })()`);
 assert.deepEqual(imports,Array.from({length:8},()=>['v=release-'+candidate,candidate]));

 await evaluate(`Promise.all([
  fetch('style.css',{headers:{Authorization:'Bearer fixture'},cache:'no-store'}),
  fetch('style.css?private=fixture',{cache:'no-store'})
 ]).then(()=>true)`);
 const cached=await evaluate(`caches.open(${JSON.stringify(candidateCache)}).then(async cache=>
  (await cache.keys()).map(r=>new URL(r.url).pathname+new URL(r.url).search).sort())`);
 assert.deepEqual(cached,['logo.png','manifest.json','style.css'].map(path=>scope+path));
 assert.equal(await evaluate("caches.has('other-application')"),true);
 assert.notEqual(await evaluate("caches.match('style.css').then(r=>r.text())"),'/* authorized response */');
 await visit('index.html');
 assert.equal(await evaluate("document.querySelector('.versao').textContent.trim()"),'VERSÃO 0.1.'+candidate);
 console.log(`PASS: a warm 0.1.133 PWA opened the direct scanner on 0.1.${candidate}, refreshed the Duardin module chain and replaced only its public cache.`);

 deployed=false;
 await verifyPublication('133',cache133);
 await visit('index.html');
 assert.equal(await evaluate("document.querySelector('.versao').textContent.trim()"),'VERSÃO 0.1.133');
 await waitForReleaseWorker('133',cache133,candidateCache);
 await visit('scanner-completo.html');
 assert.match(await evaluate(bootstrap),/v=release-133$/);
 assert.equal(await fromServer(bootstrap),'133');

 if(lateCache){
  const held=once(server,'held-fixture-asset',{signal:AbortSignal.timeout(6000)});
  await evaluate(`void(globalThis.heldLogo=fetch('logo.png',{headers:{'X-Fixture-Hold':'previous-worker'}})
   .then(response=>response.arrayBuffer()))`);
  await held;
 }
 deployed=true;
 await verifyPublication(candidate,candidateCache);
 if(activationGate){
  holdRecoveryActivation=true;
  const held=once(server,'held-fixture-activation',{signal:AbortSignal.timeout(30000)});
  await evaluate(`navigator.serviceWorker.register('sw.js?v=release-${candidate}',{updateViaCache:'none'}).then(()=>true)`);
  await held;
  const expected=JSON.stringify(origin+'sw.js?v=release-'+candidate);
  await until(`navigator.serviceWorker.controller?.scriptURL===${expected}&&
   navigator.serviceWorker.controller.state==='activating'&&
   caches.keys().then(keys=>keys.includes(${JSON.stringify(candidateCache)})&&!keys.includes(${JSON.stringify(cache133)}))`);
  await assert.rejects(waitForReleaseWorker(candidate,candidateCache,cache133,{timeoutMs:1000,handoffMs:0}),
   error=>error.cause?.message.startsWith('Timed out waiting for '),
   'The readiness check accepted an activating controller after cache cleanup');
  const handoff=once(transitionEvents,'handoff wait',{signal:AbortSignal.timeout(5000)}).then(([entry])=>{
   assert.equal(entry.activeState,'activating');
   assert.equal(entry.waiting,false);
   releaseHeldActivation();
  });
  await Promise.all([waitForReleaseWorker(candidate,candidateCache,cache133,{timeoutMs:500}),handoff]);
  holdRecoveryActivation=false;
  console.log('PASS: recovery waited for activation to finish even after the candidate controlled the page and the previous cache was removed.');
 }
 if(lateCache){
  await evaluate(`navigator.serviceWorker.register('sw.js?v=release-${candidate}',{updateViaCache:'none'}).then(()=>true)`);
  const waitingUrl=JSON.stringify(origin+'sw.js?v=release-'+candidate);
  await until(`navigator.serviceWorker.getRegistration().then(r=>r?.waiting?.scriptURL===${waitingUrl})`);
  assert.equal(await evaluate('navigator.serviceWorker.controller?.scriptURL'),origin+'sw.js?v=release-133');
  const handoff=once(transitionEvents,'handoff wait',{signal:AbortSignal.timeout(5000)}).then(([entry])=>{
   assert.equal(entry.waiting,true);
   releaseHeldAsset();
  });
  await Promise.all([waitForReleaseWorker(candidate,candidateCache,cache133,{timeoutMs:500}),handoff]);
  assert.ok(await evaluate('globalThis.heldLogo.then(bytes=>bytes.byteLength)'));
  console.log('PASS: recovery waited for a public read from the outgoing worker and removed its cache.');
  await evaluate(`caches.open(${JSON.stringify(cache133)}).then(cache=>
   cache.put('style.css',new Response('/* obsolete fixture */')))`);
  const readStylesheet=`fetch('style.css',{cache:'no-store'}).then(r=>r.headers.get('X-Fixture-Release'),()=>null)`;
  stylesheetOffline=true;
  assert.equal(await evaluate(readStylesheet),candidate,'The active worker must serve its own cached stylesheet offline');
  assert.ok(await evaluate(`caches.open(${JSON.stringify(candidateCache)}).then(cache=>cache.delete('style.css'))`));
  assert.equal(await evaluate(`fetch('style.css',{cache:'no-store'}).then(r=>r.text(),()=>null)`),null,
   'The active worker must not fall back to a stylesheet from the previous cache');
  stylesheetOffline=false;
  await evaluate(`caches.delete(${JSON.stringify(cache133)})`);
  assert.equal(await evaluate(readStylesheet),candidate);
  console.log('PASS: offline reads used only the active release cache even when an obsolete cache was present.');
 }
 await visit('scanner-completo.html');
 assert.equal(await fromServer(bootstrap),candidate);
 await waitForReleaseWorker(candidate,candidateCache,cache133);
 assert.equal(await evaluate("caches.has('other-application')"),true);
 await visit('index.html');
 assert.equal(await evaluate("document.querySelector('.versao').textContent.trim()"),'VERSÃO 0.1.'+candidate);
 assert.equal(delayedWorkerAsset,slowWorker);
 if(slowWorker)console.log('PASS: the candidate worker activated with its public cache after the delayed cache fill.');
 console.log('PASS: the local publication passed the same entry checks after the frontend rollback and the compatible recovery, replacing only its public cache.');
}finally{
 try{
  releaseHeldAsset?.();
  releaseHeldActivation?.();
  if(chrome.exitCode===null&&chrome.signalCode===null){
   const closed=once(chrome,'exit');
   try{await send('Browser.close',{},null);}catch{chrome.kill();}
   await closed;
  }
 }finally{
  server.close();
  rmSync(profile,{recursive:true,force:true,maxRetries:8,retryDelay:100});
 }
}
