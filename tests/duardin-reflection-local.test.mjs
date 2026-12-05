import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {createLocalReactionEngine} from '../cards-development/duardin-local.mjs';
const source=await readFile(new URL('../batalha.js',import.meta.url),'utf8');
const start=source.indexOf('async function aplicarReflexoDuardinLocal(');
const end=source.indexOf('function setarCriaturaNoSlot',start);
function fixture(protect,replace=false){
 const board={a:{nome:'Duardin',dono:'jogador',hpAtual:30,fichasHabilidade:2,revelada:true},b:{nome:'Duardin',dono:'oponente',hpAtual:30,fichasHabilidade:2,revelada:true}};
 const deaths=[];let calls=0;
 const engine=createLocalReactionEngine({readBoard:()=>board,readBlocked:()=>false,choose:async ctx=>{calls++;if(replace)board.b={...board.b};return protect?'duardin_proteger':null;}});
 const window={resolverReacaoDanoLocal:(targetId,amount,kind,sourceId)=>engine.react({id:'reflection',targetId,amount,kind,sourceId}),mostrarMensagemScanner:()=>{},encerrarCombateMorte:id=>deaths.push(id)};
 const apply=new Function('window','obterCriaturaNoSlot','setTimeout',source.slice(start,end)+';return aplicarReflexoDuardinLocal;')(window,id=>board[id],fn=>fn());
 return {board,deaths,apply,calls:()=>calls};
}
const result={reflectedEvent:{targetId:'b',sourceId:'a',amount:40}};
test('reflected damage can be protected once',async()=>{const f=fixture(true);await f.apply(result);assert.equal(f.board.b.hpAtual,30);assert.equal(f.board.b.fichasHabilidade,1);assert.equal(f.calls(),1);assert.equal(f.deaths.length,0);});
test('declined protection preserves lethal reflection',async()=>{const f=fixture(false);await f.apply(result);assert.equal(f.board.b.hpAtual,0);assert.equal(f.board.b.fichasHabilidade,2);assert.equal(f.deaths[0],'b');});
test('replacement target is not damaged',async()=>{const f=fixture(true,true);await f.apply(result);assert.equal(f.board.b.hpAtual,30);assert.equal(f.board.b.fichasHabilidade,2);});
