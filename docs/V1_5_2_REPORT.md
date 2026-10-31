# JessFlix Roku v1.5.2 — estabilidade e diagnóstico

Base: v1.5.1 `fed25add7b06acc79948046eeae691803d6777c7`. Sem funcionalidades novas ou redesign. Sem acesso ao Roku/provedor real. A causa exata do encerramento físico **não foi comprovada**; não se declara crash corrigido no dispositivo.

1. **Pontos de sincronização:** bootstrap inicial, provisionamento/entrada explícita de conta, retry explícito e atualização em Configurações iniciam auth/pipeline. M3U explícito possui loader próprio. `processNextXtreamQueueItem` encerra loading quando a fila do pipeline acaba; respostas globais de categorias/itens atualizam os arrays. Falha/retry não é disparado por Back. Inventário de atribuições e invalidações abaixo.
2. **Navegação provocava sync?** Não foi encontrado início de nova autenticação/pipeline causado por navegação normal em v1.5.1. Foi comprovado acoplamento diferente: `refreshHomeDynamicData` despachava reconstrução local pendente, e `catalogDirty` entrava em `isLoading`/bootstrapState como se fosse sync de rede. A Home podia voltar a “Sincronizando” por uma projeção local. Agora Home apenas apresenta resumos; agendamento fica nas entradas de dados de Storage/Xtream/M3U e na fila explícita. `catalogDirty` não significa rede. A última projeção permanece até a substituta ficar pronta, em vez de zerá-la em toda resposta de preferências.
3. **Representações grandes:** arrays lógicos da Root, transferência para a Task, `catalogTask.request`, correlação `catalogActiveOperation`, `xtreamTask.response` e índice da Task podiam coexistir. Dentro da Task, listas/grupos/busca compartilham referências em RAM; não são milhares de ContentNodes. A cópia por fronteira SceneGraph não é uma referência compartilhada entre threads. O índice antigo continuava vivo enquanto a função construía o novo.
4. **Retenções:** comprovada retenção dos payloads nos fields request/response, além de pôsteres de página oculta. Isso não prova vazamento crescente nem OOM; são fontes de pressão de memória. Root mantém só correlação pequena da operação de índice; request é limpo em DONE, resposta Xtream aceita é liberada, índice anterior é solto antes da substituição e imagens da página são liberadas na saída. Catálogo lógico não é destruído. Home/detalhes continuam com número limitado de imagens; não há instâncias de grid por item.
5. **Observers:** todos os 60 registros estão em init, sem registro a cada entrada. Nós permanentes mantêm observers de vida da cena; não se faz unobserve/reobserve por navegação. Teclado de busca é desmontado ao sair. O inventário abaixo informa registrador/callback e ações diretas. Catálogo/Storage são globais e não devem ser cancelados por geração de tela.
6. **Timers:** nove nós inventariados abaixo. EPG/debounce são parados na saída; callback de refresh EPG agora recusa tela oculta antes de renderizar. Player para OSD/progresso/watchdog ao encerrar; callbacks também exigem reprodução ativa. Watchdogs globais usam operação e relógio/token atuais; Splash é one-shot com startup idempotente; relógio do Header é global, não criado por entrada. Eventos de timer têm nome do proprietário/callback, sem position por segundo.
7. **Callbacks:** havia caminho de refresh EPG que renderizava antes de verificar visibilidade; eventos Video/OSD após stop ainda podiam executar com a tela visível no intervalo de transição. Corrigidos por propriedade explícita do ciclo de reprodução e parada também ao abandonar fullscreen por navegação. Mantidas correlações existentes de detalhes, páginas, EPG e sonda HTTP.
8. **navigationGeneration:** contador monotônico de transições, alias do `navigationEpoch` já usado nos requests/callbacks. Não há dois contadores independentes nem confusão com token Xtream. Checkpoints compartilham sequence, origem/destino, pilha, bootstrap e loading. Índice global aceita revisão/escopo válidos mesmo após mudança de tela; páginas/detalhes exigem época atual.
9. **playbackGeneration:** continua usando sessionId monotônico existente; request recebe também navigationGeneration. `playbackActive` é desativado antes de stop/limpeza e reativado somente na próxima requisição. Video state registra a sessão sem URL/erro bruto. Importante: eventos nativos do mesmo Video não carregam um ID de sessão da aplicação; não é possível provar na Cloud a identidade de um evento nativo antigo entregue depois que um novo conteúdo já começou. Não foi inventada essa garantia nem trocado o Video por sessão, preservando promoção do preview.
10. **Memória:** não foi verificada uma API de heap confiável neste runtime Cloud. `roAppMemoryMonitor` é uma possibilidade da plataforma que requer confirmar disponibilidade/contrato no aparelho; não foi invocada uma API presumida nem fabricado uso em MB. Instrumentação usa contagens proxy de arrays, revisões, fila, profundidade e pools fixos. `ACTIVE_TIMERS` informa proprietários possíveis, não um número medido de timers nativos ativos. Esses proxies não são prova de ausência de OOM. Persistem catálogo Root + índice na Task e cópia transitória de sync; reduzi-las mais exigiria alteração arquitetural fora desta correção sustentada.
11. **Stress:** 100 ciclos Home→TV→Home→Filmes→Home→Séries→Home; outros 100 ciclos com filme/detalhes e série/episódio/player/retorno. Pilha balanceada, sem recriar nós simulados ou observers. Timers nativos/heap não são emulados: verificam-se comandos e guards nas regressões, não consumo físico.
12. **Catálogo grande:** 5.000 canais + 5.000 filmes + 5.000 séries preservados. Instrumentação de classificadores/builders registra zero varreduras completas durante navegação. Slots fixos e páginas pequenas continuam.
13. **Sync no stress:** ZERO novos auth/pipelines/rebuilds de índice. Pedidos de detalhes são legítimos e contabilizados separadamente de sync completo. `catalogDirty=true` com dados prontos não inicia Task pela Home nem produz isLoading de rede.
14. **Causa do crash:** não comprovada sem console físico. Retenção de memória e callbacks de tela parada são defeitos/riscos encontrados; não se atribui o encerramento a OOM ou a uma linha sem stack trace. Não há restart automático, nova Scene ou conteúdo demo para esconder falhas.
15. **Limites:** simulação executa funções reais e mocks de nós/Tasks/Registry/Video; não reproduz renderer, decoder, pico de heap IPC ou ordem de eventos firmware. Não existe catch universal capaz de garantir que todo erro BrightScript nunca encerre o canal. Mudanças são limitadas a estados/lifecycle observados, não centenas de guards genéricos.
16. **Arquivos:** lista completa ao final. Autenticação, filtros, catálogo completo, favoritos, retomada, categorias ocultáveis, preview por OK e EPG por foco preservados.
17. **Validação:** resultados Cloud e ZIP registrados abaixo. Os 37 diagnósticos BrighterScript anteriores são comparados por arquivo/linha/código/mensagem, exclusivamente no parser M3U não modificado. Parser BrightScript é validação separada; BSC não é apresentado como compilação limpa.
18. **Versão:** v1.5.2; pacote `out/jessflix_roku_v1.5.2.zip`. v1.5.1 preservada e protegida contra sobrescrita. out/ZIP/segredos fora do Git.
19. **Commit:** hash da entrega informado na mensagem final; commit que introduz este relatório, enviado para main depois dos testes.
20. **Próximo teste físico:** iniciar captura do console antes de abrir o canal, manter desde APP_START/boot até o encerramento e eventuais mensagens de runtime/stack trace/restart do canal. Capturar NAV_BEGIN, SCREEN_HIDE_COMPLETE, STATE_UPDATED, SCREEN_SHOW_BEGIN, FOCUS_RESTORE_BEGIN/COMPLETE, NAV_COMPLETE, CATALOG_COUNTS/VISIBLE_COUNTS, CONTENT_NODE_COUNTS, CACHE_COUNTS, NAV_STACK_DEPTH, ACTIVE_TIMERS, PENDING_TASKS, TASK_RESPONSE/STORAGE_RESPONSE/XTREAM_RESPONSE, EPG_READY, VIDEO_STATE/PLAYBACK_ERROR, TIMER_EVENT e STALE_CALLBACK_IGNORED. Informar última tecla/tela, modelo/OS, sequência reproduzida e se houve novo APP_START. Não imprimir request/candidatos, username/password/token ou URL autenticada. Analisar a última sequence/checkpoint e callbacks seguintes, sem concluir que toda mensagem “Sincronizando” representa nova rede.

