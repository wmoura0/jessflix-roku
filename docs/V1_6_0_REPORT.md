# JessFlix Roku v1.6.0 — Fases A e B integradas

Base obrigatória conferida: `main`,
`3791c066e9545c4d6bae92e9c989fcc12a11bb20` (v1.5.5).

Implementação integrada das Fases A e B, com versão `1.6.0`. A Fase A foi preservada;
a interface foi implementada após decodificar e inspecionar os sete frames do `.fig`
original. A validação física no Roku Express permanece pendente.

## Fase A — Correção VOD/Séries

### Evidência e causa

O log físico fornecido mostra download, compactação e `CATEGORY_DISK_READY` para
25 filmes da categoria 228. Depois há BUILD/PAGE/STALE sem `CATEGORY_PAGE_READ`.
A auditoria da base confirma que a página dependia de `m.store`, criado em outro
RUN do CatalogIndexTask. Antes da leitura, o worker rejeitava store inexistente,
scope incompatível ou revisão incompatível. O retry reconstruía o índice e voltava
a depender dessa mesma persistência entre RUNs.

A regressão nova executa o worker da base v1.5.5, faz BUILD na revisão 17, descarta
o store antes do RUN PAGE e reproduz exatamente uma resposta stale sem leitura.
O mesmo cenário, com a nova implementação, publica os posters de `movies/228`
a partir do disco, sem store, novo download ou aumento do retry budget.

**Limite da conclusão:** o log físico apresentado não contém request/store scope,
revisão do store ou motivo do stale. Ele não permite provar retrospectivamente se
cada ocorrência foi `store_invalid`, `scope_mismatch` ou `revision_mismatch`, nem
confirmar em hardware a hipótese de descarte do store entre RUNs. A dependência
estrutural foi confirmada no código e a falha foi reproduzida no modelo de lifecycle
sem persistência. A confirmação do motivo físico exige os novos diagnósticos no
Roku. Não é apresentado como fato que o Roku sempre descarte esse estado.

`CATALOG_STORE_STALE` agora informa motivo, revisão solicitada/do store, mode,
kind, categoria, requestId e fingerprints dos scopes. Scope Xtream pode conter um
username normalizado; por isso o valor original nunca é logado. O teste injeta
marcadores sintéticos e verifica que eles não aparecem na saída.

### Solução

1. PAGE Xtream de Filmes/Séries recebe contexto autossuficiente: manifests do tipo
   solicitado, categorias/política adulta, hidden, IDs dos favoritos desse tipo,
   página/tamanho, scope, gerações e revisão. Não recebe arrays globais de mídia.
2. `diskDirect` é resolvido antes de qualquer validação de `m.store` no worker.
   `DiskResolvePage` cria apenas mapas compactos e usa `DiskNavigationPage` /
   `DiskQuery`. Live continua usando `ResolveLivePage`, que não foi alterado.
3. PAGE de disco ultrapassa dirty BUILD. Um writer de disco já iniciado ainda pode
   concluir; a exclusão existente entre writer/eviction e reader continua valendo.
4. A revisão de dispatch pertence ao contexto atual. Atualização de outra categoria
   não invalida uma página coerente. Scope, geração, navegação e identidade da
   seleção ainda impedem publicação de resposta obsoleta.
5. Cache válido não chama forceRefresh por causa de índice volátil. CacheMiss real
   continua usando a recuperação controlada da v1.5.5. Os três motivos de stale do
   índice são separados de `CACHE_INVALID` e da ausência real de arquivo.
6. O primeiro scan gera **somente contagens numéricas por bloco**. A Scene conserva
   esses pequenos metadados por prefixo de manifest e política/categoria, e os envia
   em cada RUN seguinte. Assim, a paginação repetida usa o fast path existente e
   não precisa reler toda uma categoria de 21 mil itens a cada navegação.
7. Contagens são invalidadas por novo manifest e mudança de categoria/política.
   Prefixos de datasets evictados são retirados na atualização do cache; não se cria
   um cache ilimitado de categorias. Não há índice global de títulos ou objetos.
8. O último número de página é ajustado à contagem real. Resultado vazio confirmado,
   loading e erro de arquivo permanecem distintos.

Logs do caminho novo:

`DISK_PAGE_RESOLVE_START` → `DISK_PAGE_CONTEXT_READY` → `CATEGORY_PAGE_READ` /
`DISK_PAGE_READ` → `DISK_PAGE_READY` → `CATEGORY_PAGE_READY` →
`CATEGORY_PAGE_PUBLISHED`.

