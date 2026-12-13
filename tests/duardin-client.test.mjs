import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {activateDuardinClient} from '../cards-development/duardin-client.mjs';

const paths=['script.js','supabase-game-bridge.js','chaotic-lobby.js'];
const flags=new Set(paths.flatMap(path=>readFileSync(new URL('../'+path,import.meta.url),'utf8')
 .match(/CHAOTIC_DUARDIN_[A-Z0-9_]+_STAGING/g)??[]));
assert.ok(flags.size>0);

test('the authenticated Duardin protocol activates every client consumer',async()=>{
 const client={rpc:async(name)=>{
  assert.equal(name,'chaotic_get_duardin_client_capabilities');
  return {data:{protocol:1,explicit_defense_1x1:true},error:null};
 }};
 assert.equal(await activateDuardinClient(client),true);
 for(const flag of flags)assert.equal(globalThis[flag],true,flag);
 assert.equal(await activateDuardinClient({rpc:async()=>({data:{protocol:1}})}),true);
 assert.equal(globalThis.CHAOTIC_DUARDIN_1X1_STAGING,true);
 assert.equal(globalThis.CHAOTIC_DUARDIN_1X1_EXPLICIT_DEFENSE_STAGING,false);
});

test('legacy, invalid and failed responses leave the client on legacy RPCs',async()=>{
 for(const rpc of [
  async()=>({error:{code:'PGRST202'}}),
  async()=>({data:{protocol:2}}),
  async()=>({data:{protocol:'1'}}),
  async()=>{throw Error('network offline');}
 ]){
  assert.equal(await activateDuardinClient({rpc}),false);
  for(const flag of flags)assert.equal(globalThis[flag],false,flag);
 }
});

test('a stalled protocol request cannot hold up the legacy boot or activate it later',async()=>{
 let finish;
 const result=new Promise(resolve=>{finish=resolve;});
 assert.equal(await activateDuardinClient({rpc:()=>result},5),false);
 finish({data:{protocol:1}});
 await result;
 for(const flag of flags)assert.equal(globalThis[flag],false,flag);
});
