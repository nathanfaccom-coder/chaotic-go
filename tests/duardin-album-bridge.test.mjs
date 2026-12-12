import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';

const source=readFileSync(new URL('../supabase-game-bridge.js',import.meta.url),'utf8')
 .replace(/^export /gm,'');
const capture={id:'duardin-fixture',nome:'Duardin'};
const previous={id:10,nome:'Johnes',favorito:false};
const changed={...previous,favorito:true};

test('a staged legacy save notifies album watchers with the reconciled server value',async()=>{
 let stored=[previous,capture];
 let submitted;
 const client={
  from(table){
   assert.equal(table,'chaotic_game_nodes');
   return {
    update(patch){submitted=patch.data;stored=[...submitted,capture];return this;},
    eq(){return this;},
    select(columns){return columns==='node_path'?Promise.resolve({data:[{node_path:'album'}]}):this;},
    async maybeSingle(){return {data:{data:stored}};}
   };
  }
 };
 const context={
  window:{ChaoticAuth:{getClient:()=>client},ChaoticAuthUser:{id:'owner'},CHAOTIC_DUARDIN_CAPTURE_STAGING:true},
  console
 };
 const {db,ref,onValue,set}=runInNewContext(source+'\n({db,ref,onValue,set});',context);
 const target=ref(db,'jogadores/owner/album');
 const observed=[];
 const stop=onValue(target,snapshot=>observed.push(snapshot.val()));
 try {
  await set(target,[changed]);
  assert.deepEqual(JSON.parse(JSON.stringify(submitted)),[changed]);
  assert.deepEqual(JSON.parse(JSON.stringify(observed.at(-1))),[changed,capture]);
 } finally {
  stop();
 }
});
