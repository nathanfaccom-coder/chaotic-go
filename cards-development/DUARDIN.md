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

## Verificação direta do Supabase / preparação de publicação
- O projeto ChaoticGO está acessível. O ID 17 não está presente no catálogo de referência e Duardin não está no catálogo de fichas; Johnes confirma o formato. `cards-development/duardin-catalog.sql` contém o cadastro idempotente com verificação de colisões. Não executar isoladamente antes de o motor estar pronto.
- O backend de treino 3x3 usa `chaotic_preview_3x3_allies.remaining_tokens`, HP por posição, uma janela de prioridade e um registro de dano por turno. A restrição real `chaotic_preview_3x3_training_elemental_hp_after` exige HP final igual a HP anterior menos dano base, bônus e elemental; proteção não cabe nesse cálculo. Reflexão exige registro separado e tratamento de nocaute do atacante. Não contornar essa validação com updates do cliente.
- Corrigida a identificação canônica do líder nas três verificações de composição do deck, inclusive cópias antigas que usam tipo ou tipoClasse. Bloqueio de captura reforçado no minigame, DNA e salvamento.
- Arte aprovada ausente do GitHub. Conexão Git direta indisponível por DNS; a conexão de texto não permite transportar o PNG local. Não habilitar captura nem publicar até que os arquivos originais estejam nos caminhos definidos.


## Motor de cálculo PostgreSQL
- `duardin-reaction-plan.sql` define uma função pura, interna, sem acesso por anon/authenticated. Usa valores provenientes do servidor; não é RPC de partida e não aceita dano informado pelo cliente. O chamador deverá rejeitar input inválido ou escolha recusada.
- A mesma expressão SQL passou em 22/22 cenários SELECT executados no PostgreSQL do ChaoticGO (sem mutar dados ou criar funções). `duardin-reaction-plan.test.sql` permite repetir o teste após instalar o arquivo em ambiente de homologação.
- Proteção, reflexão, recusa, dano letal duplo, fichas insuficientes, carta oculta, líder morto, controlador errado e reflexão recursiva cobertos. A reflexão usa o dano anterior ao clamp de energia, mantém o dano original.
- Ainda não ligado às sete rotinas de dano de combate 3x3. A função de nocaute atual do banco rejeita a morte do atacante e tem restrições específicas de Vento Forte e cartas emprestadas; não alterar trigger ou constraints globalmente enquanto não houver teste integrado de dupla morte e prioridade. A arte segue ausente e a captura desabilitada.

## Prioridade online: primeiro piloto (ataque 105)
- `duardin-105-priority.sql` prepara uma reserva privada de reação, limitada ao Vento Forte original de 5 pontos. O defensor autenticado é validado contra turno, pagamento, contato, líder revelado/vivo, fichas, energia, elementos e equipamento; a escolha e a passagem de prioridade seriam atômicas, sem débito de fichas antes de resolver dano.
- O piloto depende explicitamente da futura função interna `settle_duardin_105(uuid,integer,integer)`. Não instalar ou habilitar isoladamente: falta ligar o consumidor da reserva ao RPC de dano, rever a supressão de habilidades, a revelação opcional sem dano, os nocautes duplos e a proteção de todos os tipos de dano. Não habilitar com o simples fato de existir uma função com esse nome sem validar o fluxo completo.
- `duardin-priority.mjs` liga a seleção à janela existente de defesa em chaotic-lobby.js, atrás de uma flag de homologação desligada por padrão. As opções e custos vêm do servidor, o cliente envia somente sala/turno/escolha, e cancelamento/recusa não consomem fichas. Não revela identidades ou HP adversários. Não foi aplicado ao banco real.


## Liquidação piloto 105 (homologação)
- A reserva foi conectada à definição da RPC real Vento Forte em `duardin-105-settlement.sql`, com guarda de fingerprint para não sobrescrever alterações concorrentes. A proteção compensa o dano e encerra a revelação; a reflexão não letal revalida identidade, turno e fichas e debita o atacante na mesma transação. Preservado o caminho original sem reação.
- 12/12 cenários SELECT do cálculo da nova constraint passaram no PostgreSQL real. O SQL de migração NÃO foi instalado e a RPC completa não foi executada. Não habilitar até testes integrados.
- Limites temporários: reflexão letal, proteção de dano refletido por outro Duardin e demais fontes de dano ainda não cobertos. O piloto restringe Vinha conservadoramente. Não são alterações definitivas das regras da carta. Captura, flag online e publicação seguem desativadas, artes ausentes.


