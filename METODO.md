# Plano de desenvolvimento na RTX 4060

## Objetivo e decisão

A meta é manter 30 quadros **renderizados** por segundo em exploração, com saída 1920×1080, 8 GB de VRAM e 32 GB de RAM. O orçamento nominal é 33,33 ms. Priorizar tempo de quadro, estabilidade e controles. Aceitar uma correção visual barata em paralelo quando ela resolve um defeito reproduzível e preserva o trabalho visível. Aumentar definição interna depois de medir a margem por cenário.

Manter a base atual e testar pequenas adaptações dos forks. A integração de modos novos custa validação de imagem, estados de recursos e regressões no hardware de 8 GB. Trocar de base volta à pauta quando uma candidata sustenta ganho real no mesmo percurso, com os mesmos efeitos, medições de quadros únicos e uma sessão longa reproduzível.

## Revisão da metodologia

- **Preservar** os caches e saves isolados, o controle por hash de binário, o A/B de uma variável, a comparação de texels e o descarte explícito das janelas sem foco. Isso permitiu atribuir o defeito da água a um único shader.
- **Corrigir** o excesso de medições com câmera fixa e de tarefas guiadas pela contagem de traduções. A fila de compilação já ficou zerada em quatro janelas da varanda. A referência da água ficou em 22,37 FPS (44,69 ms por quadro), cerca de 11,36 ms acima do orçamento. O número de shaders emitidos não explica essa diferença.
- **Separar as escalas de medição.** O replay daquele frame marcou 42,21 ms com temporização por listas e 63,29 ms com temporização detalhada. Os valores detalhados de folhagem (6,08 e 2,27 ms) servem para ordenar candidatos. O gravador omitiu filas, barreiras e esperas. Os contadores periódicos do host incluem trabalho sobreposto. Somar esses tempos ou atribuir um p99 a uma média de cinco segundos produziria um diagnóstico falso.
- **Dimensionar o custo da prova.** Usar o CSV e o log disponíveis antes de compilar outra build. Reservar a matriz completa para mudanças em tradutor/host e promoção de candidatas. A/B de opções de launcher começa com a menor prova que pode mudar a decisão.

## Fila adaptativa

| Ordem | Decisão e evidência necessária |
|---|---|
| 1. Medição piloto concluída | Usar a release pareada no mesmo checkpoint. Comparar trechos parado, giro de câmera e comando de avanço. Registrar frame único, foco, fila de PSOs, draws e tempos de preparação, upload e cópia de volta. Uma cena urbana e o barco são controles posteriores. |
| 2. Ação atual — identificar fills elegíveis no avanço | Marcar submissão, início/fim da espera e fence no mesmo relógio, e amostrar orçamento/uso DXGI na rota lenta. Medir volume e tempo de readback por consumidor. Uma fila vazia da GPU com a CPU preparando recursos aponta para submissão. GPU ocupada com fila alimentada aponta para custo de passe. Evicções, crescimento de memória compartilhada e picos coincidentes justificam aprofundar residência. Uso agregado de VRAM por si só permite apenas formular a hipótese. |
| 3. Adaptar um único mecanismo | Se fills elegíveis esperarem a CPU, reproduzir o caso do Vice-Tay #374, incluindo uma sobreposição que exige espera, e comparar bytes produzidos. Se a GPU dominar, perfilar a folhagem na cena lenta e validar equivalência visual. Se o problema for reabertura, testar o cache de samplers do fxceless com três processos. Se houver pressão de memória, usar a contabilidade por tipo do cool_fox. |
| 4. Confirmar jogabilidade | Confirmar o delta com três pares alternados AB/BA de 60–90 s por trecho, repetir o pior trecho e jogar 15–20 min incluindo interior, exterior, mudança rápida de câmera e streaming urbano. Separar primeira visita, revisita quente e carregamento. Guardar os resultados por cena. |

As duas repetições do percurso piloto estão concluídas. O avanço marcou 16,69 e 15,98 FPS, com 10,57 e 15,44 ms de espera da GPU por quadro. O próximo experimento identifica quais fills de upload podem ler a origem de uma cópia em voo. Usar as novas contagens para decidir se vale adaptar os componentes do Vice-Tay #344/#374. O teste de controle precisa conservar a espera nas sobreposições parciais e nos recursos diferentes. A segunda cena e a folhagem seguem como alternativas se esse mecanismo explicar pouca espera.

Um resultado negativo encerra a hipótese nas condições verificadas. Reabrir com outro sintoma, mecanismo, cena ou dependência demonstrável. A prioridade muda quando o teste externo aborda a mesma perda de tempo ou um defeito visual relevante e custa menos para confirmar que a investigação em curso.

## Contrato de medição

Guardar revisão e deltas locais, SHA da build, save e driver, opções, FG desligada, tamanho de saída e do mundo antes da reconstrução, cena, entrada, duração e estado do cache. O frame da varanda verificado tinha mundo 1280×720, reconstrução 1920×1080 e composição 3840×2160. Medir dimensões de novo em outra cena. Comparar número de draws, omissões, luz, materiais e estabilidade junto com o tempo.

FPS renderizado requer quadros únicos do título; para o CSV interno conferir IDs e foco, e registrar que o intervalo mede a chamada de apresentação. FPS exibido exige uma fonte do compositor/display. Calcular FPS por contagem/tempo e os percentis p95/p99 no conjunto de intervalos. O 1% low adotado é 1.000 dividido pelo tempo médio, em ms, do 1% de quadros mais lentos, arredondando a contagem para cima. Registre pior intervalo, eventos acima de 100 ms e perda de foco. Ao dividir a rota, excluir a primeira diferença de cada trecho.

Antes da promoção medir a dispersão A/A. Para ganhos de desempenho, usar como triagem 5% no tempo médio ou 5 ms no p95, consistência por par e ausência de regressão de p99, travadas e imagem além daquela dispersão. Uma correção visual pode valer com tempos equivalentes. Para a meta final, reportar média contra 30, p95 contra 33,33 ms, p99, duração abaixo da meta, travadas e progressão por cenário. Tolerâncias do limitador devem ser explicitadas com a distribuição observada.

## Inteligência externa

O coletor registra SHAs, diffs selecionados e mudanças de issues/PRs. Uma revisão técnica identifica mecanismo, equivalência local, dependências, ganho possível, risco, teste e decisão. Novidade de referência pode ser abertura de branch, tag ou PR. Registrar o conteúdo realmente examinado antes de avançar o cursor. Revisar antes de uma intervenção custosa, fazer triagem incremental horária e descoberta semanal de fontes, incluindo relatos independentes e discussões. O Git e a API cuidam da coleta repetitiva. Um segundo agente só agrega valor na revisão independente de um diff delimitado; um único controlador usa a GPU por vez. Durante um benchmark reservar o equipamento para a medição.
