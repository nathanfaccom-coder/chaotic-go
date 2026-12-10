import test from 'node:test';
import assert from 'node:assert/strict';
import {normalizeDuardinOptions,runDuardin105Priority,runDuardin105Reflection} from '../cards-development/duardin-priority.mjs';
const data={supported:true,raw_damage:5,target_slot:4,tokens:2,options:[
{id:'duardin_proteger',cost:1},{id:'duardin_refletir',cost:2}]};
function fixture(selection='duardin_refletir',response=data){
 let calls=[],checks=0;
 return {calls,checks:()=>checks,args:{lobbyId:'room',turnNo:3,
 requireCurrent:()=>{checks++;},
 choose:async()=>selection,
 rpc:async(name,args)=>{calls.push([name,args]);return name.endsWith('_options')?response:
 {turn_no:3,choice:args.p_choice,reserved_cost:args.p_choice==='duardin_proteger'?1:2,settled:false};}}};
}
test('server controls the allowed choices and costs',()=>assert.deepEqual(normalizeDuardinOptions(data).map(x=>[x.id,x.cost]),[['duardin_proteger',1],['duardin_refletir',2]]));
test('reject unknown or tampered choice',()=>assert.throws(()=>normalizeDuardinOptions({...data,options:[{id:'toString',cost:1}]})));
test('reject incorrect cost or insufficient tokens',()=>{assert.throws(()=>normalizeDuardinOptions({...data,options:[{id:'duardin_refletir',cost:1}]}));assert.throws(()=>normalizeDuardinOptions({...data,tokens:1}));});
test('duplicate options rejected',()=>assert.throws(()=>normalizeDuardinOptions({...data,options:[data.options[0],data.options[0]]})));
test('reflection only sends identity of chosen ability, not damage or cost',async()=>{const f=fixture();const r=await runDuardin105Priority(f.args);assert.equal(r.handled,true);assert.equal(r.receipt.reserved_cost,2);assert.deepEqual(f.calls[1][1],{p_lobby_id:'room',p_expected_turn:3,p_choice:'duardin_refletir'});assert.equal(f.checks(),4);});
test('pass returns to existing defense flow',async()=>{const f=fixture('pass');assert.deepEqual(await runDuardin105Priority(f.args),{handled:false});assert.equal(f.calls.length,1);});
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
