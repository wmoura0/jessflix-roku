# JessFlix Roku v1.5.0 — relatório de implementação e validação

Base: v1.4.5, commit `af1aaeb04bb68ed586bd871f8a79667d588f4f8a`, confirmada pelo usuário no Roku físico. **Esta v1.5.0 foi validada somente na Cloud. Interface, foco real, decoder, reprodução e desempenho ainda precisam de teste no aparelho.**

1. **Causa exata dos 200 itens.** Na base, `XtreamApiTask.brs` definia `maxCount = 200` e encerrava o loop quando `items.Count() >= maxCount`. `MainScene` também marcava `allItems.Count() >= 200` como truncado; `SectionPreviewScreen` mostrava “exibindo 200 … limite de memória”. Era um corte do aplicativo, não evidência de limitação do servidor. O limite foi removido, não aumentado para outro número.

2. **Capacidade recebida.** Não existe teto fixo de registros de catálogo no novo processamento. Foram testados endpoints sintéticos de 5.000 itens para cada tipo e uma cena com 15.000 itens simultâneos (5.000 canais + 5.000 filmes + 5.000 séries). Os totais reais da conta não foram consultados. A capacidade prática continua limitada por RAM/heap e pelo tamanho do JSON entregue pelo servidor; não há promessa de capacidade infinita ou de desempenho em qualquer modelo Roku.

3. **Catálogo completo.** Arrays de metadados normalizados representam todos os registros interpretáveis retornados pelos endpoints. URLs candidatas de reprodução são montadas somente para o item selecionado, sem multiplicá-las por milhares de registros. O corpo HTTP é liberado após o parse; o JSON bruto é liberado após a normalização. Projeções filtradas e fileiras da Home são reutilizadas em RAM e invalidadas quando categorias/itens mudam ou a conta muda. Os registros brutos não são apagados pelo filtro adulto. O parse do endpoint completo ainda requer RAM: esta implementação não é um banco paginado em disco nem um parser JSON incremental.

4. **Paginação e imagens.** Filmes/séries: quatro pôsteres maiores por página (326 × 489); TV ao Vivo: oito canais por página; busca: seis resultados por página; Home: até seis metadados por fileira. Slots são reutilizados e URIs de imagens de slots inativos são liberadas. A busca e a filtragem operam nos metadados completos, sem baixar milhares de imagens. Categoria, página e posição são preservadas em atualizações da mesma seção/conta; mudar de conta reinicia a posição.

5. **Bootstrap automático.** Registry → credenciais existentes → prioridade Xtream → autenticação → categorias → canais/filmes/séries → publicação incremental da Home. Estados: `RESTORING_CREDENTIALS`, `AUTHENTICATING`, `SYNCING_CATEGORIES`, `SYNCING_CATALOG`, `PARTIAL_READY`, `READY`, `ERROR`. Conteúdo disponível permite navegação enquanto outras áreas sincronizam. Credenciais restauradas não são tratadas como autenticação já concluída. A autenticação de inicialização não regrava credenciais. Não há fallback demo ou M3U paralelo automático.

6. **Sincronização e corridas.** As seis operações iniciais são enfileiradas automaticamente. A fila Xtream corrigida na v1.4.5 foi preservada: uma Task por vez; espera por `DONE`; proteção por request ID e descarte de operações obsoletas. Um watchdog de 120 segundos converte uma operação sem conclusão em falha correlacionada e permite continuar outras áreas. Uma falha não esvazia áreas já carregadas; erros parciais não são apagados por sucessos posteriores. Selecionar uma categoria filtra o catálogo local, sem disparar seu primeiro download. Retentativa direcionada continua disponível. As gravações do StorageTask também foram serializadas para não interromper favoritos anteriores com STOP/RUN durante cliques rápidos.

7. **Filtro adulto.** Política central por `category_id`, nome da categoria e flag `is_adult`, com classificação calculada uma vez por categoria. Padrões incluem XXX, ADULT/ADULTO/ADULTOS, 18+, +18, PORN/PORNO/PORNOGRAFIA, EROTIC/ERÓTICO e HENTAI, com limites de palavras para evitar substrings como “Adulthood” ou “Hot Wheels”. Categoria conhecida como não adulta prevalece sobre um título individual ambíguo. IDs de categoria desconhecidos ficam ocultos até haver classificação; itens sem ID útil usam grupo/título como fallback. Home, listas gerais, categorias, busca, Minha Lista e respostas de retry usam a mesma política. Não foram acessadas categorias reais da conta; esses padrões precisam ser conferidos com o provedor no aparelho.

8. **Minha Lista.** A navegação antes chamada `playlists` agora aponta exclusivamente para favoritos: Todos, Canais, Filmes e Séries. Configuração de fonte, credenciais e sincronização ficam em Configurações. O rótulo do menu permanece “Minha Lista”, sem ser substituído pelo usuário da conta.

