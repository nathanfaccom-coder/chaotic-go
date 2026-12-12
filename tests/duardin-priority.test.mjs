import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizeDuardinOptions,runDuardin105Priority,runDuardin105Reflection,runDuardinBorrowed105Priority,runDuardinBorrowed105Reflection,runDuardin106Priority,runDuardin106Reflection,runDuardin106PoisonTurn,runDuardin101Priority,runDuardin101Reflection,runDuardin104Priority,runDuardin104Reflection,runDuardin107Priority,runDuardin107Reflection,runDuardin110Priority,runDuardin110Reflection,runDuardinAttackLockPriority,runDuardinAttackLockReflection,runDuardinFallenAlliesPriority,runDuardinFallenAlliesReflection} from '../cards-development/duardin-priority.mjs';
const data={supported:true,raw_damage:5,target_slot:4,tokens:2,options:[
{id:'duardin_proteger',cost:1},{id:'duardin_refletir',cost:2}]};
function fixture(selection='duardin_refletir',response=data){
 let calls=[],checks=0;
 return {calls,checks:()=>checks,args:{lobbyId:'room',turnNo:3,
 requireCurrent:()=>{checks++;},
 choose:async()=>selection,
 rpc:async(name,args)=>{calls.push([name,args]);return name.endsWith('_options')?response:
 name.endsWith('_decline')?{turn_no:3,status:'declined'}:
 {turn_no:3,choice:args.p_choice,reserved_cost:args.p_choice==='duardin_proteger'?1:2,settled:false};}}};
}
test('server controls the allowed choices and costs',()=>assert.deepEqual(normalizeDuardinOptions(data).map(x=>[x.id,x.cost]),[['duardin_proteger',1],['duardin_refletir',2]]));
test('reject unknown or tampered choice',()=>assert.throws(()=>normalizeDuardinOptions({...data,options:[{id:'toString',cost:1}]})));
test('reject incorrect cost or insufficient tokens',()=>{assert.throws(()=>normalizeDuardinOptions({...data,options:[{id:'duardin_refletir',cost:1}]}));assert.throws(()=>normalizeDuardinOptions({...data,tokens:1}));});
test('duplicate options rejected',()=>assert.throws(()=>normalizeDuardinOptions({...data,options:[data.options[0],data.options[0]]})));
test('reflection only sends identity of chosen ability, not damage or cost',async()=>{const f=fixture();const r=await runDuardin105Priority(f.args);assert.equal(r.handled,true);assert.equal(r.receipt.reserved_cost,2);assert.deepEqual(f.calls[1][1],{p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_refletir'});assert.equal(f.checks(),4);});
test('the eligible defender explicitly declines through the dedicated RPC',async()=>{
 const f=fixture('pass');
 assert.deepEqual(await runDuardin105Priority(f.args),{handled:true,declined:true});
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_105_decline',{p_lobby_id:'room',p_expected_turn:3}]);
});
test('cancel does not pass or reserve',async()=>{const f=fixture(null);assert.deepEqual(await runDuardin105Priority(f.args),{handled:true,cancelled:true});assert.equal(f.calls.length,1);});
test('no eligible choice preserves normal defense flow',async()=>{const f=fixture('duardin_refletir',{supported:false,options:[]});assert.deepEqual(await runDuardin105Priority(f.args),{handled:false});assert.equal(f.calls.length,1);});
test('forged selection not sent to server',async()=>{const f=fixture('duardin_refletir',{...data,tokens:1,options:[data.options[0]]});await assert.rejects(()=>runDuardin105Priority(f.args));assert.equal(f.calls.length,1);});
test('stale turn during choice does not reserve',async()=>{const f=fixture();let count=0;f.args.requireCurrent=()=>{if(++count===3)throw Error('stale');};await assert.rejects(()=>runDuardin105Priority(f.args));assert.equal(f.calls.length,1);});
test('server failure does not silently pass',async()=>{const f=fixture();f.args.rpc=async()=>{throw Error('offline');};await assert.rejects(()=>runDuardin105Priority(f.args));});
test('receipt from wrong turn is rejected',async()=>{const f=fixture();const original=f.args.rpc;f.args.rpc=async(name,args)=>name.endsWith('_options')?original(name,args):{turn_no:4,choice:'duardin_refletir',reserved_cost:2,settled:false};await assert.rejects(()=>runDuardin105Priority(f.args));});


function reflectionFixture(selection,status='awaiting_choice'){
 const calls=[],choices=[];
 const args={lobbyId:'room',turnNo:3,requireCurrent:()=>{},
  choose:async context=>{choices.push(context);return selection;},
  rpc:async (name,params)=>{
   calls.push([name,params]);
   return params.p_choice
    ?{status:'chosen',turn_no:3,choice:params.p_choice}
    :{status,turn_no:3,choice:'duardin_proteger',raw_damage:10,target_slot:4,tokens:1};
  }};
 return {args,calls,choices};
}
test('reflected damage offers protection only and reserves no client-supplied damage',async()=>{
 const f=reflectionFixture('duardin_proteger');
 assert.equal(await runDuardin105Reflection(f.args),true);
 assert.deepEqual(f.choices[0].options.map(x=>[x.id,x.cost]),[['duardin_proteger',1]]);
 assert.equal(f.choices[0].reflected,true);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_105_reflection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_proteger'
 }]);
});
test('reflected damage needs an explicit pass and closing the dialog leaves it pending',async()=>{
 const pass=reflectionFixture('pass');
 assert.equal(await runDuardin105Reflection(pass.args),true);
 assert.equal(pass.calls[1][1].p_choice,'pass');
 const cancel=reflectionFixture(null);
 assert.equal(await runDuardin105Reflection(cancel.args),false);
 assert.equal(cancel.calls.length,1);
});
test('an ineligible champion or a reconnected choice needs no second dialog',async()=>{
 for(const status of ['unavailable','chosen']){
  const f=reflectionFixture(undefined,status);
  assert.equal(await runDuardin105Reflection(f.args),true);
  assert.equal(f.choices.length,0);
  assert.equal(f.calls.length,1);
 }
});
test('reflected damage rejects another reflection and ignores a stale decision',async()=>{
 const recursive=reflectionFixture('duardin_refletir');
 await assert.rejects(()=>runDuardin105Reflection(recursive.args),/Escolha inválida/);
 assert.equal(recursive.calls.length,1);
 const stale=reflectionFixture('duardin_proteger');
 let checks=0;
 stale.args.requireCurrent=()=>{if(++checks===3)throw Error('stale');};
 await assert.rejects(()=>runDuardin105Reflection(stale.args),/stale/);
 assert.equal(stale.calls.length,1);
});


test('Acid 101 offers only protection for the quoted native elemental total',async()=>{
 for(const amount of [10,15,20]){
  const f=reflectionFixture('duardin_proteger');
  const rpc=f.args.rpc;
  f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:amount});
  const result=await runDuardin101Priority(f.args);
  assert.equal(result.receipt.choice,'duardin_proteger');
  assert.equal(f.choices[0].damage,amount);
  assert.equal(f.choices[0].reflected,false);
  assert.deepEqual(f.choices[0].options.map(x=>[x.id,x.cost]),[['duardin_proteger',1]]);
  assert.deepEqual(f.calls[1],['chaotic_preview_duardin_101_protection',{
   p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_proteger'
  }]);
 }
});
test('Acid 101 sends explicit passes and leaves a closed dialog pending',async()=>{
 const pass=reflectionFixture('pass');
 assert.equal((await runDuardin101Priority(pass.args)).receipt.choice,'pass');
 assert.equal(pass.calls[1][1].p_choice,'pass');
 const cancel=reflectionFixture(null);
 assert.deepEqual(await runDuardin101Priority(cancel.args),{handled:true,cancelled:true});
 assert.equal(cancel.calls.length,1);
});
test('Acid 101 rejects invalid server damage and unauthorized client choices',async()=>{
 const tampered=reflectionFixture('duardin_proteger');
 const rpc=tampered.args.rpc;
 tampered.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:35});
 await assert.rejects(()=>runDuardin101Priority(tampered.args),/Dados da proteção/);
 assert.equal(tampered.choices.length,0);
 const reflect=reflectionFixture('duardin_refletir');
 await assert.rejects(()=>runDuardin101Priority(reflect.args),/Escolha inválida/);
 assert.equal(reflect.calls.length,1);
});


