# JessFlix Roku v1.7.1

## Base, evidência e diagnóstico

Base obrigatória conferida: `main`, commit
`83296361c29d514ef367cb3ae2827313ee1de038` (v1.7.0).

O pedido inclui fotografias do Roku Express 3960BR e uma sequência do teste
físico: página de Filmes vazia, novo download/compactação e depois publicação de
oito itens. Também informa Home Seed concorrente, Busca por `sim` sem encontrar
uma série disponível no provedor e uso de pôster vertical no Hero. Não foi
fornecido um log bruto completo com todos os tempos/IDs. As conclusões abaixo
separam os fatos relatados das causas verificadas no código e nos testes.

Foram encontradas quatro causas concretas:

1. A fila impedia novos seeds fora da Home, mas não interrompia cooperativamente
   um seed já ativo. Uma categoria também podia aguardar um BUILD de manutenção
   já iniciado ou outro download antigo.
2. `executeDiskCatalog` dependia de `m.diskScope`, `m.diskGeneration` e
   `m.diskCache` entre RUNs. Ao perder esse estado, podia apagar todos os arquivos
   `jf_153_`, inclusive blocos ainda referenciados pela Scene. Essa dependência
   explica um caminho reproduzível de descritor órfão e redownload; o trecho de
   log fornecido não prova retrospectivamente qual evento apagou cada arquivo.
3. A primeira página precisava percorrer os blocos para produzir contagens por
   política, mesmo após o download ter acabado de compactar os mesmos dados.
4. A Busca v1.7.0 consultava só o cache local de categorias. O Hero preferia
   cover/icon, tinha uma área retangular isolada e um retorno antecipado que
   atualizava somente a imagem.

## Prioridade interativa e integridade do cache

A seleção/entrada em categoria tem prioridade sobre downloads antigos, Home
Seeds, construção de índice de Busca e manutenção. A fila escolhe primeiro a
requisição correspondente ao tipo/categoria visível. Seeds pendentes ficam
marcados/deferidos; não são despachados fora da Home. Índices de Busca pendentes
não são confundidos com seeds quando o usuário retorna à Home.

Um seed da própria categoria solicitada é promovido e continua. Trabalho ativo
não necessário recebe `cancelRequested`; o downloader chama `AsyncCancel` e o
parser verifica o cancelamento entre blocos. Arquivos parciais são removidos e
não se publica um manifest parcial. O prefixo de escrita é único por operação.
Se o trabalho terminar antes do cancelamento, seu descriptor completo pode ser
aproveitado. Não foi introduzido sleep, retry cego ou timeout maior.

BUILD de manutenção pode ser interrompido ao chegar uma categoria interativa;
é uma operação de leitura. A resposta antiga continua sujeita à correlação por
requestId. Novos BUILDs de manutenção ficam adiados fora da Home. Categorias e
suas preferências continuam disponíveis através de seus metadados pequenos,
sem exigir BUILD do catálogo de mídia.

Cada RUN de download recebe `diskDescriptors` explicitamente. Foi removida a
limpeza ampla de `jf_153_` baseada em estado volátil. A Task verifica o marcador
e todos os blocos do descriptor antes de reutilizá-lo; não conserva só um
manifest cujo arquivo de dados desapareceu. O cache de categorias mantém o LRU
existente de três datasets por tipo e orçamento de 32 MiB.

Sem cache, a seleção mantém o estado de carregamento e aguarda a compactação;
não publica uma página vazia intermediária. Com cache inválido, remove o
descriptor órfão e faz uma recuperação direcionada e limitada. Um erro persistente
continua sendo erro, não um ciclo de downloads.

