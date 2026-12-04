import test from 'node:test';
import assert from 'node:assert/strict';
import {singleFlight,battleOutcomePresentation} from '../cards-development/duardin-local.mjs';
test('a second end-turn request cannot repeat poison while a reaction is pending',async()=>{
 let calls=0,release;
 const finishTurn=singleFlight(async()=>{calls++;await new Promise(r=>release=r);return calls;});
 const a=finishTurn(),b=finishTurn();
 assert.equal(a,b);await Promise.resolve();assert.equal(calls,1);release();
 assert.equal(await a,1);
 const c=finishTurn();await Promise.resolve();assert.equal(calls,2);release();assert.equal(await c,2);
});
test('singleFlight releases a failed action for retry',async()=>{
 let calls=0;const run=singleFlight(async()=>{if(++calls===1)throw Error('test');return calls;});
 await assert.rejects(()=>run());assert.equal(await run(),2);
});
test('simultaneous defeat shows draw, not loss',()=>{assert.equal(battleOutcomePresentation('empate').titulo,'EMPATE!');assert.equal(battleOutcomePresentation('jogador').titulo,'VITÓRIA!');assert.equal(battleOutcomePresentation('oponente').titulo,'DERROTA!');});
