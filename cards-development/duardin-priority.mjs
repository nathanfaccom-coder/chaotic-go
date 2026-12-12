// Staging UI for server-owned 3x3 damage reactions.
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
 if(selected==='pass'){
  const receipt=await rpc('chaotic_preview_duardin_105_decline',args);
  requireCurrent();
  if(receipt?.turn_no!==turnNo||receipt.status!=='declined')throw Error('Recibo de recusa do Duardin inválido.');
  return {handled:true,declined:true};
 }
 if(!options.some(o=>o.id===selected))throw Error('Escolha não autorizada pelo servidor.');
 const receipt=await rpc('chaotic_preview_duardin_105_choose',{...args,p_choice:selected});
 requireCurrent();
 if(receipt?.turn_no!==turnNo||receipt.choice!==selected||receipt.settled!==false
 ||receipt.reserved_cost!==abilities[selected].cost)throw Error('Recibo Duardin inválido.');
 return {handled:true,receipt};
}
async function runOptionalPriority({rpc,choose,requireCurrent,lobbyId,turnNo},method,validDamage,reflected,dieMultiplier=0){
 const args={p_lobby_id:lobbyId,p_expected_turn:turnNo};
 requireCurrent();
 const data=await rpc(method,args);
 requireCurrent();
 if(data?.turn_no!==turnNo)throw Error('Resposta da proteção fora do turno.');
 if(data.status==='unavailable')return {handled:false};
 const supportedChoices=reflected?['duardin_proteger','pass']:['duardin_proteger','duardin_refletir','pass'];
 if(data.status==='chosen'&&supportedChoices.includes(data.choice))return {handled:true,receipt:data};
 const invalidRoll=dieMultiplier>0&&(![1,2,3,4,5,6].includes(data.fire_die_roll)
  ||data.raw_damage!==dieMultiplier*data.fire_die_roll);
 if(data.status!=='awaiting_choice'||!validDamage.includes(data.raw_damage)||![4,5,6].includes(data.target_slot)
  ||!Number.isInteger(data.tokens)||data.tokens<(dieMultiplier===5?0:1)||data.tokens>20||invalidRoll)
  throw Error('Dados da proteção Duardin inválidos.');
 const options=data.tokens===0?[]:[{
  id:'duardin_proteger',...abilities.duardin_proteger,
  description:reflected?'Anula apenas o dano refletido.':'Anula o dano deste ataque.'
 }];
 if(data.reflect_available===true){
  if(reflected||data.tokens<2)throw Error('Dados do contra-ataque Duardin inválidos.');
  options.push({id:'duardin_refletir',...abilities.duardin_refletir});
 }
 const selected=await choose({options,tokens:data.tokens,damage:data.raw_damage,targetSlot:data.target_slot,
  reflected,die:dieMultiplier>0?data.fire_die_roll:undefined});
 requireCurrent();
 if(selected===null)return {handled:true,cancelled:true};
 if(selected!=='pass'&&!options.some(option=>option.id===selected))
  throw Error('Escolha inválida para esta reação.');
 const receipt=await rpc(method,{...args,p_choice:selected});
 requireCurrent();
 if(receipt?.status!=='chosen'||receipt.turn_no!==turnNo||receipt.choice!==selected)
  throw Error('Recibo de proteção Duardin inválido.');
 return {handled:true,receipt};
}
// A cancelled reflection dialog leaves the attack unresolved for retry.
export async function runDuardin105Reflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_105_reflection',[10],true);
 return !result.cancelled;
}
export function runDuardin101Priority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_101_protection',[10,15,20],false);
}
export async function runDuardin101Reflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_101_reflection',[20,30,40],true);
 return !result.cancelled;
}
export function runDuardin104Priority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_104_protection',[5,10,15,20,25,30],false,5);
}
export async function runDuardin104Reflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_104_reflection',[10,20,30,40,50,60],true,10);
 return !result.cancelled;
}
export function runDuardin107Priority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_107_protection',[5,10],false);
}
export async function runDuardin107Reflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_107_reflection',[10,20],true);
 return !result.cancelled;
}
export function runDuardin110Priority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_110_protection',[10,20],false);
}
export async function runDuardin110Reflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_110_reflection',[20,40],true);
 return !result.cancelled;
}
export function runDuardinAttackLockPriority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_attack_lock_protection',[5,10],false);
}
export async function runDuardinAttackLockReflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_attack_lock_reflection',[10,20],true);
 return !result.cancelled;
}
export function runDuardin106Priority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_fallen_allies_protection',[15],false);
}
export async function runDuardin106Reflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_fallen_allies_reflection',[30],true);
 return !result.cancelled;
}
export function runDuardinFallenAlliesPriority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_fallen_allies_protection',[5,10,15,20],false);
}
export async function runDuardinFallenAlliesReflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_fallen_allies_reflection',[10,20,30,40],true);
 return !result.cancelled;
}
export function runDuardinBorrowed105Priority(args){
 return runOptionalPriority(args,'chaotic_preview_duardin_borrowed_105_protection',[5],false);
}
export async function runDuardinBorrowed105Reflection(args){
 const result=await runOptionalPriority(args,'chaotic_preview_duardin_borrowed_105_reflection',[10],true);
 return !result.cancelled;
}
export async function runDuardin106PoisonTurn({rpc,choose,requireCurrent,lobbyId,turnNo,mode="3x3"}){
 const args={p_lobby_id:lobbyId,p_expected_turn:turnNo};
 requireCurrent();
 const duel=mode==="1x1";
 const quote=await rpc(duel?'chaotic_preview_duardin_1x1_viper_turn':'chaotic_preview_duardin_106_poison',args);
 requireCurrent();
 const slots=quote?.target_slots,allowedSlots=duel?[6]:[4,5,6];
 if(quote?.turn_no!==turnNo||quote.damage!==5||!Array.isArray(slots)
 ||slots.some(slot=>!allowedSlots.includes(slot))||new Set(slots).size!==slots.length
 ||!Number.isInteger(quote.tokens)||quote.tokens<0||quote.tokens>20)
  throw Error('Dados do dano de veneno inválidos.');
 const choices={};
 let tokens=quote.tokens;
 if(tokens>0){
  const options=[{id:'duardin_proteger',...abilities.duardin_proteger,
   description:'Anula o dano deste turno e mantém o veneno.'}];
  for(const targetSlot of slots){
   const selected=tokens>0?await choose({options,tokens,damage:5,targetSlot,poison:true}):'pass';
   requireCurrent();
   if(selected===null)return null;
   if(selected!=='duardin_proteger'&&selected!=='pass')throw Error('Escolha inválida contra o veneno.');
   choices[targetSlot]=selected;
   if(selected==='duardin_proteger')tokens--;
  }
 }
 return rpc('chaotic_pass_turn_with_duardin_106',{...args,p_choices:choices});
}
export function showDuardin105Choice(doc,{options,tokens,damage,targetSlot,reflected=false,die,poison=false}){
 return new Promise(resolve=>{
  const overlay=doc.createElement('div');overlay.className='modal-overlay';
  overlay.style.cssText='position:fixed;inset:0;z-index:10000001;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,.88)';
  const panel=doc.createElement('section');
  panel.setAttribute('role','dialog');panel.setAttribute('aria-modal','true');
  panel.setAttribute('aria-label','Escolher habilidade de Duardin');
  panel.style.cssText='display:flex;flex-direction:column;gap:12px;background:#18212b;color:white;padding:18px;border-radius:12px;width:min(90vw,360px);max-height:85vh;overflow:auto';
  const title=doc.createElement('h3');
  title.textContent=poison?'Duardin — dano de veneno':reflected?'Duardin — dano refletido':'Duardin — reação ao dano';
  panel.append(title);
  const details=doc.createElement('p');
  details.textContent=(die?'Dado: '+die+' · ':'')+'Dano: '+damage+' · Alvo c'+targetSlot+' · Fichas: '+tokens;
  panel.append(details);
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
