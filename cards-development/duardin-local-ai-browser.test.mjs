// Run with Node and Chromium. The test serves only local game scripts and fixtures.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {mkdtemp,readFile,rm} from 'node:fs/promises';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';

const scenarios=['ai-protect','ai-reflect-guard','ai-reflect-pass','ai-bomb-guard','ai-bomb-pass','ai-bomb-chain',
 'ai-bomb-only-ally','ai-bomb-no-target','human-bomb-ai-guard','ai-poison-protect','ai-poison-lethal'];
const chosen=process.argv.slice(2);
assert.ok(chosen.every(id=>scenarios.includes(id)), 'Use: '+scenarios.join(' | '));

async function playFixture(scenario){
 const assert=(condition,message)=>{if(!condition)throw new Error(message);};
 const get=id=>window.obterCriaturaNoSlot(id);
 const wait=async (predicate,label)=>{
  for(let attempt=0;attempt<400;attempt++){
   if(predicate())return;
   await new Promise(resolve=>setTimeout(resolve,25));
  }
  throw new Error('Timed out waiting for '+label+' | '+window.testMessages.at(-1)
   +' | '+document.getElementById('overlay-vitoria')?.querySelector('h1')?.textContent);
 };
 const menu=()=>document.getElementById('overlay-duardin-reaction');
 const choose=(label,amount)=>{
  const dialog=menu();
  assert(dialog.textContent.includes('Dano recebido: '+amount+'.'),'Wrong damage in the human reaction');
  const buttons=[...dialog.querySelectorAll('button')];
  assert(buttons.map(button=>button.textContent).join('|')==='Proteção — 1 ficha|Não usar habilidade',
   'The human received the wrong options for non-combat damage');
  buttons.find(button=>button.textContent===label).click();
 };
 const result=()=>document.getElementById('overlay-vitoria')?.querySelector('h1')?.textContent;
 const attack=()=>{
  document.querySelector('.carta-na-mao').click();
  const play=document.querySelector('#overlay-ataque button[onclick*="usarCartaAtaque"]');
  assert(play,'The attack cannot be played from the real hand');
  play.click();
 };

 window.testMessages=[];
 window.mostrarMensagemScanner=message=>window.testMessages.push(message);
 window.abrirJokenpo=()=>{};
 window.mostrarBannerTCG=()=>{};
 window.enviarAcaoRede=()=>{throw new Error('A simulated match attempted to send a network action');};
 window.salaBatalhaAtual='sala_simulada';
 const card=(name,hp,id)=>{
  const base=MONSTROS.find(monster=>monster.nome===name);
  return {id,nome:name,tribo:base.tribo,elementos:base.elementos,img:base.cartaBlank,
   stats:{c:50,p:50,s:50,v:30,e:hp}};
 };
 const bomb=EQUIPAMENTOS.find(equipment=>equipment.id===205);
 const humanBomb=scenario==='human-bomb-ai-guard';
 const opponentBomb=scenario.startsWith('ai-bomb');
 const chain=scenario==='ai-bomb-chain';
 const onlyAlly=scenario==='ai-bomb-only-ally';
 const noBombTarget=scenario==='ai-bomb-no-target';
 const reserve=chain||onlyAlly;
 const reflect=scenario.startsWith('ai-reflect');
 const poison=scenario.startsWith('ai-poison');
 const threeChampions=poison||reserve;
 const human=card(humanBomb?'Johnes':'Duardin',reflect||humanBomb?5:20,'human-unit');
 const opponent=card(opponentBomb?'Johnes':'Duardin',opponentBomb||scenario==='ai-poison-lethal'?5:20,'ai-unit');
 const ally=card('Johnes',reserve?20:5,'ai-ally');
 const wind=ATAQUES.find(item=>item.id===105);
 const opponentCreatures=threeChampions?[null,null,null,null,reserve||scenario==='ai-poison-protect'?ally:null,opponent]:[opponent];
 window.inventario=[human,wind,bomb];
 window.estadoDrome={modo:threeChampions?'3x3':'1x1',deckSelecionado:{
  criaturas:[null,null,null,null,null,human.id],ataques:[wind.id],
  equipamentos:humanBomb||chain?[null,null,null,null,null,bomb.id]:[],
  criaturas_objs:opponentCreatures,
  equipamentos_objs:reserve?[null,null,null,null,EQUIPAMENTOS.find(equipment=>equipment.id===204),bomb]:opponentBomb?[bomb]:[]
 }};
 window.carregarDeckParaBatalha('sala_simulada',true);
 for(const id of ['jog-c6','op-c6','op-c5']){
  if(get(id))get(id).revelada=true;
 }
 const humanUnit=get('jog-c6');
 const opponentUnit=get('op-c6');
 if(humanBomb||chain)humanUnit.equipamentoRevelado=true;
 if(opponentBomb)opponentUnit.equipamentoRevelado=true;
 window.estadoTurno={jogadorAtual:poison?'oponente':'jogador',turnoNumero:1,fase:'principal'};
 window.estadoCombate={ativo:!poison,atacante:'jog-c6',defensor:'op-c6'};
 window.pontosAtaque={jogador:3,oponente:3};
 window.atualizarTelaBatalha();

 if(onlyAlly||noBombTarget){
  humanUnit.hpAtual=0;
  opponentUnit.hpAtual=0;
  window.encerrarCombateMorte('jog-c6');
  window.encerrarCombateMorte('op-c6');
  await wait(()=>result()==='EMPATE!','the draw after checking the last Bomb target');
  assert(!menu()&&!window.modoAlvo,'The AI asked for a target or reaction without a human champion');
  assert(window.testMessages.filter(message=>message.includes('KABOOM!')).length===Number(onlyAlly),
   'The Bomb either skipped its only living target or fired on a dead board');
  return;
 }
 if(poison){
  const victim=get(scenario==='ai-poison-protect'?'op-c5':'op-c6');
  victim.envenenadoLetal=true;
  if(scenario==='ai-poison-lethal')opponentUnit.fichasHabilidade=0;
  await window.executarPassagemDeTurnoLocal();
  assert(!menu() && window.estadoTurno.jogadorAtual==='jogador','The AI did not handle its poison during the turn');
  if(scenario==='ai-poison-protect'){
   assert(victim.hpAtual===5&&victim.envenenadoLetal&&opponentUnit.fichasHabilidade===1,
    'The AI did not spend one token to protect its poisoned ally');
  }else{
   await wait(()=>result()==='VITÓRIA!','the poison knockout');
   assert(victim.hpAtual===0&&window.cemiterioOponente.filter(name=>name==='Duardin').length===1,
    'Poison did not register exactly one knockout');
  }
  return;
 }
 if(humanBomb){
  humanUnit.envenenadoLetal=true;
  await window.executarPassagemDeTurnoLocal();
  await wait(()=>window.modoAlvo?.tipo==='bomba_fogo','the human Bomb targeting window');
  assert(!result(),'The outcome preceded the human Bomb');
  await window.lidarComCliqueTabuleiro('op-c6');
  await wait(()=>result()==='DERROTA!','the outcome after the AI protected the explosion');
  assert(!menu()&&opponentUnit.hpAtual===20&&opponentUnit.fichasHabilidade===1,'The AI failed to protect itself from a Bomb');
  return;
 }

 attack();
 if(scenario==='ai-protect'){
  await wait(()=>window.testMessages.includes('Todas as ações resolvidas.'),'the protected attack settling');
  assert(!menu()&&opponentUnit.hpAtual===20&&opponentUnit.fichasHabilidade===1&&humanUnit.hpAtual===20,
    'The AI failed to protect the initial attack without a human prompt');
  return;
 }
 await wait(menu,reflect?'the human protection against reflection':'the human protection against the AI Bomb');
 assert(!result()&&humanUnit.hpAtual===human.stats.e&&humanUnit.fichasHabilidade===2,
  'The attack damaged or charged the human before their choice');
 if(reflect)assert(opponentUnit.hpAtual===15&&opponentUnit.fichasHabilidade===0,
  'The AI reflection failed to spend two tokens or retain the original attack damage');
 if(opponentBomb)assert(!get('op-c6')&&window.cemiterioOponente.filter(name=>name==='Bomba de Fogo').length===1,
  'The AI Bomb was not opened by exactly one knockout');
 const protect=scenario.endsWith('guard');
 choose(protect?'Proteção — 1 ficha':'Não usar habilidade',reflect?10:25);
 if(chain){
  await wait(()=>window.modoAlvo?.tipo==='bomba_fogo','the human Bomb following the AI explosion');
  assert(!result()&&!get('jog-c6')&&get('op-c5').hpAtual===20,'The outcome preceded the second Bomb');
  await window.lidarComCliqueTabuleiro('op-c5');
  await wait(()=>result()==='EMPATE!','the draw after both Bombs');
  assert(window.testMessages.filter(message=>message.includes('KABOOM!')).length===2&&
   window.cemiterio.filter(name=>name==='Bomba de Fogo').length===1,'The Bomb chain did not settle each explosion once');
  return;
 }
 if(reflect&&protect)await wait(()=>window.testMessages.includes('Todas as ações resolvidas.'),'the protected reflection settling');
 else await wait(()=>result()===(protect?'VITÓRIA!':reflect?'DERROTA!':'EMPATE!'),'the final outcome');
 assert(humanUnit.hpAtual===(protect?human.stats.e:0)&&humanUnit.fichasHabilidade===(protect?1:2)&&!menu(),
  'The final HP, token count or prompt did not match the human choice');
 if(!protect)assert(window.cemiterio.filter(name=>name==='Duardin').length===1,'The human was not knocked out exactly once');
 if(opponentBomb)assert(window.testMessages.filter(message=>message.includes('KABOOM!')).length===1,'The Bomb did not explode exactly once');
}

