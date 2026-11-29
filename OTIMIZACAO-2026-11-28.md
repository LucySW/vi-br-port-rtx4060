# Otimização na RTX 4060 em 28/11/2026

A referência de código continua sendo a revisão upstream fixada com os dois patches do repositório. Nos ensaios de desempenho, a release local de referência foi `ffbc3bf2`, com água e LocalLights pareados. A meta de 30 FPS renderizados sustentados continua aberta. [Compilação](README.md) · [Critérios de promoção](METODO.md)

## Como medimos

- RTX 4060 desktop de 8 GB, saída configurada em 1920×1080, perfil Series S e geração de quadros desligada. O perfil da varanda usou THIN, WIDE_WAKE, BAR de 1.024 MiB e oito workers de pipeline.
- O percurso de 60 segundos divide-se em parado, giro e avanço, com 20 segundos em cada trecho. As rodadas usaram cópias do mesmo checkpoint e cache aquecido. FPS e percentis vêm de intervalos de apresentação do runtime para quadros únicos do título. A câmera e a carga em draws ainda podem variar.
- As medições em release decidem desempenho. O replay restaurado isola passes e contadores. A build de diagnóstico informa dependências e o progresso dos fences.

## Água e LocalLights

A validação visual reproduziu o defeito da água e sua correção em replay. O ensaio adicional comparou água pareada (`5dc3b25986622949`) com água mais LocalLights (`5dc3b25986622949,6f225b641c5b0708`), na mesma release. No replay fixo, o passe de LocalLights foi de 7,25 para 0,21 ms. [Validação da água](VALIDACAO.md)

| Condição na rota | FPS agregado | p95 | p99 | Quadros acima de 100 ms |
|---|---:|---:|---:|---:|
| Água pareada | 15,57 | 122,64 ms | 209,16 ms | 170 |
| Água e LocalLights pareados | 19,25 | 71,77 ms | 90,64 ms | 18 |

Na rota inteira, a segunda condição melhorou nos dois pares. No avanço do par em ordem inversa, perdeu 0,58 FPS e o p95 passou de 94,56 para 106,29 ms. As câmeras finais e os draws diferiram. Água com LocalLights fica como configuração experimental preferida para os ensaios. A validação visual em poses equivalentes e uma segunda cena continuam pendentes.

## Folhagem em replay

Com restauração de estado entre loops, os dois pipelines dominantes de folhagem levaram 3,64–4,95 ms no avanço. A estimativa exploratória de 16,10 ms veio de um replay em que as invocações mesh cresciam entre loops. Consultas D3D12 repetiram os contadores com a restauração ativa. O controle de scissor vazio zerou as invocações de pixel e preservou o trabalho mesh.

O tradutor fixava o limite de 128 primitivas por grupo. A sonda mediu médias de 62,61 e 67,23 primitivas nos dois shaders do avanço, em 1.151 e 700 grupos. Um protótipo emitiu as contagens do programa e limitou as escritas de vértices e triângulos de acordo com elas. A validação DXIL, a criação de PSOs e a comparação de profundidade e materiais passaram nas amostras verificadas. As primitivas declaradas caíram de 236.928 para 119.120 no avanço. O ganho em GPU foi de 0,44–0,80 ms na cena parada, enquanto o avanço ficou 0,16–0,17 ms mais lento nos dois pipelines dominantes. A variante ficou arquivada.

## Esperas e comparação de memória

Na captura do avanço, um dispatch pós-listas comparou integralmente um buffer de **182,5 MB**, responsável por cerca de 26% das peças examinadas naquele frame. Nas amostras do percurso, a comparação de memória consumiu 1,59–1,64 ms por quadro na GPU em média.

Uma timeline separada registrou uma espera de leitura de 32,66 ms. A GPU executou 26,28 ms dentro da janela e a thread de retorno permaneceu 8,18 ms na fase de cópias. Esses tempos se sobrepõem. A coleta posterior no percurso, instrumentada com endereços e progresso de fences, registrou 16 esperas no avanço. Em cinco delas o relay avançou sem que o fence direto progredisse. A maior foi de 50,87 ms. Nenhum dos dez intervalos a partir do p95 no avanço coincidiu diretamente com pelo menos 1 ms dessas esperas. A associação de janelas pelo relógio é observacional, em uma cadeia com frames sobrepostos.

## Seleção de páginas do relay

O protótipo gera diretamente a lista ordenada de páginas marcadas, remove duplicatas e encontra o início dessa lista por intervalo. Uma marca continua valendo para todos os intervalos que cobrem a página. O teste de limites e sobreposições passou, e um teste D3D12 confirmou os bytes devolvidos em 48 cópias na GPU.

| Ordem da rodada | Release | FPS da rota | p95 da rota | Acima de 100 ms | Seleção no avanço |
|---|---|---:|---:|---:|---:|
| A1 | Referência | 13,66 | 156,42 ms | 161 | 1,088 ms/quadro |
| B1 | Variante, excluída por foco | 18,43 | 74,79 ms | 16 | 0,917 ms/quadro |
| B2 | Variante | 20,91 | 71,21 ms | 6 | 0,724 ms/quadro |
| A2 | Referência | 20,81 | 70,32 ms | 0 | 1,076 ms/quadro |

B1 perdeu 55 amostras de foco. A1 ficou bem abaixo da repetição. O par comparável B2/A2 poupou 0,35 ms por quadro na seleção de páginas no avanço, com volume de peças e draws próximos. Nesse mesmo trecho, a versão de referência marcou 17,63 FPS e p95 de 75,32 ms. A variante marcou 17,15 FPS e p95 de 81,70 ms. A variante permaneceu experimental. O redirecionamento de fills do Vice-Tay #374 também ficou arquivado após perder no A/B em release, apesar de reduzir esperas. [Implementação do Vice-Tay](https://github.com/TaynanGT/Vice-Tay/pull/374)

## Próxima implementação

1. Medir os 6–7 ms de mesclagem no avanço, distinguindo espera pelo fetch, lock, guardas e trabalho de mesclagem. Alinhar a timeline dos dois lados com os quadros lentos.
2. Verificar em `land_card` se a ordenação por lote das faixas protegidas pode substituir filtros e ordenações por peça. Validar bytes, limites e sobreposições antes do A/B em release.
3. Identificar em uma captura própria o gatilho e a frequência da comparação de 182,5 MB. Manter a cobertura da comparação durante o diagnóstico.

As formas de medir e reproduzir a árvore pública estão em [METODO.md](METODO.md) e [VALIDACAO.md](VALIDACAO.md). Este relatório publica os resultados agregados dos protótipos locais. A árvore reproduzível continua sendo a dos dois patches de referência.
