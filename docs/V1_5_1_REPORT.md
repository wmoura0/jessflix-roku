# JessFlix Roku v1.5.1 — investigação e validação Cloud

Base preservada: v1.5.0, commit `1b71f76e1329001bb81fec644a38d362da70ed64`. Validação em 31/10/2026. Nenhum provedor real ou Roku físico foi acessado nesta execução. Os 2.177 canais brutos, 1.952 visíveis e 61 categorias são observações fornecidas pelo usuário; não foram substituídos por limites ou resultados inventados.

1. **Travamentos de 2–5 segundos: causa arquitetural encontrada.** A abertura de seções/detalhes hidratava favoritos e referências percorrendo catálogos completos com `CatalogResolvePersonalItems`. Busca montava/copiava o índice agregado na SceneGraph/UI. Projeções de visibilidade/lançamentos e notificações independentes da Home repetiam trabalho durante atualizações. O foco ao vivo também disparava reprodução após debounce, provocando abertura/troca de stream durante navegação. Esses caminhos são candidatos concretos ao congelamento observado; sua contribuição exata em milissegundos no aparelho ainda não foi medida. Não se atribui o crash ou a duração de 2–5 segundos a uma linha sem stack trace/medição física.

2. **Trabalho retirado do caminho crítico.** `CatalogIndexTask` mantém em RAM a projeção completa, classificação adulta, categorias visíveis, mapas tipo+ID e categoria→itens, texto de busca, lançamentos e favoritos indexados. Reconstrói após mudança de catálogo, conta ou preferência; favoritos/progresso atualizam apenas a projeção pessoal. Consultas textuais novas percorrem o índice na Task; páginas da mesma consulta reutilizam resultados. A UI recebe contagens, resumos pequenos e páginas de quatro pôsteres/oito canais/seis resultados. `ensureCatalogViews` e `buildSectionPayload` não hidratam o catálogo. Abertura de detalhes usa metadados já resolvidos. Teclas de foco atualizam slots/textos, sem Registry, classificação adulta, ordenação de milhares de itens ou reconstrução de índices. Os slots são reutilizados; `ContentNode` de vídeo é criado na reprodução explícita. A Home recebe um modelo por revisão; a atualização de cabeçalho não reconstrói suas fileiras. Transferência inicial de metadados entre UI/Task continua existindo durante sincronização, e precisa de medição de memória no hardware.

3. **Crash ao voltar de Séries: defeitos encontrados e limite da conclusão.** Respostas de detalhes não tinham correlação com a navegação/tela/ID ainda ativos. Fechamento do player podia desempilhar navegação sem validar sessão/view. A autoatribuição de `detailScreen.itemData` reinicializava seleção/listas durante o retorno. Esses são defeitos verificáveis e riscos plausíveis de estado inválido/foco incorreto; não há stack trace físico para confirmar qual causou o encerramento relatado. As telas principais são permanentes: não foi demonstrada destruição de um nó de série como causa.

4. **Proteções de navegação implementadas.** Transições incrementam uma época; detalhes/EPG/páginas exigem contexto atual, alvo e request/session ID correspondentes. Callbacks ocultos/obsoletos são ignorados. Voltar valida a origem, pula destinos indisponíveis e recupera a Home se a pilha estiver vazia/inválida. O fechamento do player exige sessão atual e tela de player ativa. Foram removidas reinicializações por autoatribuição dos detalhes; página, categoria, temporada e episódio são preservados. EPG, watchdog de abertura e timers do player são interrompidos ao sair. Busca desmonta seu teclado. Detalhes não possuem timer próprio. Restauração de foco usa folhas válidas. A primeira página é solicitada novamente após a seção ficar visível, pois a solicitação anterior podia ocorrer ainda na tela oculta.

5. **Erro VOD/episódio: causa de código encontrada, HTTP real pendente.** A lista fornecia/defaultava MP4; os detalhes reais podiam ser exibidos sem alimentar a requisição de reprodução. Os builders inventavam alternativa `.mp4` e tratavam TS como MP4. `direct_source` não tinha prioridade consistente. Isso produzia candidatos sem comprovação nos dados do provedor. Corrigidos esses defeitos; o HTTP/status/codec que originou o `-1` no aparelho continua sem confirmação. Uma mensagem nativa sobre resposta HTTP não prova, sozinha, que o cabeçalho enviado pelo aplicativo estava malformado.

