# JessFlix Roku v1.5.3 — catálogo com memória controlada

Base: v1.5.2, commit `8273a2bb6f65c850c5b60361500ab4d74a7fe896`.

**CAUSA COMPROVADA NO HARDWARE: `EXIT_CHANNEL_MEM_LIMIT_FG`.** O log físico fornecido pelo usuário mostra `VOD_SYNC_COMPLETE count=48105`, seguido do início de `series_list` e encerramento pelo limite de memória foreground. A razão do encerramento está comprovada; não se trata mais de uma hipótese de navegação. A participação exata de cada representação/buffer no pico não foi medida no aparelho.

1. **Arquitetura anterior.** `AsyncGetToString` produzia o corpo HTTP inteiro; `ParseJson` criava a lista bruta; `ParseCompleteXtreamCatalog` criava os objetos normalizados; a resposta da Task transferia os dados para `m.vodStreams`/`m.seriesList`; outra transferência enviava-os à CatalogIndexTask. O índice mantinha mapas por ID/categoria, vetores de itens e entradas de busca com texto normalizado. A Home usava apenas seis pôsteres, mas a arquitetura retinha o catálogo para produzi-los.

2. **Motivo do OOM.** O volume de dezenas de milhares de AAs, strings e estruturas de índice, mais transferências e intermediários, era incompatível com o limite foreground observado. O log comprova o limite de memória atingido, não o tamanho exato do heap ou que um buffer específico foi o único responsável. Não foram inventados MB usados/livres ou uma leitura de heap inexistente.

3. **Tamanho real observado.** 1.952 canais disponíveis e 48.105 filmes carregados antes de as séries começarem. O conjunto de testes de 5.000 por tipo era insuficiente para representar essa conta. O catálogo não foi limitado novamente a 200, 1.000 ou 5.000 itens.

4. **Representações coexistentes.** No parsing havia corpo JSON + JSON parseado; na normalização havia lista parseada + lista normalizada, até liberar a primeira. Após a transferência, Root e CatalogIndexTask possuíam representações normalizadas em threads distintas; o field de request e a publicação da resposta podiam acrescentar retenção transitória. Dentro de uma mesma Task, vetores/mapas referenciam os mesmos itens: não seria correto contar cada vetor como uma cópia completa dos metadados. O número físico exato de cópias de strings/fields e os bytes da serialização SceneGraph não foram medidos. `catalogViews` da v1.5.2 já era um resumo pequeno, não outro catálogo inteiro de 48 mil AAs.

5. **Arquitetura nova.** VOD/séries são arquivos temporários compactos, consultados por Task. A cena retém descritores pequenos; seus pools `m.vodStreams`/`m.seriesList` permanecem vazios no fluxo Xtream. Não há mapa residente com um objeto completo por VOD/série, nem índice de busca com cópias desses objetos. A UI recebe quatro pôsteres/oito itens por página, seis resultados de busca e projeções pequenas da Home. Live mantém o caminho já funcional. Dados M3U explícitos continuam no caminho legado; Xtream segue prioritário na restauração automática.

```mermaid
flowchart LR
  API[Xtream] -->|AsyncGetToFile| RAW[Arquivo temporário bruto]
  RAW --> READ[Blocos de 64 KiB]
  READ --> JSON[ParseJson de um registro]
  JSON --> CACHE[Arquivos compactos de páginas]
  CACHE --> TASK[Consulta na CatalogIndexTask]
  TASK --> PAGE[Página de até 8 itens]
  TASK --> HOME[Home: até 6 filmes e 6 séries]
  REG[Registry: IDs e preferências] --> TASK
  PAGE --> DETAIL[Detalhes somente ao abrir]
```

6. **VOD.** O bootstrap solicita autenticação, três listas de categorias e live streams. Não solicita uma lista global VOD em RAM. Depois dessas estruturas mínimas, a Home pode ser usada. Uma categoria visível de filmes pode alimentar a projeção inicial da Home; não há varredura de todas as categorias durante o boot. Entrar em Filmes escolhe uma categoria real visível; metadados ainda ausentes não disparam `all`. “Todas” pode carregar o conjunto global em arquivo quando o usuário a seleciona explicitamente. Retornar a uma seleção global cujo cache foi perdido apresenta instrução de recarga, em vez de disparar um novo download global por simples navegação.