9. **Favoritos.** Identidade estável é tipo + ID; números iguais em canal/filme/série não colidem. Adicionar/remover atualiza a biblioteca, sem inserir favoritos na Home. O Registry Xtream usa referências compactas (`l:ID`, `m:ID`, `s:ID`), hidratadas com os metadados sincronizados. Registros antigos em formato de objeto continuam legíveis. Não há descarte silencioso aos 60 favoritos; 300 referências foram testadas. Capacidade física do Registry ainda se aplica; falhas de Write/Flush são informadas em diagnóstico/Configurações e o estado persistido é recarregado. Credenciais e URLs autenticadas não entram no cache comum de catálogo. Referências cujos itens não estão mais disponíveis não são apagadas automaticamente.

10. **Lançamentos na Home.** Fileiras: Filmes — Lançamentos, Séries — Lançamentos, Canais ao Vivo em Destaque. Filmes e séries usam `added` quando fornecido como timestamp de inclusão; `last_modified` não é apresentado como data de lançamento/inclusão. Itens sem data conservam a ordem retornada pelo servidor, depois dos itens com data conhecida. Não se inventam datas de estreia. Favoritos não criam uma fileira pessoal na Home; persistência e retomada de reprodução em detalhes continuam existentes.

11. **TV ao Vivo.** Categorias à esquerda, lista vertical de canais no centro, prévia e programação à direita. OK abre o canal em tela cheia; Voltar retorna à seleção anterior. A grade de filmes/séries continua separada da experiência de canais. O foco usa nós folha reais, incluindo retorno à Home, busca, catálogo e player.

12. **Prévia.** Usa o mesmo e único `Video` do player existente. Após 650 ms de seleção estável, prepara a transmissão; movimentos rápidos reiniciam o timer, sem iniciar um stream por tecla. Promover a mesma transmissão para tela cheia altera geometria/controles sem substituir o conteúdo ou criar outro decoder. Sair da seção interrompe a prévia e seus timers. Falhas de prévia ficam no painel, sem roubar foco com um modal. Buffering, áudio, codecs, superfície de vídeo e eventuais eventos nativos atrasados dependem do teste físico.

13. **EPG.** `get_short_epg` com até quatro entradas, compartilhando a fila Xtream. A Task agora sempre publica resposta desse tipo. Títulos base64 usam `roByteArray`; horários UNIX válidos determinam programa atual, próximo programa, janela em hora local do Roku e progresso. Dados ausentes/inválidos mostram estado neutro, sem programação inventada e sem bloquear reprodução. Atualização a cada 30 s não reinicia o stream. EPGs pendentes são coalescidos; respostas de outro canal são ignoradas. O runtime Cloud não implementa a conversão base64 nativa e essa parte foi explicitamente ignorada no teste executável, permanecendo para Roku.

14. **Visual.** Superfícies pretas/cinzas, bordas permanentes discretas, ciano como destaque de foco, textos secundários neutros, pôsteres mais altos e informações auxiliares somente no foco. A estrutura é para FHD/TV e controle remoto. Não foi feita avaliação visual em um dispositivo ou emulador gráfico.

15. **Cache.** Categorias não sensíveis podem usar `tmp:/`, com namespace novo por escopo e TTL de cinco minutos. O bootstrap força atualização para evitar reutilizar o catálogo truncado antigo. Listagens completas, detalhes e URLs autenticadas não são serializados nesse cache. Categorias/IDs/nome/metadados e fileiras filtradas são reutilizados em RAM; favoritos ficam no Registry. Não foi adicionado cache persistente de catálogo para abertura fria: isso exigiria uma política de armazenamento e medição de espaço/heap no hardware. Credenciais permanecem no Registry.

16. **Arquivos modificados/criados.** Lista completa ao final deste documento. O antigo parser M3U que gera os diagnósticos BrighterScript não foi alterado.

17. **Testes executados.** Regressões Cloud de estados/fila/respostas, nova suíte de catálogo/experiência, parser BrightScript, BrighterScript comparado com a base, suíte PowerShell existente agora compatível com Linux, empacotamento oficial e validador do ZIP. Ferramentas: PowerShell 7.4.20, brs 0.45.0, BrighterScript 0.72.0. Regressões relevantes foram executadas entre as etapas A–F.

18. **Resultados.** `test_cloud_regressions.py`: 150 asserções aprovadas. `test_catalog_experience.py`: 52 aprovadas, uma ignorada (base64 nativo). `test_roku_suite.ps1`: 1.035 aprovadas, zero falhas, duas ignoradas (backups em caminhos particulares do Windows). Parser: 27 arquivos BrightScript analisados. ZIP: 57 entradas, 17 XMLs, 12 PNGs; CRC, bytes dos fontes, referências `pkg:/`, chunks PNG e dados comprimidos válidos. As asserções off-device simulam limites de Task/foco/Video; não provam funcionamento do decoder nem do renderer Roku.

