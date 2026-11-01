# JessFlix Roku v1.5.4 — publicação por categoria e Home estável

Base preservada: v1.5.3, commit `7018de8ec23ae14225952988343c0fe98e719c9e`. O relato físico informa que a arquitetura passou a chegar às telas sem materializar os 48.105 filmes globalmente, mas categorias não publicavam itens e a Home era instável. Não houve acesso ao provedor real nem teste físico nesta execução.

## Diagnóstico e correções

1. **Live vazio.** A publicação live usa a mesma fila `CatalogIndexTask` das outras seções. Foi reproduzida no código original uma corrida precisa: a resposta anterior arma o próximo RUN; antes de a thread iniciar, chega um callback DONE atrasado; `onCatalogStateChanged` apaga incondicionalmente `task.request`. `executeIndexOperation` encontra request inválido e retorna sem resposta. Os totais/categorias já publicados permanecem visíveis, enquanto a grade não recebe página. A regressão executa a função original do commit base e confirma o apagamento. É uma causa comprovada em simulação e compatível com o relato; sem console do teste físico não se pode afirmar que foi a única sequência ocorrida naquele aparelho.

2. **Filmes vazios.** Compartilhavam essa corrida. Além disso, `diskManifest` não tinha uma continuação explícita do pedido da tela: a retomada dependia de uma atualização incidental de `sectionData` após reconstrução do índice. Um cache hit ainda incrementava `catalogRevision` no tratamento genérico de sucesso e retornava sem reconstruir imediatamente o índice. Foram corrigidos os três contratos; salvar arquivo não é considerado publicação funcional.

3. **Séries vazias.** Mesmo fluxo compartilhado. `series_list` permanece mapeado a `get_series&category_id=...`; usa `series_id` e publica séries. `series_info`, temporadas e episódios continuam restritos à abertura dos detalhes. O teste integrado publica uma página a partir de uma categoria com 21.000 séries, sem vetor residente desse catálogo.

4. **Estágio da falha.** A corrida apaga o request entre o despacho e o início da Task, antes de PAGE_READ. O segundo problema estava entre manifest pronto e novo pedido de página. O renderer existente funciona ao receber uma resposta válida: os testes agora atravessam Root → Task → pageResponse → `onPageResponse` → campos dos cartões reutilizados, em vez de testar esses componentes apenas isoladamente.

5. **`diskManifest`.** Atualiza os descritores, invalida o índice somente quando há dados novos e chama `resumePendingSectionPage`. Quando o build termina, essa continuação é executada novamente contra o índice atual. Não exige sair/reentrar na tela. Respostas consumidas são liberadas pelo seu proprietário; DONE não apaga o pedido de um sucessor ativo.

6. **`pageRequest`.** Root preserva tipo/seção, categoria, página/tamanho, ID do cliente, scope, navigationGeneration e catalogGeneration. A retomada valida os campos antes de enfileirar. A publicação correlaciona ID/revisão/época; Section também rejeita categoria/tipo/geração divergentes e tela oculta. Pedidos de tela oculta não são emitidos; após tornar a tela visível há captura explícita do pedido atual. Categoria padrão, seleção ativa e payload usam o mesmo ID.

7. **Cache hit.** Não altera revisão nem provoca build por si só. A seleção explícita mantém o touch LRU já existente na Task e lê/publica uma página. Não realiza HTTP. Um arquivo compacto ausente gera erro visível; OK força recuperação daquela categoria, evitando repetir indefinidamente um cache hit quebrado.

8. **Cache miss.** Mostra “Carregando categoria...”, solicita somente a categoria real, baixa para arquivo, faz parsing incremental local e publica o manifest. A continuação lê a página e a publica se a tela ainda corresponder. Ao sair, o cache é conservado e a tela antiga não é alterada. Vazio só é confirmado depois de resultado válido com zero itens visíveis; falha/timeout não é anunciada como vazio.