Durante a própria compactação são calculadas contagens numéricas por bloco
para a categoria/política corrente. O manifest transporta essas contagens e uma
chave de política. A Scene as reutiliza, permitindo ler a primeira página em um
único bloco quando os primeiros oito itens cabem nele. A troca da política
adulta/oculta invalida contagens incompatíveis. Arquivos antigos sem contagens
continuam usando o caminho de leitura já existente, que produz o cache de
contagens na primeira consulta. Para respostas que ignoraram category_id, o
manifest também guarda um intervalo inicial/final de blocos e uma contagem por
categoria, sob chave de política. São metadados numéricos por categoria, sem
mapa de IDs ou objetos de mídia. A seleção salta ao intervalo correspondente e
não baixa novamente o mesmo dataset; mudança de política invalida esse atalho.
O clique em uma categoria já armazenada também deixou de chamar a Task de
rede apenas para confirmar o cache.

Logs adicionados: `INTERACTIVE_CATEGORY_PRIORITY`, `HOME_SEED_CANCELLED`,
`HOME_SEED_DEFERRED_FOR_INTERACTIVE`, `CATEGORY_CACHE_VALID`,
`CATEGORY_CACHE_INVALID`, `CATEGORY_CACHE_RECOVERY`, `CATEGORY_NETWORK_REQUIRED`
e `CATEGORY_FIRST_VISIBLE_MS`. Este último mede da solicitação da página até a
publicação dos campos dos cards na SceneGraph; não mede apresentação física do
frame pela GPU. Valores do interpretador cloud não são tratados como latência
do Roku físico.

## Busca global disk-backed

Na primeira consulta não vazia, os tipos necessários são preparados por índices
globais separados do LRU de categorias:

- Séries: `series_list` / `get_series`, `categoryId=all`.
- Filmes: `vod_streams` / `get_vod_streams`, `categoryId=all`.
- Canais: Live já residente; não dispara VOD/Séries.
- Todos: Live pode ser publicado imediatamente, enquanto os dois índices são
  preparados e consultados progressivamente.

Esses downloads globais são a exceção expressamente autorizada para Busca.
Entrar em Filmes/Séries ou abrir Minha Lista continua sem solicitar catálogo
global. O caminho de API desvia para `AsyncGetToFile` antes do GET que retornaria
string. O parser existente lê blocos de até 64 KiB e faz ParseJson de um registro
por vez; nunca executa ParseJson no array global.

O índice contém apenas ID, nome/título, categoria, arte sanitizada, extensão e
timestamp. Tem `residentCount=0`, limite bruto de 64 MiB e compacto de 16 MiB por
dataset; o conjunto global usa o orçamento de 32 MiB do cache compacto. Índices
globais e categorias têm descriptors/prefixos separados, evitando que o LRU de
uma categoria expulse o índice global. A memória da Scene guarda apenas esses
metadados, não o catálogo de mídia.

Scope e geração da fonte controlam a invalidação. Índices são reutilizados entre
consultas na sessão; não são Registry. Descriptors obsoletos são enviados para
limpeza na Task. Uma mudança de conta/fonte não consulta o índice anterior.
Arquivo ausente aciona uma recuperação controlada. Falhas de rede/espaço não
causam redownload a cada caractere; a atualização da fonte permite nova tentativa.
A duração do cache em `tmp:/` acompanha a sessão/armazenamento temporário do canal;
não se promete reaproveitamento após o Roku remover esse armazenamento.

A leitura continua incremental: até dezesseis blocos compactos por RUN, um bloco
de no máximo 64 registros por vez e até seis resultados por página. O cursor
carrega só contagem, posição e a janela limitada. Consulta/filtro/navegação
obsoletos são descartados. Mudar para um filtro que não precisa do download ativo
ou sair da Busca cancela/deferre esse trabalho sem afetar o cache válido.

A comparação é parcial, sem diferença de maiúsculas e com normalização de
acentos. O nome exibido permanece intacto. Há um caminho rápido para texto sem
acentos. `raw.name` e o fallback `raw.title` alimentam o mesmo campo compacto.
As políticas adulta e de categorias ocultas continuam sendo aplicadas.