7. **Séries.** Mesmo mecanismo por categoria, sem lista inteira normalizada no boot. Temporadas/episódios continuam sendo obtidos por `get_series_info` somente ao abrir a série. O JSON intermediário de detalhes é liberado antes da publicação. Ao abandonar detalhes para o catálogo, referências a temporadas/episódios, resposta copiada e capa são liberadas; permanecem durante detalhes→player→detalhes para preservar retomada e próximo episódio.

8. **Home.** Recebe somente os seis itens recentes de cada tipo, calculados com um acumulador de tamanho constante durante a consulta dos arquivos. Não ordena nem mantém 50 mil objetos para escolher seis. Antes de uma descoberta global explícita, os títulos indicam “categorias consultadas”; não se promete que a amostra inicial é o lançamento mais recente de toda a conta. Quando há arquivo global válido, a projeção usa o conjunto completo. Continuar Assistindo usa os pequenos registros persistidos; favoritos continuam fora dessa fileira. O cabeçalho informa filmes/séries sob demanda em vez de apresentar zero residente como zero disponível na conta.

9. **Busca global.** Uma busca textual explícita pode solicitar o dataset global de VOD/séries ao armazenamento temporário. Consulta os arquivos sequencialmente, sem índice residente de títulos/objetos; materializa uma página de registros compactos por vez e os seis resultados visuais. Resultados parciais/preparação/falha são identificados na UI. Filtros de tipo evitam baixar o tipo desnecessário; busca de canais usa o índice live existente e não lê VOD/séries do armazenamento. Nenhuma tecla de foco reconstrói o catálogo; uma consulta textual nova pode percorrer os arquivos na Task. Busca por título mantém o comportamento de lowercase, sem inventar pesquisa remota que o Xtream não oferece.

10. **Minha Lista e retomada.** Favoritos usam os IDs/tipos compactos já persistidos. A resolução ocorre durante consulta de arquivos; não depende de manter todos os metadados na Root. Abrir Minha Lista pode obter os arquivos necessários; o filtro Canais usa somente live. Favorito explícito pode contornar categoria oculta manualmente somente em Minha Lista, nunca a política adulta. Progresso conserva ID do filme/episódio, série pai, categoria, posição/duração/timestamp e metadados mínimos. A Home resolve seu pai por esses registros pequenos quando não há objeto residente, exigindo categoria conhecida e permitida. Botões Continuar/Do início, gravação de 15 s/eventos, regra de conclusão e sessão do player foram preservados. Registros antigos sem classificação suficiente não são liberados na Home por suposição.

11. **Armazenamento e APIs reais.** Usa `tmp:/`, não Registry nem cachefs presumido. O SDK instalado (`brighterscript@0.72.0`, `dist/roku-types/data.json`, gerado em 2025-10-10) documenta `roUrlTransfer.AsyncGetToFile`, `roByteArray.ReadFile(path,start_pos,length)`, `FromAsciiString` UTF-8, `ToAsciiString` sobre bytes UTF-8 válidos e `roFileSystem.Find/Stat/Delete`. A referência embutida inclui exemplo de leitura parcial de 100 bytes. A implementação usa essas APIs; não inventa `roReadFile` nem API nativa SAX. `ReadAsciiFile` é usado somente nas páginas compactas, não no JSON bruto gigante. cachefs não foi adotado sem garantir permissões/quota; Registry permanece para dados pequenos. tmp é volátil e pode consumir recursos de memória da plataforma: **arquivo temporário não é promessa de flash nem de zero RAM do processo**. Essa participação no limite foreground deve ser medida no Roku.

    Esquema 153: tuplas `[id,título,category_id,poster,container_extension,added]`, sem sinopse, direct_source ou URL de reprodução. Pôster autenticado é descartado pelo sanitizador e pela comparação com credenciais atuais. Paths usam namespace/hash de conta, tipo/categoria e token; não imprimem credenciais. O bruto recebido do provedor pode conter URLs autenticadas: fica exclusivamente no sandbox temporário do canal durante a conversão e é apagado ao concluir/falhar. Não é serializado no Registry, copiado para UI, registrado no console ou incluído no Git.

    Páginas novas possuem prefixo de geração próprio; o manifest só é publicado depois de toda a conversão bem-sucedida. Falhas de escrita, JSON inválido, registro/capacidade excessivos não produzem sucesso parcial. Arquivos incompletos são descartados; resíduos de uma operação interrompida são limpos na próxima operação de disco ou geração de catálogo. Mudança de conta, autenticação/atualização explícita e limpeza de cache invalidam datasets. Após reiniciar o app, refaz-se o bootstrap mínimo e os conjuntos são recuperados sob demanda; não se promete persistência durável em tmp.

