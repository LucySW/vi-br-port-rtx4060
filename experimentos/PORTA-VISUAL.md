# Porta visual do benchmark — PADTAPE

## Estado

A fita de entrada já passou 15 testes Rust e funcionou em duas reproduções reais. A/A de desempenho anterior foi rejeitado por variação da câmera/pose e carga. Não alterar a referência ffbc3bf2 ou atribuir ganho à fita. Nesta etapa, acrescentamos uma porta visual antes de go, marcos intermediários e verificação independente dos arquivos. Nenhuma nova partida iniciada: ainda não existe uma âncora comprovada de exploração livre. A imagem de Jason no corrimão não comprova controlabilidade.

## Preparação da âncora (local, não versionar)

Usar a build de fita isolada e uma cópia do checkpoint. Uma pessoa confirma que o personagem responde efetivamente ao controle, posiciona a câmera e captura a área cliente com o recorte 1560×780 do controlador (não desktop completo). Escolher duas regiões de geometria estática, distantes entre si, e uma região que contenha pose do personagem. Evitar céu uniforme, HUD, água animada e reflexos. Manter arquivo PNG e manifesto lado a lado. Obter SHA-256 do PNG com Get-FileHash; converter hash para minúsculas. Exemplo de esquema (valores ilustrativos, não uma âncora pronta):

~~~json
{
  "schema": 1,
  "purpose": "exploration",
  "humanVerifiedControl": true,
  "controlEvidence": "Descrever a verificação real do movimento e local exato",
  "image": "anchor.png",
  "imageSha256": "SUBSTITUIR_PELO_SHA256_REAL",
  "size": [1560, 780],
  "rois": [
    {"name":"geometria1","kind":"geometry","box":[80,210,350,570]},
    {"name":"geometria2","kind":"geometry","box":[470,80,690,480]},
    {"name":"pose","kind":"pose","box":[700,320,1100,650]}
  ]
}
~~~

A verificação humana é uma declaração explícita, não uma detecção automática de exploração. As coordenadas são apenas exemplos. Validar o manifesto com Python que tenha NumPy/Pillow: python -B monitor/Porta-Visual.py caminho/anchor.json. Não converter fotos históricas de animação em âncoras de exploração.

## Operação

Ao executar Testar-Varanda.ps1 com TapeMode Record ou Replay, informar também -GateManifest e -GatePython (caminho absoluto do interpretador). GateTimeout padrão 30 s. O controlador aguarda dois quadros consecutivos com foco e todas as regiões aceitas, em até 2,5 s entre as capturas. Usa a mesma imagem aprovada como captura inicial; não cria go se não houver correspondência. A imagem não deve ter mais de 1,5 s no início efetivo; comparador revalida o tempo. A aprovação exige gradientes assinados em dois eixos, correlação >= 0,80, delta médio de luminância <= 10/255 e desvio de gradiente >= 2. A fita registra dois marcos em 1/3 e 2/3 da janela (captura até 1 s do alvo); o comparador exige ambos, duas amostras prévias verificáveis, hashes, foco, cache, identidade da fita, limite de deriva de draws e inspeção visual. O tempo de captura é registrado; não confundir semelhança visual com determinismo.

O piloto histórico foi reavaliado offline: o autocontrole de três recortes de B1 passou; a comparação B1/B2 divergente falhou em todos (correlações 0,0035; 0,0221; -0,0121). Esses recortes são evidência de rejeição de enquadramento, não certificação de gameplay. O novo comparador também rejeita os dados antigos por falta de evidências de porta e marcos. Sem nova execução em jogo, não afirmar que o controlador completo já foi exercitado ao vivo.

## Próximo passo bloqueante

Obter uma única rota humana curta em exploração livre e o respectivo estado inicial. Gravar nessa condição, reproduzir duas vezes, verificar os quatro momentos e qualificar o A/A. Se o estado não for alcançado, registrar rejeição e não repetir indefinidamente. Depois comparar bases em ordem de menor custo e evidência disponível, sem mudar resolução, qualidade ou perfil para criar uma vantagem artificial. Manter os ensaios de GPU serializados. C: cerca de 12,4 GiB livres e E: cerca de 439 GiB na última leitura; não copiar novos caches pesados para C:, pois houve pressão de paginação em partidas anteriores. Não excluir nada sem autorização.
