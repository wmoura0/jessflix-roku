# JessFlix Roku v1.7.0

## Base e escopo

Base conferida em `main`: `281f19aa9fd2419b20d09e91c3637d4036a6c69f`.
O usuário informou que a Fase A da v1.6.0 funcionou no Roku Express físico,
com `DISK_PAGE_READY`, `UI_GRID_PUBLISHED` e `CATEGORY_PAGE_PUBLISHED`.
A v1.7.0 preserva essa implementação. A validação física desta versão ainda não
foi realizada; os testes descritos abaixo são executados fora do dispositivo.

As instruções da v1.7.0 e a referência visual enviada pelo usuário prevalecem
sobre o layout anterior. Os arquivos históricos do Figma e o relatório da v1.6.0
foram preservados. Não foram incorporados títulos, capas ou canais ilustrativos
à aplicação.

## Interface e navegação

- Sidebar global permanente somente na Home. TV, Filmes, Séries, Minha Lista,
  Buscar e Configurações não exibem esse menu. BACK dessas seções retorna à Home,
  esvazia a pilha de seções e restaura o foco no destino correspondente do menu.
  Detalhes, episódios, player e gerenciador de categorias mantêm seus retornos
  intermediários.
- TV utiliza três colunas: categorias, canais e preview/programação. Filmes e
  Séries utilizam categorias verticais e grid de quatro colunas por duas linhas.
  As categorias reutilizam onze slots e percorrem toda a lista real com D-pad;
  o grid reutiliza oito slots, independentemente do tamanho do catálogo.
- Header global contém somente relógio/data. Os glifos decorativos de busca e
  perfil foram removidos; não há sino/notificações nem controle vazio visível.
- Home mantém Hero, backdrop, título, metadados, sinopse, Assistir agora e Mais
  informações. O Hero continua usando o fluxo de playback/resume validado.
  Continuar assistindo usa imagem horizontal com crop proporcional; Filmes e
  Séries usam capas verticais 2:3. Todos têm título abaixo da imagem e borda de
  foco vermelha. Trilhos ausentes não deixam um espaço reservado vazio.
- Configurações apresenta somente Conta, Categorias ocultas e Diagnóstico.
  Reprodução e Aparência foram removidos. Conta mantém configuração da fonte,
  transferência LAN, desconexão com confirmação e saída; Diagnóstico mantém
  atualização e limpeza de cache. Categorias ocultas continuam separadas por
  TV, Filmes e Séries. O resumo não expõe senha, usuário ou scope com usuário.
- A ordem de pintura do painel de detalhes de Configurações foi corrigida;
  separadores do menu principal ficam ocultos durante o drilldown.

### Medidas implementadas

O SceneGraph mantém a resolução lógica existente de **1920×1080**, escalada pelo
Roku para **1280×720**. Não há uma segunda árvore HD nem alteração das coordenadas
do player fullscreen, login ou detalhes. A conversão abaixo é exatamente 2/3:

| Elemento | Coordenadas/tamanho lógico FHD | Equivalente HD |
| --- | --- | --- |
| Categorias de TV/Filmes/Séries | origem 30,155; largura 360 | origem 20,103; largura 240 |
| Canais | origem 420,155; largura 675 | origem 280,103; largura 450 |
| Preview, mesmo Video existente | 1120,155; 765×420 | 747,103; 510×280 |
| Grid de Filmes/Séries | origem 420,155; 4×2 slots | origem 280,103; 4×2 slots |
| Card de Filmes/Séries | 255×445; imagem 255×382 | 170×297; imagem 170×255 |
| Card vertical da Home | 240×420; imagem 240×360 | 160×280; imagem 160×240 |
| Continuar assistindo | 340×230; imagem 340×168 | 227×153; imagem 227×112 |

EPG permanece diretamente abaixo do preview, com programa atual, progresso,
próximo programa e lista de programação. Focar um canal altera a informação/EPG,
sem trocar o vídeo. Primeiro OK inicia preview; segundo OK no mesmo canal promove
exatamente o mesmo Video para fullscreen. Não foi criado um segundo decoder.
`ResolveLivePage` não foi alterado.

## Busca independente da persistência da Task

O dispatcher passa `localDirect` antes de qualquer BUILD/validação de `m.store`.
Cada RUN recebe scope, navegação, geração, revisão, consulta/filtro/página,
manifestos, categorias, política adulta, categorias ocultas e referências de
favoritos. Em Xtream não recebe arrays globais de VOD/Séries. Live utiliza o
conjunto já residente; M3U utiliza os pools existentes, sem criar outro índice
residente completo.

