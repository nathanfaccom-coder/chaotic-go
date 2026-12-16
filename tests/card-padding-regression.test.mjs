import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
const source=await readFile(new URL('../card-stats-alignment.js',import.meta.url),'utf8');
test('card overlay excludes asymmetric image padding at 2x viewport scale',()=>{
 const style={setProperty(){}};
 const image={complete:true,naturalWidth:200,naturalHeight:300,getClientRects:()=>[1],getBoundingClientRect:()=>({left:20,top:40,width:440,height:660}),addEventListener(){}};
 const container={offsetWidth:300,offsetHeight:400,getClientRects:()=>[1],getBoundingClientRect:()=>({left:0,top:0,width:600,height:800})};
 const layer={style};
 const document={readyState:'complete',getElementById:id=>id==='imagem-detalhe'?image:id==='camada-stats'?layer:null,querySelector:()=>container};
 vm.runInNewContext(source,{document,window:{addEventListener(){}},requestAnimationFrame:fn=>fn(),getComputedStyle:el=>el===image?{paddingLeft:'5px',paddingRight:'15px',paddingTop:'10px',paddingBottom:'20px',objectFit:'contain',objectPosition:'50% 50%'}:{}});
 assert.equal(style.left,'15px');
 assert.equal(style.top,'30px');
 assert.equal(style.width,'200px');
 assert.equal(style.height,'300px');
 assert.equal(style.visibility,'visible');
});
