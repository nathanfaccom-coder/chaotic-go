import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';

const source=readFileSync(new URL('../script.js',import.meta.url),'utf8');
const block=(from,to)=>source.slice(source.indexOf(from),source.indexOf(to,source.indexOf(from)+from.length));
const dnaSource=block('function gerarDNA(', 'window.abrirDetalheCarta');
const albumSource=block('const duardinsDescartados', 'onValue(albumRef,');
const buttons=block('document.getElementById("btn-acao-dir").onclick', 'window.cancelarExclusao');
const discardSource=block('window.excluirCartaConfirmada =', 'function voltarAoRadar(');
const scannerSource=block('function mostrarCenaScanner(', 'function criarMarcadorMonstro(');
const encounter='6ba64adb-36d1-447f-badc-32bd2e6ee703';
const monster={id:17,nome:'Duardin',tribo:'Azul',cartaBlank:'duardin.png',disponivelCaptura:false,duardinEncounterId:encounter};
const previous={id:50,nome:'Johnes'};
const card={id:'duardin-fixture',nome:'Duardin',stats:{c:5,p:10,s:15,v:20,e:65}};
const start='2026-12-12T12:00:00Z';
const flush=()=>new Promise(resolve=>setImmediate(resolve));

function fixture({enabled=true,status='active',beginDelay=0}={}){
 const nodes=new Map(),timers=new Map(),calls=[],messages=[],scans=[];
 let clock=0, timerId=0, failures=0, albumFailures=0, unavailableStatus=false, writes=0, id=0, album=[previous];
 function element(){
  const children=[],classes=new Set();
  return {style:{},disabled:false,innerText:'',children,classes,
   set innerHTML(_){children.length=0;},appendChild(child){children.push(child);},
   classList:{toggle:(name,on)=>on?classes.add(name):classes.delete(name),add:name=>classes.add(name),contains:name=>classes.has(name)}};
 }
 const document={getElementById(id){if(!nodes.has(id))nodes.set(id,element());return nodes.get(id);},createElement:element};
 const window={CHAOTIC_DUARDIN_CAPTURE_STAGING:enabled,inventario:album,
  ChaoticAuth:{getClient:()=>({rpc:async (method,args)=>{
   calls.push({method,args:JSON.parse(JSON.stringify(args))});
   if(method==='chaotic_begin_duardin_scanner'){
    clock+=beginDelay;
    return {data:{status,started_at:start,server_time:start,duration_ms:10000,frame_ms:400,
     targets:[{x:25,y:25},{x:65,y:25},{x:30,y:70},{x:68,y:69}],frames:Array.from({length:25},(_,frame)=>({x:frame+10,y:25})),hits:[]}};
   }
   if(method==='chaotic_scan_duardin_frame'){
    if(failures>0){failures--;return {error:{message:'Conexão indisponível'}};}
    return {data:scans.shift()};
   }
   if(method==='chaotic_preview_duardin_capture'){
    if(unavailableStatus)return {error:{message:'Estado do resgate indisponível'}};
    return {data:{card}};
   }
   if(method==='chaotic_claim_duardin_capture'){
    album={legacy:previous,[card.id]:card};
    return {data:{card}};
   }
   if(method==='chaotic_discard_duardin'){
    album={legacy:previous};
    return {data:album};
   }
   throw new Error('Unexpected scanner RPC: '+method);
  }})}};
 const context={window,document,uid:'fixture-player',MONSTROS:[monster,{id:1,statsMax:{coragem:90,poder:55,sabedoria:70,velocidade:40,energia:70}}],
  CENARIOS:{},localParaViagem:'',monstroAtual:null,tipoDeCartaAtual:'',capturaDuardin:null,mapaScanner:null,
  inventario:window.inventario,albumRef:'album',circulosParaAcertar:0,tempoRestante:0,
  timerInterval:null,miraInterval:null,
  mudarMusicaFundo(){},mostrarMensagemScanner:message=>messages.push(message),
  abrirDetalheCarta(...args){context.tipoDeCartaAtual=args[3];},voltarAoRadar(){context.tipoDeCartaAtual='';},
  abrirAlbum(){context.tipoDeCartaAtual='album';},
  salvarAlbumNaNuvem(){writes++;},
  get:async()=>{
   if(albumFailures>0){albumFailures--;throw new Error('Álbum indisponível');}
   return {val:()=>album};
  },
  performance:{now:()=>clock},crypto:{randomUUID:()=>`press-${++id}`},
  setInterval(fn){timers.set(++timerId,fn);return timerId;},clearInterval:id=>timers.delete(id),
  setTimeout:fn=>{fn();return ++timerId;}
 };
 runInNewContext(dnaSource+albumSource+buttons+discardSource+scannerSource,context);
 return {window,document,calls,messages,scans,context,advance(ms){clock+=ms;for(const draw of timers.values())draw();},
  get writes(){return writes;},failScan(){failures++;},failAlbum(){albumFailures++;},
  setStatusUnavailable(value){unavailableStatus=value;}};
}

test('Duardin requires the staging switch and a server-issued encounter',async()=>{
 const f=fixture({enabled:false});
 f.context.mapaScanner={};
 await f.context.atualizarMarcadoresDuardin();
 f.context.mapaScanner=null;
 f.context.iniciarMinigame(monster);
 await flush();
 assert.deepEqual(f.calls,[]);
 f.window.CHAOTIC_DUARDIN_CAPTURE_STAGING=true;
 f.context.iniciarMinigame({...monster,duardinEncounterId:null});
 await flush();
 assert.deepEqual(f.calls,[]);
 f.context.gerarDNA(17);
 assert.equal(f.document.getElementById('stat-energia').innerText,'');
});

