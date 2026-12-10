// Staging UI for the server-owned Vento Forte priority pilot.
const abilities=Object.freeze({
 duardin_proteger:{cost:1,label:'Proteção',description:'Anula o dano deste ataque ao campeão aliado.'},
 duardin_refletir:{cost:2,label:'Contra-ataque',description:'Duardin recebe o dano original e devolve o dobro ao atacante.'}
});
export function normalizeDuardinOptions(data){
 if(data?.supported===false&&Array.isArray(data.options)&&data.options.length===0)return [];
 if(data?.supported!==true)throw Error('Dados da reação Duardin inválidos.');
 if(data.raw_damage!==5||!Number.isInteger(data.tokens)||data.tokens<1||data.tokens>20
 ||![4,5,6].includes(data.target_slot)||!Array.isArray(data.options)
 ||!data.options.some(o=>o?.id==='duardin_proteger'))
 throw Error('Dados da reação Duardin inválidos.');
 const seen=new Set();
 return data.options.map(o=>{
  if(typeof o?.id!=='string')throw Error('Opção de reação Duardin inválida.');
  const expected=abilities[o.id];
  if(!Object.hasOwn(abilities,o?.id)||o.cost!==expected.cost||seen.has(o.id)||o.cost>data.tokens)
   throw Error('Opção de reação Duardin inválida.');
  seen.add(o.id);return {id:o.id,...expected};
 });
}
export async function runDuardin105Priority({rpc,choose,requireCurrent,lobbyId,turnNo}){
 const args={p_lobby_id:lobbyId,p_expected_turn:turnNo};
 requireCurrent();
 const data=await rpc('chaotic_preview_duardin_105_options',args);
 requireCurrent();
 const options=normalizeDuardinOptions(data);
 if(!options.length)return {handled:false};
 const selected=await choose({options,tokens:data.tokens,damage:data.raw_damage,targetSlot:data.target_slot});
 requireCurrent();
 if(selected===null)return {handled:true,cancelled:true};
 if(selected==='pass')return {handled:false};
 if(!options.some(o=>o.id===selected))throw Error('Escolha não autorizada pelo servidor.');
 const receipt=await rpc('chaotic_preview_duardin_105_choose',{...args,p_choice:selected});
 requireCurrent();
 if(receipt?.turn_no!==turnNo||receipt.choice!==selected||receipt.settled!==false
 ||receipt.reserved_cost!==abilities[selected].cost)throw Error('Recibo Duardin inválido.');
 return {handled:true,receipt};
}
// Returns false only when the player closes a pending dialog. Cancel must
// leave the attack unresolved so the same choice is available on retry.
export async function runDuardin105Reflection({rpc,choose,requireCurrent,lobbyId,turnNo}){
 const method='chaotic_preview_duardin_105_reflection';
 const args={p_lobby_id:lobbyId,p_expected_turn:turnNo};
 requireCurrent();
 const data=await rpc(method,args);
 requireCurrent();
 if(data?.turn_no!==turnNo)throw Error('Resposta à reflexão fora do turno.');
 if(data.status==='unavailable')return true;
 if(data.status==='chosen'&&['duardin_proteger','pass'].includes(data.choice))return true;
 if(data.status!=='awaiting_choice'||data.raw_damage!==10||![4,5,6].includes(data.target_slot)
  ||!Number.isInteger(data.tokens)||data.tokens<1||data.tokens>20)
  throw Error('Dados da proteção contra reflexão inválidos.');
 const selected=await choose({options:[{
  id:'duardin_proteger',cost:1,label:'Proteção',description:'Anula apenas o dano refletido.'
 }],tokens:data.tokens,damage:data.raw_damage,targetSlot:data.target_slot,reflected:true});
 requireCurrent();
 if(selected===null)return false;
 if(!['duardin_proteger','pass'].includes(selected))throw Error('Escolha inválida para dano refletido.');
 const receipt=await rpc(method,{...args,p_choice:selected});
 requireCurrent();
 if(receipt?.status!=='chosen'||receipt.turn_no!==turnNo||receipt.choice!==selected)
  throw Error('Recibo de proteção contra reflexão inválido.');
 return true;
}
export function showDuardin105Choice(doc,{options,tokens,damage,targetSlot,reflected=false}){
 return new Promise(resolve=>{
  const overlay=doc.createElement('div');overlay.className='modal-overlay';
  overlay.style.cssText='position:fixed;inset:0;z-index:10000001;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,.88)';
  const panel=doc.createElement('section');
  panel.setAttribute('role','dialog');panel.setAttribute('aria-modal','true');
  panel.setAttribute('aria-label','Escolher habilidade de Duardin');
  panel.style.cssText='display:flex;flex-direction:column;gap:12px;background:#18212b;color:white;padding:18px;border-radius:12px;width:min(90vw,360px);max-height:85vh;overflow:auto';
  const title=doc.createElement('h3');
  title.textContent=reflected?'Duardin — dano refletido':'Duardin — reação ao dano';
  panel.append(title);
  const details=doc.createElement('p');details.textContent='Dano: '+damage+' · Alvo c'+targetSlot+' · Fichas: '+tokens;panel.append(details);
  let finished=false;
  const finish=value=>{if(finished)return;finished=true;overlay.remove();resolve(value);};
  const add=(label,value,description)=>{
   const b=doc.createElement('button');b.type='button';b.className='btn-acao-modal';b.textContent=label;
   b.style.cssText='padding:12px;white-space:normal';
   b.addEventListener('click',()=>finish(value));panel.append(b);
   if(description){const p=doc.createElement('small');p.textContent=description;panel.append(p);}
   return b;
  };
  for(const o of options)add(o.label+' — '+o.cost+' ficha'+(o.cost===1?'':'s'),o.id,o.description);
  add('Receber o dano normalmente','pass');
  const cancel=add('Voltar sem escolher',null);
  overlay.append(panel);doc.body.append(overlay);cancel.focus();
  overlay.addEventListener('keydown',e=>{if(e.key==='Escape'){e.preventDefault();finish(null);}});
  overlay.addEventListener('click',e=>{if(e.target===overlay)finish(null);});
 });
}
