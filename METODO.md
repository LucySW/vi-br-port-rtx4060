# Plano de desenvolvimento na RTX 4060

A [página de estado](STATUS.md) concentra as prioridades atuais. A fila abaixo registra o plano anterior e a evidência que motivou cada item.

## Objetivo e decisão

A meta é manter 30 quadros **renderizados** por segundo em exploração, com saída 1920×1080, 8 GB de VRAM e 32 GB de RAM. O orçamento nominal é 33,33 ms. Priorizar tempo de quadro, estabilidade e controles. Aceitar uma correção visual barata em paralelo quando ela resolve um defeito reproduzível e preserva o trabalho visível. Aumentar definição interna depois de medir a margem por cenário.

Manter a base atual e testar pequenas adaptações dos forks. A integração de modos novos custa validação de imagem, estados de recursos e regressões no hardware de 8 GB. Trocar de base volta à pauta quando uma candidata sustenta ganho real no mesmo percurso, com os mesmos efeitos, medições de quadros únicos e uma sessão longa reproduzível.

## Revisão da metodologia

- **Preservar** os caches e saves isolados, o controle por hash de binário, o A/B de uma variável, a comparação de texels e o descarte explícito das janelas sem foco. Isso permitiu atribuir o defeito da água a um único shader.
- **Corrigir** o excesso de medições com câmera fixa e de tarefas guiadas pela contagem de traduções. A fila de compilação já ficou zerada em quatro janelas da varanda. A referência da água ficou em 22,37 FPS (44,69 ms por quadro), cerca de 11,36 ms acima do orçamento. O número de shaders emitidos não explica essa diferença.
- **Separar as escalas de medição.** Restaurar o estado entre loops do replay e confirmar a carga pelos contadores D3D12. A faixa validada nos dois pipelines dominantes de folhagem no avanço foi 3,64–4,95 ms. Usar o CSV de quadros em release para p95 e p99. Comparar os spans em uma linha do tempo, pois GPU, submissão e retorno podem trabalhar em paralelo. [Evidência e limitações](OTIMIZACAO-2026-11-28.md)
- **Dimensionar o custo da prova.** Usar o CSV e o log disponíveis antes de compilar outra build. Reservar a matriz completa para mudanças em tradutor/host e promoção de candidatas. A/B de opções de launcher começa com a menor prova que pode mudar a decisão.

## Fila adaptativa

| Ordem | Decisão e evidência necessária |
|---|---|
| 1. Medição piloto concluída | Usar a release pareada no mesmo checkpoint. Comparar trechos parado, giro de câmera e comando de avanço. Registrar frame único, foco, fila de PSOs, draws e tempos de preparação, upload e cópia de volta. Uma cena urbana e o barco são controles posteriores. |
| 2. Fills, folhagem e seleção de páginas testados | A adaptação Vice-Tay #374 reduziu esperas e perdeu em release. A emissão mesh dinâmica perdeu no avanço. A seleção de páginas poupou 0,35 ms nessa etapa e piorou o p95 no avanço no par comparável. Os três protótipos ficam arquivados para consulta. |
| **3. Ação atual — decompor a mesclagem no avanço** | Medir fetch, lock, guardas e mesclagem na mesma timeline do percurso. Validar offline se `land_card` pode ordenar as faixas protegidas uma vez por lote. Comparar sobreposições, limites e bytes de CPU/GPU antes de testar em jogo. |
| 4. Explicar as varreduras integrais | Atribuir a origem e a frequência do dispatch de 182,5 MB e cruzar os piores quadros com CPU e GPU. Se o orçamento local cair, confrontar evicções e memória compartilhada com as janelas lentas. |
| 5. Confirmar jogabilidade | Confirmar o delta com três pares alternados AB/BA de 60–90 s por trecho, repetir o pior trecho e jogar 15–20 min incluindo interior, exterior, mudança rápida de câmera e streaming urbano. Separar primeira visita, revisita quente e carregamento. Guardar os resultados por cena. |

Usar a release de referência com água e LocalLights pareados para avaliar a mesclagem. A sonda de leitura encontrou esperas de até 50,87 ms com o fence direto já concluído, com pouca sobreposição direta com a cauda dos quadros no avanço. As métricas de seleção, mesclagem e tempo de quadro devem acompanhar o mesmo A/B. [Resultados e próximos ensaios](OTIMIZACAO-2026-11-28.md)

Um resultado negativo encerra a hipótese nas condições verificadas. Reabrir com outro sintoma, mecanismo, cena ou dependência demonstrável. A prioridade muda quando o teste externo aborda a mesma perda de tempo ou um defeito visual relevante e custa menos para confirmar que a investigação em curso.

## Contrato de medição

Guardar revisão e deltas locais, SHA da build, save e driver, opções, FG desligada, tamanho de saída e do mundo antes da reconstrução, cena, entrada, duração e estado do cache. O frame da varanda verificado tinha mundo 1280×720, reconstrução 1920×1080 e composição 3840×2160. Medir dimensões de novo em outra cena. Comparar número de draws, omissões, luz, materiais e estabilidade junto com o tempo.

FPS renderizado requer quadros únicos do título; para o CSV interno conferir IDs e foco, e registrar que o intervalo mede a chamada de apresentação. FPS exibido exige uma fonte do compositor/display. Calcular FPS por contagem/tempo e os percentis p95/p99 no conjunto de intervalos. O 1% low adotado é 1.000 dividido pelo tempo médio, em ms, do 1% de quadros mais lentos, arredondando a contagem para cima. Registre pior intervalo, eventos acima de 100 ms e perda de foco. Ao dividir a rota, excluir a primeira diferença de cada trecho.

Antes da promoção medir a dispersão A/A. Para ganhos de desempenho, usar como triagem 5% no tempo médio ou 5 ms no p95, consistência por par e ausência de regressão de p99, travadas e imagem além daquela dispersão. Uma correção visual pode valer com tempos equivalentes. Para a meta final, reportar média contra 30, p95 contra 33,33 ms, p99, duração abaixo da meta, travadas e progressão por cenário. Tolerâncias do limitador devem ser explicitadas com a distribuição observada.

## Inteligência externa

O coletor registra SHAs, diffs selecionados e mudanças de issues/PRs. Uma revisão técnica identifica mecanismo, equivalência local, dependências, ganho possível, risco, teste e decisão. Novidade de referência pode ser abertura de branch, tag ou PR. Registrar o conteúdo realmente examinado antes de avançar o cursor. Revisar antes de uma intervenção custosa, fazer triagem incremental horária e descoberta semanal de fontes, incluindo relatos independentes e discussões. O Git e a API cuidam da coleta repetitiva. Um segundo agente só agrega valor na revisão independente de um diff delimitado; um único controlador usa a GPU por vez. Durante um benchmark reservar o equipamento para a medição.
