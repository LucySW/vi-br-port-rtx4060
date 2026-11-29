# Roadmap operacional — 29/11/2026

**Decisão vigente:** manter a referência local, antecipar a comparação controlada com os projetos concorrentes e desenvolver melhorias próprias em paralelo à triagem de mudanças externas. Não esperar por uma release privada e não trocar de base por vídeos ou médias obtidas em configurações diferentes. Este documento governa a ordem de execução; STATUS.md registra o estado e os relatórios anteriores permanecem como histórico.

## Meta e posição atual

Hardware-alvo: i7-14700KF, RTX 4060 desktop de 8 GB, 32 GB RAM, Windows. Objetivo: 30 FPS renderizados sustentados em exploração, saída 1920×1080, sem contar geração de quadros, com imagem correta e estabilidade. Registrar resolução interna, upscaler, perfil, ray tracing e trabalho omitido; não chamar saída 1080p de renderização nativa sem comprovação.

Referência ffbc3bf2, água pareada, Series S, uma thread de mapeamento. Controle estacionário qualificado de 22,62 FPS (44,21 ms/quadro): faltam 10,88 ms para 33,33 ms. No avanço, 18,28 FPS (54,70 ms): faltam 21,37 ms. São cenários distintos, não ganhos somáveis. A candidata d4fbcbc2 de aliases compilou e passou 18 testes sintéticos prévios; paridade OFF contra referência foi rejeitada por iluminação/carga variável (15,36 vs 17,52 FPS). Não promoveu ganho. Os 83 recálculos confirmam aritmética, mas não equivalência de condições. A auditoria de código foi dirigida, não leitura integral de todas as variantes.

## P0 — primeiro trabalho: desbloquear a comparação de bases

1. Preservar a referência, as entradas legais e os caches existentes; não apagar evidência nem substituir saves. Espaço livre é restrito (~15 GiB no último levantamento). Inventariar artefatos regeneráveis antes de qualquer limpeza; autorização separada para exclusão.
2. Fazer uma captura humana curta de exploração com controles (varanda -> interior ou exterior) e checkpoints/marcos verificáveis. Adaptar separadamente o gravador/reprodutor do VIctory-NVIDIA 1082df39 ao Hub::poll local. Testar parser estrito, .go exclusivo, ordem, término neutro, teclado/gamepad e ausência de controle físico. Replay por tempo de parede não torna a simulação determinística; aceitar só se trajetória, câmera, luz e carga se repetirem. Não repetir cinematográficas de Gone Fishing como benchmark jogável. Na falta de passagem humana, usar os trechos estacionários e replay D3D12 restaurado disponíveis, rotulando o limite.
3. Fazer duas execuções A/A com a mesma build e cache quente em trecho fixo de 16–24 s. Qualificar hashes, foco, PSOs, luz, marcos de imagem e distribuição de draws por subjanela. Diante de duas tentativas inválidas, investigar a causa/ajustar a cena, não acumular medições. Reaproveitar os comparadores e logs existentes, não reconstruir todo o sistema de benchmarking.
4. Comparar a referência com uma ponta fixada e licenciada de VIctory-NVIDIA, upstream edsuuu e AnyXboxX (ou outro candidato com evidência superior identificada na triagem). Começar por uma alternativa realmente executável e de menor custo de integração; testar uma de cada vez. Usar o mesmo PC, cena/checkpoint, saída, qualidade, reconstrução e FG desligado; aquecer caches próprios. Registrar versões, tempo até controle, memória, frame-time, imagem e estabilidade. Se arquiteturas ou perfis não permitirem equivalência, marcar comparação exploratória; nunca fingir um A/B controlado. Não obter builds privadas, arquivos protegidos, binários ou ativos do jogo de fontes não autorizadas.
5. Decisão: conservar a base salvo se uma alternativa superar a referência em medições qualificadas repetidas, sem regressão visual ou de estabilidade e com custo de manutenção/integração aceitável. Se vencer, transportar apenas as melhorias locais ainda úteis para uma branch isolada; manter a referência original. Não portar commits em massa.