test('the scanner renders the server frames and only reveals DNA after the winning receipt',async()=>{
 const f=fixture();
 f.context.iniciarMinigame(monster);
 await flush();
 assert.equal(f.document.getElementById('alvo-container').children.length,4);
 f.context.finalizarMinigame(true);
 assert.deepEqual(f.calls.map(call=>call.method),['chaotic_begin_duardin_scanner']);
 f.advance(800);
 assert.equal(f.document.getElementById('mira-vermelha').style.left,'12%');
 f.scans.push({status:'active',hits:[0]});
 f.context.verificarAcerto();
 await flush();
 assert.equal(f.document.getElementById('alvo-container').children[0].classes.has('atingido'),true);
 assert.equal(f.document.getElementById('stat-energia').innerText,'');
 f.advance(400);
 f.scans.push({status:'won',hits:[0,1,2,3]});
 f.context.verificarAcerto();
 await flush();
 assert.deepEqual(f.calls.at(-2),{method:'chaotic_scan_duardin_frame',args:{
  p_encounter_id:encounter,p_request_id:'press-2',p_frame:3}});
 assert.equal(f.document.getElementById('stat-energia').innerText,65);
 assert.deepEqual(f.window.inventario,[previous]);
 const save=f.document.getElementById('btn-acao-dir');
 save.onclick();
 save.onclick();
 await flush();
 assert.equal(f.calls.filter(call=>call.method==='chaotic_claim_duardin_capture').length,1);
 assert.deepEqual(f.calls.at(-1).args,{p_capture_id:encounter});
 assert.deepEqual([...f.window.inventario],[previous,card]);
 assert.equal(f.writes,0);
});

test('a transient scan failure retries the same press during the same frame',async()=>{
 const f=fixture();
 f.context.iniciarMinigame(monster);
 await flush();
 f.advance(800);
 f.failScan();
 f.context.verificarAcerto();
 await flush();
 f.scans.push({status:'active',hits:[0]});
 f.context.verificarAcerto();
 await flush();
 assert.deepEqual(f.calls.at(-1),f.calls.at(-2));
 f.context.verificarAcerto();
 assert.equal(f.calls.length,3);
});

test('latency before the server sample does not advance the rendered frame',async()=>{
 const f=fixture({beginDelay:800});
 f.context.iniciarMinigame(monster);
 await flush();
 assert.equal(f.document.getElementById('mira-vermelha').style.left,'10%');
 f.scans.push({status:'active',hits:[]});
 f.context.verificarAcerto();
 await flush();
 assert.equal(f.calls.at(-1).args.p_frame,0);
});

test('an expired challenge cannot open the DNA screen',async()=>{
 const f=fixture();
 f.context.iniciarMinigame(monster);
 await flush();
 f.advance(10000);
 f.context.verificarAcerto();
 assert.ok(f.messages.some(message=>message.includes('SINAL PERDIDO')));
 assert.deepEqual(f.calls.map(call=>call.method),['chaotic_begin_duardin_scanner']);
 assert.equal(f.document.getElementById('tela-mapa').style.display,'flex');
});

test('a reconnected player can recover and save the same receipt after an album read failure',async()=>{
 const f=fixture({status:'won'});
 f.context.iniciarMinigame(monster);
 await flush();
 assert.equal(f.document.getElementById('stat-energia').innerText,65);
 f.failAlbum();
 const save=f.document.getElementById('btn-acao-dir');
 save.onclick();
 await flush();
 assert.equal(save.disabled,false);
 assert.deepEqual(f.window.inventario,[previous]);
 f.setStatusUnavailable(true);
 save.onclick();
 await flush();
 assert.equal(save.disabled,false);
 assert.deepEqual(f.window.inventario,[previous]);
 f.setStatusUnavailable(false);
 save.onclick();
 await flush();
 assert.deepEqual(f.calls.filter(call=>call.method==='chaotic_claim_duardin_capture'),
  Array.from({length:3},()=>({method:'chaotic_claim_duardin_capture',args:{p_capture_id:encounter}})));
 assert.deepEqual(f.calls.at(-1),{method:'chaotic_preview_duardin_capture',args:{p_capture_id:encounter}});
 assert.deepEqual([...f.window.inventario],[previous,card]);
 assert.equal(f.writes,0);
});

test('an existing creature still rolls DNA and saves through the local capture flow',()=>{
 const f=fixture();
 f.context.iniciarMinigame({id:1,nome:'Johnes',tribo:'Azul',tipoClasse:'Subordinado'});
 assert.equal(f.document.getElementById('alvo-container').children.length,4);
 f.context.finalizarMinigame(true);
 assert.ok(f.document.getElementById('stat-energia').innerText>=15);
 f.document.getElementById('btn-acao-dir').onclick();
 assert.deepEqual(f.calls,[]);
 assert.equal(f.writes,1);
 assert.equal(f.window.inventario.at(-1).nome,'Johnes');
});

test('discarding a captured Duardin asks the server before adopting its album',async()=>{
 const f=fixture({status:'won'});
 f.context.inventario=[previous,card];
 f.window.inventario=f.context.inventario;
 f.context.cartaVisualizadaId=card.id;
 const operation=f.window.excluirCartaConfirmada();
 assert.deepEqual(f.window.inventario,[previous,card]);
 await operation;
 assert.deepEqual(f.calls,[{method:'chaotic_discard_duardin',args:{p_instance_id:card.id}}]);
 assert.deepEqual([...f.window.inventario],[previous]);
 assert.equal(f.writes,0);
});
