# Dois testes de movimento na varanda

Em 28/11/2026, a mesma release `ffbc3bf2` carregou duas cópias do mesmo checkpoint, em processos novos. A água pareada estava ligada, com THIN e WIDE_WAKE, BAR de 1.024 MiB, oito workers, perfil Series S, saída 1920×1080 e geração de quadros desligada. Cada passagem durou 60 segundos. Nos primeiros 20 s o personagem ficou parado, nos 20 s seguintes houve dez pulsos de giro e nos últimos 20 s houve vinte pulsos de avanço. A janela ficou em foco, as entradas foram consumidas e as leituras periódicas registraram fila de compilação zerada nas duas passagens. Os efeitos da pose, da câmera de inatividade e do mundo continuam presentes.

| Trecho | FPS 1 / 2 | p95 em ms 1 / 2 | p99 em ms 1 / 2 | 1% low em FPS 1 / 2 | Draws médios 1 / 2 |
|---|---:|---:|---:|---:|---:|
| Parado | 17,94 / 18,96 | 111,01 / 74,96 | 146,62 / 98,82 | 5,50 / 9,59 | 6.069 / 6.194 |
| Giro | 17,75 / 19,40 | 86,30 / 71,58 | 222,76 / 86,11 | 3,45 / 10,55 | 6.454 / 6.309 |
| Avanço | 16,69 / 15,98 | 81,90 / 83,41 | 88,50 / 91,15 | 10,62 / 10,35 | 9.708 / 10.086 |

As janelas completas marcaram 17,43 e 18,11 FPS, com 37 e 5 intervalos acima de 100 ms. Para cada trecho o primeiro intervalo foi excluído, portanto a soma por trecho pode diferir da janela completa. Houve grande variação entre as caudas mesmo com a build e a entrada iguais. O A/B anterior da água tinha quatro janelas estacionárias em outra sessão e mediu 22,41 / 22,37 FPS. O novo ensaio mede variação de cena dentro de uma build. As duas séries não demonstram regressão entre versões.

## Onde investigar

| Contador do host, média das amostras | Parado 1 / 2 | Avanço 1 / 2 |
|---|---:|---:|
| Espera da GPU ao encerrar trabalho em voo (ms/quadro) | 5,13 / 0,87 | **10,57 / 15,44** |
| Esperas provocadas por fills de upload por quadro | 0,16 / 0,04 | **0,23 / 0,34** |
| Submissões recusadas pelo planejamento de passos na GPU por quadro | 0,18 / 0,02 | **0,23 / 0,35** |
| Preparação (ms/quadro) | 29,57 / 38,43 | 32,43 / 32,13 |
| Cópia de volta (ms/quadro) | 9,67 / 12,63 | 12,50 / 12,83 |

A espera aumentou nos dois percursos. Nas categorias de leitura do título, as ocorrências registradas se concentraram em fills de upload. Os números agregam amostras do host e podem incluir trabalho de GPU necessário. A fração que se pode evitar ainda é desconhecida. As últimas leituras de orçamento DXGI ocorreram antes das janelas medidas, com uso local de 5.212/6.751 e 5.301/6.799 MB, respectivamente. Elas não localizam evicções no trecho de avanço.

O ponto para a próxima intervenção é `Host::card_steps` no módulo `host/card_steps.rs`. Contar, em modo diagnóstico, quais fills recusados poderiam ler a origem de uma cópia anterior, quais esperam bytes parcialmente cobertos e quais perderam a correspondência entre recurso e endereço. Registrar o motivo e tempo da espera no mesmo envio. Comparar os bytes com execução sequencial em casos de cobertura integral, parcial, escrita interveniente e backing diferente. A leitura direta só merece um A/B em jogo se houver cobertura relevante e equivalência. Os commits `df01b38` e `44a942b` falharam em `git apply --check` na fonte local, e `7706eb9` altera o launcher e a documentação. [Implementação no Vice-Tay](https://github.com/TaynanGT/Vice-Tay/commit/df01b38) · [Retentativa e diagnóstico](https://github.com/TaynanGT/Vice-Tay/commit/44a942b) · [Teste de habilitação](https://github.com/TaynanGT/Vice-Tay/pull/374)

O experimento abrange a casa e o campo de visão vizinho. Ainda faltam barco, cidade, viagem prolongada e recuperação após pressão de memória.