## Inventário completo de observers

Todos registrados em init uma única vez por instância. “Navega/sync” abaixo indica chamadas diretas detectadas, não análise dinâmica completa de todos os caminhos transitivos. Retorno global Storage/Xtream pode aplicar bootstrap/conta legitimamente; callbacks de tela seguem guards de visibilidade/época. Nenhum observer de campo foi adicionado nesta versão.

| Registrador | Campo | Callback | Ações diretas de navegação/sync |
|---|---|---|---|
| components/MainScene.brs | categoryManager.navigateBack | onScreenNavigateBack | navigateToView, onScreenNavigateBack |
| components/MainScene.brs | categoryManager.visibilityAction | onCategoryVisibilityChanged | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | playbackProbe.response | onPlaybackProbeResponse | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | playbackProbe.state | processPlaybackProbe | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | videoPlayerScreen.diagnosticRequest | onPlaybackDiagnosticRequest | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | catalogWatchdog.fire | onCatalogDeadline | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | catalogTask.response | onCatalogResponse | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | catalogTask.state | onCatalogStateChanged | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | xtreamWatchdog.fire | onXtreamWatchdogFired | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | splashScreen.splashCompleted | onSplashCompleted | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | diagnosticOverlay.actionSelected | onDiagnosticActionSelected | navigateToView |
| components/MainScene.brs | homeScreen.selectedAction | onHomeActionSelected | navigateToView, retryActiveCatalogLoad |
| components/MainScene.brs | homeScreen.favoriteAction | onHomeFavoriteToggled | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | sectionScreen.selectedItem | onSectionItemSelected | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | sectionScreen.pageRequest | onSectionPageRequest | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | sectionScreen.liveFocusRequest | onLiveFocusRequest | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | videoPlayerScreen.previewStatus | onLivePreviewStatus | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | sectionScreen.favoriteAction | onFavoriteToggled | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | sectionScreen.categorySelected | onSectionCategorySelected | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | sectionScreen.navigateBack | onScreenNavigateBack | navigateToView, onScreenNavigateBack |
| components/MainScene.brs | loginScreen.loginAction | onLoginActionTriggered | startXtreamAuthValidation |
| components/MainScene.brs | loginScreen.navigateBack | onScreenNavigateBack | navigateToView, onScreenNavigateBack |
| components/MainScene.brs | detailScreen.playAction | onDetailPlayTriggered | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | detailScreen.favoriteChanged | onDetailFavoriteChanged | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | detailScreen.navigateBack | onScreenNavigateBack | navigateToView, onScreenNavigateBack |
| components/MainScene.brs | searchScreen.selectedResult | onSearchResultSelected | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | searchScreen.searchRequest | onSearchPageRequest | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | searchScreen.favoriteAction | onSearchFavoriteToggled | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | searchScreen.navigateBack | onScreenNavigateBack | navigateToView, onScreenNavigateBack |
| components/MainScene.brs | settingsScreen.settingsAction | onSettingsActionTriggered | navigateToView, triggerXtreamRequest |
| components/MainScene.brs | settingsScreen.navigateBack | onScreenNavigateBack | navigateToView, onScreenNavigateBack |
| components/MainScene.brs | videoPlayerScreen.progressReport | onPlayerProgressReported | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | videoPlayerScreen.playerClosed | onPlayerClosed | onScreenNavigateBack |
| components/MainScene.brs | videoPlayerScreen.nextEpisodeRequest | onNextEpisodeRequested | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | storageTask.response | onStorageTaskResponse | retryActiveCatalogLoad |
| components/MainScene.brs | storageTask.state | onStorageTaskStateChanged | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | xtreamTask.response | onXtreamTaskResponse | navigateToView |
| components/MainScene.brs | xtreamTask.state | onXtreamTaskStateChanged | nenhuma direta; ver lifecycle acima |
| components/MainScene.brs | m3uTask.response | onM3uTaskResponse | navigateToView |
| components/MainScene.brs | inputTask.receivedPayload | onExternalInputReceived | nenhuma direta; ver lifecycle acima |
| components/screens/DetailScreen.brs | coverPoster.loadStatus | onCoverLoadStatusChanged | nenhuma direta; ver lifecycle acima |
| components/screens/DetailScreen.brs | top.focusedChild | onTopFocusChanged | nenhuma direta; ver lifecycle acima |
| components/screens/HomeScreen.brs | top.focusedChild | onTopFocusChanged | nenhuma direta; ver lifecycle acima |
| components/screens/LoginScreen.brs | top.focusedChild | onTopFocusChanged | nenhuma direta; ver lifecycle acima |
| components/screens/SearchScreen.brs | top.focusedChild | onTopFocusChanged | nenhuma direta; ver lifecycle acima |
| components/screens/SectionPreviewScreen.brs | epgDebounce.fire | onEpgDebounceFired | nenhuma direta; ver lifecycle acima |
| components/screens/SectionPreviewScreen.brs | epgRefresh.fire | onEpgRefreshFired | nenhuma direta; ver lifecycle acima |
| components/screens/SectionPreviewScreen.brs | top.visible | onSectionVisibilityChanged | nenhuma direta; ver lifecycle acima |
| components/screens/SectionPreviewScreen.brs | top.focusedChild | onTopFocusChanged | nenhuma direta; ver lifecycle acima |
| components/screens/SettingsScreen.brs | top.focusedChild | onTopFocusChanged | nenhuma direta; ver lifecycle acima |
| components/screens/SplashScreen.brs | finishTimer.fire | onSplashTimerFired | nenhuma direta; ver lifecycle acima |
| components/screens/VideoPlayerScreen.brs | rokuVideo.state | onVideoStateChanged | nenhuma direta; ver lifecycle acima |
| components/screens/VideoPlayerScreen.brs | rokuVideo.position | onVideoPositionChanged | nenhuma direta; ver lifecycle acima |
| components/screens/VideoPlayerScreen.brs | rokuVideo.duration | onVideoDurationChanged | nenhuma direta; ver lifecycle acima |
| components/screens/VideoPlayerScreen.brs | osdHideTimer.fire | onOsdHideTimerFired | nenhuma direta; ver lifecycle acima |
| components/screens/VideoPlayerScreen.brs | progressSaveTimer.fire | onPeriodicSaveTimerFired | nenhuma direta; ver lifecycle acima |
| components/screens/VideoPlayerScreen.brs | openWatchdogTimer.fire | onOpenWatchdogFired | nenhuma direta; ver lifecycle acima |
| components/widgets/FocusableCard.brs | iconPoster.loadStatus | onPosterLoadStatusChanged | nenhuma direta; ver lifecycle acima |
| components/widgets/HeaderBar.brs | clockTimer.fire | updateClock | nenhuma direta; ver lifecycle acima |
| components/widgets/PosterItemCard.brs | coverPoster.loadStatus | onCoverLoadStatus | nenhuma direta; ver lifecycle acima |