## P1 — frentes paralelas, ensaios GPU serializados

| Frente | Próximo experimento | Critério de decisão |
|---|---|---|
| Integridade da medição (P0/P1) | Instrumentação leve por janela/ID: Present S_OK vs informativos (oclusão), omissões deliberadas de BVH vs falhas de pipeline/binding, solicitações/recusas de slots dinâmicos e fragmentação. | Não confundir todos os dropped com falha visual; separar 76/83 processos com aviso de descritores de recusa efetiva em gameplay. Capturar causa e custo, não só contagem agregada. |
| FPS típico | LocalLights: validar saída do passe, região de efeito, máscara/escritas e regiões de controle no replay restaurado; depois A/A e AB/BA em release, caches próprios e luz equivalente. | O ganho isolado 7,25 -> 0,21 ms não garante ganho ao vivo; PSNR global alto também ocorreu quando se omitiu o shader. Só promover com fidelidade e efeito acima da dispersão. |
| Cauda e streaming | Requalificar referência vs candidata aliases OFF, depois A/B RUNS (1 thread), B/C SAME+RUNS, D/E SAME (8 threads). Contadores de chamadas, pages skipped, runs, locks e Win32 por janela/frame. | Flags devem efetivamente agir; SAME isolado com 1 thread não atua. Repetir em trecho com picos. Guardas, remapeamento parcial e dependências preservados; ganho no p95/p99 ou média, sem regressão de trabalho. |
| Descritores e fidelidade | Medir frequência real; examinar VIctory-NVIDIA d7c2d8a7 (capacidade) e Vilocity d52fdcb5 (fragmentação). | Escolher só se incidência e perfil justificarem; não ampliar heap às cegas, validar slots do título, fences e VRAM. |
| VFX | ComputeRelocations 02384a60fda6f2d0: readback de escritas e captura de efeito após PSO aceita. | Corrigir omissão de dispatch sem deteriorar semântica; não presumir ganho de FPS. |

A primeira rodada de GPU deve ser A/A da referência e ensaio de paridade, sem recompilar aliases. Enquanto isso, preparar adaptador de entrada, contadores e revisão externa offline. Se for possível obter uma segunda cena humana rapidamente, priorizá-la sobre novas tentativas de rota por teclas.

## P2 — desenvolvimento próprio baseado em custo

- CPU/relay: em shadow.rs, land_card reúne intervalos dirty/sent, mas ainda filtra/aloca vetores para cada peça. Medir a etapa; prototipar busca de intervalos ordenados/unidos por lote e reutilização de buffers. Verificar equivalência de bytes/concorrência, alocações e tempo isolado, depois caminho crítico e A/B.
- Comparação integral de 182,5 MB: instrumentar gatilho, recurso, frequência e densidade de alterações; endereços distintos não provam o mesmo objeto. Investigar a interação com CARD_COMPARE_EVERY, não desligar a proteção para melhorar FPS.
- Revisitar XSEmu d256606d (mescla ordenada/runs), TuxBox 38894edc (cache de backing) e políticas de VRAM/RAM do fxceless dff11b76 apenas quando a telemetria local mostrar o mesmo problema. Não reabrir folhagem dinâmica, redirecionamento, formato R11G11B10 ou relay esparso sem hipótese nova. CPU-opt1 inconclusivo, não fracasso comprovado.

## Inteligência externa contínua

O coletor local já observa 29 repositórios e 9 feeds a cada 30 min. Última coleta confirmada 29/11 15h58 BRT: 15 mudanças; fila em 552 refs e 3.085 versões de issues/PRs, cursor técnico distinto. Priorizar por mecanismo e SHA, não varrer milhares de itens sem filtro. Consultar a fila antes de começar cada intervenção ou promover um patch. Registrar em cada decisão: projeto, SHA, fonte/licença, mecanismo, compatibilidade com a árvore, teste mínimo, risco, custo restante, resultado e condição de reabertura. Não avançar cursor de evento não lido. A automação de revisão técnica estava pausada; este documento não a reativa.

