# Bancada consolidada — 29/11/2026

## Fonte de verdade

Este repositório é a fonte de verdade para patches, procedimentos, scripts e decisões. O workspace de 27/11 contém as entradas, caches, binários e evidências locais; a pasta de monitor operacional contém os dados incrementais do coletor agendado. O workspace de 29/11 contém os experimentos e o repositório. Não copie caches, saves, dados de jogo, binários derivados de entradas privadas ou inventários com caminhos locais para o Git. As cópias operacionais históricas não devem ser editadas retroativamente.

Use `STATUS.md` como estado corrente, `FASE-2026-11-29.md` como histórico e `TRIAGEM-2026-11-29-TARDE.md` como registro da nova triagem. O manifesto do handoff histórico teve uma divergência em STATUS.md; conservar o manifesto anterior e identificar qualquer novo snapshot explicitamente.

## Inventário

Inventário recursivo da sessão: 1.216.150 arquivos, 125,68 GiB de tamanho lógico, zero erros de enumeração e zero reparse points observados. O workspace sem sufixo de 29/11 está vazio. Os maiores conjuntos incluem revisao-estrategica-20261128 (48,94 GiB), varanda-agua-replay (12,80 GiB), varanda-replay-capture (4,92 GiB) e mips-varanda (4,67 GiB). Caches e alvos de build são potencialmente regeneráveis, mas devem ser identificados pela versão, cache seed, configuração e evidência dependente antes de qualquer exclusão. Nenhum arquivo apagado. O inventário não equivale a leitura manual do conteúdo de 1,2 milhão de arquivos.

O inventário completo por grupo está no arquivo local outputs/inventario-bancada-2026-11-29.json; contém metadados, índice de documentos/scripts e comparação de fontes.

## Identidade e reprodução

- Referência: SHA-256 ffbc3bf213d594f95c2d9e73dda0185c083551ffccf403ff897023b384bd7e47.
- Candidata release de map-alias: SHA-256 d4fbcbc20a086879fd6d479c5ac6f18e8a7ee5268351d88b6dd1df073236d2cf; Rust 1.98.1, cargo offline --locked, MSVC x64, perfil release.
- Patch map-alias-upstream: SHA-256 c4494a096ee0701f2f754b3ee5722f7cfe464dafe292a322c327bb54892a3234.
- Árvores reconstruídas: 275 arquivos em cada lado, nenhum arquivo extra/faltante, somente crates/victory-hle/src/modules/xmem.rs diferente. Verificação git apply --check e git apply --reverse --check passou.
- Candidata não é promovida automaticamente. A release de referência permanece intacta. Foram criadas duas bancadas com cache clonado do mesmo seed aquecido: work/map-alias-parity-reference-20261129 e work/map-alias-matrix-20261129.

## Protocolo

O controlador canônico está em monitor/Testar-Varanda.ps1, usa BancadaRoot e Pasta explícitos e chama monitor/Testar-Thin.ps1. Copie monitor/play-benchmark.ps1 para launcher/scripts/play.ps1 da nova bancada; fixe os SHA-256 em config.json antes de abrir. O manifesto schema 2 registra todas as opções efetivas, excetuando os caminhos voláteis de entrada e saída da telemetria. Não misture o launcher histórico com o schema 2.

Exemplo conceitual (PowerShell 7.5, shell interativo, paths definidos localmente):

```powershell
./monitor/Testar-Varanda.ps1 -BancadaRoot $root -Pasta $candidate -Experimento MAPEAMENTO -MapThreads 1 -MapSame 0 -MapRuns 0 -Rodadas A3 -AtrasoCena 21 -Segundos 16 -RegistrarStreaming
python ./monitor/marcos-key-lento.py $left $right
python ./monitor/Comparar-Matriz.py $left $right --mode parity --seconds 16 --scene-verified
```

Só usar --scene-verified após verificar a câmera e as capturas, inclusive a validação dos marcos. Não considerar uma execução rejeitada como evidência de performance. A/B de LocalLights exige dois caches distintos e comparação explícita --mode wave. A/A e demais modos preservam todas as configurações efetivas, exceto a variável prevista.

