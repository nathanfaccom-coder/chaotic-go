// Run with Chromium and a bootstrapped, empty, network-disabled PostgreSQL container.
// The real DROME script runs in two browser contexts. Only unrelated Supabase
// reads and realtime presence are stubbed by the loopback fixture adapter.
import assert from 'node:assert/strict';
import {execFileSync, spawn} from 'node:child_process';
import {randomUUID} from 'node:crypto';
import {once} from 'node:events';
import {mkdtempSync, readFileSync, rmSync} from 'node:fs';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import {fileURLToPath} from 'node:url';

const [container, database, scenario='combat', legacyRef] = process.argv.slice(2);
const handEffects = {
 'hand-108':{name:'SPEED',rpc:'chaotic_apply_preview_3x3_training_speed_108',history:'1 carta adicional comprada'},
 'hand-109':{name:'TORNADO',rpc:'chaotic_apply_preview_3x3_training_tornado_109',history:'2 carta(s) da mão adversária embaralhada(s)'},
 'hand-115':{name:'SOPRO',rpc:'chaotic_apply_preview_3x3_training_sopro_115',history:'uma carta aleatória da mão adversária foi descartada'}
};
assert.ok(container && database && ['combat','poison','poison-1x1','reflection','vento','borrowed','borrowed-reflection','acid','fire','vine','sonar','hands-111','hands-112','fallen-113','fallen-114',...Object.keys(handEffects)].includes(scenario),
 'Pass a disposable container, database, and a valid scenario');
const handEffect = handEffects[scenario];
const poison = scenario==='poison';
const poisonDuel = scenario==='poison-1x1';
if(legacyRef)assert.ok((poison||poisonDuel)&&/^[0-9a-f]{40}$/.test(legacyRef),'Pass the legacy client SHA for a poison scenario.');
const legacyLobby=legacyRef?execFileSync('git',['show',legacyRef+':chaotic-lobby.js'],{
 cwd:new URL('..',import.meta.url),encoding:'utf8'
}):null;
const reflection = scenario==='reflection';
const vento = scenario==='vento';
const acid = scenario==='acid';
const fire = scenario==='fire';
const vine = scenario==='vine';
const sonar = scenario==='sonar';
const hands = scenario.startsWith('hands-');
const handsAttackId = hands?scenario.slice(-3):null;
const fallen = scenario.startsWith('fallen-');
const fallenAttackId = fallen?scenario.slice(-3):null;
const borrowedReflection = scenario==='borrowed-reflection';
const borrowed = scenario==='borrowed'||borrowedReflection;
const docker = (args, input) => execFileSync('docker', args, {input, encoding:'utf8'}).trim();
assert.equal(docker(['inspect','--format','{{.HostConfig.NetworkMode}}',container]), 'none');
const psql = (sql, args=[]) => docker(['exec','-i',container,'psql','-XqAt','-U','postgres','-d',database,
 '-v','ON_ERROR_STOP=1',...args],sql);
assert.equal(psql('select count(*) from public.chaotic_lobbies;'), '0');

const fixtures = poisonDuel?['duardin-1x1-viper.test.sql','duardin-1x1-viper-turn.test.sql']:
 ['duardin-113-114-integration.test.sql','duardin-3x3-bomb-205.test.sql',
 'duardin-3x3-bomb-205-viper.test.sql',
 ...(borrowedReflection?['duardin-3x3-bomb-205-borrowed.test.sql']:[]),
 ...(fire||vine||sonar||hands||fallen||handEffect?['duardin-3x3-bomb-205-acid.test.sql']:[]),
 'duardin-3x3-bomb-205-'+(scenario==='combat'?'drome':hands?'hands':fallen?'fallen':handEffect?'hand-effects':scenario)+'.test.sql'];
