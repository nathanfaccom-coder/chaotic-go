import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import vm from 'node:vm';

const drome=readFileSync(new URL('../chaotic-lobby.js',import.meta.url),'utf8');
const start=drome.indexOf('  function bomb205Enabled3x3()');
const functions=drome.slice(start,drome.indexOf('  function update3x3UI()',start));
const base={turn_no:7,blast_no:1,owner_id:'guest'};
const choose={...base,status:'awaiting_target',candidates:[{actor_id:'host',slot:4},{actor_id:'guest',slot:5}]};
const respond={...base,status:'target_selected',target_id:'host',target_slot:4,can_pass:true,can_protect:true};

function fixture({userId='guest',read=()=>null,reply=async()=>null,enabled=true}={}){
 const nodes=new Map();
 const calls=[];
 const notes=[];
 let reloads=0;
 const $=id=>{
  if(!nodes.has(id))nodes.set(id,{
   hidden:true,disabled:false,textContent:'',value:'',dataset:{},options:[],
   replaceChildren(...items){this.options=items;},append(item){this.options.push(item);}
  });
  return nodes.get(id);
 };
 const context=vm.createContext({
  room:{id:'arena',mode:'3x3',host_id:'host',guest_id:'guest',status:'ready',
   expires_at:new Date(Date.now()+120_000).toISOString()},
  match:{turn_no:7,status:'active'},
  viewGeneration:1,userId,busy:false,bomb205State3x3:null,
  CHAOTIC_DUARDIN_106_STAGING:true,CHAOTIC_DUARDIN_3X3_BOMB_205_STAGING:enabled,
  $,document:{createElement:()=>({value:'',textContent:''})},
  note:(...args)=>notes.push(args),
  rpc:async(method,args)=>{
   calls.push({method,args:{...args}});
   return method==='chaotic_get_preview_3x3_bomb_205'?read():reply(method,{...args});
  },
  isActionContextCurrent:(id,turn,view)=>
   context.room.id===id&&context.match.turn_no===turn&&context.viewGeneration===view,
  refreshRoom:async()=>{reloads++;}
 });
 vm.runInContext(functions,context);
 return {context,calls,notes,refreshes:()=>reloads,node:part=>$('lobby-3x3-bomb-205'+(part?'-'+part:'')),
  refresh:()=>context.refreshBomb2053x3(context.room.id,context.match.turn_no,context.viewGeneration,
   (()=>{const {room,match,viewGeneration}=context;return ()=>context.isActionContextCurrent(room.id,match.turn_no,viewGeneration);})()),
  act:choice=>context.actOnBomb2053x3(choice)
 };
}

test('a reconnected defender gets the private reservation and sends it only after an explicit action',async()=>{
 let receipt={status:'awaiting_reservation',turn_no:7,equipment_instance_id:'original-205',hp_bonus:5};
 const f=fixture({read:()=>receipt});
 await f.refresh();
 assert.equal(f.node('reserve').hidden,false);
 assert.equal(f.calls.length,1);
 await f.act('reserve');
 assert.deepEqual(f.calls.at(-1),{
  method:'chaotic_reserve_preview_3x3_bomb_205',
  args:{p_lobby_id:'arena',p_expected_turn:7,p_equipment_instance_id:'original-205'}
 });
 assert.equal(f.refreshes(),1);
 receipt={...receipt,status:'reserved'};
 await f.refresh();
 assert.equal(f.node('reserve').hidden,true);
 assert.match(f.node('status').textContent,/preparada.*Víbora/);
});

test('the owner can choose a living ally or opponent and a second blast clears the previous selection',async()=>{
 let receipt=choose;
 const f=fixture({read:()=>receipt});
 await f.refresh();
 assert.equal(f.node('targeting').hidden,false);
 assert.equal(f.node('choose').disabled,true);
 assert.deepEqual(f.node('target').options.map(x=>x.textContent),
  ['Selecione um campeão','Equipe adversária · c4','Sua equipe · c5']);
 await f.act('target');
 assert.equal(f.calls.length,1);
 f.node('target').value='guest/5';
 await f.refresh();
 assert.equal(f.node('target').value,'guest/5');
 await f.act('target');
 assert.deepEqual(f.calls.at(-1),{method:'chaotic_target_preview_3x3_bomb_205',
  args:{p_lobby_id:'arena',p_expected_turn:7,p_blast_no:1,p_target_id:'guest',p_target_slot:5}});
 receipt={...receipt,blast_no:2};
 await f.refresh();
 assert.equal(f.node('target').value,'');
 assert.equal(f.node('choose').disabled,true);
 f.node('target').value='host/4';
 await f.act('target');
 assert.equal(f.calls.at(-1).args.p_blast_no,2);
});