12. **Política explícita.** Até três categorias por tipo, mais um dataset global por tipo quando solicitado; substituição/touch promove a categoria no cache. Seleção explícita de categoria em cache toca a entrada sem download ou rebuild. Limite combinado de arquivos compactos de 32 MiB e individual de 16 MiB. Sob pressão desse orçamento, conjuntos antigos são removidos; ao retornar, o conjunto ausente pode ser recarregado. Não são limites de quantidade de filmes acessíveis. As contagens são conhecidas por conjunto; total da conta permanece desconhecido (`-1`) até uma resposta global. `residentCount` de um descritor é zero objetos de catálogo; o resumo contabiliza as pequenas projeções Home; `catalogPoolResidentCount` VOD/séries é zero; páginas retornam seu próprio número residente. São contagens lógicas, não número de instâncias/cópias nativas de heap. `visibleCount`/`counts` aplica adulto e ocultação manual; `cachedCategoryCount` conta os descritores.

13. **Buffers residentes.** Leitura bruta de 64 KiB; um registro bruto de até 256 KiB; buffer de saída de até 64 tuplas, descarregado também ao alcançar aproximadamente 64 KiB serializados. Um registro isolado maior pode ocupar sua própria página, respeitado o teto do registro. O tamanho UTF-8 é calculado com ByteArray, sem assumir um byte por caractere. Projeções de contagem por página são apenas inteiros, recalculadas na mudança de política/dataset, e permitem pular blocos ao paginar. Não há lista de objetos de todas as categorias em RAM. Download bruto tem orçamento de 64 MiB e deadline; exceder capacidade é erro explícito, nunca truncamento silencioso. **Um servidor que exija resposta maior que o orçamento ou um dispositivo sem espaço pode continuar sem entregar aquele conjunto:** será necessária outra estratégia/capacidade suportada pelo provedor. Não se afirma acesso ilimitado independentemente dos recursos físicos. Os cenários 50k passaram nas condições simuladas abaixo.

14. **`category_id` ignorado.** O scanner compara o ID pedido com os IDs realmente presentes e registra `CATEGORY_FILTER_IGNORED`. Não confia que todos pertencem à categoria solicitada. Compacta o resultado em páginas, mesmo quando inesperadamente grande; consultas filtram pelo ID real e pelas políticas de segurança. Ao substituir um conjunto cujo filtro foi ignorado, remove conjuntos locais sobrepostos do mesmo tipo, em vez de conservar várias cópias completas. Uma resposta por categoria não é anunciada como total global comprovado; “Todas”/busca podem obter a resposta global explícita. Acima de 5.000 registros há apenas diagnóstico `CATEGORY_RESPONSE_OVERSIZED`, **não um corte**. Falhas ficam na tela correspondente e não iniciam retry infinito ou autenticação. Escolhas rápidas coalescem a fila: no máximo a categoria pendente mais recente por tipo, preservando uma descoberta global explícita quando necessária.

15. **Redução de payloads e parsing incremental.** A rota VOD/séries sai para `executeDiskCatalog` antes de `PerformHttpGetWithRedirects`/`ParseJson` global. `AsyncGetToFile` evita o corpo como String BrightScript; o scanner manual lê o arquivo por blocos, preserva aspas, escapes e aninhamento e chama `ParseJson` em um único objeto. **Existe parsing incremental local implementado; não existe parsing HTTP incremental concorrente com o download, nem API JSON streaming nativa presumida.** Buffers internos da pilha HTTP não são controlados/medidos aqui. A Task devolve só manifest/descritivos; CatalogIndexTask recebe descritores e live, não 48.105 VOD normalizados. Respostas consumidas, inclusive obsoletas, são liberadas. Redirecionamentos HTTP usam o resolvedor existente, com limite de saltos e deadline. Conteúdo e credenciais do endpoint não entram nos logs.