### Diferença dos testes Cloud anteriores

As suítes anteriores mantinham `m.store` no mesmo contexto BrightScript entre
execuções simuladas do Task. A nova suíte o descarta em cada RUN, inclusive entre
BUILD/DONE/PAGE. O cache escalar é conservado na Scene e transmitido explicitamente
no request, como em produção; nenhum sucesso depende de estado oculto no worker.

Os testes históricos de v1.5.5 foram ajustados à garantia mais forte: página de disco
completa antes de manutenção e não precisa de retry por store inválido. O teste do
orçamento de retries continua cobrindo o caminho legado de índice em memória/M3U,
com as mesmas duas tentativas. Os asserts de cache, anti-OOM e publicação permanecem.

## Fase B — Implementação Figma

### Arquivo e inspeção efetiva

Fonte principal: `JessFlix — UI Roku.fig`, fornecido pelo usuário, file key
`T2cE0F7TMquPKyqf5mZKPh`. Complemento: os três arquivos do handoff oficial em
`docs/figma/v1.6.0/`.

O original é um contêiner ZIP válido com `canvas.fig`, `thumbnail.png` e `meta.json`.
O canvas Kiwi versão 106 tem schema Deflate e mensagem Zstandard. Foi decodificado
com `kiwi-schema@0.5.0`: **571 nós originais**, dos quais **568 nós de design** foram
normalizados sem metadados pessoais de edição em
[FIGMA_EXTRACTED_NODES.json](figma/v1.6.0/FIGMA_EXTRACTED_NODES.json).

Além da geometria, foram inspecionados fills, corner radii, tipografia, posições dos
filhos e glyph outlines. Os [sete PNGs/SVGs de referência](figma/v1.6.0/reference)
foram renderizados diretamente dos caminhos vetoriais e contornos de letras do
arquivo, sem substituir a fonte por uma aproximação no render de referência.
Eles são documentação; seus títulos ilustrativos não são dados ou assets do app.
`scripts/extract_figma.py` e `scripts/render_figma_reference.py` permitem repetir a
extração e a renderização a partir do original.

O bloqueio anterior de referência foi resolvido pelo arquivo anexado. A auditoria
anterior do ZIP em `HANDOFF_AUDIT.md` é histórica: as lacunas foram preenchidas pela
inspeção do `.fig`, não por uma interpretação livre do texto.

### Escala, componentes e composição

O aplicativo já trabalha em **1920×1080 lógico FHD** (`ui_resolutions=fhd`). Foram
preservadas essas coordenadas para evitar escalas diferentes entre UI, foco, detalhes
e Video. Em uma apresentação HD, o Roku reduz proporcionalmente para 1280×720,
fator 2/3, preservando o 16:9. Não foram copiados valores FHD para uma Scene HD sem
conversão. A coerência desse desenho com o viewport físico precisa ser confirmada
no Express.

- `Sidebar`: componente único na Scene, compartilhado pelas sete telas, com largura
  330, logo nas posições originais, itens em y180..612, foco ativo 282×62/r12,
  ícones e decoração inferior. D-pad vertical, OK navega e Right/Back restaura o foco
  da tela. O foco visual da área de conteúdo é suprimido enquanto a sidebar o detém.
- `HeaderBar`: busca/perfil e relógio/data reais. Sem sino ou sistema de notificações.
  O timer do relógio para com a barra oculta.
- `RoundedPanel`: retângulos e quatro máscaras de canto compartilhadas de 12×12;
  preserva raios sem carregar grandes bitmaps de painel nem shaders de blur.
- `FocusableCard` / `PosterItemCard`: reaproveitados, com estilos de pill, categoria,
  canal, landscape, poster, busca, botão e configuração derivados dos nós originais.
- `FigmaUI.brs`: geometria/estados compartilhados, sem IO de catálogo ou acesso a
  Registry na Render Thread. Medidas e fontes dos elementos vêm do original.

Home usa Hero `[330,0,1590,505]`, conteúdo em x54/y60..392 dentro do Hero, Continue
Watching em y525/cards y575 e Novos Filmes em y755/cards y805. O Hero conserva o
mesmo item durante a sessão; a troca de scope o libera. Assistir usa o caminho
existente de detalhes/reprodução e retoma a posição salva; quando falta contêiner,
aguarda metadados reais. Mais informações abre os detalhes. Séries mantêm seleção
de temporadas/episódios. Os trilhos usam somente projeções pequenas e progresso real.

