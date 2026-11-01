# JessFlix Roku v1.7.2

## Base e evidência

Implementação sobre `main`, base obrigatória
`3e4b573199c7aa7c5fc9d858f83a9f632e3aaf83` (v1.7.1).
As correções anteriores foram preservadas. O novo pedido relata quatro fatos do
Roku Express 3960BR: categoria inicial funciona mas a troca não publica itens;
Busca mostra Live sem a série correspondente; remoção definitiva do Hero;
Minha Lista fullscreen com filtros verticais. Não há log bruto completo deste
novo teste que permita atribuir retrospectivamente cada ocorrência a um evento.

## Categorias: contrato explícito

Antes, o caminho do Root podia terminar após decidir cache/rede, enquanto a nova
página dependia de alterações de foco/renderização no componente. Agora a
confirmação de uma categoria paginada usa uma única função exportada,
`activateSectionCategory`, compartilhada por Filmes e Séries. Ela valida a
categoria e a seção, deduplica a seleção, incrementa `categoryContext`, define
categoria/nome, zera página e posição, libera os cards anteriores e apresenta
loading. `requestActiveCategoryFirstPage` emite uma única página zero.

O Root protege a ativação contra observer síncrono/assíncrono e encaminha
explicitamente essa página após remover páginas obsoletas. A chave da requisição
deduplica o observer que chegar depois. Uma Task de página antiga pode ser
interrompida; sua resposta não substitui o novo contexto. A publicação confere
requestId, contexto, seção/categoria, geração de navegação e geração de catálogo.
Loading não é limpo por resposta antiga. Live mantém seu caminho anterior.

Cache válido resolve diretamente do disco, sem rede. Cache ausente baixa somente
a categoria selecionada; o manifest retoma a página pendente correspondente.
Permanecem a recuperação limitada de descriptor órfão, contagens por bloco,
intervalos quando o provedor ignora category_id, LRU de três datasets por tipo e
orçamento compacto de 32 MiB. Não foi acrescentado retry cego ou timeout maior.
Logs técnicos adicionados: `CATEGORY_ACTIVATE`, `CATEGORY_CONTEXT_CHANGED`,
`CATEGORY_PAGE_REQUESTED`, `CATEGORY_OLD_RESPONSE_IGNORED`, `CATEGORY_CACHE_HIT`,
`CATEGORY_CACHE_MISS`, `CATEGORY_VISIBLE`.

## Busca multifonte

A janela única anterior podia ser ocupada por Live antes da varredura dos demais
tipos. `DiskResolveSearch` agora resolve Canais, Filmes e Séries separadamente:
cada fonte tem cursor, contagem, estado e janela de até seis resultados. A saída
publica grupos limitados e um máximo de dezoito itens. Fontes já concluídas não
precisam ser relidas em cada continuação; os mapas de continuação são copiados
separadamente para evitar referências compartilhadas incompatíveis com
`FormatJson`. A Task não depende de `m.store` retido entre RUNs.

Todos mostra apenas grupos não vazios, com seus títulos. D-pad vertical troca de
grupo, horizontal troca de card; avanço/retrocesso pagina apenas o grupo focado.
OK abre o item daquela fonte; Options preserva favoritos. Inserção progressiva de
um grupo preserva a identidade do card focado. Consulta/filtro novos invalidam
respostas antigas imediatamente, antes do debounce, e reiniciam as páginas por
fonte. Os filtros individuais consultam somente o tipo correspondente.

Live pode aparecer enquanto os índices/varreduras de Filmes e Séries continuam;
a interface informa “Buscando também em Filmes e Séries...”. Falhas de fonte são
expostas como falhas, sem declarar zero definitivo nem conclusão de todas as
fontes. `SEARCH_SOURCE_BEGIN`, `SEARCH_SOURCE_READY` e
`SEARCH_ALL_SOURCES_COMPLETE` não registram o texto digitado. Conclusão global só
é emitida depois que todas as fontes solicitadas terminaram com sucesso.

A indexação global autorizada somente para Busca continua usando AsyncGetToFile,
parser incremental, índices compactos separados do cache de categorias e
residentCount=0. O cursor lê no máximo dezesseis blocos por fonte/RUN, com até 64
registros por bloco. Não há ParseJson do catálogo global, Registry gigante nem
pools residentes de 50 mil filmes/21 mil séries. A varredura sequencial em disco
pode continuar demorando no Express; esta versão corrige completude e publicação
independente, sem prometer latência física ainda não medida.

## Home sem Hero

Foram removidos nós, texto, imagens, botões, indicadores, metadados, estado,
callback de artwork e funções exclusivas do Hero. Os dois PNGs de gradiente foram
excluídos. O modo Hero sem consumidores do componente compartilhado de cards,
incluindo seu label oculto, também foi removido. O atalho de autoplay exclusivo desse botão também saiu; playback e
resume manuais do detalhe continuam cobertos. Não há Hero oculto ou banner
substituto. O HeaderBar invisível da Home foi removido, evitando outro relógio
instanciado. O relógio global permanece.

A Home mantém sua sidebar e título pequeno “Início”. A primeira trilha começa em
y=90: Continuar assistindo quando houver dados, depois Novos Filmes e Séries em
Destaque. Trilhas ausentes não reservam espaço. Continuam os cards landscape com
progresso, pôsteres com título abaixo, foco vermelho, janela de imagens visíveis
e limpeza das URIs fora da janela. A navegação começa na primeira trilha ou na
sidebar; não há foco/ação invisível do Hero.

## Minha Lista