## Robustez do combate local
- A passagem de turno agora agrega chamadas concorrentes enquanto aguarda reação ao veneno. Evita duplicar a aplicação de dano por cliques repetidos. O Burst também impede que outra ação seja retirada da pilha enquanto aguarda uma escolha assíncrona.
- A interface de resultado distingue empate por nocaute simultâneo da derrota, preservando vitória/derrota. Três testes isolados novos aprovados; sintaxe do batalha.js verificada. Não foi testado em navegador ou multiplayer.
- As artes aprovadas foram verificadas localmente: duardin.png 1086x1448 RGB (1973578 bytes), duardin_perfil.png 1024x1536 RGBA (1831080 bytes). Não presentes no GitHub. A leitura de anexos só expõe referência de imagem e não os bytes ao conector GitHub; o ambiente com os PNGs não resolve api.github.com. Upload manual para a branch ainda necessário.


## Teste integrado do piloto
- `duardin-105-integration.test.sql` cria oito salas sintéticas com rollback, cobrindo proteção própria e de aliado, proteção de dano letal, reflexão não letal, líder oculto, fichas esgotadas, reflexão letal indisponível, reserva sem consumo antecipado e antirreplay. Adaptado do fixture real v0.1.63 e conferido contra as colunas/constraints atuais.
- Este teste é **preparado, não executado**. O Supabase informou apenas a branch principal (nenhuma de homologação separada). Não foi criada uma branch paga e não foram executadas alterações DDL/fixtures no banco de produção. Deve ser executado em banco de teste com o piloto instalado.
- O Anel Precioso (201) descreve perda de energia, não dano; preservado seu funcionamento atual, sem decidir que o efeito constitui dano. As duas artes anexadas continuam sem upload no GitHub: ambiente de arquivo não resolve github.com e a leitura do anexo não fornece bytes ao conector. Não reativar captura.

## Reações do adversário local
- Adaptador agora considera ambos os controladores e bloqueio Vinha por lado. IA local determinística protege aliados e reflete se sobreviver ao golpe e derrotar o atacante; não abre diálogo para o jogador escolher pelo adversário. Quatro testes isolados aprovados e sintaxe de batalha.js conferida. Política de IA provisória; ainda não valida todas as fontes de dano, navegador ou multiplayer.

## Proteção contra reflexão local
- O dano refletido passa pela reação de proteção do lado atingido, classificado como habilidade para impedir reflexão recursiva. A aplicação aguarda a escolha e revalida a identidade do alvo. Três testes isolados aprovados; navegador e servidor ainda pendentes.


## Reflexão local por identificador
- O teste de regressão reproduziu HP final 0 em vez de 20 ao entregar três cópias do mesmo evento. A liquidação local agora reserva o identificador antes de aguardar proteção e encaminha o mesmo identificador ao motor de reações. O registro é limpo ao reiniciar a partida.
- Implementação em `2c1fa95e53c5c8cbcc95973a60af836916619396` e teste em `03835e6c24c971a2cf56fb705918049b3bffa251`. Passaram a checagem de sintaxe e os arquivos duardin-local.test.mjs e duardin-reflection-local.test.mjs. A correção cobre a reflexão local durante a partida.
- Próxima ação: montar PostgreSQL isolado com a RPC original do ataque 105, aplicar o piloto e executar duardin-105-integration.test.sql. Reproduzir o bloqueio de reflexão letal antes de implementar registro e liquidação atômica dos dois nocautes, com testes de retransmissão concorrente. Usar ambiente descartável, sem fixtures no Supabase de produção.

- Verificação ampliada: 59/59 casos passaram com `node --test --test-isolation=none tests/*.test.mjs` nos nove arquivos de teste alterados pela branch, baixados do GitHub com suas dependências. Inclui a regressão de elementos das 16 criaturas anteriores. Ainda falta a suíte completa do repositório e a execução em navegador.
- Consulta somente de metadados confirmou PostgreSQL 17.11 e a RPC original 105 com fingerprint `6edf1778104ce00d6d9804d38f8f8e5a`. O terminal não resolveu github.com; a conexão GitHub permitiu gravar e verificar os commits. O download de PostgreSQL local pelo Docker foi iniciado; o fixture integrado segue pendente de carregar o esquema e as RPCs de base no banco descartável.
- Os dois PNGs retornaram HTTP 404 na branch. O pedido de upload dos originais foi enviado ao responsável.
- PostgreSQL 15 descartável, sem rede: 22/22 casos do planejador e 12/12 cenários da expressão de liquidação 105 passaram. O contêiner foi removido ao encerrar. Próxima ação: carregar o esquema de base e a RPC 105 com o fingerprint acima em PostgreSQL isolado, aplicar os arquivos do piloto e executar `duardin-105-integration.test.sql` antes de alterar a liquidação letal. O teste da expressão não executa a RPC.

