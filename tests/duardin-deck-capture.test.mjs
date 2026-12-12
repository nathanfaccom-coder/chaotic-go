import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';
const source=await readFile(new URL('../script.js',import.meta.url),'utf8');
const start=source.indexOf('function classeCanonicaCriatura(');
const end=source.indexOf('function gerarDNA(',start);
const classify=vm.runInNewContext(source.slice(start,end)+'\nclasseCanonicaCriatura');
const cards=[{nome:'Duardin',tipoClasse:'Líder'},{nome:'Johnes',tipoClasse:'Subordinado'}];
test('canonical leader detection works with old copies and catalog typeClasse',()=>{
 assert.equal(classify({nome:'Duardin',tipo:'Subordinado'},cards),'lider');
 assert.equal(classify({nome:'Duardin'},cards),'lider');
 assert.equal(classify({nome:'Duardin',tipoClasse:'Líder'},[]),'lider');
 assert.equal(classify({nome:'Johnes',tipo:'Líder'},cards),'subordinado');
 assert.equal(classify({nome:'Other'},[]),'subordinado');
});
test('all three deck leader checks use the same canonical class helper',()=>{
 assert.equal((source.match(/let t = classeCanonicaCriatura\(c, /g)||[]).length,3);
});
test('Duardin bypasses the legacy capture while unavailable catalog cards stay blocked',()=>{
 assert.match(source,/function iniciarMinigame\(monstro\) \{\s*if \(monstro\?\.id === 17\) \{\s*void iniciarMinigameDuardin/);
 assert.match(source,/if \(!monstro \|\| monstro.disponivelCaptura === false\) return/);
 assert.match(source,/if \(!dados \|\| dados.id === 17 \|\| dados.disponivelCaptura === false\) return/);
 assert.match(source,/if \(monstroAtual\?\.id === 17\) \{\s*void guardarDuardin/);
 assert.match(source,/if \(!monstroAtual \|\| monstroAtual.disponivelCaptura === false\)/);
});