6. **Construção das URLs.** Live usa `/live/{usuário-codificado}/{senha-codificada}/{stream_id}.{formato}`; alternativas seguem `allowed_output_formats` da API, conservando o contrato HLS já existente quando esse campo não vem. VOD usa `/movie/.../{stream_id}.{container_extension}`. Episódio usa `/series/.../{episode_id}.{container_extension}`. Credenciais são codificadas por componente UTF-8, sem alterar o protocolo de autenticação. VOD considera `movie_data`/`info`; episódio considera seus próprios campos e `info`, inclusive `episode_id`. `direct_source` HTTP/HTTPS é preservado e priorizado; sua extensão real identifica o formato quando disponível. Fallback canônico conserva a extensão declarada. Metadados ausentes/contêiner incompatível geram estado de erro, sem inventar MP4 ou conteúdo demo. Detalhes pendentes bloqueiam o OK de reprodução até a resposta, mantendo feedback na tela.

7. **HTTP, redirect, contêiner e diagnóstico.** Um único cabeçalho User-Agent por conteúdo: live conserva VLC; VOD/episódio usa o mesmo agente da API. O agente HTTP do Video configura TLS/certificados, sem duplicar esse header. Redirecionamentos e GET/Range de reprodução continuam sob o Video nativo. Após falha nativa, `PlaybackProbeTask` executa exclusivamente HEAD, orçamento total de 2,5 s, até três redirects explícitos, incluindo relativos/raiz/query/esquema. Não há GET parcial nem download de arquivo. HEAD 405/501 é diagnóstico não suportado, não bloqueio de reprodução; HEAD pode divergir de GET. São registrados status, tipo de conteúdo de lista permitida, comprimento numérico e suporte anunciado a Range; não se afirma ter exercitado Range real. Contagem de redirects é dos saltos observados pela sonda, não garantia dos saltos internos do Video/roUrlTransfer. Cookies/headers específicos do provedor não foram inventados nem comprovados necessários. Sem uma reprodução real, 301/302, 401/403/404, TLS, cookies, codec e compatibilidade TS precisam de validação física. A sonda não atrasa o caminho normal antes de toda reprodução.

8. **Novo fluxo da TV ao vivo.** D-pad altera seleção/nome/metadados e EPG, sem iniciar vídeo. O timer restante de 250 ms serve apenas para coalescer EPG, não para autoplay. Primeiro OK inicia a pequena prévia; navegar para D mantém a prévia de C e solicita EPG de D. OK em D substitui a prévia. Segundo OK no mesmo canal promove o mesmo Video/conteúdo/sessão para tela cheia, sem `control="play"` adicional. Voltar mantém contexto da TV quando possível. Erros de prévia ficam inline e são sanitizados, sem roubar foco com modal.

9. **Categorias ocultáveis.** Configurações → Gerenciar Categorias, com TV/Filmes/Séries e Restaurar Categorias. Preferência persistida por `scopeKey` + tipo + `category_id`, em seção própria do Registry, carregada no bootstrap/troca de fonte. Renomear categoria não perde o ID oculto. Estado é indexado em memória; D-pad não lê/grava Registry. Alteração/restauração passa pela fila StorageTask e só reaplica filtros quando os dados mudam. Camadas: bruto → política adulta existente → ocultação manual → UI. Ocultadas saem de laterais, Todas, Home, busca e lançamentos. Favorito explícito pode contornar ocultação manual **somente em Minha Lista**, nunca a política adulta. Restaurar limpa apenas preferências manuais e não libera categorias adultas. O fluxo explícito M3U também carrega preferências do escopo correto; Xtream continua prioritário na restauração automática.

10. **Continuar Assistindo.** Progresso de filme ou episódio é resolvido no catálogo atual, filtrado por adulto/ocultação manual e ordenado por `updatedAt` decrescente. Filme usa ID do filme; série guarda ID exato do episódio e ID da série pai. A Home mostra até quatro itens, sem misturar favoritos, e abre os detalhes correspondentes com episódio/temporada e posição salvos. Concluídos saem da seção. Favoritos continuam independentes em Minha Lista. O índice local existente continua limitado aos dez registros recentes de histórico; isso não limita o catálogo.

11. **Salvamento de progresso.** Timer de 15 s durante reprodução; gravação adicional em pausa, Voltar/saída, troca de sessão e conclusão. Posição e duração idênticas não geram outra gravação. Exige duração conhecida e pelo menos dez segundos; guarda tipo/ID estável, posição, duração e timestamp. StorageTask executa Write/Flush e informa falhas. A requisição da sessão anterior é mantida separada da nova para não salvar uma posição sob o ID seguinte. Sessão/escopo obsoletos são recusados. Progresso Xtream não persiste candidatos, senha ou URL autenticada de reprodução. Não há gravação a cada segundo.

