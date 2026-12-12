// Actual scanner UI on loopback with RPCs in a disposable PostgreSQL container.
import assert from 'node:assert/strict';
import {execFileSync,spawn} from 'node:child_process';
import {randomUUID} from 'node:crypto';
import {once} from 'node:events';
import {mkdtempSync,readFileSync,rmSync} from 'node:fs';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';

const [container,database,mode]=process.argv.slice(2);
assert.ok(!mode||mode==='map'||mode==='album','Expected optional map or album mode.');
const fromMap=mode==='map';
const discardFromAlbum=mode==='album';
assert.ok(container&&database,'Pass a disposable PostgreSQL container and database.');
assert.equal(execFileSync('docker',['inspect','--format','{{.HostConfig.NetworkMode}}',container],{encoding:'utf8'}).trim(),'none');
const pg=sql=>execFileSync('docker',['exec','-i',container,'psql','-XqAt','-U','postgres','-d',database,'-v','ON_ERROR_STOP=1'],{
 input:sql,encoding:'utf8',stdio:['pipe','pipe','pipe']
}).trim();
assert.equal(pg('select count(*) from auth.users'),'0');
const owner=randomUUID(),encounter=randomUUID();
const sql=value=>value===null?'null':typeof value==='number'?String(value):"'"+value.replaceAll("'","''")+"'";
const authorize=fromMap
 ? `chaotic_allow_duardin_map_encounter('${encounter}','${owner}',now()+interval '1 hour',0,0)`
 : `chaotic_allow_duardin_scanner('${encounter}','${owner}',now()+interval '1 hour')`;
pg(`insert into auth.users(id) values('${owner}');
 insert into public.chaotic_game_nodes(user_id,node_path,data) values('${owner}','album','[{"id":"legacy","nome":"Johnes"}]');
 set role service_role; select public.${authorize};`);
const allowed={
 chaotic_list_duardin_map_encounters:[],
 chaotic_begin_duardin_map_encounter:['p_encounter_id','p_player_latitude','p_player_longitude'],
 chaotic_begin_duardin_scanner:['p_encounter_id'],
 chaotic_scan_duardin_frame:['p_encounter_id','p_request_id','p_frame'],
 chaotic_preview_duardin_capture:['p_capture_id'],
 chaotic_claim_duardin_capture:['p_capture_id'],
 chaotic_discard_duardin:['p_instance_id']
};
const adapter=`export const db={};export const ref=(_,path)=>path; export const onValue=()=>{};
 export const set=()=>{throw Error('The client wrote the album');};export const remove=set;export const installDbCompat=()=>{};
 export const update=path=>{if(!path.endsWith('/posicao'))set();};
 export async function get(path){const data=await (await fetch('/album')).json();return {val:()=>data,exists:()=>data!=null};}`;
