# Triagem técnica — 29/11/2026 (coleta 15h58)

Escopo: revisão seletiva da coleta local, não validação de desempenho externo. A coleta registrou 29 repositórios e 9 feeds; o cursor anterior tinha 553 eventos de refs e 3.085 versões de issues/PRs pendentes. O coletor do Windows permanece a cada 30 minutos; a triagem Codex estava pausada.

## Prioridade imediata: reprodução de entrada

- [VIctory-NVIDIA 1082df39](https://github.com/trustno1-coder/VIctory-NVIDIA/commit/1082df39e78484fe60aa888cda04d8bebf03a774), evento `e284f29d3666370bdd97` (tag v2026.11.29.02). Diff completo: um arquivo, 131 inserções, uma remoção. `VICTORY_INPUT_RECORD` registra mudanças de estados do gamepad com milissegundos desde o primeiro poll, slot e bits de botões/eixos. `VICTORY_INPUT_REPLAY` injeta esses estados; o marcador wait aguarda arquivo .go e redefine o tempo relativo.
- O patch cru não aplica ao nosso `gameinput.rs` (hunk de Hub::poll). O PadState é compatível em estrutura, mas a nossa revisão ainda retorna (pads, keys), sem mouse/overlay. Adaptar isoladamente o módulo e o ponto de entrada, sem incorporar mudanças de GPU do fork.
- Riscos a cobrir antes de uso: .go preexistente, arquivos inválidos aceitos silenciosamente, relógio de parede diferente com FPS diferente, ordem e término da fita, interação entre fallback de teclado e gamepad físico. Testes de parser, estado neutro, botão/analógico, conexão, espera e reprodução sem controle conectado. Registrar a fita e dois ensaios A/A, confirmar marcos e draws antes de comparar desempenho. Não supor que o replay por relógio torna determinística a simulação.
- Motivo da prioridade: a segunda cena está bloqueada pela navegação automatizada imprecisa e pelos saves cinematográficos. Uma gravação humana curta e repetição controlada substituem dezenas de tentativas por teclas. Não misturar este patch com map-alias.

## Outras revisões examinadas parcialmente (não fechar eventos grandes)

| Revisão | Mecanismo encontrado no diff | Decisão |
|---|---|---|
| [XSEmu d256606d](https://github.com/zortos293/XSEmu/commit/d256606d29d7ca3fcd48b931117879ce38e84614) | Mescla trechos ordenados em vez de reordenar todos os endereços, comprime páginas sujas em runs e reutiliza buffers por thread. | Alta para a preparação/submissão: medir custo de ordenação/seleção no nosso land_card e frequência. Arquitetura XCL diferente, derivar fixture, não importar quatro arquivos diretamente. |
| [TuxBox 38894edc](https://github.com/brcly/TuxBox/commit/38894edcc2bad8228cfe3da63aa51556f52b2514) | Cache de runs de backing de texturas com acompanhamento de estado de mapeamento. 20 arquivos, 1231 inserções. | Guardar como referência; alto custo de integração e risco de invalidar backing. Só reabrir se nossa telemetria mostrar resolução recorrente de runs. |
| [VIctory-NVIDIA d7c2d8a7](https://github.com/trustno1-coder/VIctory-NVIDIA/commit/d7c2d8a7f549cba85e21d3adbb84479661968c02) | Limite de 393216 slots dinâmicos no heap portátil limitado. | Candidata de fidelidade, não ganho automático de FPS. Medir refusas/omissões e orçamento antes de alterar heap; comparar imagem e trabalho efetivamente emitido. |
| [Vilocity d52fdcb5](https://github.com/voidopcode/vilocity/commit/d52fdcb5f316af58c5fb25385c5eba3e10743042) | Alocação de descritores em blocos por lista e devolução conjunta para reduzir fragmentação. Fixture de devolução fora de ordem. | Comparar contador de recusa e fragmentação no nosso host; se incidente confirmado, adaptar teste e verificar vida útil/fence. |
| [fxceless dff11b76](https://github.com/fxceless/victory-fork/commit/dff11b761bc5f3105271246a42043d9da66ff17d) | Política de pressão RAM/VRAM, número de compiladores, staging e cache por capacidade. 21 arquivos. | Não portar em bloco. Nosso cache quente já mostra PSO zero no controle; medir pressão durante streaming e a RAM/commit antes de escolher uma política. |

A fila priorizada por padrões não equivale a revisão de código. Registrar apenas o evento da tag de input integralmente examinado como revisão técnica concluída, manter os outros abertos. Não promover nenhum ganho externo sem reproduzir no hardware local.