const fixtureDir = docker(['exec',container,'mktemp','-d']);
const profile = mkdtempSync(join(tmpdir(),'drome-bomb-'));
const lobby = randomUUID();
const users = {host:randomUUID(),guest:randomUUID()};
const sqlText = value => {
 assert.equal(typeof value, 'string');
 return "'"+value.replaceAll("'","''")+"'";
};
const pgVars = ['-v','lobby='+lobby,'-v','host='+users.host,'-v','guest='+users.guest];
const roleSql = (actor, expression) => JSON.parse(psql(
 `set request.jwt.claim.sub=${sqlText(actor)}; set role authenticated; select to_jsonb(x) from (${expression}) row_data(x);`
) || 'null');
const mutations = [];
const browserErrors = [];
const rpcSignatures = new Map([
 ['chaotic_get_preview_3x3_bomb_205',[]],
 ['chaotic_get_preview_3x3_resume_status',[]],
 ['chaotic_pass_preview_3x3_defense',['p_expected_turn']],
 ['chaotic_pass_turn',['p_expected_turn']],
 ['chaotic_preview_duardin_105_options',['p_expected_turn']],
 ['chaotic_get_preview_3x3_borrowed_attacks',[]],
 ['chaotic_get_preview_3x3_borrowed_105_priority',[]],
 ['chaotic_preview_duardin_borrowed_105_reflection',['p_expected_turn','p_choice']],
 ['chaotic_settle_preview_3x3_duardin_borrowed_105_base',['p_expected_turn']],
 ['chaotic_preview_duardin_105_knockouts',[]],
 ['chaotic_reserve_preview_3x3_bomb_205',['p_expected_turn','p_equipment_instance_id']],
 ['chaotic_target_preview_3x3_bomb_205',['p_expected_turn','p_target_id','p_target_slot','p_blast_no']],
 ['chaotic_respond_preview_3x3_bomb_205',['p_expected_turn','p_blast_no','p_choice']],
 ['chaotic_continue_preview_3x3_bomb_205_turn',['p_expected_turn']],
 ['chaotic_preview_duardin_106_poison',['p_expected_turn']],
 ['chaotic_preview_duardin_1x1_viper_turn',['p_expected_turn']],
 ['chaotic_pass_turn_with_duardin_106',['p_expected_turn','p_choices']],
 ['chaotic_preview_duardin_fallen_allies_protection',['p_expected_turn','p_choice']],
 ['chaotic_preview_duardin_fallen_allies_reflection',['p_expected_turn','p_choice']],
 ['chaotic_preview_duardin_105_reflection',['p_expected_turn','p_choice']],
 ['chaotic_apply_preview_3x3_training_base_105',['p_expected_turn']],
 ['chaotic_apply_preview_3x3_training_acid_101',['p_expected_turn']],
 ['chaotic_preview_duardin_101_reflection',['p_expected_turn','p_choice']],
 ['chaotic_preview_duardin_104_protection',['p_expected_turn','p_choice']],
 ['chaotic_preview_duardin_104_reflection',['p_expected_turn','p_choice']],
 ['chaotic_apply_preview_3x3_training_fire_104',['p_expected_turn']],
 ['chaotic_preview_duardin_107_protection',['p_expected_turn','p_choice']],
 ['chaotic_preview_duardin_107_reflection',['p_expected_turn','p_choice']],
 ['chaotic_apply_preview_3x3_training_vine_107',['p_expected_turn']],
 ['chaotic_preview_duardin_110_protection',['p_expected_turn','p_choice']],
 ['chaotic_preview_duardin_110_reflection',['p_expected_turn','p_choice']],
 ['chaotic_apply_preview_3x3_training_sonar_110',['p_expected_turn']],
 ['chaotic_preview_duardin_attack_lock_protection',['p_expected_turn','p_choice']],
 ['chaotic_preview_duardin_attack_lock_reflection',['p_expected_turn','p_choice']],
 ['chaotic_apply_preview_3x3_training_attack_lock',['p_expected_turn']],
 ['chaotic_resolve_preview_3x3_sonar_search',['p_expected_turn','p_card_slot','p_lookup_only']],
 ['chaotic_apply_preview_3x3_training_fallen_allies',['p_expected_turn']]
]);
if(handEffect)rpcSignatures.set(handEffect.rpc,['p_expected_turn']);
const requiredRows = new Set(['chaotic_lobbies','chaotic_match_turns','chaotic_preview_3x3_attack_projections',
 'chaotic_preview_3x3_attack_spends','chaotic_preview_3x3_defense_windows','chaotic_preview_3x3_elemental_inspections',
 'chaotic_preview_3x3_private_equipment_checks','chaotic_preview_3x3_training_damage_events',
 'chaotic_preview_3x3_training_knockouts','chaotic_preview_3x3_training_outcomes']);
if(poisonDuel)for(const table of ['chaotic_preview_hp_wallets','chaotic_preview_mugic_token_wallets'])requiredRows.add(table);
if(borrowed){
 for(const table of ['chaotic_preview_3x3_contact_intents','chaotic_preview_3x3_attack_hand',
  'chaotic_preview_3x3_borrowed_105_plans','chaotic_preview_3x3_borrowed_105_reveal_events',
  'chaotic_preview_3x3_borrowed_105_knockouts'])
  requiredRows.add(table);
}
if(vine||hands)requiredRows.add('chaotic_preview_3x3_training_attack_locks');
if(sonar)requiredRows.add('chaotic_preview_3x3_sonar_search_events');
if(handEffect)requiredRows.add('chaotic_preview_3x3_attack_hand');
const rows = (table,actor) => table==='chaotic_preview_3x3_sonar_search_events'||(handEffect&&table==='chaotic_preview_3x3_attack_hand')
 ?roleSql(actor,`select coalesce(jsonb_agg(s),'[]'::jsonb) from public.${table} s where lobby_id=${sqlText(lobby)}`)
 :JSON.parse(psql(
 `select coalesce(jsonb_agg(t),'[]'::jsonb) from public.${table} t where ${table==='chaotic_lobbies'?'id':'lobby_id'}=${sqlText(lobby)}
 ${table==='chaotic_preview_3x3_private_equipment_checks'?' and defender_id='+sqlText(actor):''}
 ${table==='chaotic_preview_3x3_borrowed_105_plans'?' and borrower_id='+sqlText(actor):''}
 ${table==='chaotic_preview_3x3_attack_hand'?' and actor_id='+sqlText(actor):''};`
));