test('Acid 101 includes reflection only when the server offers it and verifies the receipt',async()=>{
 const f=reflectionFixture('duardin_refletir');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:15,tokens:2,reflect_available:true});
 const result=await runDuardin101Priority(f.args);
 assert.equal(result.receipt.choice,'duardin_refletir');
 assert.deepEqual(f.choices[0].options.map(option=>[option.id,option.cost]),
  [['duardin_proteger',1],['duardin_refletir',2]]);
 assert.equal(f.calls[1][1].p_choice,'duardin_refletir');
});
test('Acid 101 reflected elemental damage can only be protected or taken',async()=>{
 const f=reflectionFixture('duardin_proteger');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:30});
 assert.equal(await runDuardin101Reflection(f.args),true);
 assert.equal(f.choices[0].damage,30);
 assert.equal(f.choices[0].reflected,true);
 assert.deepEqual(f.choices[0].options.map(option=>[option.id,option.cost]),[['duardin_proteger',1]]);
 assert.equal(f.calls[1][0],'chaotic_preview_duardin_101_reflection');
 const invalid=reflectionFixture('duardin_refletir');
 const invalidRpc=invalid.args.rpc;
 invalid.args.rpc=async(method,args)=>({...await invalidRpc(method,args),raw_damage:30,reflect_available:true,tokens:2});
 await assert.rejects(()=>runDuardin101Reflection(invalid.args),/contra-ataque/);
 assert.equal(invalid.choices.length,0);
});