## Retransmissão do ataque 105 em PostgreSQL isolado
- A arte original da carta está na branch desde `1c929f92336d78990aa60eca76207188624f83e1`. O perfil aguarda a escolha entre as duas opções apresentadas.
- A definição da RPC original passou pela guarda de fingerprint. O banco PostgreSQL 15 descartável foi montado com definições e triggers exportados por consultas de metadados, catálogo mínimo e usuários sintéticos. A base de teste desta rodada está em `/workspace/duardin-art/105-baseline.sql` no ambiente Cloud. Nenhuma migração ou fixture foi executado no Supabase de produção.
- O fixture agora usa os triggers reais de formação e contato para as revelações. Os dez cenários passaram, incluindo nocaute normal do defensor, proteção letal, reflexo não letal, retransmissão no mesmo turno e no turno anterior, e recusa de acesso ao defensor e a um terceiro. A primeira execução do teste de retransmissão falhou com o erro de antirreplay. A RPC devolve agora o evento persistido ao atacante original quando a reserva correspondente já está liquidada. O caminho dos ataques sem reação conserva a recusa de repetição.
- Duas sessões locais disputaram a mesma liquidação de reflexão. A segunda aguardou o lock e recebeu o mesmo registro. Ficaram um evento, HP 20 e 35, uma aplicação de dano por lado e zero fichas no Duardin após gastar duas. O fixture permanente cobre retransmissão sequencial; a corrida foi executada separadamente no contêiner descartável. Também passaram 22 casos do planejador, 12 cenários da expressão de liquidação e 59 testes JS focados. A suíte JS completa teve 684/693 aprovações, com os mesmos nove erros no checkout limpo anterior (histórico de recompensas, sincronização privada e versionamento de entrada do DROME).
- Próxima ação: reproduzir e implementar o nocaute do atacante por reflexão no piloto 105, persistindo origem, alvo, dano e KO da reflexão na mesma transação do golpe original. Usar o trigger existente de nocaute e os registros de desfecho como fronteira de integração, preservar as validações de ataques próprios e emprestados e testar atacante, defensor e ambos sem antecipar o desfecho. A indisponibilidade da opção letal continua comprovada no fixture. Depois cobrir proteção do lado que recebe o reflexo e ampliar para as demais fontes e modalidades.

## Nocautes individuais por reflexão no piloto 105
- A regressão falhou inicialmente em `Missing eligible choice scenario 6` quando a reflexão derrubaria o atacante. O piloto passou a liquidar nocaute do atacante, do defensor ou de ambos no mesmo ataque, desde que ambas as equipes ainda tenham campeões vivos. O dano refletido tem registro privado próprio com HP anterior, HP posterior e contador de dano, vinculado à identidade do ataque e dos campeões na reserva.
- A alteração do trigger de nocaute exige o fingerprint `e299e8de8ee8457183da7b0f0a941bfa`. O ramo novo exige evidência interna pendente para o turno, o campeão, a posição e a transição correspondente. Os caminhos de nocaute que já existiam para o defensor e para ataques emprestados conservam suas validações.
- PostgreSQL isolado: 14 cenários integrados, 22 do planejador e 12 da expressão de liquidação passaram. A falha forçada na última gravação esvaziou os registros do evento e reverteu os dois HPs e as fichas. Em duas sessões concorrentes, ambas receberam o mesmo resultado, com um nocaute por lado, uma aplicação de dano por campeão e débito de duas fichas uma única vez. A corrida foi exercitada separadamente do fixture permanente. A suíte JS completa repetiu as mesmas nove falhas da revisão limpa, com 684/693 aprovações.
- Próxima ação: integrar os desfechos de equipe. Antes de habilitar reflexões que eliminem o último campeão de um lado, adaptar os registros e consumidores de resultado para validar a evidência do dano original e do refletido, decidir a vitória ou o empate depois dos dois débitos e testar as três combinações terminais e a reentrega. O piloto também continua aguardando a janela opcional de proteção para o lado que recebe a reflexão, validação de DNA/alinhamento e integração com as demais modalidades.

