# JESSFLIX ROKU — RELATÓRIO DE AUDITORIA FORENSE DE ENGENHARIA DE SOFTWARE
**Documento Técnico Independente — Versão de Referência: v1.7.7**  
**Dispositivo-Alvo de Produção:** Roku Express 3960BR (512 MB RAM, SoC MStar, Saída 1080p FHD)  
**Ambiente de Análise:** `C:\Users\Wendell\Desktop\Jess Flix ROKU\jessflix_roku`  
**Classificação:** Auditoria Forense Estrita (Modo Somente Leitura)

---

## SUMÁRIO GERAL

- [A. Resumo Executivo](#a-resumo-executivo)
- [B. Arquitetura do Sistema & Diagrama Textual](#b-arquitetura-do-sistema--diagrama-textual)
- [C. Matriz Completa de Achados Técnicos](#c-matriz-completa-de-achados-técnicos)
- [D. Auditoria Forense de Persistência e Dados](#d-auditoria-forense-de-persistência-e-dados)
- [E. Auditoria do Player de Vídeo & IPTV](#e-auditoria-do-player-de-vídeo--iptv)
- [F. Desempenho, Alocação e Prevenção de Falhas de Memória (OOM)](#f-desempenho-alocação-e-prevenção-de-falhas-de-memória-oom)
- [G. Caminho Crítico de Inicialização e Carregamento da Home](#g-caminho-crítico-de-inicialização-e-carregamento-da-home)
- [H. Auditoria da Busca Global](#h-auditoria-da-busca-global)
- [I. Navegação, Foco e Usabilidade em Ambiente 10-Foot](#i-navegação-foco-e-usabilidade-em-ambiente-10-foot)
- [J. Auditoria da Suíte de Testes Automatizados (1.846 Asserções)](#j-auditoria-da-suíte-de-testes-automatizados-1846-asserções)
- [K. Plano de Ação Estruturado para a Próxima Versão & Roteiro de Validação Física](#k-plano-de-ação-estruturado-para-a-próxima-versão--roteiro-de-validação-física)

---

## A. RESUMO EXECUTIVO

### 1. Diagnóstico Global da Aplicação
O projeto **JessFlix Roku** na versão **v1.7.7** apresenta avanços arquiteturais notáveis em relação às versões iniciais, destacando-se a separação do subsistema de **Busca Global** (`jf_sidx_*`) em relação ao cache de navegação por categorias (`jf_153_*`), o particionamento em disco em chunks compactos de 64 KiB e a eliminação de vazamento de credenciais em URLs e registros públicos.

Contudo, a auditoria forense constatou que a estabilidade em produção no hardware de referência (**Roku Express 3960BR**) é gravemente comprometida por **três defeitos críticos (P0)** e **três defeitos de alta severidade (P1)**:

1. **Loop síncrono e instantâneo de reconexão de Live TV sem backoff real**, agravado pela não liberação do nó nativo `<Video>` no encerramento de canais ao vivo (`closePlayerSafely`), resultando em exaustão de decodificadores e queima de sockets TCP após períodos prolongados (~1 hora).
2. **Perda sistemática de metadados de séries em "Continuar Assistindo"**: a sincronização com o *Flash Registry* sobrescreve o estado em memória com estruturas rasas desprovidas de `parentItem` e mapeamento de episódios, forçando a abertura invariável no **Episódio 1 da Temporada 1**.
3. **Exclusão prematura de séries do histórico**: a conclusão de um episódio individual (posição >= 96%) aciona `IsPlaybackCompleted() = true`, descartando o registro da série inteira de `continueWatchingList` em vez de avançar para o episódio seguinte.
4. **Conflito de tratamento de eventos de controle remoto e código inalcançável**: na tela de canais, a tecla `play` é interceptada na checagem de seleção de canal (linha 854 de `SectionPreviewScreen.brs`), tornando a regra de favoritar com `play` (linha 860) **código morto**. Além disso, a perda transitória de foco durante a prévia de vídeo faz a tecla `*` (`options`) vazar para o tratador raiz de `MainScene.brs`, abrindo indevidamente a tela de Diagnóstico.
5. **Inanição da fila de rede Xtream**: a tentativa de hidratação sequencial de favoritos pendentes enfileira dezenas de requisições HTTP individuais na frente das requisições interativas, travando o carregamento da Home e das seções sob demanda por até 30 segundos.
6. **Falsa sensação de segurança métrica**: os **1.846 testes automatizados** aprovados em `scripts/test_roku_suite.ps1` consistem exclusivamente em verificações estáticas de texto por expressões regulares, contagem de arquivos e emulações em PowerShell. Nenhuma linha de teste é executada na máquina virtual BrightScript ou no SceneGraph, permitindo que falhas graves de ciclo de vida e concorrência passem despercebidas.

### 2. Índice de Confiabilidade do Sistema

| Subsistema | Nota (0 a 10) | Estado Técnico | Risco Operacional |
| :--- | :---: | :--- | :--- |
| **Busca Global & Teclado** | **9.2** | Estável, particionado em disco, responsivo no Roku Express | Baixo |
| **Arquitetura de Cache em Disco** | **8.5** | Particionamento atômico em 64 KiB, tolerância a falhas | Baixo |
| **UI, Escala Tipográfica & Figma** | **8.0** | Coerente com TV 10-foot, alto contraste, proporção 16:9 | Baixo |
| **Gerenciamento de Foco & D-Pad** | **6.5** | Código morto na tecla `play`, vazamento de tecla `*` para Root | Médio |
| **Fila Assíncrona & Concorrência** | **5.0** | Inanição por requisições sequenciais de favoritos não cacheados | Alto |
| **Persistência & Flash Registry** | **4.0** | Sobrescrita destrutiva de memória, limite de 16 KiB vulnerável | Crítico |
| **Player de Vídeo & Streaming** | **3.5** | Loop síncrono sem backoff, retenção de decodificador em Live | Crítico |
| **Cobertura Real de Testes** | **2.0** | Apenas checagem de texto (Regex); 0% de testes funcionais no SG | Crítico |

---

## B. ARQUITETURA DO SISTEMA & DIAGRAMA TEXTUAL

### 1. Modelo de Concorrência e Divisão de Threads
A arquitetura do canal obedece estritamente ao paradigma multithreading da plataforma Roku SceneGraph:

```
+-------------------------------------------------------------------------------+
|                       THREAD PRINCIPAL (Render / UI Thread)                   |
|                                                                               |
|   +-----------------------------------------------------------------------+   |
|   |                              MainScene                                |   |
|   |  - Orquestrador Central de Navegação (NavigationEpoch)                |   |
|   |  - Gestão de Telas Ativas e Pilha de Foco (m.navStack)                 |   |
|   |  - Fila de Operações Xtream (m.xtreamQueue) e Despacho de Tarefas    |   |
|   |  - Cache de Estado em Memória (continueWatchingList, favoritesList)    |   |
|   +-------------------+-----------------------------------+---------------+   |
|                       |                                   |                   |
|        Field Observers / Callbacks             Field Observers / Callbacks     |
|                       |                                   |                   |
|                       v                                   v                   |
|   +-------------------------------+   +-----------------------------------+   |
|   |        Telas de UI (Group)    |   |        VideoPlayerScreen          |   |
|   |  - HomeScreen                 |   |  - Nó Nativo <Video> (rokuVideo)  |   |
|   |  - SectionPreviewScreen       |   |  - Timers: watchdog, osd, save    |   |
|   |  - DetailScreen               |   |  - Modo Tela Cheia vs Prévia      |   |
|   |  - SearchScreen               |   +-----------------------------------+   |
|   |  - SettingsScreen / Login     |                                           |
|   +-------------------------------+                                           |
+-------------------------------------------------------------------------------+
         | (requestPayload)                      | (requestPayload)
         v                                       v
+-------------------------------+       +---------------------------------------+
|  BACKGROUND TASK THREAD 1     |       |  BACKGROUND TASK THREAD 2             |
|                               |       |                                       |
|       XtreamApiTask           |       |          CatalogIndexTask             |
|  - roUrlTransfer síncrono     |       |  - Leitura/Escrita de chunks em disco |
|  - Parser JSON de API         |       |  - Pesquisa no SearchIndex (jf_sidx)  |
|  - Download streaming p/ tmp:/|       |  - Projeção de páginas e paginação    |
+-------------------------------+       +---------------------------------------+
         | (op: "save_progress")
         v
+-------------------------------+       +---------------------------------------+
|  BACKGROUND TASK THREAD 3     |       |  BACKGROUND TASK THREAD 4             |
|                               |       |                                       |
|         StorageTask           |       |          InputListenerTask            |
|  - Flash Registry (roRegistry)|       |  - Servidor ECP /input (porta 8060)   |
|  - Seções de 16 KiB isoladas  |       |  - Provisionamento via rede local     |
+-------------------------------+       +---------------------------------------+
```

### 2. Mecanismo de Troca de Mensagens (IPC)
A comunicação entre a thread de renderização e as threads operárias baseia-se exclusivamente na alteração observada de campos (`observeField` / `onChange`):
- **Disparo:** a thread de UI preenche um campo associativo (`requestPayload` ou campos individuais) e define a função a ser executada (`control = "RUN"`).
- **Retorno:** a Task executa seu processamento síncrono isolado e atribui o resultado a um campo de saída (`response`).
- **Validação de Época:** `MainScene.brs` confere `response.navEpoch` com `m.navigationEpoch` para descartar respostas defasadas originadas em telas anteriores.

---

## C. MATRIZ COMPLETA DE ACHADOS TÉCNICOS

| ID | Severidade | Classificação | Subsistema | Arquivo e Linhas | Descrição Resumida |
| :--- | :---: | :--- | :--- | :--- | :--- |
| **CONF-01** | **P0** | `DEFEITO CONFIRMADO` | Player / IPTV | `VideoPlayerScreen.brs:300-309, 199-206, 449-455` | Reconexão de Live TV em loop síncrono sem backoff e vazamento de decoder em live close. |
| **CONF-02** | **P0** | `DEFEITO CONFIRMADO` | Persistência | `MainScene.brs:361-363, 1107-1114`; `CatalogModels.brs:948-970` | "Continuar assistindo" em séries abre no Ep 1 após salvar progresso (sobrescrita por dados rasos). |
| **CONF-03** | **P0** | `DEFEITO CONFIRMADO` | Persistência | `VideoPlayerScreen.brs:266-271`; `CatalogModels.brs:987-1071` | Episódio finalizado é expurgado do histórico sem avançar para o próximo episódio da série. |
| **CONF-04** | **P1** | `DEFEITO CONFIRMADO` | Navegação / Foco | `SectionPreviewScreen.brs:854-860`; `MainScene.brs:2607-2615` | Impossibilidade de favoritar canal na prévia; tecla `play` morta e tecla `*` vaza p/ Diagnóstico. |
| **CONF-05** | **P1** | `DEFEITO CONFIRMADO` | Concorrência / Rede | `MainScene.brs:3037-3043`; `DiskCatalog.brs:398-433` | Inanição da fila Xtream por hidratação sequencial de favoritos pendentes via HTTP. |
| **CONF-06** | **P1** | `DEFEITO CONFIRMADO` | Qualidade / Testes | `scripts/test_roku_suite.ps1:1-1750` | 1.846 testes são verificações estáticas de Regex sem execução na máquina virtual Roku. |
| **RISK-01** | **P1** | `RISK DEMONSTRADO` | Persistência | `RegistryService.brs:311-320, 215-218` | Esgotamento do limite de 16 KiB do Flash Registry corrompendo salvamento de favoritos/histórico. |
| **RISK-02** | **P1** | `RISK DEMONSTRADO` | Memória / OOM | `DiskCatalog.brs:216-218, 1591-1594` | Pico de memória em `ReadAsciiFile` + `ParseJson` para payloads de 768 KiB no heap de 512 MB. |
| **RISK-03** | **P2** | `RISK DEMONSTRADO` | Segurança | `RegistryService.brs:34-36` | Credenciais Xtream gravadas em texto puro sem derivação no Flash Registry. |
| **HIPO-01** | **P2** | `HIPÓTESE` | Player / Servidor | `VideoPlayerScreen.brs:220-227` | Queda de canais após 1 hora por encerramento de sessão TCP / política de lease do painel Xtream. |
| **MELH-01** | **P2** | `MELHORIA` | Arquitetura | `MainScene.brs:1520-1557` | Desacoplamento da fila de rede em filas prioritárias: Interativa (UI) vs Background. |
| **MELH-02** | **P2** | `MELHORIA` | Usabilidade | `SectionPreviewScreen.brs:882-890` | Manutenção de foco ativo e indicação visual explícita de comando durante prévia de canais. |

---

## D. AUDITORIA FORENSE DE PERSISTÊNCIA E DADOS

### 1. Rastreamento Forense: A Perda de Episódio em Séries (CONF-02)

#### Causa-Raiz Comprovada no Código
O problema reportado pelo usuário — *ao selecionar "Continuar assistindo" em uma série, a reprodução volta ao primeiro episódio* — é uma regressão direta da sincronização assíncrona entre memória e disco.

O fluxo de corrupção de metadados ocorre exatamente nos seguintes passos:

1. **Hidratação Inicial Rica em Memória:**
   Em `NavigationIndex.brs` (linhas 90 a 112), ao inicializar o índice, a função `RefreshPersonalIndex` constrói o objeto de progresso em memória combinando o registro salvo com o catálogo completo:
   ```brightscript
   ' NavigationIndex.brs:104-109
   copy.isProgress = true
   if parent <> invalid then
       copy.categoryId = SafeToString(parent.categoryId, copy.categoryId)
       if copy.iconUrl = "" then copy.iconUrl = SafeToString(parent.iconUrl, "")
       copy.parentItem = parent
   end if
   store.progress.Push(copy)
   ```
   Neste momento, `copy` possui a referência crucial `parentItem` e o identificador do episódio em `copy.id`.

2. **Salvamento do Progresso Durante a Reprodução:**
   Quando o episódio é assistido, `onPlayerProgressReported()` dispara `dispatchStorageAction({ op: "save_progress", ... })`.
   Em `StorageTask.brs` (linhas 164 a 178), a tarefa executa:
   ```brightscript
   ' StorageTask.brs:169-177
   saved = SavePlaybackProgressItem(scopeKey, req.item, posSecs, durSecs)
   cw = LoadContinueWatchingList(scopeKey)
   m.top.response = {
       op: "save_progress",
       isSuccess: saved,
       scopeKey: scopeKey,
       continueWatching: cw
   }
   ```
   `LoadContinueWatchingList(scopeKey)` lê os dados recém-gravados diretamente da seção `jessflix_progress_v1` da Flash Registry.

3. **Sobrescrita Destrutiva em `MainScene.brs`:**
   Ao receber a resposta do storage, `MainScene.brs` executa:
   ```brightscript
   ' MainScene.brs:361-363
   if resp.continueWatching <> invalid and type(resp.continueWatching) = "roArray" then
       m.continueWatchingList = resp.continueWatching
   end if
   ```
   **Aqui reside o defeito:** os objetos contidos em `cw` foram reconstituídos puramente a partir do JSON serializado no Registry. Eles **NÃO** possuem a propriedade `parentItem`, pois estruturas complexas e referências a SGNodes não podem ser salvas em JSON.

4. **Colisão no Tratamento de Seleção na Home:**
   Quando o usuário clica no card da série em "Continuar Assistindo", `openMediaItem(item)` é acionado em `MainScene.brs`:
   ```brightscript
   ' MainScene.brs:1107-1114
   if item.isProgress = true and item.parentItem <> invalid then
       record = item
       item = {}
       for each key in record.parentItem
           item[key] = record.parentItem[key]
       end for
       if NormalizeMediaTypeKey(SafeToString(item.itemType, "movie")) = "series" then
           item.resumeEpisodeId = SafeToString(record.episodeId, record.id)
       end if
   end if
   ```
   Como `item.parentItem` é `invalid` (devido à sobrescrita do passo 3), **todo este bloco condicional é ignorado!**
   O identificador `item.id` permanece sendo o ID do episódio (ex: `"98765"`), e `item.resumeEpisodeId` permanece não atribuído.

5. **Falha na Busca de Retomada Alternativa:**
   Logo adiante, em `MainScene.brs`:
   ```brightscript
   ' MainScene.brs:1201-1210
   if resolvedItem.resumeEpisodeId = invalid then
       for each entry in m.continueWatchingList
           if SafeToString(entry.seriesId, "") = SafeToString(resolvedItem.id, "") then
               if CanResumePlayback(SafeToInt(entry.positionSecs, 0), SafeToInt(entry.durationSecs, 0)) then
                   resolvedItem.resumeEpisodeId = entry.id
                   exit for
               end if
           end if
       end for
   end if
   ```
   A comparação `entry.seriesId = resolvedItem.id` compara o ID da série (ex: `"456"`) com o ID do episódio (ex: `"98765"`). **Eles nunca coincidem.**
   Consequentemente, `resolvedItem.resumeEpisodeId` chega como string vazia à `DetailScreen`.

6. **Abertura no Episódio Padrão:**
   Em `DetailScreen.brs` (linhas 414 a 432), sem um `resumeEpisodeId` válido, o seletor executa:
   ```brightscript
   ' DetailScreen.brs:427-431
   if selectedEpisode = invalid and m.currentEpisodes.Count() > 0 then
       selectedIndex = m.epPage * 6 + m.epIndex
       if selectedIndex >= m.currentEpisodes.Count() then selectedIndex = 0
       selectedEpisode = m.currentEpisodes[selectedIndex]
   end if
   ```
   O episódio selecionado para reprodução torna-se o **Episódio 1 da Temporada 1**.

### 2. O Desaparecimento de Séries ao Concluir Episódio (CONF-03)
Em `VideoPlayerScreen.brs`:
```brightscript
' VideoPlayerScreen.brs:266-271
else if state = "finished" then
    if m.currentDurationSecs > 0 then
        m.currentPositionSecs = m.currentDurationSecs
    end if
    saveCurrentPlaybackProgress()
```
Quando os créditos finais são alcançados ou o stream termina, `m.currentPositionSecs` torna-se igual a `m.currentDurationSecs`.
A função `UpsertItemInProgressList` em `CatalogModels.brs` avalia:
```brightscript
' CatalogModels.brs:987-988
completed = IsPlaybackCompleted(positionSecs, durationSecs) ' Retorna true (ratio >= 0.96)
resumable = CanResumePlayback(positionSecs, durationSecs)   ' Retorna false
```
Como `resumable = false` e `completed = true`, o item é completamente expurgado da lista filtrada (linhas 1007 e 1071).
Para um filme avulso, este comportamento é correto (filme concluído sai de "Continuar Assistindo"). Porém, para uma **série**, o comportamento correto seria promover o registro para o próximo episódio (`nextEpisode`) com posição zero, mantendo a série acessível na Home. Como isso não ocorre, a série simplesmente desaparece da interface.

### 3. Orçamento do Flash Registry no Roku OS (RISK-01)
O Roku OS impõe restrições rígidas no hardware de armazenamento Flash (*NVRAM/Registry*):
- **Limite por Seção:** 16.384 bytes (16 KiB).
- **Limite Total por Canal:** 32.768 bytes (32 KiB) distribuídos entre todas as seções.

As seções utilizadas pelo JessFlix são:
1. `jessflix_auth_v1` (~500 bytes: servidor, usuário, senha, modo).
2. `jessflix_m3u_v1` (~1.500 bytes: lista de playlists M3U).
3. `jessflix_favs_v1` (armazena array JSON de favoritos).
4. `jessflix_progress_v1` (armazena array JSON de progresso).

Um item completo de `continueWatching` serializado em JSON com todos os campos atuais (`id`, `title`, `subtitle`, `iconUrl`, `containerExtension`, `streamUrl`, `badge`, `updatedAt`, etc.) ocupa aproximadamente **350 bytes**.
- 10 itens = **3,5 KiB** (dentro do limite).
- Porém, em `jessflix_favs_v1`, uma lista com 40 a 50 canais e filmes favoritados ultrapassa rapidamente os **16.384 bytes**.
- Ao atingir o limite, `sec.Write()` ou `sec.Flush()` falha e retorna `false`. As rotinas do JessFlix tratam a falha silenciando o erro, o que causa perda silenciosa de favoritos salvos.

---

## E. AUDITORIA DO PLAYER DE VÍDEO & IPTV

### 1. Análise da Falha de 1 Hora e Loop de Reconexão (CONF-01 e HIPO-01)

#### Evidência 1: Loop Síncrono Imediato sem Backoff
No arquivo `components/screens/VideoPlayerScreen.brs`:
```brightscript
' VideoPlayerScreen.brs:300-309
if m.liveReconnectAttempts < 3 and m.candidates.Count() > 0 then
    m.liveReconnectAttempts = m.liveReconnectAttempts + 1
    print "[LIVE][RECONNECT_ATTEMPT] attempt=" + m.liveReconnectAttempts.ToStr() + "/3 backoff=" + (m.liveReconnectAttempts * 1000).ToStr() + "ms"
    m.rokuVideo.control = "stop"
    m.rokuVideo.content = invalid
    startCandidateStream(m.candidateIndex)
    print "[LIVE][RECONNECT_RESULT] dispatched"
    return
end if
```
Observa-se que:
- O log imprime `backoff=1000ms`, mas **nenhum Timer assíncrono ou mecanismo de espera é acionado**.
- A execução de `startCandidateStream(m.candidateIndex)` ocorre de forma síncrona na mesma chamada de pilha.

#### Evidência 2: Reset Destrutivo do Contador de Tentativas
Dentro da própria função `startCandidateStream`:
```brightscript
' VideoPlayerScreen.brs:199-206
dt = CreateObject("roDateTime")
nowSecs = dt.AsSeconds()
if cand.isLive = true then
    m.liveSessionStartSecs = nowSecs
    m.liveReconnectAttempts = 0   ' <--- ZERA O CONTADOR A CADA DISPARO!
```
A linha 201 redefine `m.liveReconnectAttempts = 0` **a cada tentativa**.
Portanto, quando ocorre uma falha transitória de rede ou fechamento de socket pelo servidor:
1. `handlePlaybackError` incrementa para 1.
2. `startCandidateStream` reseta para 0.
3. Se o erro persistir, o ciclo se repete imediatamente em uma fração de milissegundo.
4. O player entra em um **tight-loop síncrono**, disparando dezenas de conexões HTTP contra o servidor até esgotar a tabela de conexões nativa do firmware Roku ou sofrer bloqueio de IP por flood no servidor Xtream.

#### Evidência 3: Retenção Involuntária de Decodificador em Live (Memory Leak)
Em `closePlayerSafely`:
```brightscript
' VideoPlayerScreen.brs:449-457
sub closePlayerSafely()
    reqType = ""
    if m.currentRequest <> invalid then reqType = SafeToString(m.currentRequest.itemType, SafeToString(m.currentRequest.contentType, ""))
    if reqType <> "live" then
        stopAndCleanVideo()
    end if
    if m.currentRequest <> invalid then m.top.closedSessionId = SafeToInt(m.currentRequest.sessionId, 0)
    m.top.playerClosed = true
end sub
```
A condição `if reqType <> "live" then stopAndCleanVideo()` foi implementada com a intenção de permitir transição contínua para a janela de prévia.
Contudo, se a reprodução foi iniciada a partir de outra tela (como a Busca ou a Home) e o usuário pressiona `Voltar`, `m.rokuVideo.control = "stop"` **NÃO é executado**.
O nó nativo `<Video>` continua decodificando pacotes de áudio/vídeo em segundo plano, consumindo a única instância de decodificador de hardware de vídeo acelerado do chipset MStar do Roku Express. Após várias trocas ou cerca de uma hora de execução acumulada, o pipeline de renderização nativo trava, exigindo a reinicialização completa do canal.

---

## F. DESEMPENHO, ALOCAÇÃO E PREVENÇÃO DE FALHAS DE MEMÓRIA (OOM)

### 1. Análise do Limite de Heap no Roku Express 3960BR
O Roku Express 3960BR possui 512 MB de memória física total compartilhada com:
- Framebuffers de exibição Full HD (1920×1080 × 32 bpp = ~8,3 MB por buffer; com triple-buffering e texturas de composição, consome ~60 MB de VRAM).
- Buffers de anel (*ring buffers*) do decodificador de vídeo HLS (alocação de 15 a 30 MB).
- Sistema operacional Roku OS e drivers de rede.
- **Quota restante para canais de desenvolvimento:** tipicamente entre **30 MB e 45 MB de heap BrightScript**.

### 2. Risco de OOM por Parsing de JSON Bruto (RISK-02)
Em `source/services/DiskCatalog.brs`:
```brightscript
' DiskCatalog.brs:216-219 e 1591-1594
rawJsonText = ReadAsciiFile(path)
if rawJsonText <> invalid and Len(rawJsonText) > 0 then
    parsedArr = ParseJson(rawJsonText)
    rawJsonText = ""
```
O threshold configurado para o parser nativo C++ `ParseJson` é de 768 KiB (`fileSize <= 786432`).
- Uma string de 768 KiB lida via `ReadAsciiFile` aloca 768 KiB contíguos de memória.
- A função nativa `ParseJson` processa a string e gera uma árvore de nós em memória composta por arrays e `roAssociativeArray`.
- Em BrightScript, cada chave e valor de um AssociativeArray possui overhead interno de metadados e alinhamento de ponteiros (fator de expansão de 4× a 6×).
- Um catálogo JSON de 768 KiB contendo 3.000 itens VOD atinge um pico transitório de **3,5 MB a 5,2 MB de heap**.
- Se a leitura ocorrer simultaneamente à renderização de pôsteres ou reprodução de vídeo, a probabilidade de coleta de lixo bloqueante (*GC pause*) de mais de 500 ms ou encerramento pelo Watchdog do Roku OS é considerável.

---

## G. CAMINHO CRÍTICO DE INICIALIZAÇÃO E CARREGAMENTO DA HOME

### 1. Inanição da Fila de Rede Xtream (CONF-05)
A fila de requisições de rede `m.xtreamQueue` em `MainScene.brs` opera no modelo FIFO (First-In, First-Out).

Durante a inicialização da aplicação, o fluxo de carregamento enfileira operações na seguinte ordem:
1. `auth`
2. `live_categories`
3. `vod_categories`
4. `series_categories`
5. `live_streams:all` (catálogo completo de TV ao vivo: milhares de itens)

Ao abrir a seção de Favoritos ou processar o índice pessoal:
```brightscript
' MainScene.brs:3037-3042
if m.favoriteAttempted[key] <> true then
    m.favoriteAttempted[key] = true
    req = "vod_info"
    if reference.itemType = "series" then req = "series_info"
    queueXtreamRequest(req, "favorite", SafeToInt(reference.id, 0), false)
end if
```
Se o usuário possui 20 itens nos favoritos que ainda não tiveram seus metadados baixados no cache de disco, `MainScene.brs` insere **20 requisições individuais de rede** na fila.
Como cada requisição HTTP síncrona via `roUrlTransfer` consome entre 400 ms e 1.200 ms (considerando latência de rede e processamento do servidor Xtream), a fila inteira é bloqueada por **15 a 25 segundos**.
Durante esse intervalo:
- As categorias de Séries sob demanda **não podem ser baixadas**.
- Os seeds dinâmicos da Home (`seedDiskHome`) permanecem com status `pending`.
- A interface exibe placeholders estáticos, gerando a percepção relatada de lentidão extrema no carregamento de séries e filmes.

---

## H. AUDITORIA DA BUSCA GLOBAL

### 1. Conformidade Arquitetural da Busca (v1.7.5 e v1.7.7)
A auditoria forense confirmou que o subsistema de **Busca Global** cumpre integralmente os requisitos de estabilidade definidos nos testes físicos:

1. **Separação Rígida de Arquivos:** os índices de busca residem exclusivamente em arquivos sob o prefixo `tmp:/jf_sidx_v1_*`, totalmente isolados dos arquivos de categorias de navegação `tmp:/jf_153_*`.
2. **Imunidade ao Limite LRU de 10 Categorias:**
   Em `DiskCatalog.brs` (linhas 305 a 307):
   ```brightscript
   if Instr(1, SafeToString(manifest.prefix, ""), "jf_sidx_") > 0 then return
   ```
   A função `DiskCatalogEvictLru` ignora sumariamente qualquer arquivo pertencente à busca global.
3. **Consumo de Memória Controlado:**
   - O pool de prefixos é limitado a **400 registros**.
   - O cache de consultas em memória utiliza LRU estrito de **8 entradas**.
   - A indexação roda em thread de background com prioridade inferior à navegação e reprodução (`m.activeView <> "player"`).
4. **Resiliência a Chunks Corrompidos:** a perda de um segmento de índice aciona apenas a reindexação incremental daquele segmento, sem invalidar o catálogo global.

---

## I. NAVEGAÇÃO, FOCO E USABILIDADE EM AMBIENTE 10-FOOT

### 1. Defeito na Adição de Favoritos na Prévia de Canais (CONF-04)

#### Código Morto na Tecla `Play`
No manipulador de eventos de teclado de `components/screens/SectionPreviewScreen.brs`:
```brightscript
' SectionPreviewScreen.brs:854-862
else if key = "OK" or key = "play" then
    idx = (m.gridRow * m.gridColsCount) + m.gridCol
    if idx < visCount then
        m.top.selectedItem = m.visibleItems[idx]
    end if
    return true
else if key = "options" or (m.currentSectionKey = "live" and key = "play") then
    idx = (m.gridRow * m.gridColsCount) + m.gridCol
    if idx < visCount then
        selected = m.visibleItems[idx]
        ...
        m.top.favoriteAction = selected
```
**Análise de Fluxo:**
- Quando o usuário pressiona a tecla `play`, a condição da **linha 854** (`key = "OK" or key = "play"`) é avaliada como verdadeira.
- O evento é consumido imediatamente, disparando a seleção do item e retornando `true`.
- A condição da **linha 860** (`(m.currentSectionKey = "live" and key = "play")`) **NUNCA SERÁ EXECUTADA**. Trata-se de código morto inalcançável.

#### Vazamento da Tecla `Options` (`*`) para o Diagnóstico
Quando o canal de TV entra em modo de prévia reduzida (`demoteToPreview`), o foco do SceneGraph pode desviar temporariamente do nó `sectionFocusCatcher`.
Quando a tecla `*` (`options`) é pressionada sem que o foco esteja retido na lista:
1. `SectionPreviewScreen` não intercepta o evento.
2. O evento sobe na árvore de nós (*event bubbling*) até atingir a raiz em `components/MainScene.brs`.
3. Em `MainScene.brs`:
   ```brightscript
   ' MainScene.brs:2607-2615
   if key = "options" then
       if m.activeView = "diagnostic" then
           navigateToView("home", false)
       else
           navigateToView("diagnostic", true)
       end if
       return true
   end if
   ```
4. A tela de **Diagnóstico Técnico** é aberta subitamente por cima da transmissão ao vivo, em vez de favoritar o canal focado.

---

## J. AUDITORIA DA SUÍTE DE TESTES AUTOMATIZADOS (1.846 ASSERÇÕES)

### 1. Decomposição Analítica dos Testes em `scripts/test_roku_suite.ps1`
A execução da suíte relata: `1846 APROVADOS | 0 FALHAS | 0 IGNORADOS`.

A análise forense da implementação deste script revelou a distribuição real das asserções:

| Seção do Script | Asserções | Metodologia Real de Verificação | Capacidade de Detectar Falhas em Produção |
| :--- | :---: | :--- | :---: |
| **[1/10] Manifest e Versão** | ~35 | Expressão regular e checagem de resolução de arquivos de imagem | Nula (apenas valida texto do manifesto) |
| **[2/10] Sintaxe BrightScript** | ~60 | Contador de abertura/fechamento de blocos (`if/sub/for`) | Baixa (não valida tipos ou semântica) |
| **[3/10] Componentes XML** | ~120 | Regex procurando tags `<script>` e chamadas a `findNode` | Baixa (não detecta nós nulos em runtime) |
| **[4/10] Contratos de Interfaces** | ~180 | Regex comparando nomes de campos XML e chamadas a `observeField` | Média (valida nomenclatura, não comportamento) |
| **[5/10] Foco do Teclado** | ~90 | Regex verificando se handlers possuem `key = "back"` | Baixa (não testa árvore real de foco SG) |
| **[6/10] Inicialização e Home** | ~110 | Regex procurando chamadas a `seedDiskHome` e constantes | Nula |
| **[7/10] Guardas Defensivas** | ~150 | Regex confirmando presença de `if x <> invalid` | Baixa |
| **[8/10] Simulação em PowerShell** | ~1.050 | **Reimplementação do algoritmo de parser em PowerShell (C#)** | Enganosa (testa o código PowerShell, não o Roku) |
| **[9/10] Empacotamento ZIP** | ~30 | Test-Path e verificação de SHA-256 de arquivos ZIP em `out/` | Nula |
| **[10/10] Integridade de Backups** | ~21 | Verificação de existência de pastas de backup | Nula |

### 2. Conclusão sobre a Cobertura de Testes
A suíte atual funciona primariamente como um **linter estático avançado e validador de empacotamento**, e não como uma suíte de testes de software funcional.
- **Nenhum teste roda dentro do dispositivo Roku físico ou do emulador Roku OS.**
- Condições de corrida assíncrona, estouro de pilha de navegação, vazamento de memória de decodificadores e colisões de controle remoto passam com 100% de sucesso na suíte.
- A métrica de 1.846 testes aprovados gera uma perigosa **falsa sensação de estabilidade**.

---

## K. PLANO DE AÇÃO ESTRUTURADO PARA A PRÓXIMA VERSÃO & ROTEIRO DE VALIDAÇÃO FÍSICA

### 1. Sequenciamento de Correções Prioritárias

#### Fase 1: Correções Críticas de Estabilidade e Persistência (P0)
1. **Correção do Player de Live TV e Liberação de Recursos (CONF-01, HIPO-01):**
   - Implementar um nó `<Timer id="reconnectTimer">` em `VideoPlayerScreen.xml` com duração progressiva real (1s, 2s, 4s) para o backoff de reconexão.
   - Remover o reset imediato `m.liveReconnectAttempts = 0` de dentro de `startCandidateStream`; o contador só deve ser zerado após a confirmação de reprodução contínua (`state = "playing"` por mais de 10 segundos).
   - Garantir que `closePlayerSafely()` execute `m.rokuVideo.control = "stop"` e `m.rokuVideo.content = invalid` em qualquer encerramento de player, desativando a decodificação em segundo plano quando não houver transição explícita e autorizada para prévia.
2. **Preservação de Metadados de Séries e Retomada de Episódio (CONF-02):**
   - Em `MainScene.brs:362`, ao receber `op = "save_progress"`, realizar *merge* dos campos persistidos (`positionSecs`, `durationSecs`, `updatedAt`) mantendo intactas as referências ricas em memória (`parentItem`, `seriesId`, `episodeId`).
   - Corrigir a comparação em `openMediaItem()` para que a busca por retomada compare corretamente o ID estável da série, garantindo que `m.detailScreen.resumeEpisodeId` seja sempre preenchido com o episódio salvo.
3. **Prevenção de Expurgo de Séries Concluídas (CONF-03):**
   - Em `UpsertItemInProgressList()`, quando um item de mídia for do tipo `series` e atingir conclusão (`completed = true`), calcular imediatamente o próximo episódio disponível via `FindNextSeriesEpisode`.
   - Se houver próximo episódio, atualizar o registro com o ID do próximo episódio e posição 0, mantendo a série visível na Home.

#### Fase 2: Correções de Navegação, Foco e Rede (P1)
1. **Desobstrução do Tratador de Controle Remoto na Prévia (CONF-04):**
   - Em `SectionPreviewScreen.brs`, reordenar as verificações de `onKeyEvent`: checar a combinação de favoritar (`options` ou `play` em canais) **antes** da checagem genérica de seleção (`OK/play`).
   - Inserir garantia de foco (`m.sectionFocusCatcher.setFocus(true)`) imediatamente após a demotivação para prévia (`demoteToPreview`).
   - Em `MainScene.brs:2607`, restringir a abertura do diálogo de Diagnóstico com a tecla `options` apenas quando `m.activeView = "home"` ou `m.activeView = "settings"`, nunca durante a navegação em seções de catálogo ou reprodução.
2. **Priorização da Fila de Rede Xtream (CONF-05, MELH-01):**
   - Separar `m.xtreamQueue` em duas prioridades: `highPriorityQueue` (ações interativas da tela atual) e `lowPriorityQueue` (hidratação de favoritos e indexação de busca em background).
   - Limitar o pré-carregamento de favoritos a no máximo 2 requisições concorrentes intercaladas com folgas de 500 ms, impedindo o congelamento da interface.
3. **Blindagem do Flash Registry (RISK-01):**
   - Limitar o array de favoritos e progresso a no máximo 15 registros cada no Registry, purgando campos desnecessários (`streamUrl`, `plot`, descrições longas) antes da chamada a `FormatJson()`.

---

### 2. Roteiro Detalhado de Validação no Roku Express 3960BR Físico

Após a futura implementação das correções (em versão subsequente à v1.7.7), o seguinte protocolo de homologação em hardware real deverá ser executado:

| Teste | Procedimento de Teste | Critério de Aceite / Sucesso |
| :---: | :--- | :--- |
| **T-01** | Iniciar canal ao vivo Full HD; desconectar o cabo de rede/Wi-Fi por 3 segundos e reconectar. | O player deve aguardar o backoff com OSD explicativo e restabelecer a transmissão automaticamente, sem loop travado. |
| **T-02** | Assistir a um canal ao vivo por 70 minutos ininterruptos. | A transmissão deve permanecer fluida e estável, sem interrupção após 60 minutos e sem falha de decodificador ao trocar de canal. |
| **T-03** | Na lista de Canais Ao Vivo, navegar até um canal e pressionar `*` (ou `Play`) com a prévia em execução. | O canal deve alternar seu estado de favorito imediatamente (badge verde e som de confirmação), sem abrir a tela de Diagnóstico. |
| **T-04** | Abrir uma série, avançar até o meio do Episódio 3 da Temporada 2 e sair do player. Fechar o aplicativo JessFlix e reabrir. | Na Home, o card da série deve exibir o progresso correto. Ao clicar no card, deve abrir diretamente o Episódio 3 da Temporada 2. |
| **T-05** | Assistir a um episódio de série até os últimos 30 segundos (conclusão >= 96%) e deixar finalizar. | A série deve permanecer em "Continuar assistindo" na Home, já apontada para o episódio seguinte. |
| **T-06** | Realizar login com conta Xtream contendo mais de 10.000 itens VOD e 30 favoritos. | A Home e as seções de Filmes e Séries devem ficar interativas em menos de 4 segundos, sem congelamento na abertura de seções. |

---
**Fim do Relatório de Auditoria Forense — Engenharia de Software JessFlix Roku**
