import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const drome=readFileSync(new URL('../chaotic-lobby.js',import.meta.url),'utf8');
const source=drome.slice(drome.indexOf('  function currentBomb205()'),drome.indexOf('  async function refreshEffectCandidates()'));
const pending={status:'awaiting_target',turn_no:3,owner_id:'guest',target_id:'host',hp_before:25};
const selecting={...pending,status:'awaiting_choice'};
const draw={...pending,status:'settled',hp_after:0,draw:true};

function fixture({userId,receipt=pending,reply=selecting,enabled=true}={}){
 const nodes=new Map();
 const calls=[];
 let refreshes=0;
 const context={
  room:{id:'room',mode:'1x1',host_id:'host',guest_id:'guest',status:'ready',
   expires_at:new Date(Date.now()+60_000).toISOString()},
  match:{turn_no:3,status:'active'},viewGeneration:1,userId,
  CHAOTIC_DUARDIN_1X1_BOMB_205_STAGING:enabled,bomb205State:null,
  hpWallets:[],hpEvents:[],duardin1x1Reaction:null,
  isActionContextCurrent:(id,turn,view)=>context.room.id===id&&context.match.turn_no===turn&&context.viewGeneration===view,
  api:{from(){return {select(){return this;},eq(){return this;},order(){return this;},async limit(){return {data:[]};}};}},
  async rpc(method,args){
   calls.push({method,args:{...args}});
   if(method==='chaotic_get_preview_1x1_bomb_205')return receipt;
   return typeof reply==='function'?reply(context):reply;
  },
  $:id=>{
   if(!nodes.has(id))nodes.set(id,{hidden:true,textContent:''});
   return nodes.get(id);
  },
  updateClashUI(){},
  updateMatchUI(){},
  async refreshRoom(){refreshes++;context.match.status='finished';}
 };
 const run=command=>vm.runInNewContext(source+'\n'+command,context);
 return {context,calls,read:()=>run('refreshHpLedger()'),choice:name=>run('respondBomb205('+JSON.stringify(name)+')'),
  button:which=>context.$('lobby-hp-bomb-205-'+which),refreshes:()=>refreshes};
}

test('only the revealed equipment owner can confirm the living opponent as the target',async()=>{
 const owner=fixture({userId:'guest'});
 await owner.read();
 assert.equal(owner.button('target').hidden,false);
 assert.equal(owner.button('protect').hidden,true);
 await owner.choice('target');
 assert.deepEqual(owner.calls.at(-1),{
  method:'chaotic_respond_preview_1x1_bomb_205',
  args:{p_lobby_id:'room',p_expected_turn:3,p_choice:'target',p_target_id:'host'}
 });
 assert.equal(owner.button('target').hidden,true);
 assert.match(owner.button('status').textContent,/Aguardando a escolha de Duardin/);

 const target=fixture({userId:'host'});
 await target.read();
 assert.equal(target.button('target').hidden,true);
 await target.choice('target');
 assert.equal(target.calls.length,1);
});

test('reconnection restores the explicit protection or refusal and renders the server draw',async()=>{
 const target=fixture({userId:'host',receipt:selecting,reply:draw});
 await target.read();
 assert.equal(target.button('target').hidden,true);
 assert.equal(target.button('protect').hidden,false);
 assert.equal(target.button('pass').hidden,false);
 await target.choice('duardin_refletir');
 assert.equal(target.calls.length,1);
 await target.choice('pass');
 assert.deepEqual(target.calls.at(-1).args,{p_lobby_id:'room',p_expected_turn:3,p_choice:'pass',p_target_id:null});
 assert.equal(target.refreshes(),1);
 assert.equal(target.button('protect').hidden,true);
 assert.equal(target.button('pass').hidden,true);
 assert.match(target.button('status').textContent,/25 → 0 HP.*Empate/);
});

test('the staged panel ignores a late choice response from another view and stays hidden when disabled',async()=>{
 const disabled=fixture({userId:'guest',enabled:false});
 await disabled.read();
 assert.equal(disabled.calls.length,0);
 assert.equal(disabled.button('status').hidden,true);

 const stale=fixture({userId:'host',receipt:selecting,reply:context=>{
  context.viewGeneration++;
  return draw;
 }});
 await stale.read();
 await stale.choice('duardin_proteger');
 assert.equal(stale.refreshes(),0);
 assert.doesNotMatch(stale.button('status').textContent,/Empate/);
});