### GTAC (sinal externo, não benchmark)

Em 26/11, publicação de @humam_Gem relatou 60 FPS com RTX 2070 SUPER e DLSS; em 28/11, relatou objetivo de 30–60 FPS e lançamento único, sem atualizações posteriores. Outros relatos citam RTX 2070, 4K com DLSS e média de 66 FPS; há inconsistências de hardware/configuração e ausência de dados brutos. A página do Discord contém resumos automáticos das discussões, inclusive menções a frame generation. Não há reprodução independente verificada, fonte/revisão pública testável, janela e configuração inequívocas que permitam validar a meta de FPS renderizados. Não classificar como superior nem descartar: acompanhar anúncios públicos e dados verificáveis, sem baixar material não autorizado, e promover a comparação apenas quando houver evidência técnica utilizável.

Fontes consultadas em 29/11/2026:
- [GTA.com.ua: relato das publicações de 26 e 28/11](https://gta.com.ua/en/news/gta6/unofficial-pc-ports-race)
- [GTAC: página pública do Discord](https://discord.com/servers/gtac-gta-vi-1521702827074781306) (resumos automáticos, não validação independente).
- [Linha do tempo: alegação de desempenho do GTAC](https://gta6-port-timeline.vercel.app/) (classifica a alegação como não verificada).
- [Tracker por README, 29/11](https://gtapcport.org/) (dados reportados pelos projetos, não medição no hardware-alvo). VIctory-NVIDIA reportava 26–30 FPS na RTX 5070 e AnyXboxX mediana ~24 FPS na 4070 SUPER; hardware/perfis diferentes impedem comparação direta.

## P3 — promoção e encerramento

Antes de integrar: teste funcional pertinente, A/A, A/B qualificado e reversão disponível. Integrar uma mudança por vez, medir cumulativamente e documentar negativos. Para promoção final: ao menos três pares alternados de 60–90 s em cenas jogáveis distintas (interior/exterior/streaming) e sessão de 15–20 min; registrar FPS renderizados únicos, p50/p95/p99, 1% low, tempo acima de 33,33 ms, picos >100 ms, VRAM/RAM, falhas e imagem. Critério de trabalho proposto: média >=30 FPS, p95 próximo do orçamento (alvo <=36,7 ms), p99 <=50 ms e 1% low >=24 FPS, sem engasgos >100 ms recorrentes ou perda de fidelidade. Relatar todos os desvios; esse limite provisório não transforma 30 FPS médios em 30 FPS sustentados. Confirmar saída e resolução interna, FG desativado e ausência de omissões inesperadas relevantes.

## Referências locais

[STATUS.md](STATUS.md) · [Auditoria aprofundada](AUDITORIA-APROFUNDADA-2026-11-29.md) · [Bancada](BANCADA.md) · [Triagem](TRIAGEM-2026-11-29-TARDE.md) · [Resultados](FASE-2026-11-29.md).

Publicar somente documentação, scripts próprios e patches de código com procedência/licença verificadas. Excluir arquivos de jogo, chaves, saves, caches, executáveis, logs brutos e caminhos pessoais do Git. Não publicar uma build jogável como parte deste roadmap.

## Progresso P0 — fita de entrada

[Resultado PADTAPE](experimentos/PADTAPE.md): gravação e reprodução de controles validadas no runtime, inclusive duas partidas reais. O A/A não qualificou por diferenças na cena inicial/final e na carga, apesar de fita e configurações idênticas. O próximo experimento é normalizar o estado jogável e condicionar o início a marcos visuais/pose, registrando pontos intermediários. Só depois repetir o A/A e comparar bases. Não repetir às cegas a janela da varanda com câmera de inatividade.

### Retomada após o piloto PADTAPE

Porta visual e marcos intermediários implementados; ver [protocolo](experimentos/PORTA-VISUAL.md). Obter uma âncora de exploração com resposta real ao controle e executar gravação e dois replays. Não repetir o piloto de varanda como se fosse gameplay validado. Comparação de bases só após qualificação; usar E: para novos caches, preservar C: e referência.
