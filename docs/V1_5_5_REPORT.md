# JessFlix Roku v1.5.5

Base: `main`, `12ac6f010b36810a393fe7b9f90ea4eb33fd9275` (v1.5.4).
A versão anterior permanece no histórico; o empacotador também protege o ZIP v1.5.4.

## Diagnóstico e limites da evidência

Os fatos fornecidos do Roku físico mostram 2.177 canais recebidos e 1.952 após
filtros, mas nenhuma publicação após a seleção da categoria 20. Não há motivo
para refazer o download Live como solução. A auditoria confirmou estes caminhos:

1. `processCatalogQueue` verificava `catalogDirty` antes de retirar PAGE da fila.
   Cada conclusão de seed podia elevar a revisão global e fazer outro BUILD
   ultrapassar uma página já esperando. Isso permite starvation por manutenção
   contínua. Os seeds existentes são limitados; só o trecho de log fornecido não
   prova espera infinita nem qual operação específica ficou ativa no hardware.
2. `CatalogIndexTask` rejeitava operações antes de `CATEGORY_PAGE_READ` quando
   `m.store` era inválido ou sua revisão/scope diferia do request. A Scene também
   descartava qualquer resposta cuja revisão global tivesse mudado. Esses caminhos
   explicam a ausência de `LIVE_PAGE_READY` mesmo com Live residente. Sem o estado
   completo do worker no dispositivo, não se pode distinguir qual desses caminhos
   ocorreu em cada seleção física.
3. Home podia continuar encadeando seeds fora da Home. Os manifests alteravam
   `catalogRevision`, `catalogDirty`, snapshots e builds de seções independentes.
   `refreshHomeDynamicData` também notificava os campos SceneGraph da Home oculta.
4. `DiskRead` chamava `ReadAsciiFile` sem verificar existência. Query, quick-page e
   decoração chamavam `ParseJson(DiskRead(...))`, inclusive com string vazia.
5. O writer podia fazer eviction enquanto o indexador tinha um snapshot antigo:
   removia páginas antes do manifest e publicava a nova lista depois. Isso cria
   referências antigas a arquivos já removidos. Não foi encontrado publish
   antecipado em `DiskBuildFile`: a v1.5.4 já escrevia todas as páginas antes do
   manifest. O nome do arquivo físico que falhou não consta nos fatos fornecidos;
   a corrida e o acesso cego são confirmados no código, não uma identificação
   retrospectiva de um arquivo particular.
6. O mesmo request era chamado pelo observer, pela navegação e por retomadas após
   builds/manifests. Além disso, Root e Section usavam o mesmo log REQUEST. Atualizar
   `sectionData` durante um build podia criar outro request lógico sem necessidade.

## Correções

- **Live independente:** `ResolveLivePage`, no worker, percorre apenas Live
  residente, aplica política adult/hidden/categoria/favoritos, calcula contagem e
  mantém até oito referências de saída. Não requer `m.store`, manifest, disco,
  VOD, Séries ou rebuild global. Página fora do intervalo é ajustada.
- **Revisão relevante:** `liveDataRevision` muda por alterações de Live/política,
  não por conclusão de seed VOD/Séries. Uma mudança relevante refaz a página Live
  diretamente. Escopo, geração de catálogo, navegação e request da tela continuam
  protegendo a publicação.
- **Prioridade:** PAGE/SEARCH entram à frente de manutenção personal. Live passa
  antes de dirty BUILD. Filmes/Séries usam a revisão do snapshot construído,
  exigindo um rebuild quando os dados necessários ainda não estão nesse snapshot.
  Depois desse build, a página sai antes de outro dirty BUILD. Builds não são
  interrompidos no meio; a espera é limitada ao trabalho já iniciado e, se preciso,
  ao build necessário, sem consumir toda a fila background.
- **Coalescing:** dirty permanece booleano; a revisão do build concluído determina
  se ainda há manutenção pendente. Mudança global posterior não descarta o build
  útil nem a página de um snapshot coerente.