test('two clients expose different choices and send no reaction while recovering a turn',async()=>{
 const owner=fixture({read:()=>({...respond,can_pass:false,can_protect:false})});
 const target=fixture({userId:'host',read:()=>respond});
 await Promise.all([owner.refresh(),target.refresh()]);
 assert.equal(owner.node('protect').hidden,true);
 assert.equal(owner.node('pass').hidden,true);
 assert.equal(target.node('protect').hidden,false);
 assert.equal(target.node('pass').textContent,'Recusar proteção');
 await owner.act('duardin_proteger');
 await target.act('duardin_refletir');
 assert.equal(owner.calls.length,1);
 assert.equal(target.calls.length,1);
 await target.act('duardin_proteger');
 assert.deepEqual(target.calls.at(-1),{method:'chaotic_respond_preview_3x3_bomb_205',
  args:{p_lobby_id:'arena',p_expected_turn:7,p_blast_no:1,p_choice:'duardin_proteger'}});
 assert.equal(target.refreshes(),1);
});

test('an unreadable or stale Bomb state cannot offer choices for a different view',async()=>{
 let release;
 const f=fixture({read:()=>new Promise(resolve=>{release=resolve;})});
 const pending=f.refresh();
 f.context.viewGeneration++;
 release(choose);
 await pending;
 await f.act('target');
 assert.equal(f.calls.length,1);
 assert.equal(f.node().hidden,true);
 assert.equal(f.context.currentBomb205Read3x3(),null);

 const failed=fixture({read:()=>{throw new Error('offline');}});
 await failed.refresh();
 assert.equal(failed.context.currentBomb205Read3x3(),null);
 assert.match(failed.notes[0][0],/offline/);

 const disabled=fixture({enabled:false,read:()=>choose});
 await disabled.refresh();
 await disabled.act('target');
 assert.equal(disabled.calls.length,1);
 assert.equal(disabled.node().hidden,true);
});

test('the final receipt is rendered after a reload, with the same result on both clients',async()=>{
 const settled={...base,status:'settled',target_id:'host',winner_id:'host',hp_before:25,hp_after:25,damage_prevented:25};
 for(const userId of ['host','guest']){
  const f=fixture({userId,read:()=>settled});
  f.context.match.status='finished';
  await f.refresh();
  assert.equal(f.node().hidden,false);
  assert.match(f.node('status').textContent,
   userId==='host'?/Duardin impediu 25 de dano.*Você venceu/:/Duardin impediu 25 de dano.*adversário venceu/);
  assert.equal(f.node('targeting').hidden,true);
  assert.equal(f.node('protect').hidden,true);
 }
});

test('the reconnected victim completes a paused pass without requesting the poison choice again',async()=>{
 const resolved={...base,status:'settled',hp_before:40,hp_after:15,resume_pass:true};
 const f=fixture({
  read:()=>resolved,
  reply:async()=>({turn_no:8,status:'active',current_player:'host'})
 });
 Object.assign(f.context,{
  action:fn=>fn(),
  require3x3Phase:async()=>({phase:'ready',turn_no:7}),
  requireActionContext:()=>{},
  updateMatchUI:()=>{},
  refreshHistory:async()=>{},
  CHAOTIC_DUARDIN_106_TURN_STAGING:true
 });
 f.context.match.current_player='guest';
 const first=drome.indexOf('    $("lobby-turn-pass").onclick');
 vm.runInContext(drome.slice(first,drome.indexOf('    $("lobby-turn-stop").onclick',first)),f.context);
 await f.refresh();
 assert.match(f.node('status').textContent,/Conclua a passagem do turno/);
 await f.context.$('lobby-turn-pass').onclick();
 assert.equal(f.calls.length,2);
 assert.deepEqual(f.calls.at(-1),{method:'chaotic_continue_preview_3x3_bomb_205_turn',
  args:{p_lobby_id:'arena',p_expected_turn:7}});
 assert.equal(f.context.match.turn_no,8);
});