TV mantém categorias `[355,155,300,850]`, canais `[675,155,420,850]` e painel direito
`[1120,155,765,850]`. O único Video é redimensionado para `[1120,155,765,420]` em
preview. Programa, horário, progresso e EPG ficam abaixo, na composição original
com EPG em y585 relativo ao painel. A lista exibe até cinco entradas reais, destaca
a atual e mantém estado “Programação indisponível” quando necessário. D-pad não
inicia nem troca o stream; primeiro OK inicia preview, segundo OK no mesmo canal
promove o mesmo Video a fullscreen. Right alcança o EPG e Left retorna aos canais.

Filmes/Séries mantêm o grid de seis colunas, poster 210×310, x380..1605 e linhas
base y230/y590. Minha Lista usa cinco colunas e cards 245×325 em y235/y605. A janela
ativa preserva oito objetos de mídia, sem truncar o catálogo. As pills recebem
categorias/filtros reais e percorrem todos os IDs por D-pad.

Buscar mantém campo `[380,160,1450,70]`, pills em y325 e sugestões landscape
265×165 em y495. A busca continua incremental/disk-backed. Não se fabricam buscas
populares: a área é usada para filtros reais de tipo. O sexto resultado de um batch
limitado desliza para o trilho de cinco posições, mantendo os seis resultados
acessíveis e sem alocar um catálogo visual global.

Configurações mantém painel `[380,160,1100,760]`, as cinco linhas e botão Sair em
`[1510,820,320,72]`. Conta e Diagnóstico dão acesso em subpainel aos comandos
existentes: conexão, LAN, sync, cache e desconexão confirmada. Categorias abre o
manager existente por tipo; Reprodução/Aparência explicam as capacidades reais,
sem inventar preferências que o aplicativo não implementa. Registry não é apagado
por uma atualização normal.

### Comparação tela a tela

Comparação feita entre os nós/contornos originais, os PNGs gerados e as coordenadas,
cores e estados dos componentes SceneGraph. O teste de UI confere os bindings com
os node IDs originais e executa os controladores no modo Figma ativado. Não houve
captura da renderização nativa de um Roku nem comparação pixel a pixel em hardware.

| Tela | Frame consultado | Fidelidade de estrutura auditada | Adaptações Roku | Pendências físicas |
| --- | --- | --- | --- | --- |
| Home | `2:2`, `reference/home.png` | Sidebar, Hero, tipografia/tamanhos, botões, quatro cards CW e cinco de Filmes mapeados | Fontes nativas; terceiro trilho por scroll; conteúdo real | Font metrics, imagens, safe area e foco à distância |
| TV ao vivo | `2:78`, `reference/live.png` | Três colunas, linhas, preview, programa/progresso e EPG abaixo | Oito canais residentes por janela; um Video nativo | Composição do plano de vídeo, EPG real e preview/fullscreen |
| Filmes | `2:193`, `reference/movies.png` | Pills, seis colunas, origens y230/y590 e cards 210×310 | Janela de oito, paginação integral; metadados reais | Latência de imagem e legibilidade |
| Séries | `2:282`, `reference/series.png` | Grid e pills nas medidas originais | Mesma janela limitada e episódios sob demanda | Temporadas/episódios e Back |
| Minha Lista | `2:367`, `reference/favorites.png` | Cinco colunas, cards 245×325, favoritos e estados | Oito por janela; filtro Canais preservado | Progresso/favoritos mistos e empty |
| Buscar | `2:460`, `reference/search.png` | Campo, pills e rail nas caixas originais | Filtros reais substituem termos fictícios; rail virtual | Teclado nativo e busca remota |
| Configurações | `2:521`, `reference/settings.png` | Painel, cinco grupos, separadores, chevrons e Sair | Comandos antigos em drilldown; foco D-pad adicional | Confirmação, LAN, logout e retorno |

### Diferenças tecnicamente necessárias — FIGMA_DEVIATION

1. **Tela:** todas. **Elemento:** fontes. **Figma:** Inter Regular/Medium/Semi Bold/Bold.
   **Roku:** fontes de sistema regular/bold nos tamanhos declarados. **Motivo:** o
   original não contém arquivos TTF; preserva disponibilidade e leitura nativa sem
   presumir suporte a uma fonte externa. Larguras e baselines exigem validação física.