- **Retry:** mismatch do worker provoca rebuild/retry, com até duas tentativas
  por identidade de request. Se a categoria esperada ganhou um manifest depois
  de uma leitura antiga, a página é reemitida com a revisão necessária. Atualização
  interna recuperável não chama `showCategoryError`.
- **Seeds:** fora de Home não são criados novos seeds nem despachados seeds já
  enfileirados. Um request em voo pode concluir. Requests interativos ultrapassam
  seeds; selecionar uma categoria que estava esperando como seed promove o trabalho.
  Voltar à Home retoma o discovery, mantendo o limite anterior de três seeds por tipo.
- **Home oculta:** estado e projeção ficam no modelo da Scene; accountInfo/homeModel
  só são enviados à Home quando ela está ativa. Um build preserva o request
  interativo pendente, e payload de seção idêntico não é reaplicado.
- **Disco seguro:** `roFileSystem.Exists` precede `ReadAsciiFile`; `DiskReadJson`
  valida texto não vazio, array e formato das linhas compactas. Ausência/JSON
  inválido devolvem estado controlado. Não existe mais `ParseJson(DiskRead(...))`.
- **Manifest/eviction:** páginas completas continuam precedendo o manifest.
  Remoção agora retira o manifest antes das páginas. Dispatch de writer/eviction
  e indexador/leitor de disco é serializado na Scene; Live não usa esse bloqueio.
  Um snapshot com página ausente conserva o sinal de cache inválido, em vez de
  transformar a ausência em categoria vazia confirmada.
- **Recuperação de cache:** categoria com arquivo ausente é invalidada na Scene e
  recarregada com forceRefresh uma vez por request lógico. Falha persistente ou de
  rede pode mostrar erro real. As demais categorias são preservadas.
- **Deduplicação:** a identidade inclui scope, geração de catálogo, sessão de
  navegação, mode, kind, categoria, página e requestId. Retomada não duplica trabalho
  ativo/enfileirado; request concluído deixa de ficar pendente. Root registra
  ACCEPTED e Section registra REQUEST, eliminando o log duplicado entre camadas.

Logs adicionados: `CATALOG_QUEUE_ENQUEUE`, `CATALOG_QUEUE_DISPATCH`,
`CATALOG_QUEUE_COMPLETE` (mode/kind/category/requestId/priority/revision),
`CATALOG_PAGE_RETRY_STALE`, `CATALOG_BUILD_COALESCED`, `HOME_SEED_DEFERRED`,
`HOME_SEED_RESUMED`, `DISK_FILE_MISSING`, `DISK_JSON_EMPTY`, `DISK_JSON_INVALID`,
`CATEGORY_CACHE_FILE_MISSING`, `LIVE_PAGE_RESOLVE_START`. READY/PUBLISHED existentes
continuam marcando a entrega à Section e sua renderização.

## Validação em nuvem

Ferramenta: `brs@0.45.0`, Node e Python 3. Funções de produção são extraídas sem
reescrever sua lógica; IO nativo, rede, SceneGraph e vídeo são fronteiras simuladas.
Isso não substitui execução no Roku físico.