O Keyboard montado tem observer de texto com teardown explícito. Digitação e
filtros passam por debounce de 300 ms; o índice é deduplicado/reutilizado, não
baixado a cada tecla. Cancelar o teclado restaura a consulta anterior. A UI
mostra “Preparando busca de séries...”, “Preparando busca de filmes...” ou
“Buscando no catálogo...”; só apresenta resultado vazio final após concluir as
fontes necessárias. Falha é apresentada como falha, não como zero confirmado.

Logs: `SEARCH_GLOBAL_INDEX_REQUIRED`, `SEARCH_GLOBAL_INDEX_DOWNLOAD_START`,
`SEARCH_GLOBAL_INDEX_READY`, `SEARCH_GLOBAL_INDEX_CACHE_HIT`,
`SEARCH_GLOBAL_INDEX_INVALID`, `SEARCH_SCAN_START`, `SEARCH_RESULTS_READY` e
`SEARCH_RESULTS_PUBLISHED`. Não incluem consulta ou credenciais.

## Minha Lista e Hero

Minha Lista volta a exibir a sidebar global JessFlix com o destino ativo em
vermelho. Os quatro filtros continuam no conteúdo, separados do menu global.
O conteúdo foi reposicionado depois da largura da sidebar. Esquerda no primeiro
filtro alcança o menu; direita restaura o foco folha; BACK retorna à Home sem
acrescentar seções à pilha. TV, Filmes e Séries mantêm fullscreen sem essa sidebar.
Minha Lista continua exclusivamente favoritos, resolvidos por disco/ID.

`applyHeroItem` é o único responsável por identidade, imagem, labels, metadados,
botões e alvos de ação. O retorno que atualizava só a imagem foi removido. A
imagem é escolhida nesta ordem: backdropUrl, backdrop, landscapeUrl e cover/icon.
O conjunto é uma única composição, sem o retângulo bordô que separava a imagem.
Dois pequenos gradientes alfa (512×1 e 1×128) integram o texto e a arte ao fundo.
O texto auxiliar de Continuar assistindo foi ocultado para não parecer legenda
do Hero.

Backdrop real ocupa a composição horizontal, sem deformação. Cover vertical
usa scaleToFit proporcional na região direita e os mesmos overlays; não é
esticado como backdrop. Sem imagem, limpa a URI anterior. Os metadados ausentes
ficam ocultos, sem sinopse inventada ou consultas pesadas em lote. A arte fica
oculta durante carregamento/falha para não conservar visualmente a imagem do
item anterior. Assistir e Informações usam o mesmo heroFeaturedItem.

Decode: backdrop limitado a 1024×576; cover a 280×420, abaixo da altura lógica HD
que gerou o warning 513×769. Há somente um Poster de artwork, sem duplicar bitmap
ou introduzir cache de posters. Sair da janela/Home libera a URI. As dimensões
lógicas da cena permanecem FHD, com escala nativa para 1280×720; fontes nativas regular/negrito substituem Inter; recortes
continuam sujeitos ao arredondamento/renderer nativo do Roku.

## Preservação funcional

`ResolveLivePage` permanece byte a byte igual à base. Preview, EPG abaixo dele,
primeiro/segundo OK, promoção do mesmo Video e BACK do player não foram
reescritos. A aplicação continua com um Video/decoder, oito slots de seção, seis
resultados de Busca e onze slots reutilizáveis de categorias. Catálogos
VOD/Séries não foram convertidos em arrays residentes ou ContentNodes globais.
Resume, temporadas/episódios, filtros e favoritos permanecem nos fluxos existentes.

## Testes e auditorias

As suítes anteriores foram preservadas. Asserções que exigiam manutenção na
frente da tela ou proibiam o novo índice global foram atualizadas para os
requisitos explícitos da v1.7.1. Os fixtures distinguem retorno à Home para
manutenção de paginação interativa. O observer dinâmico do Keyboard passou a ter
auditoria de ciclo de vida/teardown, mantendo os observers de tela em init.
Nenhuma suíte foi desabilitada.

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
| `test_v171.py` | PASS |