A sidebar global aparece somente na Home. Minha Lista usa a tela inteira com os
quatro filtros verticais à esquerda: Todos, Canais, Filmes e Séries. O grid fica
à direita, sem sobreposição. Cima/baixo navega pelos filtros; direita entra no
grid e esquerda retorna aos filtros. Retorno do detalhe preserva seleção/página;
Back segue a pilha de navegação e retorna à Home quando apropriado.

As páginas contêm apenas IDs favoritados e resolvem metadados existentes em
disco, Live ou snapshot pessoal. A resolução de ID ausente continua pontual,
sem pedir catálogo global. Desfavoritar atualiza imediatamente a requisição da
página pessoal e persiste a alteração. Se a remoção esvazia a última página, a
página válida anterior é solicitada uma vez. Não foi adicionado download global
para abrir ou filtrar Minha Lista.

## Preservação e limites

`ResolveLivePage` é idêntica à base v1.7.1. Preview, EPG abaixo do preview, player,
retentativas de formato, resume, séries/episódios, filtro adulto, categorias
ocultas, credenciais e parser de rede não foram redesenhados. Há um único nó
Video. Categorias/Minha Lista mantêm os pools fixos de cards; Busca tem dezoito
slots fixos para as três fontes. O desaparecimento do bitmap grande da Home
reduz uma alocação visual, mas não equivale a uma medição de heap/GPU no aparelho.

## Validação cloud

As doze suítes anteriores passaram integralmente:

| Suíte | Asserções PASS |
| --- | ---: |
| cloud_regressions | 134 |
| catalog_experience | 52 |
| v151 | 666 |
| v152 | 507 |
| v153 | 543 |
| v153_bootstrap | 122 |
| v154 | 1161 |
| v155 | 67 |
| v160 | 177 |
| v160_ui | 66 |
| v170 | 957 |
| v171 | 1538 |

Os testes históricos de Hero/abas horizontais foram atualizados para os requisitos
expressos desta versão; mantiveram-se as verificações de detalhe, resume,
liberação de imagens, favoritos e navegação. A nova `scripts/test_v172.py` cobre:

- Filme/Série: confirmação real no componente → Root → Task reiniciada → disco →
  cards; uma página zero por confirmação; cache sem download; categoria sem cache;
  trinta trocas rápidas por tipo e rejeição de respostas antigas.
- Busca: 2 mil canais coincidentes, 50 mil filmes e 21.037 séries virtuais em
  blocos; “Os Simpsons” em Todos publica as três fontes, mesmo com seis Live;
  “sim” em Séries encontra a série; consulta parcial em Todos encontra os três
  tipos. Até seis itens por fonte, dezoito no total, bloco de até 64 registros e
  pools globais vazios. Dados Simpsons existem somente no fixture de teste.
- UI da Busca: grupos, publicação progressiva, D-pad, seleção correta de Série,
  omissão de grupo vazio; Minha Lista: filtros por tipo e remoção persistida sem
  download global.
- Stress adicional: 100 ciclos Home → Filmes/cinco categorias → Home →
  Séries/cinco categorias → Busca → Minha Lista → TV → Home, com cache LRU limitado,
  páginas pequenas e sem crescimento proporcional ao catálogo. São fronteiras
  nativas simuladas; os testes anteriores cobrem a pilha/foco e o caminho Live.

Comandos: `python3 scripts/test_<suíte>.py --brs
/workspace/.tools/jessflix-tests/node_modules/.bin/brs`; a nova suíte também permite
`--case category|rapid|search|ui|mylist|stress`.

Auditorias: parser brs 0.45.0 em 37 arquivos; 22 XMLs válidos; IDs únicos por
componente, referências pkg e findNode literais resolvidas; 72 registros de
observers com callbacks existentes; observer do Keyboard removido no teardown;
nenhum timer exclusivo da Home e timers de EPG/Busca com ciclo de vida preservado;
17 PNGs decodificáveis; um Video; `git diff --check`; padrões de credenciais nas
linhas adicionadas e no novo teste, sem ler valores secretos. Os harnesses também
rejeitam vazamento dos segredos sintéticos nos logs. Nenhuma credencial real foi
adicionada.

Os testes usam interpretador BrightScript com fronteiras de rede, filesystem e
SceneGraph simuladas; não são execução do Roku OS, renderização nativa nem
medição de memória do Express. Não houve sideload ou validação física.

## Pacote

Manifest e telas de versão: 1.7.2. Pacote gerado com Python zipfile (PowerShell
indisponível neste executor), com a mesma seleção de arquivos do empacotador
oficial: somente manifest/source/components/images, paths POSIX.

`out/jessflix_roku_v1.7.2.zip`: 77 entradas, 22 XML, 17 PNG, 1.293.034 bytes.
Validador confirma CRC, membership exato, referências e bytes iguais ao checkout.
SHA-256: `cbf7ec7805bcd1d79fb4c809ce47631c2c505aaacc2460267f788476bb6d8133`.
Pacote v1.7.1 preservado, SHA-256
`890146683a76679a48c376cc1dd17759e42b979fa7dfd8c4bf69df2ef93d9470`.
O ZIP é artefato local em out/ (ignorado pelo Git).

## Validação física pendente

No Roku Express 3960BR: instalar este ZIP, testar as sequências rápidas e retorno
a cache, observar ausência de Hero/espaço vazio/foco invisível, buscar “Os
Simpsons” e “sim” com as três fontes reais concluídas, abrir todos os filtros de
Minha Lista, detalhe/Back/desfavoritar, preview/EPG/playback/resume/categorias
ocultas e repetir navegação prolongada. Confirmar arte/foco nativos, tempo até
primeiro card e comportamento de memória com logs técnicos. Esta verificação
continua sob responsabilidade do teste físico posterior.