12. **Retomada.** Usa os botões de detalhes já existentes: Continuar em HH:MM:SS ou Assistir do Início, sem novo modal. Resume somente com posição ≥10 s, duração >0, progresso <96% e, para duração >120 s, mais de 45 s restantes. Ao concluir, remove do histórico retomável. `PlayStart` e um seek inicial ao entrar em playing aplicam a posição uma única vez por sessão; o estado é reiniciado ao trocar conteúdo. Episódios têm mapa de localização por ID, seleção exata e progresso independente. Persistência/favoritos não apagam o rótulo Continuar do episódio selecionado.

13. **Home.** Ordem: Continuar Assistindo quando houver itens; Filmes — Lançamentos; Séries — Lançamentos. Removidos Canais ao Vivo em Destaque e botões/atalhos Assistir Agora. Sem fileira de favoritos ou configuração de conta. Minha Lista e Configurações continuam no menu. Fileiras vazias não aparecem e o D-pad salta a antiga linha de ações Hero.

14. **Arquivos modificados.** Relação completa ao final. Os XMLs auxiliares importam o diagnóstico compartilhado necessário aos modelos. `source/services/M3uParserService.brs` não foi modificado. Não houve reescrita de autenticação, troca para M3U-first, limite de 200 ou catálogo parcial como fallback.

15. **Testes executados.** `test_cloud_regressions`, `test_catalog_experience`, `test_v151`, parser BrightScript `brs@0.45.0`, comparação `bsc@0.72.0`, `test_roku_suite.ps1`, empacotador PowerShell e `validate_roku_package.py`. Harnesses executam funções reais; Task/HTTP/Video/Registry/foco usam fronteiras simuladas. O novo teste cobre 5.000 itens de cada tipo, páginas além de 200, foco real dos handlers, busca paginada, reuso de índices, escopo/revisão/época obsoletos, fila RUN/DONE, categorias por ID, Registry reaberto, erro/retry nativo simulado, retomada, Home e promoção sem play adicional. O ciclo Séries→detalhes→catálogo→Home é repetido 25 vezes; também são exercitados VOD→erro→retorno e TV→prévia→tela cheia→Home. É teste de lógica, não renderização ou decodificação do Roku.

16. **Resultados.** Regressões existentes: 150 verificações aprovadas em seis grupos; experiência: 52 em oito grupos; v1.5.1: 666 verificações aprovadas em 16 cenários; o teste direcionado do player também foi repetido após a última alteração do cabeçalho HTTP. Auditoria Roku: 1.132 aprovados, zero falhas, dois backups Windows ignorados por indisponibilidade. O decoder base64 nativo `roByteArray` permanece explicitamente não exercitado na Cloud; bytes UTF-8/encoding têm teste puro. Parser: 33 arquivos BrightScript, 367 declarações, sem erro. ZIP: 66 entradas, 20 XML e 12 PNG; bytes exatos das fontes, referências `pkg:/`, CRC ZIP, CRC dos chunks PNG e dados comprimidos válidos. Instrumentação comprova zero reconstruções/classificações completas nas sequências de foco testadas; não estima FPS/latência/memória do dispositivo.

17. **BrighterScript antes/depois.** Exatamente **37 → 37** diagnósticos, com mesmos arquivos/linhas/códigos/mensagens, exclusivamente em `source/services/M3uParserService.brs` não modificado. Incluem interpretação antiga de `eNum` como declaração enum. O comando BSC sai com código 1 por essa base conhecida; não é apresentado como compilação limpa. Nenhum novo diagnóstico. O parser BrightScript passa em todos os 33 arquivos.

18. **Versão e pacote.** Manifest/Main/Configurações e empacotador: **v1.5.1**. Artefato: `out/jessflix_roku_v1.5.1.zip`. Tamanho: 1,259,560 bytes. SHA-256: `f2eb1c2aa30508732ed6dc283c015ee02a0eaa76e0e529e80cd71446aa6bfd27`. v1.5.0 continua protegida contra sobrescrita; seu SHA-256 permanece `1d477698622297bc9abc2498cbece9c749811f10b252acc2f6c453a44dfa61e0`. O ZIP v1.4.5 anterior também permaneceu intacto. Nenhum pacote foi colocado no Git.

19. **Commit e publicação.** A entrega é enviada para `wmoura0/jessflix-roku`, branch `main`, após as verificações Cloud. O hash é informado na mensagem final; é o commit que introduz este relatório. `out/`, ZIPs, credenciais e segredos ficam fora do commit. Não foi criada Release nem declarado anexo/download do ZIP nesta conversa.