const mapAdapter=`
 let watch;
 window.testGps=(latitude,longitude)=>watch({coords:{latitude,longitude}});
 navigator.geolocation.watchPosition=fn=>{watch=fn;return 1;};
 const map={setView(){return this;},on(){},panTo(){},removeLayer(layer){layer.button?.remove();}};
 window.L={map:()=>map,tileLayer:()=>({addTo(){}}),icon:options=>options,divIcon:options=>options,
  circle:()=>({addTo(){return this;},setLatLng(){}}),
  marker(position,options){
   return {addTo(){
     if(options.title){
      this.button=document.createElement('button');this.button.title=options.title;
      document.getElementById('meu-mapa').append(this.button);
     }
     return this;
    },on(event,callback){this.button?.addEventListener(event,callback);},
    getLatLng(){return {lat:position[0],lng:position[1]};},setLatLng(next){position=next;}
   };
  }
 };
`;
const testScript=`<pre id="test-result">pending</pre><script src="/cartas.js"></script><script>
 const fromMap=${fromMap};
 window.CHAOTIC_DUARDIN_CAPTURE_STAGING=true;window.ChaoticAuthUser={id:'${owner}'};
 window.ChaoticAuth={getClient:()=>({rpc:async (method,args)=>{
  const result=await (await fetch('/rpc',{method:'POST',body:JSON.stringify({method,args})})).json();
  if(fromMap&&method==='chaotic_begin_duardin_map_encounter'&&result.data){
   const started=sessionStorage.getItem('started');
   if(started&&started!==result.data.started_at)throw Error('Reload restarted the scan');
   sessionStorage.setItem('started',result.data.started_at);
  }
  return result;
 }})};
 ${fromMap?mapAdapter:''}
 window.Audio=class {paused=true;play(){return Promise.resolve();}pause(){}};
 window.addEventListener('error',e=>document.getElementById('test-result').textContent='FAIL '+e.message);
 </script><script type="module">
 import {iniciarMinigame} from '/script.js';
 const get=id=>document.getElementById(id);
 const until=async fn=>{for(let i=0;i<500;i++){if(fn())return; await new Promise(r=>setTimeout(r,25));}throw Error('timeout '+get('segundos').innerText+' '+get('stat-energia').innerText);};
 async function playFixture(){
 try {
  const phase=sessionStorage.getItem('phase');
  const markers=()=>document.querySelectorAll('#meu-mapa button[title="Duardin"]');
  if(fromMap){
   window.iniciarGPS();
   window.testGps(0,0.02);
   await until(()=>markers().length===1);
   markers()[0].click();
   if(!phase){
    await until(()=>get('mensagem-global')?.innerText.includes('Fora de alcance'));
    if(document.querySelector('.alvo-circulo')||markers().length!==1)throw Error('Rejected click changed the radar');
    window.testGps(0,0);
    markers()[0].click();
   }
  }else{
   iniciarMinigame({...MONSTROS.find(m=>m.id===17),duardinEncounterId:'${encounter}'});
  }
  if(phase!=='won')await until(()=>document.querySelectorAll('.alvo-circulo').length===4);
  if(phase==='active'&&!document.querySelector('.alvo-circulo.atingido'))throw Error('Reload lost a scanner hit');
  let previous='';
  await until(()=>{
   if(get('tela-detalhe-carta').style.display==='flex')return true;
   if(fromMap&&!phase&&document.querySelector('.alvo-circulo.atingido')){
    sessionStorage.setItem('phase','active');
    location.reload();
    return true;
   }
   const mira=get('mira-vermelha').style;
   const position=mira.left+':'+mira.top;
   if(position!==previous&&[...document.querySelectorAll('.alvo-circulo:not(.atingido)')]
       .some(target=>target.style.left===mira.left&&target.style.top===mira.top)){
    previous=position;
    get('btn-escanear').click();
   }
   return false;
  });
  if(fromMap&&!phase&&sessionStorage.getItem('phase')==='active')return;
  if(Number(get('stat-energia').innerText)<15||window.inventario.some(c=>c.nome==='Duardin'))throw Error('DNA preview');
  if(fromMap&&phase!=='won'){
   sessionStorage.setItem('phase','won');
   location.reload();
   return;
  }
  get('btn-acao-dir').click(); get('btn-acao-dir').click();
  await until(()=>window.inventario.some(c=>c.nome==='Duardin'));
  if(window.inventario.length!==2||window.inventario[0].id!=='legacy')throw Error('album');
  if(fromMap)await until(()=>get('tela-mapa').style.display==='flex'&&markers().length===0);
  if(${discardFromAlbum}){
   // Wait for the scanner to finish returning to the radar before opening the album.
   await until(()=>get('tela-mapa').style.display==='flex');
   window.verCartaAlbum(window.inventario.find(c=>c.nome==='Duardin').id);
   get('btn-acao-esq').click();
   await until(()=>window.inventario.length===1&&window.inventario[0].id==='legacy');
   if(get('tela-album').style.display!=='flex')throw Error('Discard did not return to the album');
  }
  if(get('test-result').textContent==='pending')get('test-result').textContent='PASS';
 }catch(e){get('test-result').textContent='FAIL '+e.message;}
 }
 await playFixture();
 </script>`;
const read=path=>readFileSync(new URL('../'+path,import.meta.url),'utf8');
const html=read('scanner.html').replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,'')
 .replace('</body>',testScript+'</body>');