9. **Filmes ausentes na Home.** A corrida compartilhada também podia interromper a projeção. O seed antigo consultava apenas a primeira categoria, sem continuidade para uma resposta vazia. O teste confirma esse caso de código, sem presumir que o servidor real devolveu vazio no teste físico. O novo estado por tipo lembra seeds consultados/em andamento; uma primeira categoria vazia pode levar à próxima permitida. Há no máximo três tentativas determinísticas para preencher cada projeção Home, não um limite de títulos acessíveis. Nenhuma navegação reinicia essa descoberta. Se essas categorias forem vazias/falharem, a Home pode continuar sem a fileira até dados relevantes chegarem; não há demo ou garantia inventada de conteúdo.

10. **Séries mudavam na Home.** A projeção era recalculada somente a partir dos arquivos então presentes no LRU, sem preservar os seis itens publicados. Eviction/touch mudavam o conjunto/ordem de varredura. Empates de timestamp dependiam da ordem do provedor/cache. Cache hits ainda invalidavam desnecessariamente o índice.

11. **Home determinística.** A Root preserva somente seis metadados de filmes e seis de séries por geração/política. Cada build combina essa projeção com os dados novos permitidos; expiração LRU não apaga os lançamentos já conhecidos. Ordenação por `addedTimestamp` decrescente e ID estável crescente nos empates; deduplicação por ID. O acumulador insere somente um candidato por vez, sem reordenar os seis vencedores inteiros a cada registro. `homeProjectionRevision` muda quando a pequena projeção muda. Conta/auth/refresh explícito, cache invalidado ou política alterada reiniciam a projeção. Favoritos/progresso atualizam sua seção sem escolher outro seed. Os rótulos “categorias consultadas” continuam identificando o recorte parcial.

12. **50k VOD.** Mantidas as simulações v1.5.3 de 50.000 VOD + 20.000 séries e 50.000 + 50.000, inclusive acesso ao último item. Novo cenário integrado representa 50.000 VOD disponíveis no servidor e uma categoria de 350: só o ID selecionado é solicitado, uma página de quatro pôsteres é publicada e o pool VOD permanece vazio. Bytes/IO/rede nativos são fronteiras simuladas; esses números não medem heap físico.

13. **Live 1952.** O teste usa 1.952 objetos live residentes reais no harness, indexados por categoria, publica oito cartões e verifica seus campos. Não usa download por categoria nem paginação em disco para live. Fluxos de EPG, primeiro OK preview, segundo OK fullscreen continuam nas regressões existentes.

14. **Séries.** A categoria de 21.000 registros é gerada em blocos virtuais de no máximo 64 tuplas. O teste verifica total, página visível, cartões e `itemType=series`. URLs de ação/encoding de categoria são verificadas na função real `executeXtreamRequest`; a rede é substituída somente na entrada do downloader.

15. **100 ciclos.** Home → TV/categoria → Home → Filmes/categoria → Home → Séries/categoria → Home, repetido cem vezes; páginas não desaparecem, IDs da Home permanecem iguais sem novos dados, não surgem requests globais nem pools globais. A→B→C→D confirma eviction de categorias. Mantidos os cem ciclos de detalhes/player/voltar e limites de pilha da v1.5.2.

16. **OOM preservado.** Bootstrap continua apenas categorias/live; nenhum `vod_streams all`/`series_list all`. Root/Task de índice recebem descritores e projeções limitadas, não 48.105 AAs VOD. Download, scanner, budgets e LRU da v1.5.3 permanecem. “Todas” em VOD/séries exige categoria real quando não há dataset global já disponível; não inicia download global. Live Todos continua local. Busca textual explícita e Minha Lista mantêm a descoberta compacta em arquivo da v1.5.3; ela pode consultar um conjunto global em arquivo, nunca em um array de metadados completo. Busca é parcial até os dados necessários estarem disponíveis. `tmp:/` continua volátil e pode participar do orçamento foreground; budgets não garantem acesso ilimitado num provedor/dispositivo sem capacidade. Necessário medir memória e IO no Roku.

