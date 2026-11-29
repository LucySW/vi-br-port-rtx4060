# Experimentos do runtime

## Identidade de quadros na timeline

`ids-present-timeline.patch` aplica sobre a fonte reconstruída com os dois patches do repositório. Aplique em uma cópia da fonte. Os eventos estão no build `diagnostics` e usam a sonda de timeline existente.

```powershell
git apply --check <caminho>/ids-present-timeline.patch
git apply <caminho>/ids-present-timeline.patch
cargo test -p victory-gpu --features diagnostics --lib timeline::report::tests -- --test-threads=1
cargo build -p victory --features diagnostics --profile diag
```

O evento de fim de `PresentX` ganha `title_frame`. O retorno de `DXGI Present` recebe o mesmo identificador e o HRESULT em 32 bits sem sinal. O agendamento assíncrono pode separar os eventos no tempo. A timeline continua encerrando a coleta pelo evento do título, então as bordas da captura podem ter marcadores sem par.

Use [Cruzar-Timeline.py](../monitor/Cruzar-Timeline.py) com a timeline Chrome e o CSV de presents da mesma execução. O script conta apenas intervalos com IDs consecutivos entre dois retornos DXGI com HRESULT zero, ambos presentes no CSV. Os spans conhecidos de trabalho da GPU são unidos antes de calcular a interseção com o intervalo. O tempo sem span é tempo sem submissão registrada no recorte e pode ser afetado pelas bordas da captura. Os resultados instrumentados servem para atribuição e a build de referência para comparar desempenho em release.

## Reutilização e agrupamento de vistas de memória

`map-alias-upstream.patch` aplica sobre uma cópia da mesma fonte reconstruída e deixa os mecanismos desligados por padrão. O patch deriva de [edsuuu f6387709](https://github.com/edsuuu/VI-BR-PORT/commit/f6387709daa78a72be935456a0d802ca35a3fae2) e [edsuuu 1307adb4](https://github.com/edsuuu/VI-BR-PORT/commit/1307adb4010dc05e6f33b10ed85388b509682702), distribuídos sob GPL-3.0, ambos com crédito `Co-Authored-By: Claude Opus 5.5`. A adaptação ajusta o contexto de um hunk à revisão anterior a `truth_compare`.

```powershell
git apply --check <caminho>/map-alias-upstream.patch
git apply <caminho>/map-alias-upstream.patch
$env:VICTORY_MAP_THREADS = '8'
cargo test -p victory-hle --lib xmem::tests -- --test-threads=1
```

`VICTORY_MAP_SAME=1` pode reaproveitar um alias cuja origem continua igual. `VICTORY_MAP_RUNS=1` pode mapear uma faixa de fontes consecutivas como uma vista, preservando a ordem de operações dependentes. Alterar uma página em uma vista agrupada pode reinstalar as demais. Em gameplay, medir as duas flags separadamente com a mesma contagem de threads e trocar o checkpoint ou a rota apenas depois de qualificar novo controle. `Preparar.ps1` continua aplicando somente os patches de referência.

## Fita de entrada para benchmark

[padtape-benchmark.patch](padtape-benchmark.patch) — implementação isolada, inspirada em VIctory-NVIDIA 1082df39, com captura do controle virtual e reprodução exclusiva por relógio monotônico. [Protocolo, testes e resultado A/A](PADTAPE.md). Mecanismo aprovado em duas reproduções reais; equivalência de cena rejeitada. Não usar para comparação de desempenho até qualificar início e trajetória.

A [porta visual](PORTA-VISUAL.md) passa a ser obrigatória para novas sessões PADTAPE; as instruções e resultados anteriores são históricos.
