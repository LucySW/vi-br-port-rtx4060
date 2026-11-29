# Estado do VI-BR-PORT para RTX 4060

Este é o ponto de entrada para o estado atual e as evidências. Última revisão em 29/11/2026. A ordem vigente de execução está no [ROADMAP.md](ROADMAP.md), que substitui as prioridades anteriores: comparação controlada de bases, reprodução de cena e integridade da medição antes da promoção de alterações. Manter a referência enquanto nenhuma alternativa for superior em evidência local. GTAC é um sinal externo não verificado, não uma dependência.

## Requisito e controle

Sustentar 30 FPS renderizados com estabilidade, imagem correta e saída 1920×1080 no Core i7-14700KF, RTX 4060 desktop de 8 GB e 32 GB de RAM. O orçamento de trabalho é 33,33 ms por quadro e a medição exclui geração de quadros. Medir a resolução interna e a saída separadamente. Aumentar a definição quando houver margem nas cenas representativas.

O executável de referência continua sendo a release SHA-256 `ffbc3bf213d594f95c2d9e73dda0185c083551ffccf403ff897023b384bd7e47`, reconstruível pela base `29543253` e pelos dois patches do repositório. A cena de controle usa Series S, saída configurada em 1080p e apenas a água com wave pareada. LocalLights continua candidata. A janela gira e avança por entradas em tempo de relógio, com risco já observado de mudar a carga e a câmera.

## Decisões verificadas

- **Água.** A tradução pareada resolveu os blocos na varanda, com impacto estacionário próximo de zero. Manter como controle visual.
- **LocalLights.** A comparação anterior melhorou 15,57 → 19,25 FPS na rota e reduziu p95 de 122,64 → 71,77 ms. A direção da câmera e a carga divergiram no avanço, e houve um par com piora. Exigir comparação visual e de carga em estado equivalente antes de promover.
- **Relay.** A seleção esparsa poupou 0,35 ms na seleção e piorou a cauda do avanço no par comparável. O caminho ativo `land_card` já mescla com AVX2. A captura de uma comparação integral de 182,45 MB ainda carece de gatilho e frequência associados ao quadro lento. A análise da sonda histórica encontrou 0 de 10 quadros da cauda do avanço com pelo menos 1 ms de sobreposição às esperas de leitura observadas.
- **Geometria, CPU e importações.** Emissão dinâmica de folhagem perdeu no avanço. O pacote do Vice-Tay #374 perdeu em release. O controle frio impediu conclusão sobre src-cpu-opt1. Guardar todos como evidência e reabrir com outra causa verificável.
- **Comparabilidade.** A1 e A2 do novo controle foram rejeitadas por foco. O marco do poste divergiu entre as imagens finais e a mediana de draws do avanço diferiu 17,9%. A3 passou a qualificação individual, com 18,28 FPS e p95 de 75,17 ms no avanço. A própria janela parada teve 13,58 FPS e p95 de 194,38 ms. Um controle de câmera sem comandos, com duas partidas de 24 s, passou com 22,50 e 22,66 FPS, p95 de 55,94 e 56,26 ms e 0,32% de diferença de draws. Esses trechos pedem investigação distinta.
- **VFX.** O driver recusou o pipeline padrão de `02384a60fda6f2d0`, apesar de DXIL válido. O mesmo executável, com wave pareada direcionada ao hash, emitiu DXIL válido e criou a PSO na RTX 4060. Um diagnóstico anterior registra uma omissão por quadro na varanda. A candidata exige readback de escritas e confirmação em captura nova. O replay do avanço existente registra comandos realmente emitidos e não contém esse nome ou hash.

## Fila ativa

| Investigação | Hipótese e teste que muda a decisão | Custo e encerramento |
|---|---|---|
| Equivalência na varanda | O piloto confirmou baixa dispersão sem comandos. Para o giro e avanço, escolher marcos visuais e de carga antes da próxima comparação. Conferir hashes, foco, fila de PSO, draw mediano e imagem. | Duas partidas completaram o piloto estacionário. Usar replay restaurado para atribuição de passes e trabalhar no roteiro guiado pelo progresso antes de aceitar a rota móvel. |
| Quadro típico e cauda | Os IDs ligaram PresentX, DXGI e CSV em quatro traces. Em dois picos, a cadeia do título foi dominada por XMemMapPhysicalPages e CopyPageMappings. O novo A/B estacionário com dois marcos alinhados mediu 22,62 FPS com uma thread e 22,10 FPS com oito, com p95 próximo e nenhum quadro acima de 100 ms. | Manter uma thread na referência. Para a cauda, repetir em um trecho que contenha os picos. A adaptação de alias repetido e agrupamento passou 18 testes sintéticos. Medir lock, chamadas ao Windows e notificações em gameplay e manter a análise de passes GPU para o custo sustentado. |
| Segunda cena | Interiores, ruas e transições podem ter outra mistura de memória e trabalho gráfico. As cutscenes do autosave do prólogo custam mais de três minutos por partida. O slot de Key Lento carrega direto em exploração. O acesso roteirizado parou no perímetro da varanda. O save manual de Gone Fishing retomou na mesma varanda; o autosave da missão ainda estava em cinematográfica no barco após 210 s do marco inicial. A janela final foi de 18,73 FPS, com dois quadros acima de 100 ms coincidentes com aumento de atividade de mapeamento, sem atribuição causal por frame. | Conservar as cinematográficas como recortes de transição. Na próxima rodada de generalização, usar um checkpoint jogável fora da varanda e duas execuções. Checar cauda, usos e limites de memória e integridade de imagem na mesma cena. |
| VFX wave64 | Wave pareada pode repor o dispatch recusado. Usar o mesmo título e recursos na RTX 4060, comparar máscara, escritas e guardas, verificar regressões em cenas em que o hash execute. | Um caso sintético de readback e uma captura nova antes de A/B. Guardar como configuração reversível enquanto faltar prova de semântica. |
| Inteligência externa | A novidade pode reduzir o custo de uma investigação ou substituir um caminho equivalente. Ler o diff e conferir se a função é alcançada pela nossa configuração. | Coleta de refs a cada 30 min. Triagem horária e consulta antes de intervenção importante. Encerrar cada decisão com SHA/URL, risco, custo restante e teste local que poderia reabri-la. |