test('Fire 104 shows the frozen die and sends only the selected ability',async()=>{
 const f=reflectionFixture('duardin_refletir');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:30,tokens:2,
  fire_die_roll:6,reflect_available:true});
 assert.equal((await runDuardin104Priority(f.args)).receipt.choice,'duardin_refletir');
 assert.equal(f.choices[0].die,6);
 assert.equal(f.choices[0].damage,30);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_104_protection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_refletir'
 }]);
});

test('Fire 104 accepts an explicit pass after the quote loses its last token',async()=>{
 const f=reflectionFixture('pass');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:5,tokens:0,fire_die_roll:1});
 assert.equal((await runDuardin104Priority(f.args)).receipt.choice,'pass');
 assert.deepEqual(f.choices[0].options,[]);
});

test('Fire 104 checks reflected damage against the same die and prevents a second reflection',async()=>{
 const f=reflectionFixture('duardin_proteger');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:60,fire_die_roll:6});
 assert.equal(await runDuardin104Reflection(f.args),true);
 assert.deepEqual(f.choices[0].options.map(o=>o.id),['duardin_proteger']);
 assert.equal(f.calls[1][0],'chaotic_preview_duardin_104_reflection');
 const inconsistent=reflectionFixture('pass');
 const reply=inconsistent.args.rpc;
 inconsistent.args.rpc=async(method,args)=>({...await reply(method,args),raw_damage:60,fire_die_roll:5});
 await assert.rejects(()=>runDuardin104Reflection(inconsistent.args),/Dados da proteção/);
 assert.equal(inconsistent.choices.length,0);
});


test('Vine 107 offers protection or reflection for the native Earth total',async()=>{
 const f=reflectionFixture('duardin_refletir');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:10,tokens:2,reflect_available:true});
 assert.equal((await runDuardin107Priority(f.args)).receipt.choice,'duardin_refletir');
 assert.equal(f.choices[0].damage,10);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_107_protection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_refletir'
 }]);
});

test('Reflected Vine 107 damage offers protection only and keeps an explicit pass',async()=>{
 const f=reflectionFixture('pass');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:20});
 assert.equal(await runDuardin107Reflection(f.args),true);
 assert.deepEqual(f.choices[0].options.map(o=>o.id),['duardin_proteger']);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_107_reflection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'pass'
 }]);
 const invalid=reflectionFixture('duardin_proteger');
 const reply=invalid.args.rpc;
 invalid.args.rpc=async(method,args)=>({...await reply(method,args),raw_damage:15});
 await assert.rejects(()=>runDuardin107Reflection(invalid.args),/Dados da proteção/);
 assert.equal(invalid.choices.length,0);
});


test('SONAR skips the Duardin dialog when immunity or zero elements make the attack harmless',async()=>{
 const f=reflectionFixture('duardin_proteger','unavailable');
 assert.deepEqual(await runDuardin110Priority(f.args),{handled:false});
 assert.equal(f.choices.length,0);
 assert.equal(f.calls.length,1);
});