## Vitória e empate do Vento Forte refletido
- O fixture reproduziu a recusa de reflexão contra o último campeão antes da mudança. O piloto próprio do ataque 105 agora pode encerrar a partida por eliminação da equipe atacante, da defensora ou de ambas. Os dois débitos de HP, as fichas, os registros de dano e nocaute, o resultado e o estado final da partida são gravados na mesma transação. O turno terminal fecha a revelação opcional. A reentrega autenticada recupera o evento já persistido.
- O resultado refletido é validado por origem, pagamento, HP dos dois lados e evidência do nocaute. Os caminhos anteriores continuam com a auditoria existente. A devolução de empréstimos também usa as identidades da sala quando há empate. Resultados decisivos continuam no histórico pessoal; empate fica no comprovante da sala, sem atribuir vitória ou derrota no histórico decisivo.
- O comprovante do DROME lê os nocautes refletidos por uma RPC limitada aos dois participantes, usando a mesma flag de homologação. Ele distingue empate de vitória e confere seis nocautes para verificar o empate. Foram adicionados testes permanentes para comparação dos comprovantes do empate e da vitória do defensor.
- PostgreSQL descartável: 15 cenários integrados, 22 do planejador e 12 da expressão de liquidação passaram, incluindo empate com devolução de empréstimo e recusa de consulta por terceiro. Duas sessões concorrentes receberam o mesmo evento e registraram um único empate, um nocaute por lado e um débito de duas fichas. A corrida foi executada separadamente do fixture permanente. JavaScript: 686/695 passaram e as nove falhas correspondem à mesma base limpa. A interface ainda não foi testada em navegador ou com dois dispositivos.
- Próxima ação: abrir prioridade de reação para o lado atingido pelo reflexo, a partir da reserva validada do defensor. Persistir a resposta opcional ou a recusa do atacante e debitar a proteção, quando escolhida, na mesma liquidação do golpe. Testar proteção própria e de aliado contra o reflexo, recusa, eligibilidade, prazo, reentrega e impossibilidade de reflexão recursiva. A arte de perfil ainda aguarda aprovação.

## Proteção opcional contra reflexão no ataque 105
- Antes da mudança, o cenário com um Duardin elegível do lado atacante falhava com `Missing eligible choice scenario 16`. O defensor agora pode reservar a reflexão, e o atacante recebe uma escolha própria antes de liquidar o dano. A única habilidade nessa janela é Proteção. Recusar é explícito e fechar o diálogo mantém a escolha pendente.
- A RPC verifica o atacante, a sala, o turno, a janela paga, o alvo original e um único Duardin vivo, revelado e com ficha disponível do lado atingido. Ela reserva a resposta pela mesma sala e turno. Repetir a resposta devolve o registro existente e trocar a resposta depois da reserva é recusado. A liquidação revalida a identidade do protetor e cobra uma ficha junto com o dano original, as duas fichas da reflexão e qualquer nocaute ou desfecho. O registro do reflexo preserva os dez pontos prevenidos, sem incrementar o contador de dano do alvo protegido.
- PostgreSQL isolado: passaram 22 cenários integrados, 22 do planejador e 12 da expressão de liquidação. Foram cobertos alvo próprio e aliado, recusa, zero fichas, líder oculto, atacante errado, turno errado, sala expirada, tentativa de refletir o reflexo e reversão dos dois débitos de fichas após falha. Duas sessões locais concorrentes recuperaram o mesmo recibo na reserva e na liquidação, com um único débito por reação; as corridas foram exercitadas separadamente do fixture permanente. JavaScript: 690/699 passaram, com as mesmas nove falhas da base limpa. A interface segue atrás da flag de homologação e ainda precisa ser testada em navegador.
- Próxima ação: validar o Duardin e os alvos pela formação e pelos snapshots autoritativos de carta, DNA e alinhamento. Reproduzir e rejeitar identidades incompatíveis com os registros server-side e preservar os DNAs legítimos antigos. Depois ampliar as fontes de dano do 3x3, do 1x1 e da IA. O perfil ainda aguarda aprovação.
