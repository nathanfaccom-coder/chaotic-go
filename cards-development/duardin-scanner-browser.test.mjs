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

const [container,database,mode,legacyRef]=process.argv.slice(2);
assert.ok(!mode||['map','album','scan-final-replay','scan-final-restore','scan-resume-expiry','preview-expiry','preview-discarded','preview-saved','preview-session','claim-reload','claim-restore','claim-intent','claim-account','claim-expiry','claim-expiry-click','claim-session','claim-session-click','claim-album','claim-stale','claim-discarded','claim-discarded-stale','claim-discard-restore','journey','journey-paused','journey-activated','legacy-activation','mixed-version'].includes(mode),'Unknown scanner fixture mode.');
const mixed=mode==='mixed-version';
const claimAccount=mode==='claim-account';
const claimExpiryClick=mode==='claim-expiry-click';
const claimExpiry=mode==='claim-expiry'||claimExpiryClick;
const previewExpiry=mode==='preview-expiry';
const previewDiscarded=mode==='preview-discarded';
const previewSaved=mode==='preview-saved';
const previewClosed=previewExpiry||previewDiscarded||previewSaved;
const scanFinalRestore=mode==='scan-final-restore';
const scanFinalReplay=mode==='scan-final-replay'||scanFinalRestore;
const scanResumeExpiry=mode==='scan-resume-expiry';
const claimSessionClick=mode==='claim-session-click';
const claimSession=mode==='claim-session'||claimSessionClick;
const previewSession=mode==='preview-session';
const sessionRecovery=claimSession||previewSession;
const loginPhase=previewSession?'preview-login':'claim-login';
const authenticatedPhase=previewSession?'preview-authenticated':'claim-authenticated';
const claimIntent=mode==='claim-intent'||claimAccount||claimExpiry||claimSession;
const claimRestore=mode==='claim-restore';
const claimReload=mode==='claim-reload'||claimRestore;
const claimStale=mode==='claim-stale';
const discardRestore=mode==='claim-discard-restore';
const claimDiscardedStale=mode==='claim-discarded-stale'||discardRestore;
const claimDiscarded=mode==='claim-discarded'||claimDiscardedStale;
const claimAlbum=mode==='claim-album'||claimStale||claimDiscarded;
const claimRecovery=claimReload||claimIntent||claimAlbum;
if(mixed)assert.match(legacyRef||'',/^[0-9a-f]{40}$/,'Pass the deployed legacy client SHA.');
const legacyLobby=mixed?execFileSync('git',['show',legacyRef+':chaotic-lobby.js'],{cwd:new URL('..',import.meta.url),encoding:'utf8'}):null;
const legacyActivation=mode==='legacy-activation';
const gameBootstrap=mode==='journey-activated'||legacyActivation||mixed||claimRecovery||previewClosed||scanFinalReplay||scanResumeExpiry||previewSession;
const pauseDuringJourney=mode==='journey-paused'||mode==='journey-activated'||mixed;
const journey=mode==='journey'||pauseDuringJourney;
const withDecks=journey||claimRecovery||scanFinalReplay||previewSession;
const fromMap=mode==='map'||withDecks||previewClosed||scanResumeExpiry;
const discardFromAlbum=mode==='album';
assert.ok(container&&database,'Pass a disposable PostgreSQL container and database.');
assert.equal(execFileSync('docker',['inspect','--format','{{.HostConfig.NetworkMode}}',container],{encoding:'utf8'}).trim(),'none');
const docker=(...args)=>execFileSync('docker',args,{encoding:'utf8'}).trim();
let activeDatabase=database;
let restoredDatabase;
const pg=(sql,...args)=>execFileSync('docker',['exec','-i',container,'psql','-XqAt','-U','postgres','-d',activeDatabase,'-v','ON_ERROR_STOP=1',...args],{
 input:sql,encoding:'utf8',stdio:['pipe','pipe','pipe']
}).trim();
assert.equal(pg('select count(*) from auth.users'),'0');
const explicit1x1=pg("select to_regprocedure('public.chaotic_begin_preview_duardin_1x1(uuid,integer)') is not null")==='t';
const project1x1=explicit1x1?'chaotic_begin_preview_duardin_1x1':'chaotic_apply_preview_hp_projection';
if(mixed)assert.equal(explicit1x1,true);
const owner=randomUUID(),encounter=randomUUID();
const fixtureLogin={email:'duardin@example.test',password:'duardin-fixture'};
const sessionWarning='Sua sessão expirou. Recarregue esta aba e entre novamente para concluir a captura.';
const albumWarning='Captura salva. Recarregue esta aba para atualizar o álbum.';
const discardNotice='Duardin descartado do álbum.';
const savedNotice='CARTA ARMAZENADA NO ÁLBUM!';
const closedPreviewNotice=previewSaved?savedNotice:previewDiscarded?discardNotice:'Autorização de captura expirada';
const secondAccount=claimAccount?randomUUID():null;
const secondAlbum=[{id:'second-legacy',nome:'Johnes'}];
const rooms={protect:{id:randomUUID(),host:randomUUID()},reflect:{id:randomUUID(),host:randomUUID()},
 team:{id:randomUUID()},'team-reflect':{id:randomUUID()},'team-draw':{id:randomUUID()}};
const fixtureVars=Object.entries({owner,encounter,team_room:rooms.team.id,protect_room:rooms.protect.id,
 reflect_room:rooms.reflect.id,protect_host:rooms.protect.host,reflect_host:rooms.reflect.host,
 team_reflect_room:rooms['team-reflect'].id,team_draw_room:rooms['team-draw'].id})
 .flatMap(([key,value])=>['-v',key+'='+value]);
const sql=value=>value===null?'null':typeof value==='number'?String(value):"'"+value.replaceAll("'","''")+"'";
const authorize=fromMap
 ? `chaotic_allow_duardin_map_encounter('${encounter}','${owner}',now()+interval '1 hour',0,0)`
 : `chaotic_allow_duardin_scanner('${encounter}','${owner}',now()+interval '1 hour')`;
const baseline=withDecks?[
 {id:'legacy',nome:'Johnes',tipoCarta:'Criatura',tipo:'Subordinado',tribo:'Azul',stats:{c:50,p:45,s:40,v:30,e:45}},
 {id:'ally',nome:'Alakazaz',tipoCarta:'Criatura',tipo:'Subordinado',tribo:'Azul',stats:{c:30,p:35,s:35,v:20,e:25}}
]:[{id:'legacy',nome:'Johnes'}];
pg(`insert into auth.users(id) values('${owner}');
 insert into public.chaotic_game_nodes(user_id,node_path,data) values('${owner}','album',${sql(JSON.stringify(baseline))});
 ${claimAccount?`insert into auth.users(id) values('${secondAccount}');
 insert into public.chaotic_game_nodes(user_id,node_path,data) values('${secondAccount}','album',${sql(JSON.stringify(secondAlbum))});`:''}
 ${legacyActivation?'':`set role service_role; select public.${authorize};`}`);
const allowed={
 chaotic_get_duardin_client_capabilities:[],
 chaotic_list_duardin_map_encounters:[],
 chaotic_begin_duardin_map_encounter:['p_encounter_id','p_player_latitude','p_player_longitude'],
 chaotic_begin_duardin_scanner:['p_encounter_id'],
 chaotic_scan_duardin_frame:['p_encounter_id','p_request_id','p_frame'],
 chaotic_preview_duardin_capture:['p_capture_id'],
 chaotic_claim_duardin_capture:['p_capture_id'],
 chaotic_discard_duardin:['p_instance_id']
};
const adapter=`export const db={};export const ref=(_,path)=>path;
 export const onValue=(path,callback)=>{
  if(path==='jogadores/'+window.ChaoticAuthUser.id+'/album'){
   const refresh=()=>get(path).then(callback);
   if(${claimDiscardedStale||previewDiscarded})window.refreshFixtureAlbum=refresh;
   refresh();
  }
  return ()=>{};
 };
 function pathToDeck(path){
  const match=/^jogadores\\/${owner}\\/decks\\/((?:1x1|3x3|6x6)_(?:slot_)?1)$/.exec(path);
  return match&&'/deck/'+match[1];
 }
 export async function set(path,value){
  const target=pathToDeck(path);
  if(!target||!${withDecks})throw Error('Unexpected client write to '+path);
  const response=await fetch(target,{method:'POST',body:JSON.stringify(value)});
  if(!response.ok)throw Error(await response.text());
 }
 export const remove=set;export const installDbCompat=()=>{};export const migratePreviousTest=async()=>{};
 export const update=path=>{if(!path.endsWith('/posicao'))throw Error('Unexpected update '+path);};
 export async function get(path){
  if(${claimAlbum}&&path==='jogadores/'+window.ChaoticAuthUser.id+'/album'){
   const bridge=await import('/fixture-real-game-bridge.js');
   return bridge.get(bridge.ref(bridge.db,path));
  }
  const data=await (await fetch(pathToDeck(path)||'/album'+location.search)).json();
  return {val:()=>data,exists:()=>data!=null};
 }`;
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
      if(options.title==='Duardin'&&options.icon?.iconUrl){
       const image=document.createElement('img');
       image.src=options.icon.iconUrl;
       this.button.append(image);
      }
      document.getElementById('meu-mapa').append(this.button);
     }
     return this;
    },on(event,callback){this.button?.addEventListener(event,callback);},
    getLatLng(){return {lat:position[0],lng:position[1]};},setLatLng(next){position=next;}
   };
  }
 };
`;
const sessionAdapter=`
 window.CHAOTIC_SUPABASE_CONFIG={url:'https://fixture.supabase.co',publishableKey:'sb_publishable_fixture'};
 window.supabase={createClient:()=>({rpc:window.fixtureRpc,auth:{
  getSession:async()=>({data:{session:sessionStorage.getItem('phase')==='${loginPhase}'?null:{}}}),
  getUser:async()=>({data:{user:{id:'${owner}'}}}),
  signInWithPassword:async({email,password})=>{
   if(email!==${JSON.stringify(fixtureLogin.email)}||password!==${JSON.stringify(fixtureLogin.password)})
    return {error:{message:'Unexpected fixture credentials'}};
   sessionStorage.setItem('phase','${authenticatedPhase}');
   return {error:null};
  }
 }})};