const dom=read('script.js')+'\nexport {iniciarMinigame};';
const rpcCalls=[];
const server=createServer(async(req,res)=>{
 const path=new URL(req.url,'http://127.0.0.1').pathname;
 try {
  if(path==='/'){
   res.setHeader('Content-Type','text/html; charset=utf-8');
   res.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:");
   return res.end(html);
  }
  if(path==='/style.css'){res.setHeader('Content-Type','text/css');return res.end(read('style.css'));}
  if(['/script.js','/supabase-game-bridge.js','/cartas.js'].includes(path)){
   res.setHeader('Content-Type','text/javascript; charset=utf-8');return res.end(path==='/script.js'?dom:path==='/supabase-game-bridge.js'?adapter:read('cartas.js'));
  }
  if(path==='/album'){
   res.setHeader('Content-Type','application/json');return res.end(pg(`set request.jwt.claim.sub='${owner}'; set role authenticated; select data from public.chaotic_game_nodes where user_id='${owner}' and node_path='album';`));
  }
  if(path==='/rpc'&&req.method==='POST'){
   let body='';for await(const chunk of req)body+=chunk;
   const {method,args}=JSON.parse(body); if(!Object.hasOwn(allowed,method))throw Error('Unknown RPC');
   rpcCalls.push(method);
   const result=pg(`set request.jwt.claim.sub='${owner}'; set role authenticated; select public.${method}(${allowed[method].map(key=>sql(args[key])).join(',')});`);
   res.setHeader('Content-Type','application/json');return res.end(JSON.stringify({data:JSON.parse(result),error:null}));
  }
  res.writeHead(204).end();
 }catch(e){res.setHeader('Content-Type','application/json');res.end(JSON.stringify({data:null,error:{message:e.stderr?.split('\n')[0]||e.message}}));}
});
server.listen(0,'127.0.0.1');await once(server,'listening');
const profile=mkdtempSync(join(tmpdir(),'duardin-scanner-'));
const chrome=spawn(process.env.DUARDIN_TEST_CHROMIUM||'chromium',[
 '--headless','--disable-gpu','--disable-background-networking','--no-first-run','--no-sandbox','--no-proxy-server',
 '--remote-debugging-pipe','--user-data-dir='+profile
],{stdio:['ignore','ignore','ignore','pipe','pipe']});
const pending=new Map();let messages='',seq=0;
chrome.stdio[4].setEncoding('utf8').on('data',chunk=>{
 messages+=chunk;while(messages.includes('\0')){const end=messages.indexOf('\0'),m=JSON.parse(messages.slice(0,end));messages=messages.slice(end+1);pending.get(m.id)?.(m);}
});
const send=(method,params={},sessionId)=>new Promise((resolve,reject)=>{
 const id=++seq,timer=setTimeout(()=>reject(Error('CDP '+method)),5000);
 pending.set(id,m=>{clearTimeout(timer);pending.delete(id);if(m.error)reject(Error(m.error.message));else resolve(m.result);});
 chrome.stdio[3].write(JSON.stringify({id,method,params,sessionId})+'\0');
});
try {
 const {targetId}=await send('Target.createTarget',{url:'about:blank'});
 const {sessionId}=await send('Target.attachToTarget',{targetId,flatten:true});
 await send('Page.navigate',{url:'http://127.0.0.1:'+server.address().port},sessionId);
 let state;
 for(let i=0;i<160;i++){
  state=(await send('Runtime.evaluate',{expression:"document.getElementById('test-result')?.textContent",returnByValue:true},sessionId)).result.value;
  if(state&&state!=='pending')break;
  await delay(100);
 }
 const diagnosis=state==='PASS'?undefined:(await send('Runtime.evaluate',{expression:`JSON.stringify({
  phase:sessionStorage.getItem('phase'),message:document.getElementById('mensagem-global')?.innerText,
  targets:document.querySelectorAll('.alvo-circulo').length,ready:document.readyState,watch:typeof window.testGps
 })`,returnByValue:true},sessionId)).result.value;
 assert.equal(state,'PASS',`UI: ${diagnosis}; RPCs: ${rpcCalls.join(', ')}`);
 assert.equal(pg(`select count(*) from chaotic_internal.duardin_capture_receipts where owner_id='${owner}' and claimed_at is not null`),'1');
 if(discardFromAlbum){
  assert.equal(pg(`select count(*) from chaotic_internal.duardin_capture_receipts where owner_id='${owner}' and discarded_at is not null`),'1');
  console.log('PASS: Guardar and the album discard button kept the original legacy card and recorded an explicit discard.');
 }
 console.log(fromMap
  ? 'PASS: the radar enforced distance, restored an active scan and recovered DNA after reload, then removed the claimed marker.'
  : 'PASS: actual scanner.html and script.js played the authorized fixture into the isolated PostgreSQL album.');
}finally{
 try{
  if(chrome.exitCode===null&&chrome.signalCode===null){
   const closed=once(chrome,'exit');
   try{await send('Browser.close');}catch{chrome.kill();}
   await closed;
  }
 }finally{
  server.close();
  pg(`delete from auth.users where id='${owner}';`);
  rmSync(profile,{recursive:true,force:true,maxRetries:8,retryDelay:100});
 }
}