| Verificação | Resultado esperado e exercitado |
| --- | --- |
| Live físico reproduzido | 2.177 carregados, 1.952 permitidos, categoria 20, conclusões de seeds VOD e Séries e 100 dirty events: oito canais publicados antes da manutenção; sem erro de categoria |
| Duplicação | 100 notificações do mesmo request: um dispatch lógico |
| Revisão Live | VOD não invalida Live; mudança real em Live refaz a página e publica a contagem atual |
| Filmes | Servidor conceitual com 50.000 VOD; categoria de 451 no disco publica posters após um build, mesmo com 20 novas marcações dirty |
| Séries | Servidor com 21.000+ séries; categoria de 127 publica séries sob demanda; suíte v1.5.4 também pagina categoria de 21.000 |
| Escala real do leitor | Suíte v1.5.3 lê fixtures virtuais de 50.000 VOD e até 50.000 séries, página por página, sem array global |
| Arquivo ausente | Manifest válido com página removida: cacheMiss, invalidação, um forceRefresh e publicação após recarga |
| Fronteira nativa | Corpo real de DiskRead com apenas APIs de filesystem substituídas: arquivo ausente nunca chama ReadAsciiFile nem ParseJSON; manifest removido antes das páginas |
| Stale do worker | Revisão do store incompatível: rebuild/retry automático e publicação; falha persistente encerra após duas tentativas, sem loop |
| Starvation | Dirty contínuo não ultrapassa Live; após um build necessário, PAGE de Filmes ultrapassa novo BUILD pendente |
| Coordenação do disco | Writer não parte com leitor ativo ou página enfileirada; categoria interativa passa à frente do seed mais antigo |
| Home | Seeds pausam fora de Home e retomam; Home oculta não recebe notificações de account/model |
| Anti-OOM | Pools residentes VOD/Séries permanecem vazios; buffers de até 64 linhas, saída até oito, cache limitado e bootstrap sem listas globais |

Suítes completas (sem `--quick`): `test_cloud_regressions.py`,
`test_catalog_experience.py`, `test_v151.py`, `test_v152.py`, `test_v153.py`,
`test_v153_bootstrap.py`, `test_v154.py`, `test_v155.py`.
Todas as oito suítes passaram. O cenário adicional de orçamento de retry também
passou, encerrando uma falha persistente após duas tentativas.
As adaptações nos testes anteriores atualizam os mocks de scheduler/IO e as
expectativas intencionalmente novas: reload automático e Home adiada quando oculta.
Asserts de navegação, playback, preview, bootstrap e limites de memória permanecem.

Também são verificados o parse dos 34 arquivos BrightScript e o pacote local:
67 entradas, 20 XML, 12 PNG, referências pkg, bytes de fonte, CRC e chunks PNG.
O ZIP é gerado apenas em `out/`, ignorado pelo Git, sem incluir testes, docs ou
configuração local.

## Escopo e entrega

Sem reescrita de playback, EPG ou preview: primeiro OK mantém preview; segundo OK
mantém fullscreen, cobertos pela suíte anterior. Sem limites novos de itens e sem
listas globais no bootstrap. Continuam os budgets e a eviction da v1.5.3/v1.5.4.

Arquivos alterados:

- `components/MainScene.brs`
- `components/tasks/CatalogIndexTask.brs`
- `source/services/NavigationIndex.brs`
- `source/services/DiskCatalog.brs`
- `manifest`, `source/Main.brs`, `components/screens/SettingsScreen.brs`
- `scripts/package_roku.ps1`, `scripts/validate_roku_package.py`
- `scripts/test_cloud_regressions.py`, `scripts/test_catalog_experience.py`
- `scripts/test_v151.py`, `scripts/test_v154.py`, `scripts/test_v155.py`
- `docs/V1_5_5_REPORT.md`

O identificador do commit e a confirmação do push são informados na entrega da
sessão, após a conclusão dos testes. Nenhum ZIP, `out/`, credencial ou URL com
credenciais reais faz parte do commit. A instalação do interpretador fica fora do
checkout, em `/workspace/.tools/jessflix-tests`; install_script/start_skill foram
salvos no rascunho do ambiente. Publicar esse ambiente é uma ação separada da
publicação do commit Git.

Validação física pendente: repetir categorias Live/Filmes/Séries no Roku e observar
REQUEST → READ/RESOLVE → READY → PUBLISHED, inclusive ao navegar durante seeds,
pressionar Back e reabrir categorias após eviction. Conferir ausência de
ReadAsciiFile/ParseJSON empty errors e ausência de crescimento de memória.

“v1.5.5 corrige a prioridade/publicação das páginas interativas e o acesso seguro ao cache em disco sem reintroduzir o catálogo global na RAM; validação física ainda necessária.”