20. **Ainda exige Roku físico.** Confirmar desaparecimento dos congelamentos e coletar durações PERF; monitorar heap durante sincronização/IPC de catálogo grande e Task reutilizada; repetir o crash com console e transições NAV; testar HTTP/status/redirects/headers/cookies/Range reais, TLS, contêineres/codecs do provedor, seek/reabertura e persistência no Flash; verificar superfície de vídeo, áudio, foco real do controle, EPG/base64/horário e promoção sem reiniciar stream. Nenhuma correção foi declarada validada fisicamente.

Logs disponíveis na Cloud em `/workspace/onboarding/v151/`: `cloud-final.log`, `experience-final.log`, `v151-final.log`, `native-final.log`, `parser-final.log`, `bsc-before.log`, `bsc-final.log`, `roku-suite-final.log`, `zip-final.log`. Não contêm credenciais reais. Os tempos do interpretador JavaScript não representam tempos do Roku.

Reprodução dos comandos (ferramentas instaladas fora do checkout):

```sh
python3 scripts/test_cloud_regressions.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_catalog_experience.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v151.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
/workspace/tools/roku-validation/node_modules/.bin/bsc --no-project --cwd . --create-package false --copy-to-staging false
# PowerShell 7.4.20: scripts/test_roku_suite.ps1 e scripts/package_roku.ps1
python3 scripts/validate_roku_package.py out/jessflix_roku_v1.5.1.zip
```

Os logs sanitizados incluem `NAV_KEY` (direções amostradas), `NAV_BACK_REQUEST`, `NAV_TRANSITION`, `FOCUS_CHANGED` (amostrado no live), `FOCUS_RESTORE`, `EPG_REQUEST`, `EPG_READY`, `PREVIEW_REQUEST`, `PREVIEW_STARTED`, `PREVIEW_STOPPED`, `FULLSCREEN_PROMOTION`, `PLAYBACK_REQUEST` (`PLAYBACK_TYPE`, `CONTAINER`, `STREAM_ID`), `PLAYBACK_STARTED`, `PLAYBACK_ERROR` (`PLAYBACK_ERROR_CODE`, `PLAYBACK_ERROR_MESSAGE` sanitizada), `PLAYBACK_HTTP` (`HTTP_STATUS`, `REDIRECT_COUNT`, `CONTENT_TYPE` controlado), `PLAYBACK_PROGRESS_SAVE`, `PLAYBACK_RESUME`, `CATEGORY_VISIBILITY_CHANGED`, `PERF_INDEX_BUILD`, `PERF_SECTION_OPEN`, `PERF_CATEGORY_CHANGE`, `PERF_PAGE_RENDER`, `PERF_EPG_UPDATE`, `PERF_HOME_RENDER` e `STALE_CALLBACK_IGNORED`. Nunca imprimir o objeto da requisição nem seus candidatos no console.

Arquivos desta entrega:

- `components/MainScene.brs`
- `components/MainScene.xml`
- `components/screens/CategoryManagerScreen.brs`
- `components/screens/CategoryManagerScreen.xml`
- `components/screens/DetailScreen.brs`
- `components/screens/DetailScreen.xml`
- `components/screens/HomeScreen.brs`
- `components/screens/HomeScreen.xml`
- `components/screens/LoginScreen.xml`
- `components/screens/SearchScreen.brs`
- `components/screens/SearchScreen.xml`
- `components/screens/SectionPreviewScreen.brs`
- `components/screens/SectionPreviewScreen.xml`
- `components/screens/SettingsScreen.brs`
- `components/screens/SettingsScreen.xml`
- `components/screens/VideoPlayerScreen.brs`
- `components/screens/VideoPlayerScreen.xml`
- `components/tasks/CatalogIndexTask.brs`
- `components/tasks/CatalogIndexTask.xml`
- `components/tasks/InputListenerTask.xml`
- `components/tasks/M3uLoaderTask.brs`
- `components/tasks/M3uLoaderTask.xml`
- `components/tasks/PlaybackProbeTask.brs`
- `components/tasks/PlaybackProbeTask.xml`
- `components/tasks/StorageTask.brs`
- `components/tasks/StorageTask.xml`
- `components/tasks/XtreamApiTask.brs`
- `components/tasks/XtreamApiTask.xml`
- `docs/V1_5_1_REPORT.md`
- `manifest`
- `scripts/package_roku.ps1`
- `scripts/test_catalog_experience.py`
- `scripts/test_cloud_regressions.py`
- `scripts/test_roku_suite.ps1`
- `scripts/test_v151.py`
- `scripts/validate_roku_package.py`
- `source/Main.brs`
- `source/models/CatalogModels.brs`
- `source/services/NavigationIndex.brs`
- `source/services/PlaybackDiagnostics.brs`
- `source/services/RegistryService.brs`
- `source/utils/PerfDiagnostics.brs`
- `source/utils/UrlSanitizer.brs`
