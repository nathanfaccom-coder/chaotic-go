import {eligibleDamageReactions,planDamageReaction,mountDamageReactionMenu} from './duardin.mjs?v=release-134';
// Adaptador para treino local; servidor autoritativo não deve confiar nele.
export function snapshotCreature(id,c) {
  return c?{id,catalogId:c.nome==='Duardin'?17:null,controller:c.dono,hp:Number(c.hpAtual),tokens:Number(c.fichasHabilidade),revealed:c.revelada===true&&!c.morrendo}:null;
}
export function contextForLocalDamage({event,board,blocked=false}) {
  const target=snapshotCreature(event.targetId,board[event.targetId]);
  if(!['jogador','oponente'].includes(target?.controller))return null;
  const attacker=snapshotCreature(event.sourceId,board[event.sourceId]);
  const leader=Object.entries(board).find(([id,c])=>c?.nome==='Duardin'&&c.dono===target.controller&&eligibleDamageReactions({event,champion:snapshotCreature(id,c),target,attacker,blocked}).length);
  return leader?{event,champion:snapshotCreature(leader[0],leader[1]),target,attacker,blocked}:null;
}
export function createLocalReactionEngine({readBoard,readBlocked,choose,onError=()=>{}}) {
  const settled=new Map(),pending=new Map();
  let queue=Promise.resolve();
  function react(event) {
    if(settled.has(event.id)) {
      const result=settled.get(event.id);
      return result===null?null:Promise.resolve(result);
    }
    if(pending.has(event.id))return pending.get(event.id);
    const before=readBoard(),original=contextForLocalDamage({event,board:before,blocked:readBlocked(event, snapshotCreature(event.targetId, before[event.targetId])?.controller)});
    if(!original){settled.set(event.id,null);return null;}
    const leader=before[original.champion.id],target=before[event.targetId],source=before[event.sourceId];
    const normal={eventId:event.id,incomingDamage:event.amount,reflectedEvent:null,tokenCost:0};
    const readCurrent=()=>{
      const board=readBoard(),current=contextForLocalDamage({event,board,blocked:readBlocked(event, snapshotCreature(event.targetId, board[event.targetId])?.controller)});
      return current&&current.champion.id===original.champion.id&&board[current.champion.id]===leader&&board[event.targetId]===target&&board[event.sourceId]===source ? current:null;
    };
    const work=queue.then(()=>{
      const current=readCurrent();
      return current?choose(current):null;
    }).then(choice=>{
      const board=readBoard(),current=readCurrent();
      let result=normal;
      if(choice&&current&&current.champion.id===original.champion.id&&board[current.champion.id]===leader&&board[event.targetId]===target&&board[event.sourceId]===source) {
        try{result=planDamageReaction(current,choice);leader.fichasHabilidade=result.tokensAfter;}catch(err){onError(err);}
      }
      settled.set(event.id,result);return result;
    }).catch(err=>{onError(err);settled.set(event.id,normal);return normal;}).finally(()=>pending.delete(event.id));
    queue=work.then(()=>undefined,()=>undefined);
    pending.set(event.id,work);return work;
  }
  return {react};
}
// Deterministic local AI: preserve a living ally, or retaliate if it can defeat the attacker without dying.
export function chooseLocalOpponentReaction(context) {
  const options=eligibleDamageReactions(context);
  const has=id=>options.some(x=>x.id===id);
  if(has('duardin_refletir') && context.event.amount<context.target.hp &&
     context.event.amount*2>=context.attacker.hp) return 'duardin_refletir';
  return has('duardin_proteger')?'duardin_proteger':null;
}
export function showLocalReactionDialog(doc,context) {
  return new Promise(resolve=>{
    const overlay=doc.createElement('div');overlay.className='modal-overlay';overlay.id='overlay-duardin-reaction';
    overlay.style.cssText='z-index:10000001;display:flex;align-items:center;justify-content:center;background:rgba(0,0,0,.9)';
    const panel=doc.createElement('div');panel.className='modal-content-fichas';panel.style.cssText='max-width:min(90vw,340px);max-height:85vh;overflow:auto;text-align:center;padding:18px';
    overlay.append(panel);doc.body.append(overlay);
    let finished=false;
    const finish=choice=>{if(finished)return;finished=true;overlay.remove();resolve(choice)};
    const menu=mountDamageReactionMenu(panel,context,finish);
    if(!menu){finish(null);return;}
    menu.style.cssText='display:flex;flex-direction:column;gap:12px';
    overlay.addEventListener('click',e=>{if(e.target===overlay)finish(null)});
  });
}

/** Coalesce overlapping asynchronous calls; a declined/failed action can be retried. */
export function singleFlight(fn) {
  let pending=null;
  return function(...args) {
    if(pending) return pending;
    const current=Promise.resolve().then(()=>fn.apply(this,args));
    pending=current;
    const clear=()=>{if(pending===current)pending=null;};
    current.then(clear,clear);
    return current;
  };
}
/** The existing engine can produce a genuine draw after simultaneous knockouts. */
export function battleOutcomePresentation(winner) {
  if(winner==='empate')return {cor:'#d6ab43',titulo:'EMPATE!',subtitulo:'AMBOS OS EXÉRCITOS FORAM DESTRUÍDOS.'};
  if(winner==='jogador')return {cor:'#4CAF50',titulo:'VITÓRIA!',subtitulo:'O DROME É SEU.'};
  return {cor:'#e53935',titulo:'DERROTA!',subtitulo:'VOCÊ FOI DESTRUÍDO.'};
}