2. **Tela:** TV/Filmes/Séries/Minha Lista. **Elemento:** ocupação da janela de mídia.
   **Figma:** 10 canais, 12 posters ou 10 favoritos. **Roku:** até oito itens por
   resposta/janela, nas posições canônicas; slots restantes não são preenchidos com
   conteúdo fictício. **Motivo:** preservar o limite explícito anti-OOM e a Fase A.
   Não é limite de catálogo: toda a contagem continua acessível por paginação.
3. **Tela:** Home. **Elemento:** Séries em Destaque. **Figma original:** não há o
   terceiro trilho no frame exportado. **Roku:** trilho abaixo do viewport em y985,
   com o mesmo ritmo e cards do trilho de Filmes. **Motivo:** requisito funcional e
   autorização de scroll no handoff complementar; mantém o frame inicial e dados reais.
4. **Tela:** Minha Lista. **Elemento:** filtro Canais. **Figma:** três pills.
   **Roku:** quarta pill no mesmo espaçamento. **Motivo:** preservar favoritos Live
   existentes, sem transformar Minha Lista em histórico.
5. **Tela:** Buscar. **Elemento:** Buscas populares. **Figma:** termos ilustrativos.
   **Roku:** filtros reais Todos/Canais/Filmes/Séries na mesma área. **Motivo:** não
   existe fonte de popularidade; não hardcodar nomes do mockup nem inventar telemetria.
6. **Tela:** Configurações. **Elemento:** ações existentes fora do frame. **Figma:**
   cinco grupos. **Roku:** mantém o principal e abre drilldowns para conta/diagnóstico.
   **Motivo:** preservar LAN, sync, cache e desconexão confirmada sem sobrecarregar
   o frame com opções sem correspondência visual.
7. **Tela:** cards/preview. **Elemento:** imagens reais e foco. **Figma:** placeholders
   sólidos; não há fills IMAGE nem estados D-pad completos. **Roku:** imagens reais,
   borda de foco de 3px e contorno branco em botão vermelho; posters nativos podem ter
   cantos retos dentro da superfície arredondada. **Motivo:** decoder nativo, contraste
   no controle remoto e ausência de shader/máscara grande. Sem blur ou animação pesada.


## Anti-OOM

- Live: coleção residente permitida, resolver da v1.5.5 preservado.
- VOD global residente: zero nos cenários Xtream.
- Séries global residente: zero nos cenários Xtream.
- Leitura compacta: um bloco de até 64 linhas por vez; parsing incremental original
  preservado. Não há ParseJSON de uma lista global.
- Objetos hidratados: limite de oito por página, preservado também nos grids novos.
  A geometria de seis/cinco colunas é virtualizada sem adicionar arrays globais.
- Categorias: onze labels reutilizáveis em Live, conforme o frame; não são objetos
  de mídia hidratados. Categorias reais adicionais continuam acessíveis por scroll.
- Contagens: números por bloco, associados apenas aos manifests do cache limitado;
  não são objetos de mídia ou um índice global.
- Favoritos enviados ao resolver: IDs e booleanos do tipo solicitado.
- ContentNodes: pools estáticos de controles reutilizados; nenhum ContentNode de
  catálogo é criado continuamente durante foco/navegação.
- Posters/bitmaps: decode sizes próximos à área renderizada; bindings liberados em
  telas ocultas. Painéis usam quatro cantos de 12px compartilhados, não texturas grandes.
- Video: continua um único nó, compartilhado entre preview e fullscreen.
- Caches: budgets e eviction da v1.5.3/v1.5.4/v1.5.5 preservados.

## Testes

Nova suíte `scripts/test_v160.py`:

- reprodução negativa com o worker original do commit base e store perdido;
- 50.000 filmes conceituais, `movies/228` com 25 no disco, BUILD/DONE/PAGE e
  publicação real nos campos dos poster slots;
- ausência de redownload com cache válido;
- 21.037 séries paginadas sem store persistente;
- leitura repetida limitada a um bloco por página com contagens escalares;
- Live com 2.177 recebidos e 1.952 permitidos, categoria 20, READY/PUBLISHED;
- 20 ciclos Filmes/Séries com Back/Home/retorno e Task reiniciado;
- seleção rápida e resposta tardia;
- cache ausente, forceRefresh controlado e recuperação;
- eviction limitada a três categorias por tipo;
- hidden/adult e favoritos do tipo correto;
- diagnóstico independente de store_invalid, scope_mismatch e revision_mismatch;
- pools globais de VOD/Séries vazios e blocos de no máximo 64 linhas.