16. **Testes realistas.** Novo gerador virtual produz páginas de no máximo 64 tuplas, sem construir um vetor com 50 mil objetos. Consulta real BrightScript percorre 50.000 VOD + 20.000 séries e 50.000 VOD + 50.000 séries; verifica último item, busca além de 200 e filtros. Outra simulação usa 2.000 canais e respostas de manifests 50.000/20.000, executa o bootstrap/filas reais da Root e confirma pools VOD/séries vazios e Home utilizável antes dos conjuntos opcionais. Testes do scanner exercitam blocos curtos, aspas/escapes/nesting, array inválido, arquivo incompleto, final de arquivo com leitura exata e falha de escrita sem publicação de catálogo parcial. IO/rede/ByteArray nativos são fronteiras simuladas; os números não são medições de memória do Roku. A emulação brs não implementa todas as APIs nativas; Formatar JSON com aspas também difere, por isso bytes/IO têm adaptadores explícitos no harness.

17. **Stress de 100 ciclos.** A→B→C→D→A, com eviction/touch e recarga quando necessário, mantém no máximo três entradas de categoria no teste de cache. Resposta ignorando filtro não deixa múltiplos datasets sobrepostos. Cem ciclos de escolhas rápidas mantêm só um pedido específico pendente por tipo. Mantidos os 100 ciclos de navegação/detalhes da v1.5.2, sem crescimento de pilha ou auth/sync completo causado por navegação. Testado também acesso antecipado a Filmes antes das categorias, sem pedido global automático.

18. **Regressões e limites.** Executadas as suítes existentes, novos testes v1.5.3, parser, comparação BSC, auditoria/empacotador Roku e validação ZIP. A antiga expectativa de seis requests globais e de arrays VOD completos foi substituída pelo contrato de quatro requests de bootstrap e descriptors; não se removeu o teste de ausência de truncamento, agora aplicado aos arquivos. Live/EPG/preview primeiro OK/fullscreen segundo OK, playback/retomada, favoritos, filtro adulto/ocultação, navigationGeneration/epochs e checkpoints permanecem testados. Arquivo temporário, decoder, UTF-8 nativo, TLS, servidor real, ordenação de eventos, espaço disponível e pico foreground exigem Roku físico. O motivo do encerramento anterior permanece comprovado; a eficácia desta correção no aparelho ainda não foi validada.

19. **Arquivos.** Lista completa abaixo. O parser M3U legado responsável pelos diagnósticos BSC não foi alterado. Não houve mudança de credenciais, solicitação de username/password, inclusão de dados reais do provedor ou introdução de demo.

20. **Entrega.** v1.5.3. v1.5.2 preservada. Commit e push para main após os testes Cloud; hash informado na conclusão (commit que introduz este relatório). Pacote `out/jessflix_roku_v1.5.3.zip`, fora do Git. Não foi criada Release nem declarado anexo/download do ZIP.

**Correção arquitetural implementada para a causa EXIT_CHANNEL_MEM_LIMIT_FG; validação física ainda necessária.**

## Próximo teste físico

Capturar desde APP_START até a navegação/abertura de categorias e eventual saída: `MEMORY_ARCH_MODE`, `CATALOG_BOOTSTRAP_MODE`, `NETWORK_BOOTSTRAP`, `CATEGORY_LOAD_START/COMPLETE`, `CATEGORY_CACHE_HIT/EVICT`, `CATEGORY_FILTER_IGNORED`, `CATEGORY_RESPONSE_OVERSIZED`, `CATALOG_COMPACT_COUNT`, `SEARCH_INDEX_COUNT`, `TASK_PAYLOAD_RELEASED`, falhas de armazenamento/HTTP e os checkpoints v1.5.2. O esperado é **ausência de VOD_SYNC_COMPLETE com dezenas de milhares de objetos em RAM** e presença de counts compactos/descritores. Validar A→B→C→D→A, Todas explícito, busca global e apenas canais, Minha Lista, retomada, textos/imagens UTF-8 e contas/categorias ocultas. Observar também tmp e buffers nativos dentro do limite foreground: não há medição de heap físico nesta execução.