## Timers

- `components/MainScene.xml`: `<Timer id="xtreamWatchdog" duration="120" repeat="false" />`
- `components/MainScene.xml`: `<Timer id="catalogWatchdog" duration="120" repeat="false" />`
- `components/screens/SectionPreviewScreen.xml`: `<Timer id="epgDebounce" duration="0.25" repeat="false" />`
- `components/screens/SectionPreviewScreen.xml`: `<Timer id="epgRefresh" duration="30" repeat="true" />`
- `components/screens/SplashScreen.xml`: `<Timer id="finishTimer" repeat="false" duration="1.7" />`
- `components/screens/VideoPlayerScreen.xml`: `<Timer id="osdHideTimer" repeat="false" duration="5" />`
- `components/screens/VideoPlayerScreen.xml`: `<Timer id="progressSaveTimer" repeat="true" duration="15" />`
- `components/screens/VideoPlayerScreen.xml`: `<Timer id="openWatchdogTimer" repeat="false" duration="25" />`
- `components/widgets/HeaderBar.xml`: `<Timer id="clockTimer" repeat="true" duration="30" />`

## Inventário de estado/sync na Root

- `init` (linha 71): `m.bootstrapState = "RESTORING_CREDENTIALS"`
- `init` (linha 82): `m.isCatalogLoading = false`
- `applyExternalProvisionPayload` (linha 309): `startXtreamAuthValidation(srv, usr, pwd, true)`
- `tryCompleteStartupTransition` (linha 491): `m.isCatalogLoading = true`
- `tryCompleteStartupTransition` (linha 503): `m.isCatalogLoading = true`
- `tryCompleteStartupTransition` (linha 513): `triggerXtreamRequest("auth", "all", 0, true)`
- `tryCompleteStartupTransition` (linha 515): `m.isCatalogLoading = false`
- `ensureCatalogViews` (linha 560): `m.catalogViews = {`
- `updateBootstrapState` (linha 593): `m.bootstrapState = "RESTORING_CREDENTIALS"`
- `updateBootstrapState` (linha 605): `m.bootstrapState = "PARTIAL_READY"`
- `updateBootstrapState` (linha 609): `m.bootstrapState = "AUTHENTICATING"`
- `updateBootstrapState` (linha 611): `m.bootstrapState = "SYNCING_CATEGORIES"`
- `updateBootstrapState` (linha 613): `m.bootstrapState = "SYNCING_CATALOG"`
- `updateBootstrapState` (linha 617): `m.bootstrapState = "READY"`
- `updateBootstrapState` (linha 618): `if failed then m.bootstrapState = "PARTIAL_READY"`
- `updateBootstrapState` (linha 621): `m.bootstrapState = "ERROR"`
- `retryActiveCatalogLoad` (linha 868): `m.isCatalogLoading = true`
- `retryActiveCatalogLoad` (linha 872): `triggerXtreamRequest("auth", "all", 0, true)`
- `startM3uLoad` (linha 1237): `m.isCatalogLoading = true`
- `startXtreamAuthValidation` (linha 1251): `sub startXtreamAuthValidation(serverUrl as string, username as string, password as string, remember as boolean)`
- `startXtreamAuthValidation` (linha 1259): `m.isCatalogLoading = true`
- `onLoginActionTriggered` (linha 1292): `startXtreamAuthValidation(srv, usr, pwd, remFlag)`
- `clearAllActiveSessionState` (linha 1306): `m.catalogViews = invalid`
- `clearAllActiveSessionState` (linha 1321): `m.isCatalogLoading = false`
- `processNextXtreamQueueItem` (linha 1391): `m.isCatalogLoading = false`
- `processNextXtreamQueueItem` (linha 1418): `m.bootstrapState = "AUTHENTICATING"`
- `processNextXtreamQueueItem` (linha 1421): `m.bootstrapState = "SYNCING_CATEGORIES"`
- `processNextXtreamQueueItem` (linha 1424): `m.bootstrapState = "SYNCING_CATALOG"`
- `onXtreamTaskResponse` (linha 1592): `m.catalogViews = invalid`
- `onXtreamTaskResponse` (linha 1614): `m.isCatalogLoading = true`
- `onM3uTaskResponse` (linha 1865): `m.isCatalogLoading = false`
- `onM3uTaskResponse` (linha 1922): `m.catalogViews = invalid`
- `onSettingsActionTriggered` (linha 2051): `m.isCatalogLoading = true`
- `onSettingsActionTriggered` (linha 2054): `triggerXtreamRequest("auth", "all", 0, true)`
- `onCatalogResponse` (linha 2261): `m.catalogViews = response.summary`

