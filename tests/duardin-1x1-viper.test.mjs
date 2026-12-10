import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const drome=readFileSync(new URL('../chaotic-lobby.js',import.meta.url),'utf8');
const refresh=drome.slice(drome.indexOf('  async function refreshHpLedger()'),drome.indexOf('  async function refreshEffectCandidates()'));

function fixture({staging=true,poison=[],stillCurrent=true,viperTurns=false,status='active',result=null}={}){
 const nodes=new Map();
 const calls=[];
 let checks=0;
 const context={
  room:{id:'room',mode:'1x1',host_id:'host',guest_id:'guest'},
  match:{turn_no:3,status},
  userId:'guest',
  viewGeneration:1,
  CHAOTIC_DUARDIN_1X1_VIPER_STAGING:staging,
  CHAOTIC_DUARDIN_1X1_VIPER_TURN_STAGING:viperTurns,
  rpc:async(method,args)=>{calls.push({method,lobby:args.p_lobby_id});return result;},
  hpWallets:[],
  hpEvents:[],
  duardin1x1Reaction:null,
  isActionContextCurrent:()=>++checks<3||stillCurrent,
  updateClashUI:()=>{},
  $:id=>{
   if(!nodes.has(id))nodes.set(id,{hidden:true,textContent:''});
   return nodes.get(id);
  },
  api:{from(table){
   const request={table,filters:[]};
   calls.push(request);
   const rows=table==='chaotic_preview_hp_wallets'
    ?[{actor_id:'guest',creature_instance_id:'guest-unit',hp_max:70,hp_remaining:55}]
    :table==='chaotic_preview_1x1_viper_statuses'?poison:[];
   return {
    select(fields){request.fields=fields;return this;},
    eq(field,value){request.filters.push([field,value]);return this;},
    order(){return this;},
    async limit(){return {data:rows};}
   };
  }}
 };
 return {calls,nodes,refresh:()=>vm.runInNewContext(refresh+'\nrefreshHpLedger()',context)};
}

test('the 1x1 HP ledger displays only the current victim instance and identifies the source turn',async()=>{
 const f=fixture({poison:[{source_turn:3}]});
 await f.refresh();
 const panel=f.nodes.get('lobby-hp-viper-status');
 assert.equal(panel.hidden,false);
 assert.match(panel.textContent,/Veneno incurável.*turno 3.*desativado/);
 assert.deepEqual(f.calls.at(-1),{
  table:'chaotic_preview_1x1_viper_statuses',fields:'source_turn',
  filters:[['lobby_id','room'],['victim_id','guest'],['victim_creature_instance_id','guest-unit']]
 });
});

test('no Viper message appears without a receipt, after switching rooms, or with the pilot disabled',async()=>{
 for(const options of [{},{poison:[{source_turn:3}],stillCurrent:false},{staging:false}]){
  const f=fixture(options);
  await f.refresh();
  assert.equal(f.nodes.get('lobby-hp-viper-status').hidden,true);
  if(options.staging===false)assert.equal(f.calls.length,2);
  else assert.equal(f.calls.at(-1).table,'chaotic_preview_1x1_viper_statuses');
 }
});

test('the periodic pilot advertises five HP only when enabled for the living victim',async()=>{
 const f=fixture({staging:false,viperTurns:true,poison:[{source_turn:3}]});
 await f.refresh();
 assert.match(f.nodes.get('lobby-hp-viper-status').textContent,/5 de dano no fim do próprio turno/);
});

test('finished training shows a poison knockout from the member-scoped result',async()=>{
 const f=fixture({viperTurns:true,status:'finished',result:{winner_id:'host'}});
 await f.refresh();
 const panel=f.nodes.get('lobby-hp-viper-status');
 assert.equal(panel.hidden,false);
 assert.match(panel.textContent,/nocauteado pelo veneno.*adversário venceu/);
 assert.deepEqual(f.calls.at(-1),{method:'chaotic_get_preview_1x1_viper_result',lobby:'room'});
});
