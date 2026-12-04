import test from 'node:test';
import assert from 'node:assert/strict';
import {createLocalReactionEngine} from '../cards-development/duardin-local.mjs';
function fixture(choice='duardin_proteger'){
 const board={'jog-c1':{nome:'Duardin',dono:'jogador',hpAtual:40,fichasHabilidade:2,revelada:true},'jog-c2':{nome:'Johnes',dono:'jogador',hpAtual:30,revelada:true},'op-c1':{nome:'Frador',dono:'oponente',hpAtual:50,revelada:true}};
 let asked=0,blocked=false;
 const engine=createLocalReactionEngine({readBoard:()=>board,readBlocked:()=>blocked,choose:async()=>{asked++;return choice;}});
 const event={id:'a',targetId:'jog-c1',sourceId:'op-c1',amount:20,kind:'combat'};
 return {board,engine,event,asked:()=>asked,block:()=>blocked=true};
}
test('protection settles one token and zero damage, duplicate event cannot charge twice',async()=>{const f=fixture();const p=f.engine.react(f.event);assert.equal(p,f.engine.react(f.event));const r=await p;assert.equal(r.incomingDamage,0);assert.equal(f.board['jog-c1'].fichasHabilidade,1);assert.deepEqual(await f.engine.react(f.event),r);assert.equal(f.asked(),1);assert.equal(f.board['jog-c1'].fichasHabilidade,1);});
test('counterattack spends two, retains incoming and doubles damage',async()=>{const f=fixture('duardin_refletir');const r=await f.engine.react(f.event);assert.equal(r.incomingDamage,20);assert.equal(r.reflectedEvent.amount,40);assert.equal(r.reflectedEvent.targetId,'op-c1');assert.equal(f.board['jog-c1'].fichasHabilidade,0);});
test('ally can be protected',async()=>{const f=fixture();const r=await f.engine.react({...f.event,targetId:'jog-c2'});assert.equal(r.incomingDamage,0);});
test('poison cannot be reflected',async()=>{const f=fixture('duardin_refletir');const r=await f.engine.react({...f.event,kind:'poison',sourceId:null});assert.equal(r.incomingDamage,20);assert.equal(f.board['jog-c1'].fichasHabilidade,2);});
test('decline keeps original damage and tokens',async()=>{const f=fixture(null);const r=await f.engine.react(f.event);assert.equal(r.incomingDamage,20);assert.equal(f.board['jog-c1'].fichasHabilidade,2);});
test('cannot protect enemy',()=>{const f=fixture();assert.equal(f.engine.react({...f.event,targetId:'op-c1'}),null);});
test('block before choosing makes no reaction',()=>{const f=fixture();f.block();assert.equal(f.engine.react(f.event),null);});
test('tokens revalidated at settlement',async()=>{const f=fixture();const p=f.engine.react(f.event);f.board['jog-c1'].fichasHabilidade=0;assert.equal((await p).incomingDamage,20);});
test('replacement target cannot inherit reaction',async()=>{const f=fixture();const p=f.engine.react({...f.event,targetId:'jog-c2'});f.board['jog-c2']={...f.board['jog-c2']};assert.equal((await p).incomingDamage,20);assert.equal(f.board['jog-c1'].fichasHabilidade,2);});

test('concurrent damage presents one prompt at a time, revalidating tokens before the next',async()=>{
 const f=fixture(); let release,started=0;
 const engine=createLocalReactionEngine({readBoard:()=>f.board,readBlocked:()=>false,choose:async ctx=>{
  started++;
  if(started===1) return new Promise(resolve=>release=resolve);
  assert.equal(ctx.champion.tokens,1);
  return 'duardin_proteger';
 }});
 const a=engine.react(f.event),b=engine.react({...f.event,id:'b',targetId:'jog-c2'});
 await Promise.resolve(); assert.equal(started,1);
 release('duardin_proteger'); assert.equal((await a).incomingDamage,0);
 assert.equal((await b).incomingDamage,0);assert.equal(started,2);
 assert.equal(f.board['jog-c1'].fichasHabilidade,0);
});
test('queued reaction automatically declines after prior reflection spends both tokens',async()=>{
 const f=fixture();let count=0;
 const engine=createLocalReactionEngine({readBoard:()=>f.board,readBlocked:()=>false,choose:async()=>{count++;return 'duardin_refletir';}});
 const first=engine.react(f.event),second=engine.react({...f.event,id:'b'});
 assert.equal((await first).reflectedEvent.amount,40);assert.equal((await second).incomingDamage,20);
 assert.equal(count,1);assert.equal(f.board['jog-c1'].fichasHabilidade,0);
});
