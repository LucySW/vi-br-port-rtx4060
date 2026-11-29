# Coleta incremental

O [estado atual](../STATUS.md) concentra as decisões de investigação e promoção.

No Windows, abra PowerShell 7.2 ou superior nesta pasta com Git no PATH. `./Monitor.ps1` consulta repositórios públicos e cria `dados` ao lado dos scripts. A primeira execução estabelece a referência. A próxima armazena mudanças de SHAs, os commits entre as pontas, eventos por referência e os patches pequenos que puder recuperar. `./Monitor.ps1 -ReportHours 24` lê o estado local. `./Monitor.ps1 -Only 'edsuuu/VI-BR-PORT'` permite testar uma única fonte. O resumo de uma coleta parcial descreve apenas as fontes selecionadas.

`projetos.json` define as fontes e os feeds de issues e PRs. `dados/issues` contém o último estado de cada item observado com horário e URL. A primeira coleta lê seis horas e a próxima retoma o cursor. A API anônima do GitHub tem limites e informa cada falha no resumo. O Git mantém o histórico local mesmo quando a consulta de issues falha. Comentários, discussões e benchmarks independentes entram na revisão técnica a partir dos links.

Para registrar a tarefa recorrente na sessão Windows do usuário, execute `./Registrar-Coleta.ps1`. A tarefa usa o mesmo nome a cada registro e consulta os repositórios a cada 30 minutos. Uma execução programada adia a coleta ao encontrar o runtime aberto. A triagem interpreta separadamente os diffs e suas implicações no hardware. Use `Registrar-Decisao.ps1` para registrar uma decisão com sua evidência e `Cruzar-Pendencias.ps1` para atualizar o quadro.

`Medir-Trajeto.ps1 -Tentativa <diretório>` usa PowerShell 7.5 e os registros de um ensaio local de três segmentos de 20 s. Requer `janela.json`, `resultado.json`, `rodada.json`, `fim.json`, `trajeto.json`, `stderr.log` e `presents-runtime.csv` gerados pelo controlador do ensaio. Campos, critérios de aceitação e resultados estão no [relatório do percurso](../PERCURSO.md).

## Comparação A/A

Use Python 3.11 ou posterior com duas pastas de tentativas da mesma cena e configuração. O comparador verifica duração, foco, hashes do checkpoint, build, cache, entradas, contadores de compilação e ordem dos presents. O resultado inclui a carga mediana e os piores intervalos com ID, além de mediana, p95, p99, 1% low e fração do tempo acima de 33,33 ms. O limite inicial de 5% de diferença na mediana de draws é ajustável com `--draw-drift`.

```powershell
python ./Comparar-Controle.py $primeira $segunda
python ./Comparar-Controle.py $primeira $segunda --stationary-seconds 24 --scene-verified
python ./Cruzar-Timeline.py $timeline $presents
./Fila-Triagem.ps1 -Limite 12
```

Use `--scene-verified` após conferir posição, câmera e marcos pelas capturas. O JSON inclui os hashes das capturas e do CSV usados na decisão. Código de saída 0 indica qualificação, 1 indica evidência insuficiente ou rejeitada e 2 indica erro de leitura ou argumentos. Os dados vêm do runtime. A verificação de trabalho renderizado e apresentação efetiva usa a configuração e os artefatos da cena.

`Fila-Triagem.ps1` usa PowerShell 7.5 e lista referências por ID e versões de issues e PRs por URL e horário. A lista é informativa e preserva o cursor. Após cada coleta bem-sucedida em PowerShell 7.5, o monitor publica a lista resumida em `dados/fila-triagem.json`. Use a fila nas pausas dos testes e antes de intervenções de maior custo.

Para comparar a configuração de mapeamento, use `--vary-map-threads` em tentativas que registrem valores explícitos diferentes de `MapThreads`. As outras identidades continuam exigidas. Para perfilar a cauda, [compile a build diagnóstica com a sonda de IDs](../experimentos/README.md).

## Controladores canônicos de benchmark

`Testar-Thin.ps1`, `Testar-Varanda.ps1` e `Validar-Candidata.ps1` foram trazidos para o repositório. Informe as entradas e `BancadaRoot` explicitamente; a bancada histórica continua intacta. Instale `play-benchmark.ps1` como `launcher/scripts/play.ps1` numa cópia isolada, com hashes em `config.json`. O manifesto schema 2 registra as opções efetivas. `Comparar-Matriz.py` exige diferenças explícitas e únicas (`aa`, `parity`, `runs`, `same`, `threads`, `wave`); `marcos-key-lento.py` compara os marcos das quatro capturas. Não use `--scene-verified` sem conferir a cena. Consulte [BANCADA.md](../BANCADA.md) para ordem, pré-condições e matriz. `Priorizar-Triagem.py` ranqueia a coleta local sem alterar o cursor; o ranqueamento não substitui inspeção de diffs.