A nova suíte passou nos sete cenários, incluindo a reprodução negativa da base.
O caso de política também foi reexecutado após reforçar a verificação de invalidação
com cache previamente aquecido, e passou.

| Suíte | Resultado |
| --- | --- |
| `test_cloud_regressions.py` | PASS, sem `--quick` |
| `test_catalog_experience.py` | PASS, sem `--quick` |
| `test_v151.py` | PASS, sem `--quick` |
| `test_v152.py` | PASS, sem `--quick` |
| `test_v153.py` | PASS, sem `--quick` |
| `test_v153_bootstrap.py` | PASS, sem `--quick` |
| `test_v154.py` | PASS, sem `--quick` |
| `test_v155.py` | PASS, sem `--quick` |
| `test_v160.py` | PASS, sete cenários; política reforçada também passou |
| `test_v160_ui.py` | PASS, nove cenários com modo Figma ativado |

A validação da Fase A passou antes das alterações visuais. Os números de arquivos e
os resultados integrados atualizados estão registrados abaixo.

A suíte adicional `test_v160_ui.py` executa o modo Figma verdadeiro: grids, limite de
oito, troca Movies/Series/Favorites/Live, pills, EPG, Hero, sidebar, busca horizontal,
Configurações e autoplay com espera de metadados/retomada. Ela também verifica todas
as referências literais findNode dos controladores contra os XML reais, evitando
que mocks de nodes ocultem IDs ausentes. As suítes anteriores continuam cobrindo os
protocolos legados e as mesmas funcionalidades de dados; somente as expectativas
antigas de largura do preview foram atualizadas de 720 para 765, conforme o Figma.

O parse dos 37 BrightScript e o pacote local passaram: 77 entradas, 22 XML e 17 PNG,
com fontes byte a byte, referências pkg, CRC e chunks das imagens. O ZIP fica em
`out/`, ignorado pelo Git; nenhuma credencial ou URL com userinfo é adicionada.

As dez suítes integradas passaram sem `--quick`: as oito históricas, `test_v160.py`
e `test_v160_ui.py`. O modo Figma foi reexecutado após os ajustes finais de baseline,
foco, Hero e decode sizes. Nenhum teste anterior foi removido ou desabilitado.
`git diff --check` e a validação byte a byte do pacote também passaram.
Testes Cloud não executam o decoder/compositor nativo do Roku.

## Validação física

No Roku Express 3960BR, após disponibilizar uma versão para teste:

1. Entrar em Filmes, categoria 228, e verificar a cadeia DISK_PAGE_* até PUBLISHED.
2. Reabrir a mesma categoria: deve usar cache, sem CATEGORY_REQUEST_START adicional.
3. Abrir categoria grande de Séries e paginar; confirmar ausência de arrays globais,
   de loops BUILD/PAGE/STALE e de downloads repetidos.
4. Trocar rapidamente Filmes/Séries, voltar à Home e retornar; resposta anterior não
   pode substituir seleção atual.
5. Exercitar hidden, favoritos, empty, cache miss e eviction.
6. Confirmar Live com filtros e seleção; D-pad só muda foco/EPG, primeiro OK preview,
   segundo OK no mesmo canal fullscreen, Back retorna à TV.
7. Observar novos CATALOG_STORE_STALE nos caminhos de índice legados e registrar o
   motivo exato, sem valores de credenciais ou scopes originais.
8. Validar memória, responsividade e bitmaps no hardware. Cloud não prova ausência
   de OOM no dispositivo nem sucesso físico da correção.

Após os testes integrados, commit/push para main e SHA são informados na entrega.
As referências Figma são documentação e não entram no pacote Roku. O histórico de
v1.5.5 é preservado e seu ZIP está protegido contra sobrescrita pelo empacotador.

“v1.6.0 integra a correção estrutural de publicação VOD/Séries com a reprodução fiel do design aprovado no Figma para Home, TV ao vivo, Filmes, Séries, Minha Lista, Buscar e Configurações, adaptando somente o necessário ao Roku SceneGraph e preservando catálogo VOD/Séries sob demanda e arquitetura anti-OOM; validação física no Roku ainda necessária.”