## Arquivos da entrega

- `components/MainScene.brs`
- `components/screens/SectionPreviewScreen.brs`
- `components/screens/SettingsScreen.brs`
- `components/screens/SplashScreen.brs`
- `components/screens/VideoPlayerScreen.brs`
- `components/tasks/CatalogIndexTask.brs`
- `docs/V1_5_2_REPORT.md`
- `manifest`
- `scripts/package_roku.ps1`
- `scripts/test_catalog_experience.py`
- `scripts/test_cloud_regressions.py`
- `scripts/test_roku_suite.ps1`
- `scripts/test_v152.py`
- `scripts/validate_roku_package.py`
- `source/Main.brs`

## Pesquisa de memória e evidências

A consulta à referência oficial `https://developer.roku.com/docs/references/brightscript/components/roappmemorymonitor.md` não pôde ser obtida neste ambiente (URLError). Isso não demonstra ausência da API no Roku. Nenhum valor de heap foi inventado. A disponibilidade e os métodos precisam ser confirmados no runtime físico antes de instrumentar memória nativa.

Logs Cloud em `/workspace/onboarding/v152/`. Comandos: `python3 scripts/test_v152.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs`, além das três suítes Python existentes; PowerShell 7.4.20 executa `scripts/test_roku_suite.ps1`/`scripts/package_roku.ps1`; `python3 scripts/validate_roku_package.py`. BSC 0.72.0: `--no-project --cwd . --create-package false --copy-to-staging false`. Interpretador/parser brs 0.45.0; fronteiras nativas simuladas.

