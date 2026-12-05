import test from 'node:test';
import assert from 'node:assert/strict';
import {createLocalReactionEngine,chooseLocalOpponentReaction} from '../cards-development/duardin-local.mjs';
function fixture(blockedSide=null){
 const board={d:{nome:'Duardin',dono:'oponente',hpAtual:40,fichasHabilidade:2,revelada:true},a:{nome:'Johnes',dono:'oponente',hpAtual:20,revelada:true},s:{nome:'Johnes',dono:'jogador',hpAtual:10,revelada:true}};
 const engine=createLocalReactionEngine({readBoard:()=>board,readBlocked:(_,side)=>side===blockedSide,choose:chooseLocalOpponentReaction});
 return {board,engine};
}
test('opponent protects ally without player input',async()=>{const {board,engine}=fixture();const r=await engine.react({id:1,targetId:'a',sourceId:'s',amount:5,kind:'combat'});assert.equal(r.incomingDamage,0);assert.equal(board.d.fichasHabilidade,1);});
test('opponent reflects nonlethal combat to defeat attacker',async()=>{const {board,engine}=fixture();const r=await engine.react({id:1,targetId:'d',sourceId:'s',amount:5,kind:'combat'});assert.equal(r.reflectedEvent.amount,10);assert.equal(board.d.fichasHabilidade,0);});
test('opponent suppression is independent of player suppression',async()=>{const e={id:1,targetId:'a',sourceId:'s',amount:5,kind:'combat'};assert.equal(fixture('oponente').engine.react(e),null);assert.equal((await fixture('jogador').engine.react(e)).incomingDamage,0);});
test('opponent protects itself instead of lethal retaliation',async()=>{const {engine}=fixture();assert.equal((await engine.react({id:1,targetId:'d',sourceId:'s',amount:40,kind:'combat'})).incomingDamage,0);});
