# Fita de entrada — benchmark reproduzível

Candidata isolada da referência ffbc3bf2; inspirada na gravação/reprodução de gamepad de [VIctory-NVIDIA 1082df39](https://github.com/trustno1-coder/VIctory-NVIDIA/commit/1082df39e78484fe60aa888cda04d8bebf03a774). Adaptação própria GPL-3.0-or-later para o Hub::poll local. Não incorpora aliases ou mudanças gráficas. O patch altera gameinput.rs e acrescenta gameinput/padtape.rs; 275 arquivos de referência, 276 na candidata, somente esses dois caminhos diferem. SHA-256 do patch 3fa5a5a1590c6abd42b22cd4a2723290a35e2bd082fbba4c7d34a66d78c2f8ee; release 8585446bbcebc362d30ad3e1a426b06ddad76ca2cec011bcc24e27d144a9fd62. Aplicação e reversão verificadas. Rust 1.98.1/MSVC, offline/locked; 15 testes GameInput aprovados, dos quais sete específicos de fita; 19 testes Python do monitor aprovados, quatro novos.

## Semântica

Apenas modo one-pad: a fita grava o controle virtual após combinar teclado de gameplay e gamepads; não grava teclas brutas nem entrada de outros aplicativos. Antes do marcador go, menus usam entrada normal; a partir de go, o controle virtual é exclusivo e o dispositivo de teclado fica neutro até o fim do processo. A gravação termina com stop; a reprodução termina no tempo end e neutraliza o controle. Arquivo texto versionado VIC-PADTAPE 1: tempo decimal em ms e sete campos hex de 32 bits (botões e bits dos seis floats). Parser estrito, estados em faixa, tempos ordenados, limite de 180 s/50 mil eventos/16 MiB, criação exclusiva e diretório de marcadores novo por tentativa. Erros fecham a entrada em estado neutro. A fita conserva as mudanças, não um estado para cada frame.

Os marcadores ready, go, active, stop, done, error separam espera, início real e conclusão; active registra o relógio UTC e a reprodução usa relógio monotônico. Atrasos e eventos colapsados são registrados, não ocultados. Reproduzir por relógio não torna o jogo determinístico: FPS, física, streaming, luz e câmera podem divergir. As sessões são piloto de entrada; não demonstram paridade de desempenho da nova build com a referência.

## Uso local

Aplicar experimentos/padtape-benchmark.patch numa cópia da fonte reconstruída por Preparar.ps1. Usar cargo test --offline --locked -p victory-hle --lib gameinput:: -- --test-threads=1 e build release. Preparar bancada com cópias verificadas de seed/cache, launcher play-benchmark.ps1 atualizado e hashes em config.json. Em PowerShell 7:

```powershell
./monitor/Testar-Varanda.ps1 -BancadaRoot $root -Pasta $bench -Experimento MAPEAMENTO -MapThreads 1 -Rodadas A1 -AtrasoCena 21 -Segundos 12 -TapeMode Record -TapePath "$bench/pilot.tape" -TapePulse @('4:L','8:W') -RegistrarStreaming
./monitor/Testar-Varanda.ps1 -BancadaRoot $root -Pasta $bench -Experimento MAPEAMENTO -MapThreads 1 -Rodadas B1,B2 -AtrasoCena 21 -Segundos 12 -TapeMode Replay -TapePath "$bench/pilot.tape" -RegistrarStreaming
python ./monitor/Comparar-Fitas.py $first $second --seconds 12
```

Para gravação humana, omitir TapePulse e pilotar somente durante a janela; evitar trocar foco. Não usar teclas de menu após go. Comparar-Fitas verifica hash da fita/launcher, opções efetivas, checkpoint, foco, cache, duração, atraso (máx. 40 ms) e ausência de eventos colapsados; compara draws em subintervalos e capturas correspondentes de início e fim (gradientes e luminância de quatro regiões). --scene-verified só depois da inspeção visual independente. Nenhuma qualificação automática se a pose/luz/carga não conferirem.

## Gravação piloto em 29/11

Rodada A1, 20261129T1936086827202. Fita SHA-256 c8ccd20a9c546172633563e346cd0614264b58eaa3aa09d991a6e3b20bee786c: 12.165 ms, cinco estados, giro do analógico direito de 4174 a 4375 ms e avanço de 8207 a 8414 ms; 241 presentes em 11,974 s, 20,13 FPS, p95 60,094 ms, dois acima de 100 ms, foco 24/24, compilação zero nas duas amostras e exit 0. São dados de demonstração da gravação, não ganho sobre a referência. O teste usou pulsos automatizados em vez de uma rota humana longa. As fitas, capturas e dados brutos ficam locais.

O volume C: chegou a cerca de 1,6 GiB durante a partida e recuperou aproximadamente 10 GB após a saída. A paginação temporária justifica manter reserva adicional para reprodução. Não excluir artefatos históricos.

## Duas reproduções em jogo: mecanismo aprovado, A/A rejeitado

B1: 20261129T1941380102162; B2: 20261129T1944279950089. Mesma fita SHA-256, release, launcher, checkpoint, cache e opções efetivas. O cache experimental foi realocado para E: via junção NTFS, preservando o caminho lógico. Conferidos os nomes, tamanhos e datas de 48.042 arquivos (3.565.194.071 bytes) e hashes de 128 arquivos amostrados deterministicamente. O cache de referência não foi modificado. A verificação integral por SHA-256 da cópia foi interrompida por custo de I/O. A reserva no C: durante as reproduções ficou acima de 3,8 GiB nas amostras; não houve alteração de paginação ou exclusão de arquivos históricos.

| Medição | B1 | B2 |
|---|---:|---:|
| Estados reproduzidos | 5 | 5 |
| Eventos colapsados | 0 | 0 |
| Atraso máximo da entrada | 8 ms | 6 ms |
| Término efetivo | 12.168 ms | 12.170 ms |
| FPS observado (janela de 12 s) | 15,15 | 11,28 |
| p95 | 127,305 ms | 208,869 ms |
| Quadros >100 ms | 23 | 34 |
| Foco | 24/24 | 24/24 |
| PSOs pendentes nas amostras | 0 | 0 |
| Exit | 0 | 0 |

Comparar-Fitas retornou 1 (rejeitado), sem erros de identidade, duração, fita, foco ou cache. Deriva mediana de draws: 6,68% no primeiro meio, 5,15% no segundo e 6,66% na janela inteira, acima do limite de 5%. Todos os quatro recortes de início e fim falharam no teste visual. Inspeção das imagens confirma mudança da câmera de inatividade e pose inicial (enquadramento distante no B1, próximo no B2), além de posição/orientação final distintas. A diferença do tempo de espera após o marco foi só 13 ms. O arquivo bruto padtape-aa-20261129.json e a montagem replay-aa-review.jpg estão locais; não publicar imagens, saves ou fita de gameplay.

Conclusão: gravação/reprodução funciona em duas partidas reais com todos os eventos; isso não prova determinismo do título. A fita atual não está qualificada para comparar forks. Não atribuir diferenças de FPS à implementação. Próximo trabalho: obter controle jogável fora da animação de inatividade (checkpoint de exploração ou percurso humano), implementar porta de início por marcos de imagem/pose antes de go e registrar pontos intermediários; só aceitar o A/A quando a cena inicial, as transições e a carga coincidirem. Não afrouxar o limite de draws, não repetir a mesma rotina esperando coincidência e não promover o patch à referência antes de paridade OFF/ON quando aplicável.

## Atualização posterior: porta visual

Os comandos acima documentam o piloto anterior. Novas execuções com fita exigem -GateManifest e -GatePython, conforme [PORTA-VISUAL.md](PORTA-VISUAL.md). O comparador revalida as amostras aprovadas e os dois marcos intermediários. Os resultados anteriores permanecem rejeitados e não devem ser requalificados retroativamente.