## Resultado final Cloud

- `cloud-final.log`: 150 verificações aprovadas, 6 grupos.
- `experience.log`: 52 verificações aprovadas, 8 grupos.
- `v151-final.log`: 666 verificações aprovadas, 16 grupos.
- `stress.log`: 507 verificações aprovadas, 1 grupos.
- Auditoria Roku: 1.133 aprovados, zero falhas, dois backups Windows indisponíveis. Decoder base64 nativo permanece explicitamente ignorado na suíte de experiência.
- Parser: 33 arquivos aprovados; BrighterScript: 37 → 37 diagnósticos antigos idênticos em M3uParserService.brs não modificado; saída BSC 1 esperada por essa base, nenhum diagnóstico novo.
- Stress: 100 ciclos por fluxo; 15.000 itens; ZERO sync/auth/rebuilds; alocações de nós simulados estáveis, sem crescimento de pilha. Não mede heap/timers reais.
- ZIP validado (bytes das fontes, XML/pkg:/, PNG e CRC):

```text
PASS: 66 ZIP entries; 20 XML; 12 PNG; source bytes, references, CRC and image chunks valid
ZIP: /workspace/jessflix-roku/out/jessflix_roku_v1.5.2.zip (1260693 bytes)
SHA-256: 7807ea624bcf4a7878d95d64af398aa7198b49a41b6ec7715b178076c1a7f147
```

SHA-256 v1.5.1 preservado: `f2eb1c2aa30508732ed6dc283c015ee02a0eaa76e0e529e80cd71446aa6bfd27`.
