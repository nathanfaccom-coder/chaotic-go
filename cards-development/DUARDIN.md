# Duardin — preparação isolada (não publicada)

Base main: dff4a769c675114ef83e3b977cd05526e89c069f. A arte aprovada tem os cinco valores variáveis em branco e as duas fichas fixas. ID 17 proposto; raridade pendente (não presumir que 0,1 significa probabilidade de 10%). O arquivo duardin.mjs contém os dados preliminares e opções de reação, sem registrar no catálogo ativo. Os testes exercitam somente a lógica pura; não constituem teste de navegador ou Supabase.

## Regras de trabalho
- Proteção: 1 ficha, qualquer dano positivo recebido pelo próprio campeão ou aliado vivo; dano zerado.
- Contra-ataque: 2 fichas, exclusivamente dano de combate ao próprio Duardin, retorna o dobro ao atacante adversário. Interpretação provisória: o dano original continua a ser aplicado, inclusive se letal; não reflete dano refletido. Proteção ainda pode zerar dano indireto.
- Ambas opcionais, antes da liquidação do dano. Não pagar ao abrir o menu; validar e pagar exatamente uma vez quando o evento for liquidado. Sem reação para campeão morto, oculto, bloqueado, sem fichas ou dano zero.
- Não confundir redução de dano com imunidade a veneno, nem perda de energia por ajuste de máximo com dano.
- A camada atual batalha.js usa efeitoId/custoHabilidade únicos; o módulo oferece opções por evento e uma interface DOM reutilizável, ainda não ligada ao motor.

## Bloqueios de publicação
1. Enviar a arte aprovada real em cartas/criaturas/azul/duardin.png e um ícone em cartas/icones/duardin_perfil.png; preservar a geometria do template Johnes e conferir overlay em PWA e navegador.
2. Definir raridade, conferir ID 17 livre, adicionar ao MONSTROS e atualizar testes que fixam 16 criaturas; revisar captura, álbum, líder/deck, recompensas e catálogo de referência Supabase.
3. Ligar a escolha à janela de reação a cada evento de dano: ataques, habilidades, magia, bomba, veneno e demais fontes. Não utilizar flag global para proteger o próximo dano. Integrar dedução e liquidação atômicas por ID de evento, autoria, alvo, prioridade, contador de fichas, estado HP e morte. Dano refletido não deve duplicar dano nem gerar reflexão recursiva.
4. O DROME 3x3 tem liquidação server-side e funções específicas de efeitos; adicionar suporte e testes autoritativos antes de disponibilizar o campeão em partidas oficiais. Não usar sincronização cega de HP/fichas para substituir a validação.
5. Testar 1x1/3x3, burst e cancelamento, desconexão/replay, duas telas, veneno/dano de área, derrota simultânea, deck e arte. Atualizar versão e verificar GitHub Pages após integração com main.
6. Conferir com a evolução mais recente do outro chat; preservar alterações existentes. Não fazer merge deste rascunho enquanto os bloqueios estiverem abertos.

## Integração de homologação local
Catálogo da branch: ID 17, raridade provisória 0,1, captura desativada. Menu e dedução conectados ao combate local em ataques, Bomba de Fogo, Leona e Frador. O veneno também está conectado ao adaptador local. Falta revisar demais fontes de dano, teste em navegador, concorrência, mortes simultâneas e DROME/Supabase autoritativo. Não integrar main enquanto faltarem artes e validação.
A proteção contra veneno zera apenas o dano daquele evento; não cura nem retira a condição de envenenamento.

## Revisão de 04/12
- Incorporada a correção mais recente de alinhamento da main sem substituir as outras cartas.
- Calibração específica da arte Duardin (1086 x 1448), mantendo os demais templates intactos.
- Fila de reações locais: apenas um diálogo por vez e revalidação de fichas/alvo antes de mostrar a próxima escolha.
- Artes PNG ainda requerem upload no caminho exato. O perfil aprovado (1024 x 1536) possui alpha. Multiplayer autoritativo e publicação seguem bloqueados.