function rpc(actor, method, args){
 if(!borrowed&&method==='chaotic_get_preview_3x3_borrowed_attacks')return {borrowed_attacks:[]};
 if(method==='chaotic_ping_preview_3x3_player')return {self_ready:true,peer_ready:true};
 if(method==='chaotic_get_preview_3x3_safe_state')return handEffect?{
  allies:JSON.parse(psql(`select coalesce(jsonb_agg(a),'[]'::jsonb) from public.chaotic_preview_3x3_allies a
   where lobby_id=${sqlText(lobby)} and actor_id=${sqlText(actor)};`))
 }:{};
 if(method==='chaotic_get_preview_3x3_safe_inspections')return {};
 if(!rpcSignatures.has(method))throw new Error('Unexpected RPC in browser fixture: '+method);
 assert.equal(args.p_lobby_id,lobby);
 const values=rpcSignatures.get(method).map(key=>{
  const value=args[key];
  if(value===undefined||value===null)return 'null';
  if(Number.isInteger(value)||typeof value==='boolean')return String(value);
  if(key==='p_choices')return sqlText(JSON.stringify(value));
  return sqlText(value);
 });
 if(method.includes('reserve_preview_3x3_bomb')||method.includes('target_preview_3x3_bomb')
  ||method.includes('respond_preview_3x3_bomb')||method==='chaotic_continue_preview_3x3_bomb_205_turn'
  ||method==='chaotic_pass_turn_with_duardin_106'
  ||method==='chaotic_settle_preview_3x3_duardin_borrowed_105_base'||method==='chaotic_apply_preview_3x3_training_acid_101'
  ||method==='chaotic_apply_preview_3x3_training_fire_104'
  ||method==='chaotic_apply_preview_3x3_training_vine_107'
  ||method==='chaotic_apply_preview_3x3_training_sonar_110'||method==='chaotic_apply_preview_3x3_training_attack_lock'
  ||(fallen&&method==='chaotic_apply_preview_3x3_training_fallen_allies')
  ||(fallen&&method==='chaotic_preview_duardin_fallen_allies_protection'&&args.p_choice)
  ||(handEffect&&[handEffect.rpc,'chaotic_pass_preview_3x3_defense','chaotic_pass_turn'].includes(method))
  ||(method==='chaotic_resolve_preview_3x3_sonar_search'&&args.p_lookup_only===false)
  ||(['chaotic_preview_duardin_104_protection','chaotic_preview_duardin_107_protection',
   'chaotic_preview_duardin_110_protection','chaotic_preview_duardin_attack_lock_protection'].includes(method)&&args.p_choice))mutations.push(method);
 if(method==='chaotic_preview_duardin_105_knockouts'){
  return roleSql(actor,`select coalesce(jsonb_agg(k),'[]'::jsonb) from public.${method}(${sqlText(lobby)}) k`);
 }
 return roleSql(actor,`select public.${method}(${[sqlText(lobby),...values].join(',')})`);
}

function html(side,legacy){
 const actor=users[side];
 return `<!doctype html><meta charset="utf-8"><style>[hidden]{display:none!important}</style>
 <main id="tela-menu"></main><section id="tela-entrada-drome"></section><script>
 const side=${JSON.stringify(side)}, actor=${JSON.stringify(actor)}, lobby=${JSON.stringify(lobby)};
 window.fixturePageKey=${JSON.stringify(randomUUID())};
 window.CHAOTIC_DUARDIN_106_STAGING=true;
 window.CHAOTIC_DUARDIN_FALLEN_ALLIES_STAGING=${JSON.stringify(fallen)};
 window.CHAOTIC_DUARDIN_ATTACK_LOCK_STAGING=${JSON.stringify(hands)};
 window.CHAOTIC_DUARDIN_110_STAGING=${JSON.stringify(sonar)};
 window.CHAOTIC_DUARDIN_107_STAGING=${JSON.stringify(vine)};
 window.CHAOTIC_DUARDIN_104_STAGING=${JSON.stringify(fire)};
 window.CHAOTIC_DUARDIN_105_STAGING=${JSON.stringify(reflection||vento||acid||Boolean(handEffect))};
 window.CHAOTIC_DUARDIN_BORROWED_105_STAGING=${JSON.stringify(borrowed)};
 window.CHAOTIC_DUARDIN_106_TURN_STAGING=${JSON.stringify(poison)};
 window.CHAOTIC_DUARDIN_1X1_VIPER_TURN_STAGING=${JSON.stringify(poisonDuel)};
 window.CHAOTIC_DUARDIN_3X3_BOMB_205_STAGING=true;
 window.ChaoticAuthUser={id:actor};
 const call=async (kind,body)=>(await fetch('/'+side+'/'+kind,{
  method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify(body)
 })).json();
 function from(table){
  const query={
   select(){return this;},eq(){return this;},in(){return this;},order(){return this;},
   limit(){return this;},neq(){return this;},
   maybeSingle(){return call('rows',{table,single:true});},
   then(resolve,reject){return call('rows',{table,single:false}).then(resolve,reject);}
  };
  return query;
 }
 window.ChaoticAuth={getClient:()=>({from,rpc:(method,args)=>call('rpc',{method,args}),
  channel:()=>({on(){return this;},subscribe(){return this;}}),removeChannel(){}})};
 localStorage.setItem('chaotic-go:last-room:'+actor,JSON.stringify({id:lobby,expires_at:new Date(Date.now()+3600000).toISOString()}));
 </script><script src="${legacy?'/legacy-drome.js':'/chaotic-lobby.js'}"></script><script>window.abrirSalaPrivadaDrome()</script>`;
}