test('SONAR sends a protection choice for validated natural damage',async()=>{
 const f=reflectionFixture('duardin_proteger');
 assert.equal((await runDuardin110Priority(f.args)).receipt.choice,'duardin_proteger');
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_110_protection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_proteger'
 }]);
});

test('SONAR reflection exposes only protection and rejects invalid reflected damage',async()=>{
 const f=reflectionFixture('pass');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:20});
 assert.equal(await runDuardin110Reflection(f.args),true);
 assert.deepEqual(f.choices[0].options.map(o=>o.id),['duardin_proteger']);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_110_reflection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'pass'
 }]);
 const invalid=reflectionFixture('duardin_proteger');
 await assert.rejects(()=>runDuardin110Reflection(invalid.args),/Dados da proteção/);
 assert.equal(invalid.choices.length,0);
});


test('the native 111 and 112 damage values share the Duardin defense workflow',async()=>{
 for(const damage of [10,5]){
  const f=reflectionFixture('duardin_proteger');
  const rpc=f.args.rpc;
  f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:damage});
  assert.equal((await runDuardinAttackLockPriority(f.args)).receipt.choice,'duardin_proteger');
  assert.equal(f.choices[0].damage,damage);
  assert.deepEqual(f.calls[1],['chaotic_preview_duardin_attack_lock_protection',{
   p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_proteger'
  }]);
 }
});

test('reflection from 111 and 112 permits protection or an explicit pass',async()=>{
 for(const damage of [20,10]){
  const f=reflectionFixture('pass');
  const rpc=f.args.rpc;
  f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:damage});
  assert.equal(await runDuardinAttackLockReflection(f.args),true);
  assert.deepEqual(f.choices[0].options.map(option=>option.id),['duardin_proteger']);
  assert.deepEqual(f.calls[1],['chaotic_preview_duardin_attack_lock_reflection',{
   p_lobby_id:'room',p_expected_turn:3,p_choice:'pass'
  }]);
 }
});


test('a zero-damage PURGATÓRIO leaves the Duardin menu closed',async()=>{
 const f=reflectionFixture('duardin_proteger','unavailable');
 assert.deepEqual(await runDuardinFallenAlliesPriority(f.args),{handled:false});
 assert.equal(f.choices.length,0);
 assert.equal(f.calls.length,1);
});

test('conditional attacks use the quoted total and send only the ability decision',async()=>{
 for(const damage of [5,10,15,20]){
  const f=reflectionFixture('duardin_proteger');
  const rpc=f.args.rpc;
  f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:damage});
  assert.equal((await runDuardinFallenAlliesPriority(f.args)).receipt.choice,'duardin_proteger');
  assert.equal(f.choices[0].damage,damage);
  assert.deepEqual(f.calls[1],['chaotic_preview_duardin_fallen_allies_protection',{
   p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_proteger'
  }]);
 }
});

test('the highest ESQUELETO reflection opens protection only',async()=>{
 const f=reflectionFixture('pass');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:40});
 assert.equal(await runDuardinFallenAlliesReflection(f.args),true);
 assert.deepEqual(f.choices[0].options.map(option=>option.id),['duardin_proteger']);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_fallen_allies_reflection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'pass'
 }]);
});


test('Viper opens a choice for exactly 15 combat damage and reserves pass',async()=>{
 const f=reflectionFixture('pass');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:15,tokens:2,reflect_available:true});
 assert.equal((await runDuardin106Priority(f.args)).receipt.choice,'pass');
 assert.deepEqual(f.choices[0].options.map(option=>option.id),['duardin_proteger','duardin_refletir']);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_fallen_allies_protection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'pass'
 }]);
});

test('the double Viper hit can only be protected and an incorrect quote fails before choosing',async()=>{
 const f=reflectionFixture('duardin_proteger');
 const rpc=f.args.rpc;
 let rawDamage=25;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:rawDamage});
 await assert.rejects(runDuardin106Reflection(f.args),/Dados da proteção/);
 assert.equal(f.choices.length,0);
 rawDamage=30;
 assert.equal(await runDuardin106Reflection(f.args),true);
 assert.equal(f.choices[0].damage,30);
 assert.deepEqual(f.choices[0].options.map(option=>option.id),['duardin_proteger']);
 assert.deepEqual(f.calls[2],['chaotic_preview_duardin_fallen_allies_reflection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_proteger'
 }]);
});


