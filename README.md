# VI-BR-PORT para RTX 4060

Patches experimentais para a camada de compatibilidade [VI-BR-PORT](https://github.com/edsuuu/VI-BR-PORT), com foco em placas NVIDIA de 8 GB. O projeto reaplica as alterações sobre a revisão upstream `2954325320735fa8b56a15e7f3e9654965e3462e` e compila a fonte localmente.

## Compilar no Windows

Use Git, PowerShell 7.2 ou superior, Rust com a toolchain indicada pelo repositório de origem e Visual Studio Build Tools com MSVC x64 e Windows SDK. O script busca a revisão fixada e monta a fonte em uma pasta nova.

```powershell
./Preparar.ps1 -Destino ../vi-br-port-fonte
```

O executável fica em `../vi-br-port-fonte/target/release/victory.exe`. Use `-SomenteFonte` para reconstruir a árvore sem compilar.

## Alterações

- `0001-experimental.patch` preserva os ajustes locais de tradução, descritores, BVH, geometria, seleção de mips, readback e instrumentação dos tempos de apresentação.
- `0002-agua-wave-pareada.patch` adiciona tradução em wave pareada e seleção por hash, com testes. A opção permanece desligada até ser configurada. Para o experimento da água, use apenas `VICTORY_WAVE_PAIRED_FOR=5dc3b25986622949`. Separe os caches das execuções com e sem essa opção.

Consulte [VALIDACAO.md](VALIDACAO.md) para os resultados e as condições dos testes. A licença dos patches é GPL-3.0-or-later, seguindo o projeto de origem. Os créditos e as revisões das principais mudanças estão em [ORIGEM.md](ORIGEM.md). [Texto da licença](LICENSE)

## Desenvolvimento e resultados

A meta é 30 FPS renderizados durante exploração na RTX 4060 de 8 GB. O último A/B comparável ficou em 20,81 FPS na rota de referência e 20,91 FPS na variante de seleção de páginas do relay. A variante ficou experimental após piorar o p95 no avanço. A próxima etapa é medir onde se concentram os 6–7 ms de mesclagem dos dados devolvidos pela GPU nesse trecho. [Relatório de otimização](OTIMIZACAO-2026-11-28.md)

[Percurso piloto](PERCURSO.md) · [Plano vigente e critérios de decisão](METODO.md) · [Auditoria de código e medições externas](AUDITORIA-2026-11-28.md) · [Coletor incremental](monitor/README.md)