const server=createServer(async(req,res)=>{
 try{
  const {pathname:path,searchParams}=new URL(req.url,'http://127.0.0.1');
  const side=path.split('/')[1];
  res.setHeader('Cache-Control','no-store');
  if(req.method==='POST'&&Object.hasOwn(users,side)){
   let body='';
   for await(const chunk of req)body+=chunk;
   const data=JSON.parse(body);
   const kind=path.split('/')[2];
   const actor=users[side];
   const result=kind==='rpc'?rpc(actor,data.method,data.args)
    :requiredRows.has(data.table)?rows(data.table,actor):[];
   res.setHeader('Content-Type','application/json');
   res.end(JSON.stringify({data:data.single?result[0]??null:result,error:null}));
  }else if(path==='/legacy-drome.js'&&legacyLobby){
   res.setHeader('Content-Type','text/javascript');
   res.end(legacyLobby);
  }else if(path==='/chaotic-lobby.js'||/^\/cards-development\/[a-z0-9-]+\.mjs$/.test(path)){
   res.setHeader('Content-Type','text/javascript');
   res.end(readFileSync(new URL('..'+path,import.meta.url)));
  }else if(Object.hasOwn(users,side)){
   res.setHeader('Content-Type','text/html; charset=utf-8');
   res.end(html(side,Boolean(legacyLobby)&&searchParams.has('legacy')));
  }else{
   res.writeHead(404).end();
  }
 }catch(error){
  const message=error.stderr?.split('\n')[0]||error.message;
  browserErrors.push(message);
  res.setHeader('Content-Type','application/json');
  res.end(JSON.stringify({data:null,error:{message}}));
 }
});