## Reprodução Cloud

Ferramentas fora do checkout: `brs@0.45.0`, `bsc@0.72.0`, PowerShell 7.4.20.

```sh
python3 scripts/test_cloud_regressions.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_catalog_experience.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v151.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v152.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v153.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
python3 scripts/test_v153_bootstrap.py --brs /workspace/tools/roku-validation/node_modules/.bin/brs
/workspace/tools/roku-validation/node_modules/.bin/bsc --no-project --cwd . --create-package false --copy-to-staging false
# PowerShell: scripts/test_roku_suite.ps1 e scripts/package_roku.ps1
python3 scripts/validate_roku_package.py out/jessflix_roku_v1.5.3.zip
```

Logs e extratos das referências SDK: `/workspace/onboarding/v153/`. A comparação BSC usa a base v1.5.0 preservada na Cloud; os 37 diagnósticos têm de permanecer idênticos em arquivo, linha, código e mensagem. BSC sai 1 por essa base; parser BrightScript é uma verificação separada. Dados de teste são sintéticos e não foram feitas requisições ao provedor real.

## Arquivos da entrega

- `components/MainScene.brs`
- `components/screens/DetailScreen.brs`
- `components/screens/DetailScreen.xml`
- `components/screens/HomeScreen.brs`
- `components/screens/SearchScreen.brs`
- `components/screens/SearchScreen.xml`
- `components/screens/SectionPreviewScreen.brs`
- `components/screens/SectionPreviewScreen.xml`
- `components/screens/SettingsScreen.brs`
- `components/tasks/CatalogIndexTask.xml`
- `components/tasks/XtreamApiTask.brs`
- `components/tasks/XtreamApiTask.xml`
- `docs/V1_5_3_REPORT.md`
- `manifest`
- `scripts/package_roku.ps1`
- `scripts/test_cloud_regressions.py`
- `scripts/test_roku_suite.ps1`
- `scripts/test_v153.py`
- `scripts/test_v153_bootstrap.py`
- `scripts/validate_roku_package.py`
- `source/Main.brs`
- `source/services/CatalogPolicy.brs`
- `source/services/DiskCatalog.brs`
- `source/services/NavigationIndex.brs`

## Resultados finais Cloud

| Verificação | Resultado |
| --- | --- |
| `test_cloud_regressions` | 134 verificações, 6 grupos, sem falhas |
| `test_catalog_experience` | 52 verificações, 8 grupos, sem falhas |
| `test_v151` | 666 verificações, 16 grupos, sem falhas |
| `test_v152` | 507 verificações, sem falhas; observers restritos ao init |
| `test_v153` | 543 verificações, 7 grupos, sem falhas; cenários 50k/20k e 50k/50k |
| `test_v153_bootstrap` | 122 verificações, sem falhas |
| Parser BrightScript | 34 arquivos aceitos |
| BrighterScript antes/depois | 37/37 diagnósticos idênticos, exclusivamente em `M3uParserService.brs`; nenhum novo |
| `test_roku_suite.ps1` | 1.146 aprovados, zero falhas, 2 ignorados: backups externos Windows ausentes no Linux |
| Empacotamento configurado | ZIP v1.5.3 gerado com sucesso pela suíte |
| Validação independente do ZIP | 67 entradas, 20 XML, 12 PNG; bytes idênticos ao checkout, referências pkg:/ e CRC íntegros |

Total das seis suítes Python/BrightScript: 2.024 verificações. Essas contagens medem asserções, não memória ou tempo de execução em Roku físico. O comando BrighterScript termina com código 1 pelos 37 erros legados conhecidos; o parser independente passou. Nenhum teste acessou uma conta IPTV real.

Pacote: `out/jessflix_roku_v1.5.3.zip`, **1.270.589 bytes**.

SHA-256: `9d89ba94e320b285fde5c4683e1af9d6061ac8df0292fca80815d5c981bb01e0`.

O pacote v1.5.2 existente permaneceu byte a byte preservado, SHA-256 `7807ea624bcf4a7878d95d64af398aa7198b49a41b6ec7715b178076c1a7f147`. Ambos ficam fora do commit. O hash do commit v1.5.3 será informado na mensagem final após o push.
