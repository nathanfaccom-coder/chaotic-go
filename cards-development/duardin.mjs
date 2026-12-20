// Preparação isolada: não ligar ao catálogo ativo sem integração transacional.
export const DUARDIN_DRAFT = {
  "id": 17,
  "nome": "Duardin",
  "tribo": "Azul",
  "tipoClasse": "Líder",
  "raridade": null,
  "elementos": [
    "Fogo",
    "Terra"
  ],
  "fichasHabilidade": 2,
  "temEfeito": true,
  "habilidades": [
    {
      "efeitoId": "duardin_proteger",
      "custoHabilidade": 1,
      "gatilho": "dano_aliado",
      "precisaAlvo": false
    },
    {
      "efeitoId": "duardin_refletir",
      "custoHabilidade": 2,
      "gatilho": "dano_combate_proprio",
      "precisaAlvo": false
    }
  ],
  "textoCarta": "Sempre que este ou qualquer outro campeão de seu controle sofrer qualquer tipo de dano, descarte 1 ficha de habilidade de Duardin e o dano é zerado. Se este campeão sofrer dano de combate, descarte 2 fichas de habilidades deste campeão e devolva o valor do dano dobrado ao campeão oponente.",
  "cartaBlank": "cartas/criaturas/azul/duardin.png",
  "iconeMapa": "cartas/criaturas/azul/duardin.png",
  "statsMax": {
    "coragem": 90,
    "poder": 55,
    "sabedoria": 70,
    "velocidade": 40,
    "energia": 70
  }
};

export function eligibleDamageReactions({event, champion, target, attacker, blocked = false}) {
  if (!event || !champion || !target || blocked || event.resolved || event.reactionId != null) return [];
  if (champion.catalogId !== 17 || champion.id == null || champion.controller == null || champion.hp <= 0 || !Number.isFinite(champion.hp) || !champion.revealed || !Number.isInteger(champion.tokens) || champion.tokens < 1) return [];
  if (target.id == null || target.controller !== champion.controller || target.id !== event.targetId || !Number.isFinite(target.hp) || target.hp <= 0 || !Number.isFinite(event.amount) || event.amount <= 0 || event.id == null) return [];
  const choices=[{id:"duardin_proteger",label:"Proteção",cost:1,description:"Zera o dano recebido por um campeão aliado."}];
  if(champion.tokens>=2 && event.kind==="combat" && event.reflected!==true && target.id===champion.id && attacker?.id!=null && attacker.id===event.sourceId && attacker.controller!=null && attacker.controller!==champion.controller && Number.isFinite(attacker.hp) && attacker.hp>0) choices.push({id:"duardin_refletir",label:"Contra-ataque",cost:2,description:"Devolve o dobro do dano de combate ao campeão adversário."});
  return choices;
}

export function planDamageReaction(context, choice) {
  const {event,champion, target,attacker}=context;
  const allowed=eligibleDamageReactions(context).find(x=>x.id===choice);
  if(!allowed) throw new Error("Habilidade indisponível para este dano.");
  const reflect=choice==="duardin_refletir";
  return {eventId:event.id, reactionId:choice, championId:champion.id, targetId:target.id, tokenCost:allowed.cost, tokensBefore:champion.tokens,tokensAfter:champion.tokens-allowed.cost, incomingDamage:reflect?event.amount:0, reflectedEvent:reflect?{id:`${event.id}:duardin-reflection`,sourceId:champion.id,targetId:attacker.id,amount:event.amount*2,kind:"ability",reflected:true,parentEventId:event.id}:null};
}

export function mountDamageReactionMenu(container,context,onChoice) {
  const options=eligibleDamageReactions(context);
  if(!options.length) return null;
  const doc=container.ownerDocument;
  const panel=doc.createElement("section");
  panel.className="chaotic-damage-reactions";
  panel.setAttribute("aria-label","Escolher habilidade de reação");
  const heading=doc.createElement("h3");heading.textContent="Duardin — escolher habilidade";panel.append(heading);
  const hint=doc.createElement("p");hint.textContent=`Fichas disponíveis: ${context.champion.tokens}. Dano recebido: ${context.event.amount}.`;panel.append(hint);
  let chosen=false;
  const addButton=(label,description,id)=>{
    const button=doc.createElement("button");button.type="button";button.className="btn-acao-modal";button.textContent=label;
    if(description)button.title=description;
    button.addEventListener("click",()=>{if(chosen)return;chosen=true;panel.querySelectorAll("button").forEach(b=>b.disabled=true);onChoice(id);});
    panel.append(button);
  };
  for(const option of options)addButton(`${option.label} — ${option.cost} ficha${option.cost===1?"":"s"}`,option.description,option.id);
  addButton("Não usar habilidade","Receber o dano normalmente.",null);
  container.append(panel);
  return panel;
}