let chrome;
try{
 for(const fixture of fixtures)
  docker(['cp',fileURLToPath(new URL(fixture,import.meta.url)),container+':'+fixtureDir+'/'+fixture]);
 const seedFlag=hands?'bomb_hands_concurrency':fallen?'bomb_fallen_bomb_concurrency':handEffect?'bomb_hand_effect_concurrency':{
  combat:'bomb_drome_browser',poison:'bomb_poison_concurrency','poison-1x1':'viper_1x1_turn_concurrency',reflection:'bomb_reflection_concurrency',
  vento:'bomb_vento_concurrency',borrowed:'bomb_borrowed_concurrency','borrowed-reflection':'bomb_borrowed_reflection_concurrency',
  acid:'bomb_acid_concurrency',fire:'bomb_fire_concurrency',vine:'bomb_vine_concurrency',sonar:'bomb_sonar_concurrency'
 }[scenario];
 const seedFlags=['-v',seedFlag+'=1',...(reflection?['-v','bomb_reflection_browser=1']:[]),
  ...(hands||fallen||handEffect?['-v','attack_id='+scenario.slice(-3)]:[]),
  ...(handEffect?['-v','hold_defense=true']:[])];
 psql('',[...pgVars,...seedFlags,'-f',fixtureDir+'/'+fixtures.at(-1)]);
 server.listen(0,'127.0.0.1');
 await once(server,'listening');
 const origin='http://127.0.0.1:'+server.address().port;
 chrome=spawn(process.env.DUARDIN_TEST_CHROMIUM||'chromium',[
  '--headless','--disable-gpu','--disable-background-networking','--no-first-run','--no-sandbox',
  '--remote-debugging-pipe','--user-data-dir='+profile
 ],{stdio:['ignore','ignore','ignore','pipe','pipe']});
 let pendingText='',nextId=0;
 const awaiting=new Map();
 chrome.stdio[4].setEncoding('utf8').on('data',chunk=>{
  pendingText+=chunk;
  while(pendingText.includes('\0')){
   const end=pendingText.indexOf('\0');
   const message=JSON.parse(pendingText.slice(0,end));
   pendingText=pendingText.slice(end+1);
   if(message.method==='Runtime.exceptionThrown')browserErrors.push(message.params.exceptionDetails.text);
   awaiting.get(message.id)?.(message);
   awaiting.delete(message.id);
  }
 });
 const send=(method,params={},sessionId)=>new Promise((resolve,reject)=>{
  const id=++nextId;
  const timer=setTimeout(()=>{awaiting.delete(id);reject(new Error('Chromium timed out: '+method));},5000);
  awaiting.set(id,message=>{
   clearTimeout(timer);
   if(message.error)reject(new Error(message.error.message));else resolve(message.result);
  });
  chrome.stdio[3].write(JSON.stringify({id,method,params,sessionId})+'\0');
 });
 const tab=async side=>{
  const {browserContextId}=await send('Target.createBrowserContext');
  const {targetId}=await send('Target.createTarget',{url:'about:blank',browserContextId});
  const {sessionId}=await send('Target.attachToTarget',{targetId,flatten:true});
  await send('Runtime.enable',{},sessionId);
  return {side,sessionId};
 };
 const evaluate=async(t,expression)=>{
  const result=await send('Runtime.evaluate',{expression,returnByValue:true},t.sessionId);
  if(result.exceptionDetails)throw new Error(result.exceptionDetails.exception?.description||result.exceptionDetails.text);
  return result.result.value;
 };
 const wait=async(t,expression)=>{
  for(let attempt=0;attempt<80;attempt++){
   if(await evaluate(t,expression))return;
   await delay(75);
  }
  const state=await evaluate(t,`[document.getElementById('lobby-notice')?.textContent,
   document.getElementById('lobby-3x3-bomb-205-status')?.textContent]`);
  throw new Error(t.side+' did not reach '+expression+' '+JSON.stringify({state,browserErrors}));
 };
 const navigate=async(t,legacy=false)=>{
  const previous=t.pageKey??null;
  await send('Page.navigate',{url:origin+'/'+t.side+'/lobby'+(legacy?'?legacy=1':'')},t.sessionId);
  await wait(t,'window.fixturePageKey && window.fixturePageKey!=='+JSON.stringify(previous));
  t.pageKey=await evaluate(t,'window.fixturePageKey');
 };
 const ref=part=>`document.getElementById('lobby-3x3-bomb-205${part?'-'+part:''}')`;
 const visible=id=>`Boolean(document.getElementById('${id}') && !document.getElementById('${id}').closest('[hidden]'))`;
 const click=(t,id)=>evaluate(t,`document.getElementById('${id}').click()`);
 const suffix='lobby-3x3-bomb-205-';
 const refuse=`[...document.querySelectorAll('[role="dialog"] button')].find(b=>b.textContent==='Receber o dano normalmente')`;
 const [guest,host]=await Promise.all([tab('guest'),tab('host')]);

 await Promise.all([navigate(guest,Boolean(legacyLobby)),navigate(host)]);
 if(poison||poisonDuel){
  const room=sqlText(lobby),victim=sqlText(users.guest);
  const snapshot=()=>psql(`select turn_no,
   (select hp_remaining from public.${poisonDuel?'chaotic_preview_hp_wallets':'chaotic_preview_3x3_hp_wallets'}
    where lobby_id=${room} and actor_id=${victim}${poisonDuel?'':' and position=4'}),
   (select remaining_tokens from public.${poisonDuel?'chaotic_preview_mugic_token_wallets':'chaotic_preview_3x3_allies'}
    where lobby_id=${room} and actor_id=${victim}${poisonDuel?'':' and position=4'}),
   (select count(*) from chaotic_internal.${poisonDuel?'duardin_1x1_viper_ticks':'duardin_106_poison_ticks'} where lobby_id=${room})
   from public.chaotic_match_turns where lobby_id=${room};`);
  const before=snapshot();
  assert.equal(before,poisonDuel?'4|5|2|0':'2|5|2|0');
  if(legacyLobby){
   await wait(guest,"document.getElementById('lobby-notice')?.textContent.includes('Sala recuperada')");
   await evaluate(guest,"document.getElementById('lobby-turn-pass').onclick()");
   const warning='Atualize o Chaotic GO para responder ao veneno da Víbora';
   await wait(guest,`document.getElementById('lobby-notice')?.textContent.includes(${JSON.stringify(warning)})`);
   assert.equal(snapshot(),before);
   assert.equal(browserErrors.length,1);
   assert.match(browserErrors.pop(),new RegExp(warning));
   await navigate(guest);
  }
  await wait(guest,visible('lobby-turn-pass'));
  await click(guest,'lobby-turn-pass');
  await wait(guest,'Boolean('+refuse+')');
  if(legacyLobby){
   await navigate(guest);
   await wait(guest,visible('lobby-turn-pass'));
   await click(guest,'lobby-turn-pass');
   await wait(guest,'Boolean('+refuse+')');
  }
  assert.equal(snapshot(),before);
  if(legacyLobby)console.log('PASS: the legacy '+(poisonDuel?'1x1':'3x3')+' client requested an update and left the poison choice untouched.');
  if(poisonDuel){
   const protect=`[...document.querySelectorAll('[role="dialog"] button')].find(b=>b.textContent.startsWith('Proteção'))`;
   await evaluate(guest,protect+'.click()');
   await wait(guest,"document.getElementById('lobby-turn-count')?.textContent==='5'");
   await Promise.all([navigate(guest),navigate(host)]);
   await wait(guest,"document.getElementById('lobby-turn-count')?.textContent==='5'");
   assert.equal(snapshot(),'5|5|1|1');
   assert.deepEqual(mutations,['chaotic_pass_turn_with_duardin_106']);
   assert.deepEqual(browserErrors,[]);
   console.log('PASS: the 1x1 poison choice survived reload and protection settled one tick with one token.');
  }
 }
 if(handEffect){
  const defense='lobby-3x3-defense-pass';
  const attack='lobby-3x3-training-damage';
  const handHistory="document.getElementById('lobby-3x3-training-damage-history')?.textContent";
  await wait(guest,visible(defense));
  await click(guest,defense);
  await wait(guest,"document.getElementById('lobby-notice')?.textContent.includes('Defensor passou')");
  assert.equal(await evaluate(guest,'Boolean('+refuse+')'),false);
  await navigate(host);
  await wait(host,visible(attack));
  await click(host,attack);
  await wait(host,handHistory+'.includes('+JSON.stringify(handEffect.history)+')');
  await Promise.all([navigate(guest),navigate(host)]);
  for(const player of [host,guest]){
   await wait(player,handHistory+'.includes('+JSON.stringify(handEffect.history)+')');
   const history=await evaluate(player,handHistory);
   assert.ok(history.includes(handEffect.name+': c4 HP de TREINO 15 → 15 (0 de dano)'));
   assert.equal(await evaluate(player,visible(suffix+'targeting')),false);
   assert.equal(await evaluate(player,'Boolean('+refuse+')'),false);
   assert.equal(await evaluate(player,`document.body.textContent.includes('fixture-${player.side==='host'?'guest':'host'}-private-')`),false);
  }
  await wait(host,visible('lobby-turn-pass'));
  await click(host,'lobby-turn-pass');
  await wait(host,"document.getElementById('lobby-turn-count')?.textContent==='8'");
  assert.deepEqual(mutations,['chaotic_pass_preview_3x3_defense',handEffect.rpc,'chaotic_pass_turn']);
  assert.deepEqual(browserErrors,[]);
  console.log('PASS: two Chromium sessions recovered the '+handEffect.name+' hand effect with zero damage, and advanced without firing the Bomb.');
 }else if(poison){
  await evaluate(guest,refuse+'.click()');
  await wait(guest,visible(suffix+'targeting'));
  await navigate(guest);
  await wait(guest,visible(suffix+'targeting'));
  assert.equal(await evaluate(guest,visible('lobby-turn-pass')),false);
  const picker=ref('target');
  await evaluate(guest,`(${picker}).value=${JSON.stringify(users.host+'/4')};(${picker}).dispatchEvent(new Event('change'))`);
  await click(guest,suffix+'choose');
  await wait(guest,ref('status')+"?.textContent.includes('Confirme os 25')");
  await navigate(host);
  await wait(host,visible(suffix+'pass'));
  await click(host,suffix+'pass');
  await wait(host,ref('status')+"?.textContent.includes('25 → 0 HP')");
  await navigate(guest);
  await wait(guest,"document.getElementById('lobby-turn-pass')?.textContent==='Concluir passagem do turno'");
  await click(guest,'lobby-turn-pass');
  await wait(guest,"document.getElementById('lobby-turn-count')?.textContent==='3'");
  assert.deepEqual(mutations,[
   'chaotic_pass_turn_with_duardin_106','chaotic_target_preview_3x3_bomb_205',
   'chaotic_respond_preview_3x3_bomb_205','chaotic_continue_preview_3x3_bomb_205_turn'
  ]);
  assert.equal(psql(`select count(*) from chaotic_internal.duardin_106_poison_ticks
   where lobby_id=${sqlText(lobby)} and turn_no=2 and hp_after=0;`),'1');
  assert.deepEqual(browserErrors,[]);
  console.log('PASS: two Chromium sessions recovered a poison-triggered Bomb and advanced the turn without repeating the tick.');
 }else if(reflection||vento||borrowed||acid||fire||vine||sonar||hands||fallen){
  const striker=reflection?guest:host;
  const bombOwner=borrowedReflection?host:guest;
  const target=borrowedReflection?guest:host;
  const strikeButton=borrowed?'lobby-3x3-borrowed-settle-base':'lobby-3x3-training-damage';
  let fireDie;
  if(fire||vine||sonar||hands||fallen){
   await wait(guest,visible('lobby-3x3-defense-pass'));
   await click(guest,'lobby-3x3-defense-pass');
   await wait(guest,'Boolean('+refuse+')');
   assert.deepEqual(mutations,[]);
   const preview=await evaluate(guest,`document.querySelector('[role="dialog"]').textContent`);
   if(fire){
    fireDie=Number(preview.match(/Dado: ([1-6])/)?.[1]);
    assert.ok(Number.isInteger(fireDie)&&fireDie>=1&&fireDie<=6);
   }else{
    const damage=fallenAttackId==='114'?20:handsAttackId==='112'?5:10;
    assert.ok(preview.includes('Dano: '+damage+' ·'));
   }
   await evaluate(guest,refuse+'.click()');
   await wait(guest,"document.getElementById('lobby-notice')?.textContent.includes('Reação Duardin reservada')");
   await navigate(host);
  }
  await wait(striker,visible(strikeButton));
  await click(striker,strikeButton);
  if(reflection){
   await wait(striker,'Boolean('+refuse+')');
   await evaluate(striker,refuse+'.click()');
  }
  await wait(bombOwner,visible(suffix+'targeting'));
  if(fire)await wait(host,`document.getElementById('lobby-notice')?.textContent.includes('dado do servidor ${fireDie} × 5')`);
  if(hands){
   const lock="document.getElementById('lobby-3x3-training-attack-locks')?.textContent";
   const duration=handsAttackId==='111'?2:1;
   await wait(host,lock+".includes('impedida de atacar nos "+duration+" próximo(s) turno(s)')");
   assert.equal(await evaluate(host,lock+".includes('de comprar carta')"),false);
  }
  if(vine){
   await wait(host,"document.getElementById('lobby-notice')?.textContent.includes('Terra natural +5')");
   await wait(host,"document.getElementById('lobby-3x3-training-attack-locks')?.textContent.includes('de comprar carta no próximo turno próprio')");
  }
  if(borrowed){
   await wait(host,"document.getElementById('lobby-notice')?.textContent.includes('Conclua a Bomba de Fogo')");
   assert.equal(await evaluate(host,visible('lobby-3x3-borrowed-reveal-panel')),false);
  }
  await navigate(bombOwner);
  await wait(bombOwner,visible(suffix+'targeting'));
  if(fallen){
   const damageBreakdown='Aliados derrotados no ataque: 2; dano-base '+(fallenAttackId==='114'?10:0)+' + bônus 10';
   const damageHistory="document.getElementById('lobby-3x3-training-damage-history')?.textContent.includes("+JSON.stringify(damageBreakdown)+")";
   await Promise.all([wait(guest,damageHistory),wait(host,damageHistory)]);
  }
  const picker=ref('target');
  if(sonar){
   await navigate(target);
   await wait(target,ref('status')+"?.textContent.includes('escolher o alvo')");
   assert.equal(await evaluate(target,visible('lobby-3x3-sonar-list')),false);
   await evaluate(bombOwner,`(${picker}).value=${JSON.stringify(users.host+'/5')};(${picker}).dispatchEvent(new Event('change'))`);
  }else{
   assert.deepEqual(await evaluate(bombOwner,`[...(${picker}).options].map(o=>o.textContent)`),
    ['Selecione um campeão','Equipe adversária · c4']);
   await evaluate(bombOwner,`(${picker}).selectedIndex=1;(${picker}).dispatchEvent(new Event('change'))`);
  }
  await click(bombOwner,suffix+'choose');
  await wait(bombOwner,ref('status')+"?.textContent.includes('Confirme os 25')");
  await navigate(target);
  await wait(target,visible(suffix+'pass'));
  await click(target,suffix+'pass');
  if(sonar){
   await wait(target,visible('lobby-3x3-sonar-list'));
   await navigate(target);
   await wait(target,visible('lobby-3x3-sonar-list'));
   await click(target,'lobby-3x3-sonar-list');
   await wait(target,visible('lobby-3x3-sonar-choose'));
   assert.deepEqual(await evaluate(target,`[...document.getElementById('lobby-3x3-sonar-choice').options].map(o=>o.textContent)`),
    ['Vento Forte · custo 1 · slot 3']);
   await click(target,'lobby-3x3-sonar-choose');
   await wait(target,"document.getElementById('lobby-3x3-sonar-search-history')?.textContent.includes('Vento Forte')");
   await navigate(bombOwner);
   await wait(bombOwner,ref('status')+"?.textContent.includes('40 → 15 HP')");
   assert.equal(await evaluate(bombOwner,visible('lobby-3x3-sonar-list')),false);
   assert.equal(await evaluate(bombOwner,"document.getElementById('lobby-3x3-sonar-search-history').textContent.includes('Vento Forte')"),false);
  }else{
   await wait(target,ref('status')+"?.textContent.includes('Empate')");
   await navigate(bombOwner);
   await wait(bombOwner,ref('status')+"?.textContent.includes('Empate')");
  }
  if(borrowed||acid||fire||vine||sonar||hands||fallen){
   const text=fallen?(fallenAttackId==='113'?'PURGATÓRIO':'ESQUELETO')
    :hands?(handsAttackId==='111'?'MÃO ELETRÔNICA':'MÃO MÃO'):sonar?'SONAR':vine?'Armadilha de Vinha':fire?'Fogo Primordial 2.0':acid?'Ácido Gástrico':borrowedReflection?'a reflexão de Duardin':'carta original devolvida';
   const knockout="document.getElementById('lobby-3x3-knockout-history')?.textContent.includes("+JSON.stringify(text)+")";
   await Promise.all([wait(guest,knockout),wait(host,knockout)]);
  }
  assert.deepEqual(mutations,[
   ...(borrowed?['chaotic_settle_preview_3x3_duardin_borrowed_105_base']:[]),
   ...(acid?['chaotic_apply_preview_3x3_training_acid_101']:[]),
   ...(fire?['chaotic_preview_duardin_104_protection','chaotic_apply_preview_3x3_training_fire_104']:[]),
   ...(vine?['chaotic_preview_duardin_107_protection','chaotic_apply_preview_3x3_training_vine_107']:[]),
   ...(sonar?['chaotic_preview_duardin_110_protection','chaotic_apply_preview_3x3_training_sonar_110']:[]),
   ...(hands?['chaotic_preview_duardin_attack_lock_protection','chaotic_apply_preview_3x3_training_attack_lock']:[]),
   ...(fallen?['chaotic_preview_duardin_fallen_allies_protection','chaotic_apply_preview_3x3_training_fallen_allies']:[]),
   'chaotic_target_preview_3x3_bomb_205','chaotic_respond_preview_3x3_bomb_205',
   ...(sonar?['chaotic_resolve_preview_3x3_sonar_search']:[])
  ]);
  assert.equal(psql(`select count(*) from chaotic_internal.duardin_3x3_bomb_205_pending
   where lobby_id=${sqlText(lobby)} and owner_id=${sqlText(users[bombOwner.side])} and reflection_origin=${reflection||borrowedReflection}
     and (borrowed_custody_id is not null)=${borrowed} and hp_after=${sonar?15:0};`),'1');
  assert.deepEqual(browserErrors,[]);
  console.log(sonar?'PASS: two Chromium sessions recovered the Bomb and resumed the private SONAR search in the same turn.'
   :'PASS: two Chromium sessions recovered the Bomb and saw the same draw in scenario '+scenario+'.');
 }else if(scenario==='combat'){
  await wait(guest,visible(suffix+'reserve'));
  await wait(host,visible('lobby-turns')+' && '+ref('')+'?.hidden');
  assert.equal(mutations.length,0);
  assert.equal(await evaluate(guest,visible('lobby-3x3-defense-pass')),false);
  await click(guest,suffix+'reserve');
  await wait(guest,ref('status')+"?.textContent.includes('preparada')");
  await navigate(guest);
  await wait(guest,ref('status')+"?.textContent.includes('preparada')");
  await wait(guest,visible('lobby-3x3-defense-pass'));
  await click(guest,'lobby-3x3-defense-pass');
  await wait(guest,'Boolean('+refuse+')');
  await evaluate(guest,refuse+'.click()');
  await wait(guest,"document.getElementById('lobby-notice')?.textContent.includes('Reação Duardin reservada')");
  await navigate(host);
  await wait(host,visible('lobby-3x3-training-damage'));
  await click(host,'lobby-3x3-training-damage');
  await wait(host,ref('status')+"?.textContent.includes('escolher o alvo')");
  assert.equal(await evaluate(host,visible('lobby-turn-pass')),false);
  await navigate(guest);
  await wait(guest,visible(suffix+'targeting'));
  const picker=ref('target');
  assert.deepEqual(await evaluate(guest,`[...(${picker}).options].map(o=>o.textContent)`),
   ['Selecione um campeão','Equipe adversária · c4']);
  await evaluate(guest,`(${picker}).selectedIndex=1;(${picker}).dispatchEvent(new Event('change'))`);
  await click(guest,suffix+'choose');
  await wait(guest,ref('status')+"?.textContent.includes('Aguardando a resposta')");
  await navigate(host);
  await wait(host,visible(suffix+'protect'));
  assert.equal(await evaluate(host,ref('pass')+'.textContent'),'Recusar proteção');
  await click(host,suffix+'protect');
  await wait(host,ref('status')+"?.textContent.includes('Você venceu')");
  await navigate(guest);
  await wait(guest,ref('status')+"?.textContent.includes('adversário venceu')");
  assert.deepEqual(mutations,[
   'chaotic_reserve_preview_3x3_bomb_205','chaotic_target_preview_3x3_bomb_205','chaotic_respond_preview_3x3_bomb_205'
  ]);
  assert.equal(psql(`select remaining_tokens from public.chaotic_preview_3x3_allies
   where lobby_id=${sqlText(lobby)} and actor_id=${sqlText(users.host)} and position=4;`),'1');
  assert.deepEqual(browserErrors,[]);
  console.log('PASS: two isolated Chromium sessions restored the private Bomb reservation, target, protection and final receipt.');
 }
}finally{
 if(chrome&&chrome.exitCode===null){chrome.kill();await once(chrome,'exit');}
 server.close();
 try{
  psql(`begin;
delete from public.chaotic_preview_3x3_attack_spends where lobby_id=:'lobby';
delete from public.chaotic_lobbies where id=:'lobby';
delete from auth.users where id in (:'host',:'guest');
commit;`,pgVars);
 }finally{
  docker(['exec',container,'rm','-rf','--',fixtureDir]);
  rmSync(profile,{recursive:true,force:true});
 }
}