const files=new Set(['/cartas.js','/batalha.js','/cards-development/duardin-local.mjs','/cards-development/duardin.mjs']);
const server=createServer(async (request,response)=>{
 const url=new URL(request.url,'http://127.0.0.1');
 if(url.pathname==='/'){
  const slots=['jog','op'].flatMap(side=>Array.from({length:6},(_,i)=>`<div id="${side}-c${i+1}"></div>`)).join('');
  response.setHeader('Content-Type','text/html; charset=utf-8');
  response.end(`<!doctype html><meta charset="utf-8"><main id="tela-batalha">${slots}<div class="mao-jogador"></div></main>
   <pre id="result">pending</pre><script src="/cartas.js"></script><script type="module">
   import '/batalha.js';
   const result=document.getElementById('result');
   window.addEventListener('error',event=>{result.textContent='FAIL '+event.message;});
   try { await (${playFixture.toString()})(${JSON.stringify(url.searchParams.get('scenario'))});
    if(result.textContent==='pending')result.textContent='PASS';
   } catch(error){result.textContent='FAIL '+error.message;}
   </script>`);
 }else if(files.has(url.pathname)){
  response.setHeader('Content-Type','text/javascript; charset=utf-8');
  response.end(await readFile(new URL('..'+url.pathname,import.meta.url)));
 }else response.writeHead(204).end();
});