`;
const testScript=actor=>`<pre id="test-result">pending</pre><script src="/cartas.js"></script><script>
 const fromMap=${fromMap};
 const user={id:'${actor}'};
 if(!${gameBootstrap}){
  window.CHAOTIC_DUARDIN_CAPTURE_STAGING=true;
  window.ChaoticAuthUser=user;
 }
 let claimAcknowledged=false;
 const rpc=async(method,args={})=>{
  const phase=sessionStorage.getItem('phase');
  const result=await (await fetch('/rpc'+location.search,{method:'POST',body:JSON.stringify({method,args,phase})})).json();
  if(method==='chaotic_claim_duardin_capture'&&result.data)claimAcknowledged=true;
  if(fromMap&&method==='chaotic_begin_duardin_map_encounter'&&result.data){
   const started=sessionStorage.getItem('started');
   if(started&&started!==result.data.started_at)throw Error('Reload restarted the scan');
   sessionStorage.setItem('started',result.data.started_at);
  }
  return result;
 };
 function from(table){
  if(table!=='chaotic_game_nodes')throw Error('Unexpected table '+table);
  const filters={};
  return {
   select(){return this;},
   eq(key,value){filters[key]=value;return this;},
   async maybeSingle(){
    if(filters.user_id!==user.id||filters.node_path!=='album')throw Error('Unexpected album query');
    const params=new URLSearchParams({phase:sessionStorage.getItem('phase')||'',claimAcknowledged});
    const response=await fetch('/album?'+params);
    return response.ok?{data:{data:await response.json()},error:null}:{data:null,error:await response.json()};
   }
  };
 }
 ${sessionRecovery?'window.fixtureRpc=rpc;'+sessionAdapter:'window.ChaoticAuth={requireUser:async()=>user,getClient:()=>({rpc,from})};'}
 ${fromMap?mapAdapter:''}
 window.Audio=class {paused=true;play(){return Promise.resolve();}pause(){}};
 window.addEventListener('error',e=>document.getElementById('test-result').textContent='FAIL '+e.message);
 </script>${sessionRecovery?'<script src="/auth-client.js"></script>':''}<script type="module">
 const get=id=>document.getElementById(id);
 const until=async fn=>{for(let i=0;i<500;i++){if(fn())return; await new Promise(r=>setTimeout(r,25));}throw Error('timeout '+get('segundos').innerText+' '+get('stat-energia').innerText);};
 async function verifyDuardinImage(image){
  if(!image)throw Error('Missing Duardin image element');
  await until(()=>image.complete);
  if(image.naturalWidth===0||new URL(image.src).pathname!=='/cartas/criaturas/azul/duardin.png')
   throw Error('Duardin image did not load from the existing card: '+image.src);
 }
 async function verifyAlbumAndDecks(){
  if(window.inventario.length!==${baseline.length+1}||window.inventario[0].id!=='legacy')throw Error('album');
  if(${withDecks}){
   const card=window.inventario.find(c=>c.nome==='Duardin');
   window.verCartaAlbum(card.id);
   await until(()=>get('imagem-detalhe').naturalWidth>0);
   for(const [key,name] of Object.entries({c:'coragem',p:'poder',s:'sabedoria',v:'velocidade',e:'energia'})){
    if(get('stat-'+name).innerText!==String(card.stats[key]))throw Error('Album differs from captured DNA at '+name);
   }
   get('btn-acao-dir').click();
   get('tela-mapa').style.display='none';
   const choose=(slot,name)=>{
    get(slot).click();
    get('mini-hub-criatura').click();
    [...get('lista-cartas').querySelectorAll('strong')].find(el=>el.textContent===name).closest('button').click();
   };
   const mode=get('seletor-modo-deck');
   for(const size of ['1x1','3x3']){
    mode.value=size;
    mode.dispatchEvent(new Event('change'));
    window.abrirOficinaDecks();
    await until(()=>get('mensagem-global')?.innerText.includes('SLOT VAZIO'));
    choose(size==='1x1'?'c6':'c4','Duardin');
    if(size==='3x3'){choose('c5','Johnes');choose('c6','Alakazaz');}
    get('btn-salvar-deck').click();
    await until(()=>get('mensagem-global')?.innerText.includes('DECK SALVO COM SUCESSO'));
   }
  }
 }
 async function playFixture(){
 try {
  if(${gameBootstrap}){
   await import('/full-game-bootstrap.js?v=release-134');
   const connected=()=>get('cloud-status').textContent.startsWith('Conta conectada.');
   await until(()=>connected()||!get('cloud-alert').hidden);
   if(!connected())throw Error(get('cloud-alert-text').textContent);
   if((window.CHAOTIC_DUARDIN_CAPTURE_STAGING===true)!==${!legacyActivation})throw Error('Unexpected Duardin activation after login');
   if(${legacyActivation}){
    await until(()=>window.inventario?.some(card=>card.id==='legacy'));
    get('test-result').textContent='PASS';
    return;
   }
  }
   const {iniciarMinigame,abrirAlbum,atualizarMarcadoresDuardin}=await import('/script.js?v=release-134');
  const phase=sessionStorage.getItem('phase');
  if(${actor===secondAccount}){
   if(phase!=='claim-pending'||window.ChaoticAuthUser.id!==user.id)throw Error('Account change did not keep the same tab and authenticate the second user');
   await until(()=>window.inventario.some(card=>card.id==='second-legacy'));
   if(window.inventario.length!==1)throw Error('The second account saw a different album');
   const {data,error}=await window.ChaoticAuth.getClient().rpc('chaotic_list_duardin_map_encounters');
   if(error||!Array.isArray(data)||data.length!==0)throw Error('The second account saw the owner encounter');
   get('test-result').textContent='ACCOUNT-CHECKED';
   return;
  }
  if(${claimReload}&&phase==='claim-pending'){
   await until(()=>get('mensagem-global')?.innerText.includes('Não foi possível confirmar a captura de Duardin.'));
   sessionStorage.setItem('phase','claim-retry');
   location.reload();
   return;
  }
  if(${claimExpiry}&&phase==='claim-pending'){
   await until(()=>get('mensagem-global')?.innerText.includes('Autorização de captura expirada'));
   sessionStorage.setItem('phase','claim-expired');
   location.reload();
   return;
  }
  if(${claimSession}&&phase==='claim-pending'){
   await until(()=>get('mensagem-global')?.innerText===${JSON.stringify(sessionWarning)});
   sessionStorage.setItem('phase','claim-login');
   location.reload();
   return;
  }
  if(phase==='claim-expired'||phase==='preview-closed'){
   await until(()=>window.inventario.some(card=>card.id==='legacy'));
   if(window.inventario.length!==${baseline.length+(previewSaved?1:0)})throw Error('A closed capture changed the album');
   const {data,error}=await window.ChaoticAuth.getClient().rpc('chaotic_list_duardin_map_encounters');
   if(error||!Array.isArray(data)||data.length!==0)throw Error('The closed encounter is still visible on the map');
   get('test-result').textContent='PASS';
   return;
  }
  if(phase==='claim-pending'||phase==='claim-retry'||phase==='claim-authenticated'){
   if(${claimDiscarded}){
    const mensagem=()=>get('mensagem-global')?.innerText;
    await until(()=>mensagem()===${JSON.stringify(discardNotice)}||mensagem()?.includes('CARTA ARMAZENADA NO ÁLBUM'));
    if(mensagem()!==${JSON.stringify(discardNotice)})throw Error('Claim replay confirmed a discarded Duardin from a stale album');
    if(window.inventario.some(card=>card.nome==='Duardin'))throw Error('Claim replay restored a discarded Duardin');
    if(${claimDiscardedStale}){
     abrirAlbum();
     await window.refreshFixtureAlbum();
     const nomes=[...get('lista-cartas').querySelectorAll('strong')].map(el=>el.textContent);
     if(!nomes.includes('Johnes')||nomes.includes('Duardin')||window.inventario.some(card=>card.nome==='Duardin'))
      throw Error('A later album notification restored a discarded Duardin');
    }
   }else{
    await until(()=>get('mensagem-global')?.innerText.includes('CARTA ARMAZENADA NO ÁLBUM'));
    await verifyAlbumAndDecks();
   }
   if(${claimReload||claimAlbum}){
    sessionStorage.setItem('phase','claim-confirmed');
    location.reload();
    return;
   }
   get('test-result').textContent='PASS';
   return;
  }
  if(phase==='claim-confirmed'){
   await until(()=>window.inventario.some(card=>${claimDiscarded} ? card.id==='legacy' : card.nome==='Duardin'));
   const stored=window.inventario.filter(card=>card.nome==='Duardin').length;
   if(stored!==${claimDiscarded?0:1}||window.inventario.length!==${baseline.length+(claimDiscarded?0:1)})
    throw Error('Reload after confirmation changed the album');
   const {data,error}=await window.ChaoticAuth.getClient().rpc('chaotic_list_duardin_map_encounters');
   if(error||!Array.isArray(data)||data.length!==0)throw Error('Reload after confirmation still listed the encounter');
   get('test-result').textContent='PASS';
   return;
  }
  const markers=()=>document.querySelectorAll('#meu-mapa button[title="Duardin"]');
  if(fromMap){
   window.iniciarGPS();
   window.testGps(0,0.02);
   await until(()=>markers().length===1);
   if(${mode==='journey-activated'}&&!phase)await verifyDuardinImage(markers()[0].querySelector('img'));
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
  if(${scanResumeExpiry}&&phase==='active'){
   const pendingRadarRefresh=atualizarMarcadoresDuardin();
   await until(()=>get('mensagem-global')?.innerText.includes('SINAL PERDIDO'));
   if(get('tela-minigame').style.display==='block'||get('tela-mapa').style.display!=='flex')
    throw Error('Expired scanner reopened the minigame instead of keeping the radar visible');
   const markersAtExpiry=markers().length;
   const released=await fetch('/scanner-test-release-radar',{method:'POST'});
   if(!released.ok)throw Error('The stale radar response was not held through expiration');
   await pendingRadarRefresh;
   if(markers().length!==0)throw Error('The stale radar response kept or restored the expired marker');
   if(markersAtExpiry!==0)throw Error('The expired marker was still visible after the scanner rejected the encounter');
   if(get('tela-detalhe-carta').style.display==='flex'||document.querySelector('.alvo-circulo'))
    throw Error('Expired scanner exposed a capture scene');
   get('test-result').textContent='PASS';
   return;
  }
  if(phase!=='won'&&phase!=='preview-authenticated')await until(()=>document.querySelectorAll('.alvo-circulo').length===4);
  if(${mode==='journey-activated'}&&!phase)await verifyDuardinImage(get('monstro-cena'));
  if(phase==='active'&&!document.querySelector('.alvo-circulo.atingido'))throw Error('Reload lost a scanner hit');
  await until(()=>{
   if(get('tela-detalhe-carta').style.display==='flex')return true;
   if(${previewSession}&&get('mensagem-global')?.innerText.includes('JWT expired'))
    throw Error('The DNA preview offered a scan instead of sign-in');
   if(${previewSession}&&get('mensagem-global')?.innerText===${JSON.stringify(sessionWarning)})return true;
   if(${previewClosed}&&get('mensagem-global')?.innerText.includes(${JSON.stringify(closedPreviewNotice)}))return true;
   if(${scanFinalReplay}&&get('mensagem-global')?.innerText.includes('SINAL PERDIDO'))
    throw Error('The scanner lost a win already committed in PostgreSQL');
   if(fromMap&&!phase&&document.querySelector('.alvo-circulo.atingido')){
    sessionStorage.setItem('phase','active');
    location.reload();
    return true;
   }
   const mira=get('mira-vermelha').style;
   // A rejected read leaves the target unmarked. The live handler guards in-flight and confirmed frames.
   if([...document.querySelectorAll('.alvo-circulo:not(.atingido)')]
       .some(target=>target.style.left===mira.left&&target.style.top===mira.top)){
    get('btn-escanear').click();
   }
   return false;
  });
  if(fromMap&&!phase&&sessionStorage.getItem('phase')==='active')return;
  if(${previewSession}&&get('mensagem-global')?.innerText===${JSON.stringify(sessionWarning)}){
   sessionStorage.setItem('phase','preview-login');
   location.reload();
   return;
  }
  if(${previewClosed}){
   if(get('tela-detalhe-carta').style.display==='flex')throw Error('Closed DNA preview opened the card');
   if(get('mensagem-global')?.innerText!==${JSON.stringify(closedPreviewNotice)})throw Error('Closed DNA preview offered another scan');
   await until(()=>get('tela-mapa').style.display==='flex'&&get('tela-minigame').style.display==='none'&&markers().length===0);
   if(${previewDiscarded}){
    await window.refreshFixtureAlbum();
    if(window.inventario.some(card=>card.nome==='Duardin'))throw Error('An old album read restored the discarded card');
   }
   if(${previewSaved}&&window.inventario.filter(card=>card.nome==='Duardin').length!==1)
    throw Error('The already saved card was not synchronized exactly once');
   sessionStorage.setItem('phase','preview-closed');
   location.reload();
   return;
  }
  if(Number(get('stat-energia').innerText)<15||window.inventario.some(c=>c.nome==='Duardin'))throw Error('DNA preview');
  if(fromMap&&phase!=='won'&&!${scanFinalReplay||previewSession}){
   sessionStorage.setItem('phase','won');
   location.reload();
   return;
  }
  if(${claimIntent})sessionStorage.setItem('phase','claim-clicked');
  get('btn-acao-dir').click(); get('btn-acao-dir').click();
  if(${claimExpiryClick}){
   await until(()=>!get('btn-acao-dir').disabled&&get('mensagem-global')?.innerText==='Autorização de captura expirada');
   await until(()=>get('tela-mapa').style.display==='flex'&&get('tela-detalhe-carta').style.display!=='flex'&&markers().length===0);
   sessionStorage.setItem('phase','claim-expired');
   location.reload();
   return;
  }
  if(${claimRecovery}){
   await until(()=>!get('btn-acao-dir').disabled);
   if(${claimAlbum}&&get('mensagem-global')?.innerText!==${JSON.stringify(albumWarning)})
    throw Error('Guardar did not distinguish success in PostgreSQL from an unavailable or stale album: '+get('mensagem-global')?.innerText);
   if(get('tela-detalhe-carta').style.display!=='flex'||get('mensagem-global')?.innerText.includes('CARTA ARMAZENADA'))
    throw Error('Lost response was reported as success before reload');
   if(${claimSessionClick}&&get('mensagem-global')?.innerText!==${JSON.stringify(sessionWarning)})
    throw Error('Guardar did not explain how to resume after a session expiry');
   sessionStorage.setItem('phase',${claimSessionClick}?'claim-login':'claim-pending');
   if(${claimAccount})location.assign('/?account=second');
   else location.reload();
   return;
  }
  await until(()=>window.inventario.some(c=>c.nome==='Duardin'));
  if(fromMap)await until(()=>get('tela-mapa').style.display==='flex'&&markers().length===0);
  await verifyAlbumAndDecks();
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
const html=read('scanner.html').replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,'');
const login=sessionRecovery?read('login-completo.html').replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi,'')
 .replace('</body>',`<script>${sessionAdapter}</script><script src="/auth-client.js"></script><script src="/login-auth.js"></script></body>`):null;
const dom=read('script.js')+'\nexport {iniciarMinigame,abrirAlbum,atualizarMarcadoresDuardin};';
const rpcCalls=[];
const claimAttempts=[];
const claimReceipts=[];
const captureErrors=[];
const previewCards=[];
const previewAttempts=[];
const winningScans=[];
const scannerTimeline=[];
let unclaimedScanReceipt;
let interruptedClaim;
let interruptedScan;
let resumedScanHits;
let delayedScannerReopen=false;
let activeRadarReads=0;
let releaseRadarRead;
function recordScannerEvent(event){
 scannerTimeline.push(event);
 if(scannerTimeline.length>40){
  const oldestRead=scannerTimeline.findIndex(entry=>entry.method==='chaotic_scan_duardin_frame');
  scannerTimeline.splice(Math.max(0,oldestRead),1);
 }
 return event;
}
function captureProgress(){
 return JSON.parse(pg(`select jsonb_build_object('capture_id',r.capture_id,'claimed_at',r.claimed_at,'album',n.data)
  from chaotic_internal.duardin_capture_receipts r join public.chaotic_game_nodes n on n.user_id=r.owner_id
  where r.capture_id='${encounter}' and r.owner_id='${owner}' and n.node_path='album'`));
}
function captureReceiptRow(){
 return JSON.parse(pg(`select to_jsonb(r) from chaotic_internal.duardin_capture_receipts r
  where r.capture_id=${sql(encounter)} and r.owner_id=${sql(owner)}`));
}
async function interruptClaimResponse(res){
 // Start the response before cutting it so Chromium does not resend the POST itself.
 res.writeHead(200,{'Content-Type':'application/json'});
 res.write('{"data":');
 await delay(50);
 res.destroy();
}
const arenaCalls=[];
const arenaTables=new Set([
 'chaotic_lobbies','chaotic_match_turns','chaotic_combat_declarations','chaotic_preview_board',
 'chaotic_preview_loadouts','chaotic_preview_clashes','chaotic_preview_individual_damage',
 'chaotic_preview_hp_wallets','chaotic_preview_hp_events','chaotic_preview_room_locations',
 'chaotic_preview_mugic_token_wallets','chaotic_preview_duardin_1x1_reactions',
 'chaotic_preview_3x3_contact_intents','chaotic_preview_3x3_attack_projections',
 'chaotic_preview_3x3_attack_spends','chaotic_preview_3x3_defense_windows',
 'chaotic_preview_3x3_elemental_inspections','chaotic_preview_3x3_private_equipment_checks',
 'chaotic_preview_3x3_training_damage_events','chaotic_preview_3x3_training_knockouts',
 'chaotic_preview_3x3_training_outcomes'
]);
const arenaMethods={
 chaotic_apply_preview_hp_projection:['p_expected_turn'],
 chaotic_begin_preview_duardin_1x1:['p_expected_turn'],
 chaotic_respond_preview_duardin_1x1:['p_expected_turn','p_choice'],
 chaotic_respond_preview_duardin_1x1_reflection:['p_expected_turn','p_choice'],
 chaotic_pass_turn:['p_expected_turn'],
 chaotic_get_preview_1x1_viper_result:[],
 chaotic_get_preview_1x1_bomb_205:[],
 chaotic_get_preview_3x3_bomb_205:[],
 chaotic_get_preview_3x3_borrowed_105_priority:[],
 chaotic_get_preview_3x3_safe_state:[],
 chaotic_get_preview_3x3_safe_inspections:[],
 chaotic_get_preview_3x3_resume_status:[],
 chaotic_preview_duardin_105_knockouts:[],
 chaotic_preview_duardin_105_options:['p_expected_turn'],
 chaotic_preview_duardin_105_choose:['p_expected_turn','p_choice'],
 chaotic_preview_duardin_105_reflection:['p_expected_turn','p_choice'],
 chaotic_pass_preview_3x3_defense:['p_expected_turn'],
 chaotic_apply_preview_3x3_training_base_105:['p_expected_turn']
};
const signed=actor=>`set request.jwt.claim.sub=${sql(actor)}; set role authenticated;`;
async function readBody(req){
 let body='';for await(const chunk of req)body+=chunk;
 return JSON.parse(body);
}
function arenaPage(base,actor,room,legacy=false){
 return `<!doctype html><meta charset="utf-8"><style>[hidden]{display:none!important}</style>
 <main id="tela-menu"></main><section id="tela-entrada-drome"></section>
 <script src="/cartas.js"></script><script>
 window.fixturePageKey=${JSON.stringify(randomUUID())};
 if(!${gameBootstrap}){
  window.CHAOTIC_DUARDIN_1X1_STAGING=true;
  window.CHAOTIC_DUARDIN_1X1_EXPLICIT_DEFENSE_STAGING=${explicit1x1};
  window.CHAOTIC_DUARDIN_105_STAGING=true;
 }
 window.ChaoticAuthUser={id:${JSON.stringify(actor)}};
 const call=async(kind,body)=>{
  const result=await (await fetch(${JSON.stringify(base)}+'/'+kind,{method:'POST',body:JSON.stringify(body)})).json();
  if(${legacy}&&kind==='rpc'){
   window.fixtureRpcTrace??=[];
   window.fixtureRpcTrace.push([body.method,result.data?.phase??null,result.data?.your_action_required??null,result.error?.message??null]);
  }
  return result;
 };
 function from(table){
  let columns;
  return {select(keys){columns=keys;return this;},eq(){return this;},order(){return this;},limit(){return this;},
   maybeSingle(){return call('rows',{table,columns,single:true});},
   then(ok,fail){return call('rows',{table,columns,single:false}).then(ok,fail);}};
 }
 window.ChaoticAuth={getClient:()=>({from,rpc:(method,args={})=>call('rpc',{method,args}),
  channel:()=>({on(){return this;},subscribe(){return this;}}),removeChannel(){}})};
 localStorage.setItem(${JSON.stringify('chaotic-go:last-room:'+actor)},
  JSON.stringify({id:${JSON.stringify(room)},expires_at:new Date(Date.now()+3600000).toISOString()}));
 </script><script type="module">
 if(${gameBootstrap&&!legacy}){
  const {activateDuardinClient}=await import('/cards-development/duardin-client.mjs?v=release-134');
  if(!await activateDuardinClient(window.ChaoticAuth.getClient()))throw Error('Duardin did not activate in DROME');
 }
 await import('${legacy?'/legacy-drome.js':'/chaotic-lobby.js?v=release-134'}');
 window.abrirSalaPrivadaDrome();
 </script>`;
}
let albumFailure;
let discardedAlbumReads=0;
let stalePreviewAlbum;
let stalePreviewRead=false;
let savedPreviewReceipt;
const discardChecks=[];
const server=createServer(async(req,res)=>{
 const {pathname:path,searchParams}=new URL(req.url,'http://127.0.0.1');
 const actor=claimAccount&&searchParams.get('account')==='second'?secondAccount:owner;
 let scannerEvent;
 try {
  if(scanResumeExpiry&&path==='/scanner-test-release-radar'&&req.method==='POST'){
   assert.ok(releaseRadarRead,'Expected a held radar response');
   releaseRadarRead();
   releaseRadarRead=undefined;
   return res.writeHead(204).end();
  }
  if(path==='/'||(sessionRecovery&&['/scanner-completo.html','/login-completo.html'].includes(path))){
   res.setHeader('Content-Type','text/html; charset=utf-8');
   res.setHeader('Content-Security-Policy',"default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:");
   return res.end(path==='/login-completo.html'?login:html.replace('</body>',testScript(actor)+'</body>'));
  }
  if(sessionRecovery&&['/auth-client.js','/login-auth.js'].includes(path)){
   res.setHeader('Content-Type','text/javascript; charset=utf-8');
   return res.end(read(path.slice(1)));
  }
  if(path==='/style.css'){res.setHeader('Content-Type','text/css');return res.end(read('style.css'));}
  if(path==='/legacy-drome.js'&&legacyLobby){
   res.setHeader('Content-Type','text/javascript; charset=utf-8');return res.end(legacyLobby);
  }
  if(path==='/cartas/criaturas/azul/duardin.png'){
   res.setHeader('Content-Type','image/png');
   return res.end(readFileSync(new URL('..'+path,import.meta.url)));
  }
  if(((journey||gameBootstrap)&&(path==='/chaotic-lobby.js'||/^\/cards-development\/[a-z0-9-]+\.mjs$/.test(path)))||
   (gameBootstrap&&['/full-game-bootstrap.js','/batalha.js','/training-history.js','/official-rewards.js'].includes(path))){
   res.setHeader('Content-Type','text/javascript; charset=utf-8');
   return res.end(read(path.slice(1)));
  }
  const deckPath=/^\/deck\/((?:1x1|3x3|6x6)_(?:slot_)?1)$/.exec(path);
  if(deckPath){
   const node=sql('decks/'+deckPath[1]);
   if(req.method==='POST'&&withDecks){
    const deck=await readBody(req);
    pg(`${signed(owner)} insert into public.chaotic_game_nodes(user_id,node_path,data)
     values(${sql(owner)},${node},${sql(JSON.stringify(deck))})
     on conflict(user_id,node_path) do update set data=excluded.data;`);
    return res.writeHead(204).end();
   }
   res.setHeader('Content-Type','application/json');
   return res.end(withDecks?pg(`${signed(owner)} select data from public.chaotic_game_nodes
    where user_id=${sql(owner)} and node_path=${node};`)||'null':'null');
  }
  const arena=/^\/arena\/(protect|reflect|team|team-reflect|team-draw)\/(host|guest)(?:\/(rows|rpc))?$/.exec(path);
  if(journey&&arena){
   const [,scenario,side,kind]=arena;
   const {id,host=rooms.protect.host}=rooms[scenario],actor=side==='host'?host:owner;
   if(!kind){
    res.setHeader('Content-Type','text/html; charset=utf-8');
    res.setHeader('Cache-Control','no-store');
    return res.end(arenaPage(path,actor,id,mixed&&searchParams.has('legacy')));
   }
   assert.equal(req.method,'POST');
   const body=await readBody(req);
   let data;
   if(kind==='rows'){
    const table=body.table;
    const filter=(table==='chaotic_lobbies'?'id':'lobby_id')+'='+sql(id)
     +(table==='chaotic_preview_3x3_private_equipment_checks'?' and defender_id='+sql(actor):'');
    const rows=arenaTables.has(table)?JSON.parse(pg(
     `${table==='chaotic_preview_duardin_1x1_reactions'?signed(actor):''}
      select coalesce(jsonb_agg(t),'[]') from public.${table} t where ${filter};`
    )):[];
    const projected=body.columns&&body.columns!=='*'?rows.map(row=>
     Object.fromEntries(body.columns.split(',').map(key=>[key,row[key]]))):rows;
    data=body.single?projected[0]??null:projected;
   }else if(body.method==='chaotic_get_duardin_client_capabilities'){
    assert.ok(gameBootstrap);
    data=JSON.parse(pg(`${signed(actor)} select public.chaotic_get_duardin_client_capabilities();`));
   }else{
    assert.equal(body.args.p_lobby_id,id);
    if(body.method==='chaotic_ping_preview_3x3_player'){
     data={self_ready:true,peer_ready:true,peer_active:true};
    }else if(body.method==='chaotic_get_preview_3x3_borrowed_attacks'){
     data={borrowed_attacks:[]};
    }else{
     assert.ok(Object.hasOwn(arenaMethods,body.method),body.method);
     const args=[sql(id),...arenaMethods[body.method].map(key=>sql(body.args[key]??null))].join(',');
     const rpc=`public.${body.method}(${args})`;
     const query=body.method==='chaotic_preview_duardin_105_knockouts'
      ?`select coalesce(jsonb_agg(k),'[]') from ${rpc} k;`:`select coalesce(to_jsonb(${rpc}),'null');`;
     data=JSON.parse(pg(`${signed(actor)} ${query}`));
     if(body.method.startsWith('chaotic_apply_preview')||body.method.startsWith('chaotic_respond_preview')
       ||body.method==='chaotic_begin_preview_duardin_1x1'||body.method==='chaotic_preview_duardin_105_choose'||body.args.p_choice){
      arenaCalls.push({scenario,side,method:body.method,choice:body.args.p_choice??null});
     }
    }
   }
   res.setHeader('Content-Type','application/json');
   return res.end(JSON.stringify({data,error:null}));
  }
  if(['/script.js','/supabase-game-bridge.js','/cartas.js'].includes(path)){
   res.setHeader('Content-Type','text/javascript; charset=utf-8');return res.end(path==='/script.js'?dom:path==='/supabase-game-bridge.js'?adapter:read('cartas.js'));
  }
  if(path==='/fixture-real-game-bridge.js'&&claimAlbum){
   res.setHeader('Content-Type','text/javascript; charset=utf-8');
   return res.end(read('supabase-game-bridge.js'));
  }
  if(path==='/album'){
   res.setHeader('Content-Type','application/json');
   if(stalePreviewAlbum&&!stalePreviewRead){
    stalePreviewRead=true;
    return res.end(JSON.stringify(stalePreviewAlbum));
   }
   if(claimDiscardedStale&&searchParams.get('phase')==='claim-pending'&&searchParams.get('claimAcknowledged')==='true'){
    assert.deepEqual(captureProgress().album,baseline);
    discardedAlbumReads++;
    return res.end(JSON.stringify(albumFailure.album));
   }
   if(claimAlbum&&searchParams.get('phase')==='won'&&claimReceipts.length===1&&!albumFailure){
    albumFailure=captureProgress();
    if(claimStale||claimDiscarded)return res.end(JSON.stringify(baseline));
    res.writeHead(503);
    return res.end(JSON.stringify({message:'Álbum indisponível'}));
   }
   return res.end(pg(`${signed(actor)} select data from public.chaotic_game_nodes where user_id='${actor}' and node_path='album';`));
  }
  if(path==='/rpc'&&req.method==='POST'){
   const {method,args,phase}=await readBody(req); if(!Object.hasOwn(allowed,method))throw Error('Unknown RPC');
   rpcCalls.push(method);
   const scannerRead=method==='chaotic_scan_duardin_frame';
   const scannerBegin=method==='chaotic_begin_duardin_map_encounter'||method==='chaotic_begin_duardin_scanner';
   if(scannerRead||scannerBegin){
    scannerEvent=recordScannerEvent({method,phase,frame:args.p_frame,receivedAt:new Date().toISOString()});
   }
   const resumedAccountScan=claimAccount&&phase==='active'&&scannerRead;
   if(resumedAccountScan&&interruptedScan===undefined){
    assert.equal(args.p_encounter_id,encounter);
    assert.ok(Number.isInteger(args.p_frame));
    const target=pg(`select ordinality-1 from chaotic_internal.duardin_scanner_encounters e
     cross join lateral jsonb_array_elements(e.targets) with ordinality t(position,ordinality)
     where e.encounter_id=${sql(encounter)} and t.position=e.frames->${sql(args.p_frame)}`);
    assert.match(target,/^[0-3]$/);
    interruptedScan=Number(target);
    Object.assign(scannerEvent,{error:'Scanner temporariamente indisponível',respondedAt:new Date().toISOString()});
    res.writeHead(503,{'Content-Type':'application/json'});
    return res.end(JSON.stringify({data:null,error:{code:'PGRST003',message:'Scanner temporariamente indisponível'}}));
   }
   const claim=(claimRecovery||previewSession)&&method==='chaotic_claim_duardin_capture';
   if(previewSession&&method==='chaotic_preview_duardin_capture'){
    previewAttempts.push({actor,phase,id:args.p_capture_id});
    if(previewAttempts.length===1){
     interruptedClaim=captureProgress();
     const error={code:'PGRST301',message:'JWT expired'};
     captureErrors.push(error);
     res.writeHead(401,{'Content-Type':'application/json'});
     return res.end(JSON.stringify({data:null,error}));
    }
   }
   const expiredPreview=previewExpiry&&method==='chaotic_preview_duardin_capture';
   const discardedPreview=previewDiscarded&&method==='chaotic_preview_duardin_capture';
   if(previewSaved&&method==='chaotic_preview_duardin_capture'&&!savedPreviewReceipt){
    savedPreviewReceipt=JSON.parse(pg(`${signed(owner)} select public.chaotic_claim_duardin_capture(${sql(encounter)});`));
    assert.ok(savedPreviewReceipt.claimed_at);
   }
   if(expiredPreview){
    interruptedClaim=captureProgress();
    pg(`update chaotic_internal.duardin_capture_receipts
      set expires_at=statement_timestamp()-interval '1 second' where capture_id='${encounter}';`);
   }
   if(discardedPreview){
    const receipt=JSON.parse(pg(`${signed(owner)} select public.chaotic_claim_duardin_capture(${sql(encounter)});`));
    stalePreviewAlbum=captureProgress().album;
    assert.deepEqual(stalePreviewAlbum,[...baseline,receipt.card]);
    const remaining=pg(`${signed(owner)} select public.chaotic_discard_duardin(${sql(receipt.card.id)});`);
    assert.deepEqual(JSON.parse(remaining),baseline);
   }
   if(claim){
    claimAttempts.push({actor,phase,id:args.p_capture_id});
    if(claimDiscarded&&claimAttempts.length===2){
     const instance=claimReceipts[0].card.id;
     const remaining=pg(`${signed(owner)} select public.chaotic_discard_duardin(${sql(instance)});`);
     assert.deepEqual(JSON.parse(remaining),baseline);
     if(discardRestore){
      const discarded=captureReceiptRow();
      assert.ok(discarded.discarded_at);
      restoreFixtureDatabase();
      assert.deepEqual(captureReceiptRow(),discarded,'The backup changed the discard receipt');
      pg(read('cards-development/duardin-capture-pause.sql'));
      const saved=pg(`${signed(owner)} update public.chaotic_game_nodes
       set data=${sql(JSON.stringify(albumFailure.album))}::jsonb
       where user_id=${sql(owner)} and node_path='album' returning data;`);
      assert.deepEqual(JSON.parse(saved),baseline,'The restored album accepted a stale copy of the discarded card');
     }
    }
    if(claimIntent&&claimAttempts.length===1){
     interruptedClaim=captureProgress();
     if(claimExpiry)pg(`update chaotic_internal.duardin_capture_receipts
      set expires_at=statement_timestamp()-interval '1 second' where capture_id='${encounter}';`);
     if(!claimSessionClick&&!claimExpiryClick)return await interruptClaimResponse(res);
    }
    if(claimSession&&phase===(claimSessionClick?'claim-clicked':'claim-pending')){
     const error={code:'PGRST301',message:'JWT expired'};
     captureErrors.push(error);
     res.writeHead(401,{'Content-Type':'application/json'});
     return res.end(JSON.stringify({data:null,error}));
    }
   }
   const query=`${signed(actor)} select public.${method}(${allowed[method].map(key=>sql(args[key])).join(',')});`;
   let result;
   if(scannerRead){
    const output=pg('select clock_timestamp();\n'+query);
    const line=output.indexOf('\n');
    scannerEvent.databaseAt=output.slice(0,line);
    result=output.slice(line+1);
   }else{
    result=expiredPreview||(claim&&claimExpiry)?pg(query,'-v','VERBOSITY=verbose'):pg(query);
   }
   const data=JSON.parse(result);
   if(scanResumeExpiry&&phase==='active'&&method==='chaotic_list_duardin_map_encounters'&&++activeRadarReads===2){
    assert.deepEqual(data.map(({encounter_id,status})=>[encounter_id,status]),[[encounter,'active']]);
    releaseRadarRead=()=>res.writeHead(200,{'Content-Type':'application/json'}).end(JSON.stringify({data,error:null}));
    return;
   }
   if(scannerBegin){
    Object.assign(scannerEvent,{startedAt:data.started_at,serverSampleAt:data.server_time,status:data.status});
    if((claimAccount||scanResumeExpiry)&&phase==='active'&&!delayedScannerReopen){
     delayedScannerReopen=true;
     const wait=scanResumeExpiry?Math.max(0,Date.parse(data.started_at)+data.duration_ms-Date.now())+150:1200;
     await delay(wait);
    }
   }
   if(scannerRead)Object.assign(scannerEvent,{status:data.status,hits:data.hits});
   if(resumedAccountScan&&resumedScanHits===undefined)resumedScanHits=data.hits;
   if(discardedPreview)assert.equal(data.discarded,true);
   if(scanFinalReplay&&method==='chaotic_scan_duardin_frame'&&data.status==='won'){
    winningScans.push({args,data});
    if(winningScans.length===1){
     if(scanFinalRestore){
      unclaimedScanReceipt=captureReceiptRow();
      assert.equal(unclaimedScanReceipt.claimed_at,null);
      assert.deepEqual(captureProgress().album,baseline);
      restoreFixtureDatabase();
      assert.deepEqual(captureReceiptRow(),unclaimedScanReceipt,'The backup changed the unclaimed scanner receipt');
      pg(read('cards-development/duardin-capture-pause.sql'));
     }
     // Close a response that has begun, so Chromium cannot transparently replay the HTTP request.
     scannerEvent.respondedAt=new Date().toISOString();
     res.writeHead(200,{'Content-Type':'application/json'});
     res.write('{"data":');
     const wait=Number(pg(`select greatest(0,ceil(extract(epoch from started_at+interval '10 seconds'-clock_timestamp())*1000))
      from chaotic_internal.duardin_scanner_encounters where encounter_id='${encounter}';`));
     await delay(wait+300);
     return res.destroy();
    }
    assert.equal(pg(`select started_at+interval '10 seconds'<=clock_timestamp()
     from chaotic_internal.duardin_scanner_encounters where encounter_id='${encounter}';`),'t');
   }
   if((claimRecovery||previewSession)&&method==='chaotic_preview_duardin_capture'){
    previewCards.push(data.card);
    if(claimAlbum&&claimReceipts.length>0)discardChecks.push({phase,discarded:data.discarded===true});
   }
   if(claim){
    claimReceipts.push(data);
    if(claimRestore&&claimReceipts.length===1){
     const committed=captureProgress();
     assert.deepEqual(committed,{capture_id:encounter,claimed_at:data.claimed_at,album:[...baseline,data.card]});
     restoreFixtureDatabase();
     assert.deepEqual(captureProgress(),committed,'The backup changed the committed claim');
     pg(read('cards-development/duardin-capture-pause.sql'));
    }
    // Both the original claim and its first replay reach PostgreSQL before the response is cut.
    if(claimReload&&claimReceipts.length<=2)return await interruptClaimResponse(res);
   }
   if(scannerEvent)scannerEvent.respondedAt=new Date().toISOString();
   res.setHeader('Content-Type','application/json');return res.end(JSON.stringify({data,error:null}));
  }
  res.writeHead(204).end();
 }catch(e){
  const firstLine=e.stderr?.split('\n')[0];
  const sqlError=firstLine?.match(/^ERROR:\s+([A-Z0-9]{5}): (.+)$/);
  const error=sqlError?{code:sqlError[1],message:sqlError[2]}:{message:firstLine||e.message};
  if(scannerEvent){
   if(scannerEvent.method==='chaotic_scan_duardin_frame'&&e.stdout){
    scannerEvent.databaseAt=e.stdout.trim().split('\n')[0];
   }
   Object.assign(scannerEvent,{error:error.message,respondedAt:new Date().toISOString()});
  }
  if((claimExpiry||previewExpiry)&&sqlError)captureErrors.push(error);
  res.writeHead(500,{'Content-Type':'application/json'});
  res.end(JSON.stringify({data:null,error}));
 }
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
const origin='http://127.0.0.1:'+server.address().port;
async function newTab(){
 const {targetId}=await send('Target.createTarget',{url:'about:blank'});
 const {sessionId}=await send('Target.attachToTarget',{targetId,flatten:true});
 return sessionId;
}
async function evaluate(sessionId,expression){
 const result=await send('Runtime.evaluate',{expression,returnByValue:true},sessionId);
 if(result.exceptionDetails)throw Error(result.exceptionDetails.exception?.description||result.exceptionDetails.text);
 return result.result.value;
}
const visible=id=>`Boolean(document.getElementById('${id}') && !document.getElementById('${id}').closest('[hidden]'))`;
async function waitFor(sessionId,expression){
 for(let i=0;i<140;i++){
  if(await evaluate(sessionId,expression))return;
  await delay(75);
 }
 const status=await evaluate(sessionId,`['lobby-notice','lobby-duardin-1x1-status','lobby-hp-summary',
  'lobby-3x3-defense-history','lobby-3x3-training-damage-history','lobby-3x3-training-outcome'].map(id=>document.getElementById(id)?.textContent)`);
 throw Error('Timed out waiting for '+expression+': '+JSON.stringify(status));
}
async function openArena(sessionId,scenario,side,legacy=false){
 const before=await evaluate(sessionId,'window.fixturePageKey??null');
 await send('Page.navigate',{url:origin+'/arena/'+scenario+'/'+side+(legacy?'?legacy=1':'')},sessionId);
 await waitFor(sessionId,'window.fixturePageKey && window.fixturePageKey!=='+JSON.stringify(before));
}
async function playArena(host,guest,scenario,button){
 await Promise.all([openArena(host,scenario,'host'),openArena(guest,scenario,'guest')]);
 await waitFor(host,visible('lobby-hp-apply'));
 assert.equal(await evaluate(guest,visible(button)),false);
 await evaluate(host,"document.getElementById('lobby-hp-apply').click()");
 await waitFor(host,"document.getElementById('lobby-duardin-1x1-status')?.textContent.includes('Aguardando a escolha')");
 assert.equal(await evaluate(host,visible(button)),false);
 await openArena(guest,scenario,'guest');
 await waitFor(guest,visible(button));
 const roomSql=sql(rooms[scenario].id);
 assert.equal(pg(`select sum(hp_remaining) from public.chaotic_preview_hp_wallets where lobby_id=${roomSql};`),'15');
 await evaluate(guest,`document.getElementById('${button}').click()`);
 if(scenario==='reflect'){
  await waitFor(guest,hasText('lobby-duardin-1x1-status','Aguardando a resposta ao reflexo'));
  if(mixed)await verifyLegacyProjection(host,scenario,true);
  await openArena(host,scenario,'host');
  await waitFor(host,visible('lobby-duardin-1x1-pass'));
  assert.equal(await evaluate(host,visible('lobby-duardin-1x1-reflect')),false);
  await click(host,'lobby-duardin-1x1-pass');
  await openArena(guest,scenario,'guest');
 }
 const result=scenario==='protect'
  ?"document.getElementById('lobby-hp-events')?.textContent.includes('5 → 5')"
  :"document.getElementById('lobby-duardin-1x1-status')?.textContent.includes('Empate no treino')";
 await waitFor(guest,result);
 await Promise.all([openArena(host,scenario,'host'),openArena(guest,scenario,'guest')]);
 await Promise.all([waitFor(host,result),waitFor(guest,result)]);
 assert.equal(await evaluate(guest,visible(button)),false);
 const count=pg(`select
  (select count(*) from public.chaotic_preview_hp_events where lobby_id=${roomSql}),
  (select sum(hp_remaining) from public.chaotic_preview_hp_wallets where lobby_id=${roomSql}),
  (select remaining_tokens from public.chaotic_preview_mugic_token_wallets where lobby_id=${roomSql} and actor_id=${sql(owner)});`);
 assert.equal(count,scenario==='protect'?'1|15|1':'1|0|0');
}
const choiceButton=label=>`[...document.querySelectorAll('[role="dialog"] button')].find(b=>b.textContent.startsWith(${JSON.stringify(label)}))`;
const hasText=(id,value)=>`document.getElementById(${JSON.stringify(id)})?.textContent.includes(${JSON.stringify(value)})`;
const click=(tab,id)=>evaluate(tab,`document.getElementById(${JSON.stringify(id)}).click()`);
async function verifyLegacyProjection(host,scenario,reflected){
 const room=sql(rooms[scenario].id);
 const snapshot=()=>pg(`select turn_no,
  (select sum(hp_remaining) from public.chaotic_preview_hp_wallets where lobby_id=${room}),
  (select sum(remaining_tokens) from public.chaotic_preview_mugic_token_wallets where lobby_id=${room}),
  (select count(*) from public.chaotic_preview_hp_events where lobby_id=${room}),
  (select count(*) from public.chaotic_preview_duardin_1x1_reactions where lobby_id=${room} and awaiting_reflection)
  from public.chaotic_match_turns where lobby_id=${room};`);
 await openArena(host,scenario,'host',true);
 await waitFor(host,hasText('lobby-notice','Sala recuperada'));
 const before=snapshot();
 assert.equal(before,reflected?'3|15|4|0|1':'3|15|2|0|0');
 await evaluate(host,"document.getElementById('lobby-turn-pass').onclick()");
 const passError=reflected?'Aguarde a escolha do Duardin':'Resolva o dano de treino';
 await waitFor(host,hasText('lobby-notice',passError));
 await evaluate(host,"document.getElementById('lobby-hp-apply').onclick()");
 await waitFor(host,hasText('lobby-notice','Atualize o Chaotic GO'));
 assert.equal(snapshot(),before);
 assert.equal(pg(`select count(*) from public.chaotic_preview_duardin_1x1_reactions where lobby_id=${room}`),reflected?'1':'0');
}
function restoreFixtureDatabase(){
 const backup=execFileSync('docker',['exec',container,'pg_dump','-U','postgres','--format=custom',database],{
  maxBuffer:16*1024*1024
 });
 const restored='duardin_restore_'+owner.replaceAll('-','');
 docker('exec',container,'createdb','-U','postgres','-T','template0',restored);
 restoredDatabase=restored;
 execFileSync('docker',['exec','-i',container,'pg_restore','-U','postgres','--exit-on-error','-d',restored],{
  input:backup,stdio:['pipe','ignore','pipe']
 });
 activeDatabase=restored;
}
async function verifyLegacyDefense(host,guest){
 const room=sql(rooms.team.id);
 const snapshot=()=>JSON.parse(pg(`select jsonb_build_object(
  'window',(select jsonb_build_array(status,defender_passed_at,attack_instance_id)
   from public.chaotic_preview_3x3_defense_windows where lobby_id=${room}),
  'payment',(select jsonb_build_array(attack_instance_id,points_before,points_after,resolution_status)
   from public.chaotic_preview_3x3_attack_spends where lobby_id=${room}),
  'hp',(select hp_remaining from public.chaotic_preview_3x3_hp_wallets where lobby_id=${room} and actor_id=${sql(owner)} and position=5),
  'tokens',(select remaining_tokens from public.chaotic_preview_3x3_allies where lobby_id=${room} and actor_id=${sql(owner)} and position=4),
  'damageEvents',(select count(*) from public.chaotic_preview_3x3_training_damage_events where lobby_id=${room})
 );`));
 const before=snapshot();
 assert.deepEqual(before,{
  window:['awaiting_defender',null,'journey-vento'],payment:['journey-vento',3,2,'paid_training_unresolved'],
  hp:15,tokens:2,damageEvents:0
 });
 restoreFixtureDatabase();
 assert.deepEqual(snapshot(),before,'The backup changed the pending 3x3 defense or its paid attack');
 const update=hasText('lobby-notice','Atualize o Chaotic GO para escolher a reação de Duardin');
 const bypassed=hasText('lobby-notice','Defensor passou na janela de treinamento');
 await Promise.all([openArena(host,'team','host'),openArena(guest,'team','guest',true)]);
 await waitFor(guest,hasText('lobby-notice','Sala recuperada'));
 // Exercise the shipped handler even when the fixture's synthetic layout hides its button.
 await evaluate(guest,"document.getElementById('lobby-3x3-defense-pass').onclick()");
 try{await waitFor(guest,`${update} || ${bypassed}`);}
 catch(error){throw Error(error.message+'; legacy RPCs: '+JSON.stringify(await evaluate(guest,'window.fixtureRpcTrace')));}
 assert.deepEqual(snapshot(),before,'The 0.1.133 client passed the eligible defender window without a reaction');
 assert.equal(await evaluate(guest,update),true);
 assert.equal(await evaluate(host,visible('lobby-3x3-training-damage')),false);
 console.log('PASS: the restored 3x3 defense retained its paid attack, HP and tokens. The 0.1.133 client asked the defender to update.');
}
function verifyPausedCombatProtocol(){
 assert.equal(pg('select enabled from chaotic_internal.duardin_capture_control where singleton'),'f');
 assert.deepEqual(JSON.parse(pg(`${signed(owner)} select public.chaotic_get_duardin_client_capabilities();`)),{
  protocol:1,explicit_defense_1x1:true
 });
}
async function playTeam(host,guest,scenario){
 const againstAlly=scenario==='team';
 const guard=scenario==='team-reflect';
 const room=sql(rooms[scenario].id);
 const defend='lobby-3x3-defense-pass';
 const damage='lobby-3x3-training-damage';
 const protect=choiceButton('Proteção');
 const reflect=choiceButton('Contra-ataque');
 const pass=choiceButton('Receber o dano normalmente');
 const dialogText="document.querySelector('[role=dialog]')?.textContent";
 const mutationCount=arenaCalls.length;
 await Promise.all([openArena(host,scenario,'host'),openArena(guest,scenario,'guest')]);
 assert.equal(await evaluate(host,visible(damage)),false);
 await waitFor(guest,visible(defend));
 await click(guest,defend);
 await waitFor(guest,dialogText+".includes('Dano: 5 · Alvo c"+(againstAlly?5:4)+"')");
 assert.equal(await evaluate(guest,'Boolean('+reflect+')'),!againstAlly);
 await openArena(guest,scenario,'guest');
 await waitFor(guest,visible(defend));
 assert.equal(arenaCalls.length,mutationCount);
 await click(guest,defend);
 const firstChoice=againstAlly?protect:reflect;
 await waitFor(guest,'Boolean('+firstChoice+')');
 await evaluate(guest,firstChoice+'.click()');
 await waitFor(guest,hasText('lobby-notice','Reação Duardin reservada'));
 await openArena(host,scenario,'host');
 await waitFor(host,visible(damage));
 assert.equal(pg(`select min(remaining_tokens),max(remaining_tokens) from public.chaotic_preview_3x3_allies
  where lobby_id=${room} and position=4;`),'2|2');
 await click(host,damage);
 if(!againstAlly){
  await waitFor(host,dialogText+".includes('dano refletido')");
  assert.equal(await evaluate(host,dialogText+".includes('Dano: 10 · Alvo c4')"),true);
  assert.equal(await evaluate(host,'Boolean('+reflect+')'),false);
  await openArena(host,scenario,'host');
  await waitFor(host,visible(damage));
  await click(host,damage);
  const response=guard?protect:pass;
  await waitFor(host,'Boolean('+response+')');
  await evaluate(host,response+'.click()');
 }
 const damageHistory=hasText('lobby-3x3-training-damage-history',againstAlly?'15 → 15':'5 → 0');
 await waitFor(host,againstAlly?damageHistory:damageHistory+'||'+hasText('lobby-3x3-training-outcome','RESULTADO SOMENTE'));
 assert.equal(pg(`select hp_before,hp_after,duardin_prevented_damage from public.chaotic_preview_3x3_training_damage_events
  where lobby_id=${room};`),againstAlly?'15|15|5':'5|0|0');
 assert.equal(pg(`select count(*),coalesce(sum(prevented_damage),0),coalesce(sum(hp_after),0)
  from chaotic_internal.duardin_105_reflections where lobby_id=${room};`),
  againstAlly?'0|0|0':guard?'1|10|10':'1|0|0');
 assert.equal(pg(`select string_agg(remaining_tokens::text,',' order by actor_id=${sql(owner)})
  from public.chaotic_preview_3x3_allies where lobby_id=${room} and position=4;`),
  againstAlly?'2,1':guard?'1,0':'2,0');
 assert.equal(pg(`select count(*) from chaotic_internal.duardin_105_intents i
  join chaotic_internal.duardin_capture_receipts c on c.owner_id=i.defender_id
   and i.leader_instance='duardin-'||c.instance_id
  where i.lobby_id=${room} and i.state='settled' and c.capture_id=${sql(encounter)};`),'1');
 await Promise.all([openArena(host,scenario,'host'),openArena(guest,scenario,'guest')]);
 const hostResult=againstAlly?hasText('lobby-3x3-training-damage-history','Duardin protegeu c5'):
  hasText('lobby-3x3-training-outcome',guard?'Sua equipe deixou':'Empate.');
 const guestResult=againstAlly?hostResult:hasText('lobby-3x3-training-outcome',guard?'Equipe adversária deixou':'Empate.');
 await Promise.all([waitFor(host,hostResult),waitFor(guest,guestResult)]);
 if(againstAlly){
  for(const tab of [host,guest]){
   assert.equal(await evaluate(tab,hasText('lobby-3x3-defense-history','Proteção aplicada.')),true);
  }
 }else{
  assert.equal(await evaluate(host,hasText('lobby-3x3-knockout-history','reflexão de Duardin')),!guard);
 }
 assert.deepEqual(arenaCalls.slice(mutationCount).map(x=>[x.side,x.method,x.choice]),[
  ['guest','chaotic_preview_duardin_105_choose',againstAlly?'duardin_proteger':'duardin_refletir'],
  ...(!againstAlly?[['host','chaotic_preview_duardin_105_reflection',guard?'duardin_proteger':'pass']]:[]),
  ['host','chaotic_apply_preview_3x3_training_base_105',null]
 ]);
}
let fixtureDir;
try {
 const sessionId=await newTab();
 await send('Page.navigate',{url:origin},sessionId);
 let state;
 let accountChecked=false;
 let sessionReauthenticated=false;
 const stateExpression=sessionRecovery
  ? "location.pathname==='/login-completo.html' && typeof document.getElementById('btn-entrar')?.onclick==='function' ? 'LOGIN-REQUIRED' : document.getElementById('test-result')?.textContent"
  : "document.getElementById('test-result')?.textContent";
 for(let i=0;i<(claimReload||sessionRecovery?240:160);i++){
  state=await evaluate(sessionId,stateExpression);
  if(state==='LOGIN-REQUIRED'&&sessionRecovery){
   if(!sessionReauthenticated){
    assert.equal(await evaluate(sessionId,"sessionStorage.getItem('phase')"),loginPhase);
    assert.deepEqual(claimAttempts,previewSession?[]:[
     {actor:owner,phase:'claim-clicked',id:encounter},
     ...(!claimSessionClick?[{actor:owner,phase:'claim-pending',id:encounter}]:[])
    ]);
    assert.deepEqual(captureErrors,[{code:'PGRST301',message:'JWT expired'}]);
    assert.deepEqual(captureProgress(),interruptedClaim);
    await evaluate(sessionId,`document.getElementById('btn-abrir-login').click();
     document.getElementById('usuario').value=${JSON.stringify(fixtureLogin.email)};
     document.getElementById('senha').value=${JSON.stringify(fixtureLogin.password)};
     document.getElementById('btn-entrar').click();`);
    sessionReauthenticated=true;
   }
   await delay(100);
   continue;
  }
  if(state==='ACCOUNT-CHECKED'&&claimAccount){
   if(!accountChecked){
    assert.deepEqual(claimAttempts,[{actor:owner,phase:'claim-clicked',id:encounter}],
     'Only the owner may have attempted the pending claim during the account switch.');
    assert.throws(()=>pg(`${signed(secondAccount)} select public.chaotic_claim_duardin_capture('${encounter}');`),
     error=>/Captura de Duardin não autorizada/.test(error.stderr));
    assert.deepEqual(captureProgress(),interruptedClaim);
    accountChecked=true;
    await send('Page.navigate',{url:origin},sessionId);
   }
   await delay(100);
   continue;
  }
  if(state&&state!=='pending')break;
  await delay(100);
 }
 const diagnosis=state==='PASS'?undefined:(await send('Runtime.evaluate',{expression:`JSON.stringify({
  phase:sessionStorage.getItem('phase'),message:document.getElementById('mensagem-global')?.innerText,
  targets:document.querySelectorAll('.alvo-circulo').length,ready:document.readyState,watch:typeof window.testGps
 })`,returnByValue:true},sessionId)).result.value;
 if(claimAccount&&(state==='PASS'||interruptedScan!==undefined)){
  assert.ok(resumedScanHits?.includes(interruptedScan),
   `The first successful scan after the interruption missed the aligned target ${interruptedScan}. Hits: ${JSON.stringify(resumedScanHits)}. Scanner timeline: ${JSON.stringify(scannerTimeline)}`);
 }
 assert.equal(state,'PASS',`UI: ${diagnosis}; RPCs: ${rpcCalls.join(', ')}. Scanner timeline: ${JSON.stringify(scannerTimeline)}`);
 if(!legacyActivation)assert.equal(pg(`select count(*) from chaotic_internal.duardin_capture_receipts where owner_id='${owner}' and claimed_at is not null`),claimExpiry||previewExpiry||scanResumeExpiry?'0':'1');
 if(scanResumeExpiry){
  const reopened=scannerTimeline.filter(event=>event.method==='chaotic_begin_duardin_map_encounter'&&event.phase==='active');
  assert.deepEqual(reopened.map(event=>event.status),['active','expired']);
  assert.equal(reopened[0].startedAt,reopened[1].startedAt);
  assert.ok(Date.parse(reopened[1].serverSampleAt)-Date.parse(reopened[1].startedAt)>=10000);
  assert.equal(scannerTimeline.filter(event=>event.method==='chaotic_scan_duardin_frame'&&event.phase==='active').length,0);
  assert.ok(!rpcCalls.includes('chaotic_preview_duardin_capture')&&!rpcCalls.includes('chaotic_claim_duardin_capture'));
  const stored=pg(`select cardinality(hit_targets),won_at is null,
    (select count(*) from chaotic_internal.duardin_capture_receipts where capture_id=e.encounter_id)
   from chaotic_internal.duardin_scanner_encounters e where e.encounter_id=${sql(encounter)}`);
  assert.equal(stored,'1|t|0');
  assert.deepEqual(JSON.parse(pg(`select data from public.chaotic_game_nodes where user_id=${sql(owner)} and node_path='album'`)),baseline);
  console.log('PASS: the expired scanner removed the marker, discarded the late radar entry and issued no capture receipt.');
 }
 if(scanFinalReplay){
  if(scanFinalRestore){
   assert.ok(restoredDatabase,'Scanner replay must use a restored PostgreSQL database');
   assert.equal(activeDatabase,restoredDatabase);
   assert.equal(pg('select enabled from chaotic_internal.duardin_capture_control where singleton'),'f');
   const {album,claimed_at:claimedAt}=captureProgress();
   assert.ok(claimedAt);
   assert.deepEqual(album.slice(0,-1),baseline);
   const card=album.at(-1);
   assert.equal(card.id,`duardin-${unclaimedScanReceipt.instance_id}`);
   assert.deepEqual(card.stats,unclaimedScanReceipt.dna);
   assert.equal(pg(`select count(*) from public.chaotic_game_nodes where user_id=${sql(owner)}
    and node_path in ('decks/1x1_1','decks/1x1_slot_1','decks/3x3_1','decks/3x3_slot_1')
    and data->'criaturas' @> jsonb_build_array(${sql(card.id)})`),'2');
  }
  assert.equal(winningScans.length,2);
  assert.deepEqual(winningScans[0],winningScans[1]);
  assert.equal(pg(`select count(*) from chaotic_internal.duardin_scanner_presses
   where encounter_id='${encounter}' and request_id=${sql(winningScans[0].args.p_request_id)};`),'1');
  assert.equal(rpcCalls.filter(method=>method==='chaotic_preview_duardin_capture').length,2);
  assert.equal(rpcCalls.filter(method=>method==='chaotic_claim_duardin_capture').length,1);
  console.log(scanFinalRestore
   ?'PASS: after restoring the scanner win with admission paused, replay kept the same receipt and original DNA in the album and both decks.'
   :'PASS: the scanner replayed the same fourth hit after a lost reply and the deadline, then saved one DNA card.');
 }
 if(previewDiscarded){
  assert.equal(stalePreviewRead,true);
  assert.equal(rpcCalls.filter(method=>method==='chaotic_preview_duardin_capture').length,1);
  assert.ok(!rpcCalls.includes('chaotic_claim_duardin_capture'));
  assert.deepEqual(captureProgress().album,baseline);
  assert.equal(pg(`select count(*) from chaotic_internal.duardin_capture_receipts where capture_id='${encounter}' and discarded_at is not null`),'1');
  assert.equal(pg(`select count(*) from public.chaotic_game_nodes where user_id='${owner}' and node_path like 'decks/%'`),'0');
  console.log('PASS: a discarded DNA preview closed the scanner without reopening the card or issuing another claim.');
 }
 if(previewSaved){
  assert.equal(rpcCalls.filter(method=>method==='chaotic_preview_duardin_capture').length,2);
  assert.ok(!rpcCalls.includes('chaotic_claim_duardin_capture'));
  assert.deepEqual(captureProgress(),{capture_id:encounter,claimed_at:savedPreviewReceipt.claimed_at,
   album:[...baseline,savedPreviewReceipt.card]});
  assert.equal(pg(`select count(*) from public.chaotic_game_nodes where user_id='${owner}' and node_path like 'decks/%'`),'0');
  console.log('PASS: a DNA preview for an already saved capture synchronized one album card without reopening Guardar or repeating the claim.');
 }
 if(previewSession){
  assert.equal(sessionReauthenticated,true);
  assert.deepEqual(interruptedClaim,{capture_id:encounter,claimed_at:null,album:baseline});
  assert.deepEqual(previewAttempts,['active','preview-authenticated','preview-authenticated']
   .map(phase=>({actor:owner,phase,id:encounter})));
  assert.deepEqual(claimAttempts,[{actor:owner,phase:'preview-authenticated',id:encounter}]);
  assert.equal(claimReceipts.length,1);
  const receipt=claimReceipts[0];
  assert.deepEqual(previewCards,[receipt.card,receipt.card]);
  assert.deepEqual(captureProgress(),{capture_id:encounter,claimed_at:receipt.claimed_at,album:[...baseline,receipt.card]});
  console.log('PASS: the preview HTTP 401 directed the player to sign in and recover the same DNA for one explicit claim.');
 }
 if(claimRecovery){
  if(claimRestore){
   assert.ok(restoredDatabase,'Claim replay must use a restored PostgreSQL database');
   assert.equal(activeDatabase,restoredDatabase);
   assert.equal(pg('select enabled from chaotic_internal.duardin_capture_control where singleton'),'f');
  }
  assert.deepEqual(claimAttempts,[
   {actor:owner,phase:claimIntent?'claim-clicked':'won',id:encounter},
   ...(!claimSessionClick&&!claimExpiryClick?[{actor:owner,phase:'claim-pending',id:encounter}]:[]),
   ...(claimReload?[{actor:owner,phase:'claim-retry',id:encounter}]:[]),
   ...(claimSession?[{actor:owner,phase:'claim-authenticated',id:encounter}]:[])
  ],'Expected one replay after each interruption and no replay after the result was final.');
 }
 if(claimExpiry||previewExpiry){
  assert.deepEqual(captureErrors,[{code:'PDU01',message:'Autorização de captura expirada'}]);
  assert.deepEqual(interruptedClaim,{capture_id:encounter,claimed_at:null,album:baseline});
  assert.deepEqual(captureProgress(),interruptedClaim);
  assert.equal(pg(`select count(*) from public.chaotic_game_nodes where user_id='${owner}' and node_path like 'decks/%'`),'0');
  if(previewExpiry){
   assert.equal(rpcCalls.filter(method=>method==='chaotic_preview_duardin_capture').length,1);
   assert.ok(!rpcCalls.includes('chaotic_claim_duardin_capture'));
   console.log('PASS: the expired DNA preview returned to the radar without offering a retry or attempting a claim.');
  }else if(claimExpiryClick){
   console.log('PASS: an expired Guardar returned to the radar, removed the marker and did not claim again on reload. Album and decks were unchanged.');
  }else{
   console.log('PASS: the expired authorization was shown once, dropped from the map, and was not replayed on reload. Album and decks were unchanged.');
  }
 }else if(claimRecovery){
  if(claimSession)assert.equal(sessionReauthenticated,true);
  if(claimAccount){
   assert.equal(accountChecked,true);
   const reopenings=scannerTimeline.filter(event=>event.method==='chaotic_begin_duardin_map_encounter'&&event.phase==='active');
   assert.equal(reopenings.length,2);
   const [delayed,resumed]=reopenings;
   const interrupted=scannerTimeline.find(event=>event.error==='Scanner temporariamente indisponível');
   const received=scannerTimeline.find(event=>event.phase==='active'&&event.databaseAt&&event.hits?.includes(interruptedScan));
   assert.equal(resumed.startedAt,delayed.startedAt);
   assert.ok(Date.parse(delayed.respondedAt)-Date.parse(delayed.serverSampleAt)>=1100);
   assert.ok(Date.parse(resumed.serverSampleAt)>=Date.parse(delayed.respondedAt));
   assert.equal(interrupted.databaseAt,undefined);
   assert.ok(Date.parse(received.databaseAt)>=Date.parse(resumed.serverSampleAt));
   assert.deepEqual(JSON.parse(pg(`select data from public.chaotic_game_nodes
    where user_id='${secondAccount}' and node_path='album'`)),secondAlbum);
  }
  const [committed,...repeated]=claimReceipts;
  if(claimIntent){
   assert.deepEqual(interruptedClaim,{capture_id:encounter,claimed_at:null,album:baseline});
   assert.equal(claimReceipts.length,1);
  }else{
    assert.equal(claimReceipts.length,claimAlbum?2:3);
    if(claimAlbum)assert.deepEqual(albumFailure,{
     capture_id:encounter,claimed_at:committed.claimed_at,album:[...baseline,committed.card]
    });
   for(const receipt of repeated)assert.deepEqual(receipt,committed);
  }
  assert.equal(committed.capture_id,encounter);
  assert.ok(committed.claimed_at);
  assert.ok(previewCards.length>0);
  for(const card of previewCards)assert.deepEqual(committed.card,card);
  const album=JSON.parse(pg(`select data from public.chaotic_game_nodes where user_id='${owner}' and node_path='album'`));
  assert.deepEqual(album,claimDiscarded?baseline:[...baseline,committed.card]);
  if(claimDiscarded){
   if(discardRestore){
    assert.ok(restoredDatabase,'Discard replay must use a restored PostgreSQL database');
    assert.equal(activeDatabase,restoredDatabase);
    assert.equal(pg('select enabled from chaotic_internal.duardin_capture_control where singleton'),'f');
   }
   if(claimDiscardedStale)assert.ok(discardedAlbumReads>=2);
   assert.deepEqual(discardChecks,[{phase:'won',discarded:false},{phase:'claim-pending',discarded:true}]);
   assert.equal(pg(`select count(*) from chaotic_internal.duardin_capture_receipts where capture_id='${encounter}' and discarded_at is not null`),'1');
   assert.equal(pg(`select count(*) from public.chaotic_game_nodes where user_id='${owner}' and node_path like 'decks/%'`),'0');
  }else{
   if(claimStale)assert.deepEqual(discardChecks,[{phase:'won',discarded:false},{phase:'claim-pending',discarded:false}]);
   else if(claimAlbum)assert.deepEqual(discardChecks,[{phase:'claim-pending',discarded:false}]);
   for(const mode of ['1x1','3x3']){
    const deck=JSON.parse(pg(`select data from public.chaotic_game_nodes
     where user_id='${owner}' and node_path in ('decks/${mode}_1','decks/${mode}_slot_1')`));
    assert.equal(deck.criaturas.filter(id=>id===committed.card.id).length,1);
   }
  }
  if(claimSessionClick)console.log('PASS: HTTP 401 on Guardar gave a Portuguese recovery message. Signing in again in the same tab recovered one claim with the original DNA and both deck references.');
  else if(claimSession)console.log('PASS: the expired session received HTTP 401 and the scanner redirected to login. Reauthentication in the same tab recovered one claim with the original DNA and both deck references.');
  else if(claimAccount)console.log('PASS: the scanner refreshed a delayed reopening on the same deadline and recovered the interrupted target. The second account sent no claim and switching back recovered the owner DNA and both deck references.');
  else if(discardRestore)console.log('PASS: the restored database with capture paused preserved the discard through a stale album save, claim replay and stale notifications.');
  else if(claimDiscardedStale)console.log('PASS: the discard remained visible through stale album reads and notifications, with no claim after the next reload.');
  else if(claimDiscarded)console.log('PASS: a discard in a separate session ended recovery. The same receipt was replayed and the next reload sent no claim.');
  else if(claimStale)console.log('PASS: Guardar kept the claim pending after HTTP 200 returned a stale album. Reload recovered one card and the next reload sent no claim.');
  else if(claimAlbum)console.log('PASS: Guardar was committed before the album read failed. Reload recovered the same receipt and one album card, and the next reload sent no claim.');
  else if(claimIntent)console.log('PASS: preview and reload left the capture unclaimed. Guardar interrupted before SQL resumed after reload with one claim, the same DNA and both deck references.');
  else if(claimRestore)console.log('PASS: with capture paused, the restored database returned the original receipt and one album card, and both decks referenced that card.');
  else console.log('PASS: two lost claim responses recovered the same receipt and DNA. Reload after confirmation sent no claim and preserved both deck references.');
 }
 if(gameBootstrap){
  assert.ok(rpcCalls.includes('chaotic_get_duardin_client_capabilities'));
  if(legacyActivation)assert.deepEqual(rpcCalls,['chaotic_get_duardin_client_capabilities']);
 }
 if(journey){
  fixtureDir=docker('exec',container,'mktemp','-d');
  for(const name of ['duardin-journey.fixture.sql','duardin-journey-3x3.fixture.sql','duardin-1x1-viper.test.sql']){
   docker('cp',new URL(name,import.meta.url).pathname,container+':'+fixtureDir+'/'+name);
  }
  const prepareMatch=scenario=>{
   const {id,host=rooms.protect.host}=rooms[scenario];
   pg('',...fixtureVars,'-v','scenario='+scenario,'-v','match_room='+id,'-v','match_host='+host,
    '-f',fixtureDir+'/duardin-journey.fixture.sql');
  };
  const closeMatch=scenario=>{
   const {id,host=rooms.protect.host}=rooms[scenario];
   pg(`${signed(host)}
    select public.chaotic_stop_match(lobby_id) from public.chaotic_match_turns
     where lobby_id='${id}' and status='active';
    select public.chaotic_close_lobby('${id}');`);
  };
  prepareMatch('protect');
  const host=await newTab();
  if(mixed){
   pg(readFileSync(new URL('duardin-capture-pause.sql',import.meta.url),'utf8'));
   verifyPausedCombatProtocol();
   await verifyLegacyProjection(host,'protect',false);
  }
  await playArena(host,sessionId,'protect','lobby-duardin-1x1-protect');
  if(pauseDuringJourney&&!mixed){
   const protectedReceipt=`select receipt from public.chaotic_preview_duardin_1x1_reactions where lobby_id='${rooms.protect.id}' and turn_no=3`;
   const saved=pg(protectedReceipt);
   assert.ok(saved,'The first match must already have a settled protection receipt.');
   pg(readFileSync(new URL('duardin-capture-pause.sql',import.meta.url),'utf8'));
   assert.equal(pg('select enabled from chaotic_internal.duardin_capture_control where singleton'),'f');
   assert.equal(pg(protectedReceipt),saved);
   console.log('PASS: the operator paused capture without changing an existing 1x1 receipt.');
  }
  closeMatch('protect');
  prepareMatch('reflect');
  await playArena(host,sessionId,'reflect','lobby-duardin-1x1-reflect');
  closeMatch('reflect');
  assert.deepEqual(arenaCalls.map(x=>[x.scenario,x.side,x.method,x.choice]),[
   ['protect','host',project1x1,null],
   ['protect','guest','chaotic_respond_preview_duardin_1x1','duardin_proteger'],
   ['reflect','host',project1x1,null],
   ['reflect','guest','chaotic_respond_preview_duardin_1x1','duardin_refletir'],
   ['reflect','host','chaotic_respond_preview_duardin_1x1_reflection','pass']
  ]);
  if(mixed)console.log('PASS: 0.1.133 could neither skip the paid hit nor mistake an outstanding 1x1 reaction for settled damage.');
  console.log('PASS: the radar capture entered both native formats from decks saved in Chromium.');
  console.log('PASS: both 1x1 sessions recovered optional protection and the draw from lethal reflected damage without replaying mutations.');
  for(const scenario of ['team','team-reflect','team-draw']){
   prepareMatch(scenario);
   if(mixed&&scenario==='team')await verifyLegacyDefense(host,sessionId);
   await playTeam(host,sessionId,scenario);
   if(mixed&&scenario==='team'){
    const room=sql(rooms.team.id);
    assert.equal(pg(`select
     (select count(*) from public.chaotic_preview_3x3_attack_spends where lobby_id=${room}),
     (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=${room})`),'1|1');
    console.log('PASS: the compatible client settled the restored 3x3 defense once without charging the attack again.');
   }
   closeMatch(scenario);
  }
  if(mixed){
   verifyPausedCombatProtocol();
   console.log('PASS: both formats recovered on the compatible frontend while capture stayed paused and the combat protocol remained available.');
  }
  console.log('PASS: the same captured Duardin protected an ally and reflected a lethal 3x3 hit. Both browsers restored the guarded reflection and the draw without replay.');
 }
 if(discardFromAlbum){
  assert.equal(pg(`select count(*) from chaotic_internal.duardin_capture_receipts where owner_id='${owner}' and discarded_at is not null`),'1');
  console.log('PASS: Guardar and the album discard button kept the original legacy card and recorded an explicit discard.');
 }
 if(!claimRecovery&&!scanResumeExpiry)console.log(legacyActivation?'PASS: the normal scanner bootstrap loaded the legacy album without deployment support.':fromMap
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
  try{
   activeDatabase=database;
   if(journey)pg(`begin;
    delete from public.chaotic_preview_3x3_attack_spends where lobby_id in (:'team_room',:'team_reflect_room',:'team_draw_room');
    delete from public.chaotic_lobbies where id in (:'protect_room',:'reflect_room',:'team_room',:'team_reflect_room',:'team_draw_room');
    delete from auth.users where id in (:'owner',:'protect_host',:'reflect_host');
    commit;`,...fixtureVars);
   else pg(`delete from auth.users where id in ('${owner}',${sql(secondAccount)});`);
  }finally{
   try{
    if(restoredDatabase)docker('exec',container,'dropdb','-U','postgres',restoredDatabase);
   }finally{
    if(fixtureDir)docker('exec',container,'rm','-rf','--',fixtureDir);
    rmSync(profile,{recursive:true,force:true,maxRetries:8,retryDelay:100});
   }
  }
 }
}