As doze suítes passaram, sem modo quick. Comando por suíte:
`python3 scripts/test_<nome>.py --brs <brs@0.45.0>`. As suítes afetadas pelos
ajustes finais foram repetidas. A auditoria de observer foi corrigida para
distinguir observeField de unobserveField e a v1.5.2 passou novamente; o
comportamento de navegação já havia passado na primeira rodada. Os testes da
v1.7.1 incluem também as trocas/cancelamentos rápidos e a restauração do filtro
de Minha Lista após refresh.

Auditorias aprovadas: parse de 37 arquivos BrightScript; 22 XML; todas as
referências literais findNode; ResolveLivePage idêntico à base; um Video/decoder;
ausência de notificações; git diff --check; ausência de URLs com credenciais nas
adições; pacote v1.7.0 anterior preservado byte a byte.

A suíte `test_v171.py` cobre contexto da Task perdido entre RUNs; seed concorrente;
prioridade da categoria atual; seed necessário promovido; global index adiado;
descriptor órfão, recuperação única e segunda abertura sem download; contagens
geradas durante o parser e primeira página com uma leitura; cancelamento sem
manifest parcial; Busca de mais de 21 mil séries com Os Simpsons no bloco final,
consultas sim/simp/simpsons, acentos, Live sem VOD, cache e scope novo; Hero A/B
alternado 200 vezes, ações, backdrop/cover/sem imagem; estados de Busca; e 100
ciclos entre Home, TV, Filmes, Séries e Minha Lista.

Os testes executam código BrightScript de produção com fronteiras nativas de
HTTP, arquivos e SceneGraph simuladas. Não medem heap, FPS ou decoder real, nem
comprovam ausência de `EXIT_CHANNEL_MEM_LIMIT_FG` no aparelho. Os limites de
alocação e ausência de catálogo global residente são verificados estruturalmente.
O script PowerShell histórico fixado em v1.5.4 é preservado, mas não é contado
como executado neste Linux sem PowerShell; XML, sintaxe, referências e pacote
são auditados pelos testes Python/BrightScript.

## Pacote e publicação

Versão: major 1, minor 7, build 1. Pacote de entrega:
`out/jessflix_roku_v1.7.1.zip`. O deploy aponta explicitamente para essa versão;
pacotes anteriores estão protegidos. O ZIP contém somente manifest, source,
components e images, sem testes, relatórios, dados ilustrativos ou arquivos
privados. Validação aprovada: 79 entradas, 22 XML, 19 PNG, referências pkg:/, CRC, chunks
PNG e igualdade dos bytes com o checkout. Tamanho: 1292528 bytes.
SHA-256 do ZIP: `890146683a76679a48c376cc1dd17759e42b979fa7dfd8c4bf69df2ef93d9470`.
O SHA do commit é informado na entrega, evitando referência circular neste arquivo.

## Pendências físicas

Validar no Express 3960BR: tempos CATEGORY_FIRST_VISIBLE_MS com cache e rede;
seed cancelado/promovido sem redownload indevido; busca de séries nunca abertas;
falha de rede/espaço e retomada; rápida troca de consulta/filtro e saída durante
indexação; composição do Hero e ausência do warning de textura; sidebar e foco
de Minha Lista; TV/preview/EPG/fullscreen; favoritos, resume e 100 ciclos reais.
Não foi realizado deploy nem teste físico nesta sessão.

v1.7.1 corrige a prioridade e o cache das categorias de Filmes/Séries, transforma a Busca em catálogo global disk-backed sem catálogos residentes, restaura a sidebar em Minha Lista e integra o Hero da Home em uma composição cinematográfica coerente, preservando a arquitetura anti-OOM e os fluxos de TV validados; validação física no Roku ainda necessária.