17. **Arquivos modificados.** Lista completa adiante. Sem reescrita do projeto, alteração de autenticação/Registry/credenciais, retirada de filtro adulto ou conteúdo demo. Preferências são verificadas antes de downloads por categoria e antes da publicação; a pequena projeção preservada também é filtrada novamente quando a política muda.

18. **Suítes.** Resultados finais e artefato registrados abaixo após a execução. Testes exercitam funções reais BrightScript, com adaptadores explícitos para IO, eventos SceneGraph e cartões. Não equivalem à execução do firmware, renderização nativa nem rede do provedor.

19. **Versão.** v1.5.4. ZIP anterior v1.5.3 preservado. Empacotamento oficial, XML, PNG, pkg:/, bytes e CRC validados; out/ e ZIPs não entram no Git.

20. **Commit.** Commit/push para main somente após aprovação das verificações Cloud. Hash informado na conclusão; este relatório pertence à mesma entrega. Nenhuma Release ou upload externo do ZIP foi solicitado.

## Logs para o próximo teste físico

`CATEGORY_SELECTED`, `CATEGORY_REQUEST_START/COMPLETE`, `CATEGORY_DOWNLOAD`, `CATEGORY_PARSE`, `CATEGORY_DISK_READY`, `CATEGORY_PAGE_REQUEST`, `CATEGORY_PAGE_READ`, `CATEGORY_PAGE_READY`, `CATEGORY_PAGE_PUBLISHED`, `CATEGORY_EMPTY_CONFIRMED`, `CATEGORY_STALE_IGNORED`, `LIVE_CATEGORY_SELECTED`, `LIVE_PAGE_READY`, `LIVE_PAGE_PUBLISHED`, além de cache/performance/navegação existentes. Logs de categoria imprimem somente tipo permitido, categoria numérica ou seletor conhecido, contagem e ID de correlação; nomes, URLs, scope/credenciais não entram nesses eventos.

Exemplo de leitura: DISK_READY count=350 e PAGE_READY count=4, mas nenhum PAGE_PUBLISHED, localiza a interrupção após o worker; DISK_READY count=0 distingue uma resposta parseada vazia de 350 registros reduzidos a zero pela política; erro de IO é apresentado como falha, não EMPTY_CONFIRMED. PAGE_PUBLISHED significa que os campos dos slots foram atualizados pelo script; a exibição efetiva dos pixels ainda precisa de aparelho.

Validar no físico seleção Live/Filmes/Séries, cache hit A→voltar→A, eviction, primeira categoria vazia, Home estável sem novos dados, ocultação/adulto, busca explícita, favoritos, retomada, EPG/preview/fullscreen, callbacks atrasados e pico de memória. O relato físico anterior continua válido; esta execução não declara sucesso físico da v1.5.4.

## Reprodução Cloud

Ferramentas externas ao checkout: brs 0.45.0, bsc 0.72.0 e PowerShell 7.4.20.

```sh
python3 scripts/test_cloud_regressions.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_catalog_experience.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v151.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v152.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v153.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v153_bootstrap.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v154.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
/workspace/tools/roku-validation/node_modules/.bin/bsc --no-project --cwd . --create-package false --copy-to-staging false
# PowerShell: scripts/test_roku_suite.ps1; scripts/package_roku.ps1
python3 scripts/validate_roku_package.py out/jessflix_roku_v1.5.4.zip
```

Logs: `/workspace/onboarding/v154/`. Os 37 diagnósticos BSC legados de `M3uParserService.brs` são comparados por localização, código e mensagem com a base; esse arquivo permanece não modificado. O parser BrightScript é executado separadamente. O antigo teste que esperava apagar um pedido ativo em DONE foi substituído pela proteção contra esse apagamento, precisamente a regressão reproduzida nesta versão.

**v1.5.4 corrige a publicação do catálogo sob demanda e a estabilidade da Home sem reintroduzir o catálogo VOD/séries completo na RAM; validação física ainda necessária.**

## Arquivos da entrega