19. **BrighterScript antes/depois.** 37 diagnósticos antes e 37 depois, exatamente iguais, todos no `M3uParserService.brs` não modificado (interpretação de `eNum` como enum e erros decorrentes). O comando BrighterScript continua saindo com código 1; a comparação passou e não foram introduzidos novos diagnósticos. O parser BrightScript separado passou.

20. **Versão/artefato.** v1.5.0, `out/jessflix_roku_v1.5.0.zip`, 1.244.157 bytes. SHA-256: `1d477698622297bc9abc2498cbece9c749811f10b252acc2f6c453a44dfa61e0`. O ZIP da v1.4.5 permanece intacto, SHA-256 `33e67e0ca6b284aa43dd7cbd4c1b8eca8853e011bdb8933e6edbdfeefaa8e624`. O empacotador protege a versão anterior contra sobrescrita. Nenhum ZIP nem pasta `out/` integra o commit.

21. **Versionamento.** Destino solicitado: `wmoura0/jessflix-roku`, branch `main`. O hash do commit publicado é informado na resposta final da tarefa e pode ser consultado no histórico do repositório; este documento faz parte desse commit.

22. **Validação física pendente.** Instalação da v1.5.0; login sem intervenção com Registry já existente; totais reais do provedor; última página e busca além de 200; categorias adultas reais e classificações desconhecidas; gravação/retirada de favoritos e reabertura; foco/D-pad e retorno de página; EPG real/base64/fuso horário; ausência de EPG; troca rápida de canais; tempo de debounce; promoção da prévia para tela cheia e retorno; codecs/HLS/TS, áudio, buffering, erro de decoder, memória/heap, tempos de parse e estabilidade prolongada. A confirmação física anterior aplica-se à v1.4.5, não a esta versão.

## Reproduzir na Cloud

Instale as ferramentas de teste fora do checkout para não criar dependências Node no aplicativo:

```sh
npm install --prefix /tmp/jessflix-validation --ignore-scripts brs@0.45.0 brighterscript@0.72.0
python3 scripts/test_cloud_regressions.py --brs /tmp/jessflix-validation/node_modules/.bin/brs
python3 scripts/test_catalog_experience.py --brs /tmp/jessflix-validation/node_modules/.bin/brs
pwsh -NoLogo -NoProfile -File scripts/test_roku_suite.ps1
pwsh -NoLogo -NoProfile -File scripts/package_roku.ps1
python3 scripts/validate_roku_package.py
/tmp/jessflix-validation/node_modules/.bin/bsc --no-project --cwd . --create-package false --copy-to-staging false
```

No ambiente gerenciado desta tarefa, o PowerShell está em `/workspace/tools/powershell-7.4.20/opt/microsoft/powershell/7/pwsh`; antes de executá-lo, defina `XDG_DATA_HOME=/workspace/.local/share`, `XDG_CACHE_HOME=/workspace/.cache` e `XDG_CONFIG_HOME=/workspace/.config`. O último comando acima tem os 37 diagnósticos de base já descritos, e não deve ser apresentado como compilação sem erros.

## Lista de arquivos

- `.gitignore`
- `components/MainScene.brs`
- `components/MainScene.xml`
- `components/screens/DetailScreen.xml`
- `components/screens/DiagnosticOverlay.brs`
- `components/screens/DiagnosticOverlay.xml`
- `components/screens/HomeScreen.brs`
- `components/screens/HomeScreen.xml`
- `components/screens/LoginScreen.xml`
- `components/screens/SearchScreen.brs`
- `components/screens/SearchScreen.xml`
- `components/screens/SectionPreviewScreen.brs`
- `components/screens/SectionPreviewScreen.xml`
- `components/screens/SettingsScreen.brs`
- `components/screens/SettingsScreen.xml`
- `components/screens/SplashScreen.xml`
- `components/screens/VideoPlayerScreen.brs`
- `components/screens/VideoPlayerScreen.xml`
- `components/tasks/M3uLoaderTask.xml`
- `components/tasks/StorageTask.brs`
- `components/tasks/StorageTask.xml`
- `components/tasks/XtreamApiTask.brs`
- `components/tasks/XtreamApiTask.xml`
- `components/widgets/FocusableCard.brs`
- `components/widgets/FocusableCard.xml`
- `components/widgets/HeaderBar.brs`
- `components/widgets/HeaderBar.xml`
- `components/widgets/PosterItemCard.brs`
- `components/widgets/PosterItemCard.xml`
- `docs/V1_5_0_REPORT.md`
- `manifest`
- `scripts/package_roku.ps1`
- `scripts/test_catalog_experience.py`
- `scripts/test_cloud_regressions.py`
- `scripts/test_roku_suite.ps1`
- `scripts/validate_roku_package.py`
- `source/Main.brs`
- `source/models/CatalogModels.brs`
- `source/services/CatalogPolicy.brs`
- `source/services/EpgService.brs`
- `source/services/RegistryService.brs`
- `source/utils/AppTheme.brs`
