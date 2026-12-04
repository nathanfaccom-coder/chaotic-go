import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
const source=await readFile(new URL('../card-stats-alignment.js',import.meta.url),'utf8');
test('Duardin calibration stays inside each approved cell; another card resets all overrides',()=>{
 const stats=Object.fromEntries(['stat-coragem','stat-poder','stat-sabedoria','stat-velocidade','stat-energia'].map(id=>[id,{style:{}}]));
 let load;
 const rect={left:0,top:0,width:1086,height:1448};
 const img={complete:true,naturalWidth:1086,naturalHeight:1448,src:'cartas/criaturas/azul/duardin.png',getClientRects:()=>[rect],getBoundingClientRect:()=>rect,addEventListener:(name,fn)=>{if(name==='load')load=fn;}};
 const layer={style:{setProperty(){}}},container={offsetWidth:1086,offsetHeight:1448,getClientRects:()=>[rect],getBoundingClientRect:()=>rect};
 const document={readyState:'complete',getElementById:id=>id==='imagem-detalhe'?img:id==='camada-stats'?layer:stats[id],querySelector:()=>container};
 vm.runInNewContext(source,{document,window:{addEventListener(){}},getComputedStyle:()=>({objectFit:'contain',objectPosition:'50% 50%'}),requestAnimationFrame:f=>f()});
 for(const [i,id] of Object.keys(stats).entries()){
  const x=parseFloat(stats[id].style.left)*10.86,y=parseFloat(stats[id].style.top)*14.48;
  if(i<4){assert.ok(x>112&&x<174);assert.ok(y>903+i*93&&y<994+i*93);}
  else {assert.ok(x>838&&x<1060);assert.ok(y>1295&&y<1418);}
 }
 img.src='cartas/criaturas/azul/johnes.jpg';load();
 for(const n of Object.values(stats)){assert.equal(n.style.left,'');assert.equal(n.style.top,'');}
});