function poisonTurnFixture(selection,quote={turn_no:3,damage:5,tokens:1,target_slots:[4,5]}){
 const calls=[],windows=[];
 return {calls,windows,args:{lobbyId:'room',turnNo:3,requireCurrent(){},
  choose:async offer=>{windows.push(offer);return selection;},
  rpc:async(method,args)=>{calls.push([method,args]);return method.includes('preview')?quote:{turn_no:4};}
 }};
}

test('Viper turn offers protection only and spends at most the quoted token budget',async()=>{
 const f=poisonTurnFixture('duardin_proteger');
 assert.equal((await runDuardin106PoisonTurn(f.args)).turn_no,4);
 assert.equal(f.windows.length,1);
 assert.deepEqual(f.windows[0].options.map(option=>option.id),['duardin_proteger']);
 assert.equal(f.windows[0].poison,true);
 assert.deepEqual(f.calls[1],['chaotic_pass_turn_with_duardin_106',{
  p_lobby_id:'room',p_expected_turn:3,p_choices:{4:'duardin_proteger',5:'pass'}
 }]);
});

test('closing a poison choice leaves the turn and previous choices unsettled',async()=>{
 const f=poisonTurnFixture(null);
 f.args.choose=async({targetSlot})=>targetSlot===4?'pass':null;
 assert.equal(await runDuardin106PoisonTurn(f.args),null);
 assert.equal(f.calls.length,1);
});

test('Viper turn without tokens sends no choice and forged reflection is rejected',async()=>{
 const unprotected=poisonTurnFixture(null,{turn_no:3,damage:5,tokens:0,target_slots:[4]});
 await runDuardin106PoisonTurn(unprotected.args);
 assert.equal(unprotected.windows.length,0);
 assert.deepEqual(unprotected.calls[1][1].p_choices,{});
 const forged=poisonTurnFixture('duardin_refletir');
 await assert.rejects(runDuardin106PoisonTurn(forged.args),/Escolha inválida/);
 assert.equal(forged.calls.length,1);
});

test('the borrowed Vento Forte can reserve protection, reflection or an explicit pass',async()=>{
 const f=reflectionFixture('duardin_refletir');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:5,tokens:2,reflect_available:true});
 assert.equal((await runDuardinBorrowed105Priority(f.args)).receipt.choice,'duardin_refletir');
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_borrowed_105_protection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_refletir'
 }]);
 f.args.choose=async()=>null;
 assert.equal((await runDuardinBorrowed105Priority(f.args)).cancelled,true);
});

test('borrowed reflection offers only protection before settlement',async()=>{
 const f=reflectionFixture('duardin_proteger');
 const rpc=f.args.rpc;
 f.args.rpc=async(method,args)=>({...await rpc(method,args),raw_damage:10});
 assert.equal(await runDuardinBorrowed105Reflection(f.args),true);
 assert.deepEqual(f.choices[0].options.map(option=>option.id),['duardin_proteger']);
 assert.deepEqual(f.calls[1],['chaotic_preview_duardin_borrowed_105_reflection',{
  p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_proteger'
 }]);
});

test('Viper 1x1 quotes only the duel slot and reserves an explicit protection',async()=>{
 const f=poisonTurnFixture('duardin_proteger',{turn_no:3,damage:5,tokens:1,target_slots:[6]});
 await runDuardin106PoisonTurn({...f.args,mode:'1x1'});
 assert.equal(f.calls[0][0],'chaotic_preview_duardin_1x1_viper_turn');
 assert.equal(f.windows[0].targetSlot,6);
 assert.deepEqual(f.calls[1],['chaotic_pass_turn_with_duardin_106',{
  p_lobby_id:'room',p_expected_turn:3,p_choices:{6:'duardin_proteger'}
 }]);
 const forged=poisonTurnFixture('pass',{turn_no:3,damage:5,tokens:1,target_slots:[4]});
 await assert.rejects(runDuardin106PoisonTurn({...forged.args,mode:'1x1'}),/Dados do dano/);
 assert.equal(forged.calls.length,1);
});