- `components/MainScene.brs`
- `components/screens/SectionPreviewScreen.brs`
- `components/screens/SectionPreviewScreen.xml`
- `components/screens/SettingsScreen.brs`
- `components/tasks/CatalogIndexTask.brs`
- `components/tasks/XtreamApiTask.brs`
- `docs/V1_5_4_REPORT.md`
- `manifest`
- `scripts/package_roku.ps1`
- `scripts/test_cloud_regressions.py`
- `scripts/test_roku_suite.ps1`
- `scripts/test_v152.py`
- `scripts/test_v154.py`
- `scripts/validate_roku_package.py`
- `source/Main.brs`
- `source/services/CatalogPolicy.brs`
- `source/services/DiskCatalog.brs`
- `source/services/NavigationIndex.brs`
- `source/utils/PerfDiagnostics.brs`

## Resultados finais Cloud

| Verificação | Resultado |
| --- | --- |
| `test_cloud_regressions` | 134 verificações, 6 grupos, sem falhas |
| `test_catalog_experience` | 52 verificações, 8 grupos, sem falhas |
| `test_v151` | 666 verificações, 16 grupos, sem falhas |
| `test_v152` | 507 verificações, sem falhas; observers apenas no init |
| `test_v153` | 543 verificações, 7 grupos, sem falhas; cenários 50k/20k e 50k/50k |
| `test_v153_bootstrap` | 122 verificações, sem falhas |
| Parser BrightScript | 34 arquivos aceitos |
| BrighterScript | 37 diagnósticos antes/depois idênticos em localização, código e mensagem; nenhum novo |
| `test_roku_suite.ps1` | 1.150 aprovados, zero falhas, dois backups externos Windows ignorados no Linux |
| Empacotamento configurado | ZIP v1.5.4 gerado com sucesso |
| ZIP independente | 67 entradas, 20 XML, 12 PNG; bytes do checkout, referências pkg:/ e CRC válidos |

As seis suítes anteriores somam 2.024 asserções. O comando BSC termina com código 1 pelos 37 diagnósticos legados conhecidos; o parser independente passou. Contagens não são medições de memória/tempo no Roku físico. O stress integrado v1.5.4 e seu resultado são registrados na conclusão abaixo.

Pacote: `out/jessflix_roku_v1.5.4.zip`, **1.272.883 bytes**.

SHA-256: `c627ec952b7c4978205bd7e5a39c5cdcd441e9d60a415837ac4d7e06f6faac4e`.

O ZIP v1.5.3 permaneceu preservado com SHA-256 `9d89ba94e320b285fde5c4683e1af9d6061ac8df0292fca80815d5c981bb01e0`. Ambos os ZIPs ficam fora do Git.

### Regressões v1.5.4 concluídas

Os casos foram executados separadamente, sempre com sucesso: pipeline integrado **1.153 asserções**, seeds **12**, requests/desempate **4**, mais **1** reprodução da corrida com a função original v1.5.3. São **1.170 asserções distintas**; a reprodução de baseline também foi repetida ao fim de cada invocação. Nenhum caso final apresentou FAIL/Traceback. Logs finais: `pipeline-final.log`, `seeds-final.log`, `urls-final.log`.

O pipeline completo concluiu os cem ciclos, a categoria de 21.000 séries, a categoria de 350 filmes, os 1.952 canais, eviction LRU, seleção Todas sem request global, recuperação de página ausente com retry forçado e manifest tardio sem publicação na tela abandonada. Cache hit não altera catalogRevision; os slots recebem itens reais do worker. O cenário de 50 mil itens em cada tipo permaneceu aprovado na suíte v1.5.3. Somando as seis suítes anteriores, são **3.194 asserções distintas Python/BrightScript**, além das 1.150 verificações da auditoria Roku.

O teste reproduz estados/eventos em emulação; as durações do interpretador brs na Cloud não são estimativas de desempenho do aparelho. A validação física continua necessária para memória foreground/tmp, IO/UTF-8 nativo, eventos reais SceneGraph, rede e exibição/reprodução.