`DiskResolveLocal` percorre os dados compactos e hidrata somente a janela de
resultados. A busca em disco lê **no máximo dezesseis blocos por RUN**, cada bloco
com até 64 linhas. Publica resultados parciais e devolve uma continuação compacta
(bloco, contagem, até seis resultados). O Root cede a execução entre RUNs e só
continua se a consulta ainda for a atual. Outro filtro, consulta, navegação ou
scope invalida a resposta. Mudança real do catálogo durante continuação reinicia
uma consulta com contexto novo; nunca tenta recuperar `m.store` com BUILD/retries.
Tipos não solicitados não são lidos.

Diagnósticos implementados, sem logar a consulta ou credenciais:

- `SEARCH_REQUEST`
- `SEARCH_DISK_RESOLVE_START`
- `SEARCH_RESULTS_READY`
- `SEARCH_RESULTS_PUBLISHED`
- `SEARCH_STALE_IGNORED`

A UI informa que a busca abrange o catálogo disponível no dispositivo. Não promete
pesquisa remota completa de itens ainda não consultados. Consulta vazia também é
local. Paginação permanece limitada a seis resultados; nenhum resultado gera
ContentNodes para o restante do catálogo. Busca antiga não cria continuação nem
loop `search → stale → build`.

## Prevenção de downloads globais e favoritos

`ensureDiskCategory` rejeita `all`, `favorites` e categoria vazia como requisição
de rede. Abrir Filmes/Séries seleciona uma categoria real. “Todas” não baixa nem
reconstrói o catálogo global: usa o estado local ou pede seleção de categoria.
Recuperação de arquivo ausente também não dispara um download de `all`.

A compactação/manifestos/LRU da v1.6.0 foram preservados. Se o servidor ignorar
`category_id`, a resposta continua sendo compactada em disco, com
`residentCount=0`; não é convertida em catálogo residente ou árvore de nós.

Minha Lista também recebe contexto explícito por RUN. Resolve IDs nos blocos
compactos e no Live existente. Para referência legada ausente localmente,
resolve **um ID por vez** por `vod_info`/`series_info`, sem `vod_streams=all` ou
`series_list=all`. A Task salva um bloco compacto de uma linha com seis campos,
separado por scope hash/tipo/ID em `tmp:/`; não conserva sinopse, URL de playback,
credenciais ou lista de episódios. A próxima página consulta esse snapshot.
Não há hidratação simultânea de todos os favoritos.

Cada ID ausente é tentado uma vez por sessão de fonte, evitando retry infinito
em ID removido, servidor indisponível ou falha de escrita. Troca de fonte limpa
as tentativas. Snapshots são metadados em disco referentes a IDs pessoais, não
cache de bitmaps; arquivos temporários não substituem o Registry de favoritos.
Se a API não conseguir resolver um ID, a referência salva é preservada, e os
itens já disponíveis continuam navegáveis.

## Imagens e limites

- `loadWidth`/`loadHeight` limitados às áreas exibidas; Hero 770×505, capas da Home
  240×360, grid 255×382 e logos 38×38. Não há pedido de decode 600×900 para esses
  elementos. Mantemos as URLs reais; não presumimos variantes de tamanho que a
  origem não anunciou.
- `scaleToZoom` mantém proporção e preenche a área com crop. Capas têm área 2:3;
  landscape tem área horizontal própria. O fundo de fallback é escuro, sem
  grandes áreas bordô ao redor de imagem pequena.
- A Home liga URIs somente aos trilhos que intersectam a janela; rolar libera
  trilhos fora dela e o Hero fora de vista. Retornar restaura suas URIs.
  Sair das telas libera URIs dos slots. Não foi criado cache ilimitado de posters.
- Foco usa borda vermelha sem animação/escala adicional, priorizando D-pad,
  estabilidade e memória do Roku Express 3960BR.
- Ler/compactar arquivos permanece nas Tasks; o render thread recebe metadados,
  contagens e páginas. O caminho `disk descriptor → DiskResolvePage → disk read →
  page ready → UI grid published → category page published` foi preservado.

## Validação

Ferramenta: `brs@0.45.0`, instalada fora do checkout. Todas as suítes anteriores
foram mantidas. As expectativas visuais de `test_v160_ui.py` foram atualizadas
somente onde a v1.7.0 substitui explicitamente a geometria/navegação anterior.
O teste de bootstrap que autorizava download global pela Busca agora verifica
sua ausência, conforme o requisito novo. O harness inclui a nova dependência de
restauração do foco da Home; nenhuma suíte foi desabilitada.

| Suíte | Resultado |
| --- | --- |
| `test_cloud_regressions.py` | PASS |
| `test_catalog_experience.py` | PASS |
| `test_v151.py` | PASS |
| `test_v152.py` | PASS |
| `test_v153.py` | PASS |
| `test_v153_bootstrap.py` | PASS |
| `test_v154.py` | PASS |
| `test_v155.py` | PASS |
| `test_v160.py` | PASS |
| `test_v160_ui.py` | PASS |
| `test_v170.py` | PASS |

