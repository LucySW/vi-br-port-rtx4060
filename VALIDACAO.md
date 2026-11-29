# Validação

## Reprodução da fonte

A revisão upstream fixada e os dois patches foram buscados e aplicados em uma pasta limpa. A árvore reconstruída coincidiu com os 275 arquivos da fonte usada na compilação local, com SHA-256 idêntico em cada arquivo.

## Testes offline

A RTX 4060 desktop de 8 GB usou o driver 621.40. O alvo `5dc3b25986622949` passou na validação DXIL e na criação de PSO D3D12, tanto na build de diagnóstico quanto na de release. A matriz de release aprovou os oito controles, incluindo 52 de 52 pipelines de BVH e 195 de 195 casos de geometria.

No replay D3D12 de um frame da varanda com perfil Series S, a substituição de apenas `5dc3b25986622949` suprimiu os retângulos escuros em duas execuções com wave pareada. Nas duas execuções de controle, a luma média ficou em aproximadamente 76 no bloco e 119 na água adjacente, em escala de 0 a 255. A tradução pareada elevou essa medida dentro do bloco para 131 e manteve a água adjacente perto de 119. A captura e a referência de replay diferem em outras regiões. Esse ensaio valida a alteração visual nesse frame. Qualquer conclusão sobre estabilidade de FPS precisa das medições em jogo.

## Comparação em jogo

A mesma build de release foi usada em quatro janelas de 24 segundos na varanda do Jason, duas por configuração, na RTX 4060 de 8 GB. O perfil Series S usou saída 1920×1080, `VICTORY_THIN=1`, `VICTORY_WIDE_WAKE=1`, BAR de 1.024 MB e oito workers de pipelines. Cada processo carregou uma cópia do mesmo checkpoint. Os caches foram aquecidos separadamente e a fila de compilação de pipelines ficou zerada durante a medição. Os percentis vêm dos intervalos do DXGI Present registrados pelo runtime. O primeiro intervalo de cada janela foi descartado para excluir o intervalo que cruza a fronteira.

A ordem prevista era A–B–B–A. A primeira tentativa de B2 perdeu o foco e foi descartada. A repetição válida veio depois de A2. O giro de câmera ocorreu após a janela cronometrada. Com a opção ligada, os retângulos escuros desapareceram nas duas rodadas, inclusive após o giro.

| Wave pareada | Quadros | FPS | p95 (ms) | p99 (ms) | Acima de 100 ms |
|---|---:|---:|---:|---:|---:|
| Desligada | 1.074 | 22,41 | 56,32 | 61,86 | 0 |
| Ligada | 1.072 | 22,37 | 56,41 | 61,91 | 0 |

A diferença agregada foi de −0,04 FPS, +0,09 ms no p95 e +0,05 ms no p99. As duas rodadas por configuração deram resultados próximos nessa tomada. Ainda faltam um percurso longo com streaming, cenas no barco e subaquáticas e verificação de 30 FPS sustentados.

A validação posterior com a mesma build inclui giro e avanço na varanda. O relatório de otimização traz os A/B de LocalLights e da seleção de páginas do relay, a restauração do replay e o teste sintético de cópias D3D12. [Percurso piloto](PERCURSO.md) · [Resultados posteriores](OTIMIZACAO-2026-11-28.md)