A investigação própria mede o custo típico em paralelo aos picos. Na varanda, os dois marcos fixos deram um controle de 16 s para o A/B de mapeamento. A próxima captura diagnóstica deve atribuir os passes da GPU e as chamadas de mapeamento quando a cauda reaparecer. Uma varredura integral de 182,5 MB também apareceu no log do autosave. Verificar com uma captura por cena se o recurso ou apenas o tamanho se repete e delimitar o custo antes de implementar outra seleção.

A inteligência externa abastece essa fila com revisões específicas. Quando uma revisão cobre a mesma chamada ou o mesmo shader, guardar o diff e o estado do experimento, comparar semântica e custo restante e decidir na próxima pausa da bancada. A validação começa em árvore e cache isolados, passa pelo teste funcional pertinente e pelo A/A qualificado, e só então permite comparar performance e fidelidade em release no hardware-alvo. Uma alteração que passa o teste sintético continua candidata até sobreviver à cena em que o mecanismo é usado.

## Evidência e reprodução

- [Medições, tentativas rejeitadas e coleta após a aprovação](FASE-2026-11-29.md).

- [Comparador A/A](monitor/Comparar-Controle.py) e [fila de triagem](monitor/Fila-Triagem.ps1) incorporam os controles de identidade de insumos e janela encontrados nas auditorias. [Uso e qualificação](monitor/README.md).
- [Histórico de otimização, tentativas rejeitadas e identificação das variantes](OTIMIZACAO-2026-11-28.md).
- [Protocolo da rota original](PERCURSO.md), [método e decisões anteriores](METODO.md), [auditoria de código externo](AUDITORIA-2026-11-28.md) e [procedência dos patches](ORIGEM.md).

## Retomada consolidada (29/11 à tarde)

A referência continua ffbc3bf2 e a release candidata de aliases foi compilada em ambiente isolado (d4fbcbc2). O inventário, a identidade das árvores e a matriz estão em [BANCADA.md](BANCADA.md). O ponto de partida é a paridade com as duas flags desligadas; não ativar SAME sozinho com uma thread. A triagem identificou o gravador/reprodutor de gamepad do VIctory-NVIDIA 1082df39 como candidata de alta prioridade para a segunda cena, mas exige adaptação ao Hub::poll local e testes independentes. [Triagem da tarde](TRIAGEM-2026-11-29-TARDE.md). LocalLights segue frente independente de desempenho sustentado; não integrar até qualificar imagem e carga.

**Resultado de paridade:** rejeitado. Controle ffbc3bf2 15,36 FPS, candidata d4fbcbc2 OFF 17,52 FPS; a iluminação na porta e no corrimão variou, a moldura não qualificou e ambas tiveram picos. Nenhum ganho atribuído ao patch; não ligar flags antes de repetir o controle sob iluminação estável. [Dados e conclusão](FASE-2026-11-29.md).


## Auditoria aprofundada posterior

Consulte [AUDITORIA-APROFUNDADA-2026-11-29.md](AUDITORIA-APROFUNDADA-2026-11-29.md) para o recálculo de 83 janelas, riscos de descritores, limites da auditoria e ordem revisada. A prioridade passa por qualificar a cena e medir omissões por motivo antes de promover candidatos. A paridade continua rejeitada; não iniciar matriz com flags ativas sem controle equivalente.

## Progresso da reprodução de entradas

[Experimento PADTAPE](experimentos/PADTAPE.md): release isolada 8585446b, 15 testes GameInput e 19 testes de monitor aprovados. Gravação real e dois replays consumiram a mesma fita integralmente, sem eventos colapsados (atrasos máximos 8 e 6 ms). A/A rejeitado por câmera/pose inicial e deriva de draws de 6,66% na janela. Próxima prioridade P0: porta de início baseada em estado visual de exploração, fora da câmera de inatividade, com pontos intermediários de validação. Não iniciar comparação de bases com essa fita ainda; referência ffbc3bf2 intacta.

## Porta visual (29/11)

[PORTA-VISUAL.md](experimentos/PORTA-VISUAL.md): porta antes de go e dois marcos intermediários implementados; validação offline rejeitou a divergência de enquadramento do piloto. Comparação entre bases continua bloqueada até obter uma âncora de exploração efetivamente verificada e dois replays qualificados. Nenhuma nova build ou partida nesta etapa.