## Matriz de mapeamento (flags efetivas)

| Braço | Threads | SAME | RUNS |
|---|---:|---:|---:|
| A — candidata desativada | 1 | 0 | 0 |
| B — runs | 1 | 0 | 1 |
| C — runs e same | 1 | 1 | 1 |
| D — controle paralelo | 8 | 0 | 0 |
| E — same paralelo | 8 | 1 | 0 |
| F — ambos paralelos | 8 | 1 | 1 |

Primeiro comparar referência original com A (paridade); fazer A/A qualificado se dispersão exceder o controle de 22,50–22,66 FPS. Depois A/B (RUNS), B/C (SAME), D/E (SAME), e cruzamentos apenas se as evidências justificarem. SAME isolado com uma thread e RUNS=0 é inelegível, controlador rejeita. Usar ordens alternadas e mesma duração, cache quente, câmera e save. Registrar tempo médio, p95/p99, picos >100 ms, 1% low, draws, XMem, lock e chamadas Win32. O contador MAP_SAME no código é impresso nas mensagens de modo auto; para prova de atividade com threads fixas, instrumentar contagem explícita por janela antes da promoção, se a telemetria existente não demonstrar a atividade. A configuração efetiva prova o parâmetro, não a incidência no workload.

## Frente LocalLights (paralela na preparação, serial na GPU)

Preservar os dois caches aquecidos existentes em work/revisao-estrategica-20261128/jogo-ab-locallights-controlado, respectivamente cache e cache-locallights-pareada. A próxima execução usa apenas a água vs água + LocalLights, mesma build, mesmo save, mesma duração, same/runs desligados e uma thread; comparar --mode wave. A câmera fixa permite uma triagem de desempenho; comparação visual de iluminação e segunda cena são necessárias para promoção. Não somar o ganho do passe em replay com outros ganhos teóricos. Não executar duas sessões de jogo simultaneamente.

## Próximos passos históricos (antes da revisão estratégica)

A ordem vigente é a do [ROADMAP.md](ROADMAP.md). A matriz e o protocolo acima continuam válidos; a comparação com outras bases e a qualificação de integridade foram antecipadas.

1. Paridade da candidata com ambas as flags desligadas. Se falhar identidade, foco, imagem ou carga, corrigir bancada e repetir; se paridade qualificada mas piorar acima da dispersão, investigar diferença de build antes de ligar flags.
2. A/B A/B e B/C no checkpoint fixo e depois D/E em cenário com picos. A/B da cauda exige timeline por frame, não apenas agregados.
3. LocalLights independente, qualificação de imagem e carga, medição em release e depois nova cena.
4. Adaptar isoladamente padtape do commit 1082df39, gravar passagem humana e validar duas repetições; evitar novos testes de Gone Fishing cinematográfico.
5. Medir submit/relay e identificar origem das varreduras de 182,5 MB, com análise de caminho crítico e VRAM por janela.
6. Integrar apenas ganhos comprovados e repetir benchmarks longos em cenas distintas.

## Monitor

O coletor agendado continua operacional. A fila técnica pode ser filtrada sem avançar cursor com monitor/Priorizar-Triagem.py. Revisar diffs reais antes de registrar decisões; não confundir correspondências por palavras-chave com resultados comprovados.

## Resultado do primeiro ensaio de paridade

O par foi rejeitado visualmente: 15,36 vs 17,52 FPS, p95 de 145,09 vs 111,40 ms, ambas as flags desligadas, 3,66% de deriva de draws, foco íntegro. O marco da quina ficou alinhado, mas a moldura não passou; a inspeção das quatro imagens mostrou luz solar direta na primeira e sombra nas três seguintes. Não promover, não iniciar braços B/C/D/E/F com base nesse par. Fixar previamente critérios de iluminação estável e usar marcos invariantes; repetir A/A e paridade. [Evidências e decisão](FASE-2026-11-29.md).