server.listen(0,'127.0.0.1');
await once(server,'listening');
const origin='http://127.0.0.1:'+server.address().port;
const profile=await mkdtemp(join(tmpdir(),'duardin-ai-'));
const chrome=spawn(process.env.DUARDIN_TEST_CHROMIUM||'chromium',[
 '--headless','--disable-gpu','--disable-background-networking','--no-first-run','--no-sandbox','--no-proxy-server',
 '--user-data-dir='+profile,'--remote-debugging-pipe'
],{stdio:['ignore','ignore','ignore','pipe','pipe']});
const dispatch=new Map();
let buffer='',sequence=0;
chrome.stdio[4].setEncoding('utf8').on('data',chunk=>{
 buffer+=chunk;
 while(buffer.includes('\0')){
  const end=buffer.indexOf('\0');
  const message=JSON.parse(buffer.slice(0,end));
  buffer=buffer.slice(end+1);
  dispatch.get(message.id)?.(message);
 }
});
const send=(method,params={},sessionId)=>new Promise((resolve,reject)=>{
 const id=++sequence;
 const timer=setTimeout(()=>{dispatch.delete(id);reject(new Error('Chromium timed out: '+method));},5000);
 dispatch.set(id,message=>{
  clearTimeout(timer);
  dispatch.delete(id);
  if(message.error)reject(new Error(message.error.message));else resolve(message.result);
 });
 chrome.stdio[3].write(JSON.stringify({id,method,params,sessionId})+'\0');
});
try{
 for(const scenario of chosen.length?chosen:scenarios){
  const {targetId}=await send('Target.createTarget',{url:'about:blank'});
  const {sessionId}=await send('Target.attachToTarget',{targetId,flatten:true});
  await send('Page.navigate',{url:origin+'/?scenario='+scenario},sessionId);
  let status;
  for(let attempt=0;attempt<170;attempt++){
   const response=await send('Runtime.evaluate',{
    expression:"document.getElementById('result')?.textContent",returnByValue:true
   },sessionId);
   status=response.result.value;
   if(status&&status!=='pending')break;
   await delay(100);
  }
  assert.equal(status,'PASS',scenario+' | '+status);
  console.log('PASS: '+scenario);
  await send('Target.closeTarget',{targetId});
 }
}finally{
 if(chrome.exitCode===null&&chrome.signalCode===null){
  const closed=once(chrome,'exit');
  try{await send('Browser.close');}catch{chrome.kill();}
  await closed;
 }
 server.close();
 await rm(profile,{recursive:true,force:true,maxRetries:8,retryDelay:100});
}