Comando por suíte: `python3 scripts/test_<nome>.py --brs <brs@0.45.0>`.
Execução completa, sem `--quick`. Os dois testes de interface foram repetidos
após os ajustes finais de foco; não houve mudança funcional posterior.

Auditorias: parse dos 37 BrightScript; 22 XML válidos; todas as referências
literais `findNode` dos controladores presentes no XML; oito slots de posters e
um Video; ausência de notificações; `ResolveLivePage` idêntico à base;
`git diff --check`; pacote v1.6.0 preservado byte a byte.

Empacotamento: `out/jessflix_roku_v1.7.0.zip`, somente `manifest`, `source`,
`components` e `images`. O validador compara os bytes com o checkout e verifica
77 entradas, referências `pkg:/`, XML, CRC e os chunks das 17 imagens PNG.
O pacote não inclui relatórios, testes, dados ilustrativos ou arquivos privados.
`deploy_roku.ps1` agora empacota e envia explicitamente o ZIP v1.7.0; antes apontava
para o antigo `jessflix_roku_dev.zip`, mesmo após empacotar outra versão. Nenhum
deploy ou teste no aparelho foi executado nesta sessão.

PowerShell não está instalado neste executor Linux. O script histórico
`test_roku_suite.ps1` (fixado em v1.5.4) foi preservado e não é contado como suíte
executada. As auditorias de XML, versão, referências, sintaxe e empacotamento desta
entrega foram executadas pelo pipeline Python/BrightScript descrito acima.
O empacotador/deploy PowerShell permanece disponível para uso no computador do
usuário; sua execução em Windows não foi declarada validada.
As onze suítes passaram. A suíte longa `test_v154.py` concluiu 1.169 asserções,
incluindo 100 ciclos entre três seções, LRU e callbacks obsoletos. A v1.7.0
acrescenta oito cenários; testes adicionais de interface foram repetidos depois
do ajuste do rodapé, fontes e foco. A validação física permanece pendente.

O ZIP final possui 1286841 bytes. SHA-256:
`a539f29fa096712f801ee3592485a5baf2eb9566c3967450211a3da081ecbea3`.
O SHA do commit é informado na entrega, evitando referência circular no relatório.

### Cobertura adicional da v1.7.0

`test_v170.py` executa funções de produção, descartando `m.store` entre RUNs:

- Busca de 2.300 filmes em três RUNs limitados; filtro de Séries, páginas,
  categorias ocultas e cancelamento de consulta antiga; nenhum download global.
- Favoritos em disco, referência ausente resolvida por ID, tentativa única,
  leitura de snapshot e endpoint real com fronteira HTTP simulada. Verifica
  snapshot de seis campos, scope hash e descarte dos episódios no lookup pessoal.
- Quatro colunas, oito posters, onze categorias e scroll por mais de 70 categorias.
- Abertura dos controladores reais de Filmes/Séries solicita somente a categoria
  específica; nenhuma requisição global ao abrir as telas.
- Carregamento/liberação/restauração dos trilhos e Hero da Home.
- 100 ciclos × três seções: ausência de sidebar nas seções, retorno à Home,
  restauração de foco e pilha sem crescimento.

As suítes anteriores também cobrem preview, EPG, promoção do mesmo Video,
fullscreen, resume, favoritos, filtros, detalhes/temporadas/episódios, 50 mil VOD,
21 mil séries, LRU, parser em blocos e navegação prolongada. Esses testes simulam
Task/IO/SceneGraph; não medem a heap, FPS ou decoder real do Express.

## Adaptações do SceneGraph e teste físico pendente

A escala FHD→HD pode arredondar um pixel em coordenadas fracionárias. Fontes são
as nativas regular/negrito, preservando legibilidade; não se promete igualdade
pixel a pixel com Inter. Posters usam o recorte nativo proporcional com foco
retangular; não há máscara grande ou animação pesada. Os títulos podem ocupar
até duas linhas abaixo da capa, com truncamento quando necessário. O Hero e os
trilhos usam apenas o conteúdo real disponível; metadados ausentes não são
inventados.

No Roku Express 3960BR, validar ainda: legibilidade a distância, recorte de capas,
consumo/avisos de textura, latência de D-pad, rede real e todos os percursos de
BACK solicitados. Conferir especialmente preview de A → foco em B sem trocar
vídeo → OK em B → segundo OK em B → fullscreen → BACK → TV → BACK → Home;
Filmes/Séries com categoria e posição restauradas; Busca cancelada durante scan;
favoritos antigos após reinício e sem catálogos globais locais. Os testes desta
entrega **não constituem validação física da v1.7.0**.

v1.7.0 reorganiza TV ao vivo, Filmes e Séries em experiências full-screen com categorias verticais, corrige os cards da Home, simplifica Configurações e corrige a Busca preservando integralmente a arquitetura disk-backed/anti-OOM validada fisicamente na v1.6.0; validação física no Roku ainda necessária.
