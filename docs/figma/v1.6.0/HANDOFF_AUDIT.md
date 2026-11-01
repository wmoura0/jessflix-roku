# Auditoria histórica do handoff textual — v1.6.0

**Atualização:** as lacunas abaixo foram resolvidas pelo `.fig` original anexado
posteriormente. Ver `FIGMA_EXTRACTED_NODES.json`, `reference/` e o relatório da v1.6.0.
Esta auditoria registra o que faltava no ZIP isolado; não é um bloqueio atual.

Fonte recebida: `JessFlix_Figma_Handoff_v1.6.0.zip`.
SHA-256: `bfa7296ab32e4e2aa737ee772709b51e2f1778daa21a9771922b97d531461ebf`.
Integridade CRC do ZIP verificada. Os três arquivos originais foram preservados
nesta pasta, sem alterações. Não foram executadas instruções do arquivo
`CODEX_CONTINUACAO.txt`: ele foi lido como referência de continuidade; autorização,
escopo e condições de entrega continuam sendo as instruções da conversa.

## O que está disponível

- Sete nomes de frames e respectivos node IDs.
- Base 1920×1080 e alvo lógico 1280×720, escala proporcional de 2/3.
- Paleta global e família Inter, com os quatro pesos indicados; substituição
  tecnicamente necessária no Roku já autorizada.
- Sidebar com largura de 330, posição do logo e coordenadas verticais dos itens.
- Posição e tipografia dos cabeçalhos padrão.
- Geometria principal de Hero, rails e cards da Home.
- Três regiões principais de TV ao vivo.
- Dimensões/posições de pills e grids de Filmes/Séries/Minha Lista.
- Campo de busca, pills e sugestões de Buscar.
- Painel, linhas e botão Sair de Configurações.
- Política explícita de imagens dinâmicas, sem conteúdo fictício hardcoded.

O JSON é um resumo de geometria. Não contém a árvore completa dos nós, paints,
strokes, effects, constraints, estilos de componentes ou bounding boxes de seus
filhos. O ZIP não contém PNG, SVG, PDF ou outra renderização dos frames.

A ausência de assets raster fixos, informada no handoff, **não é um bloqueio**:
posters/backdrops/logos de canais devem vir do catálogo real. Renderizações dos
frames são referências de composição, não assets para embutir no aplicativo.

## Informações que faltam para reproduzir e comparar sem inventar

| Tela / nó | Elementos | Referência adicional necessária |
| --- | --- | --- |
| Todas / sidebar compartilhada | Logo, ícones e itens | Tamanho do logo; x e dimensões dos ícones e labels; retângulo ativo/focado com x/y/w/h, raio, fill/stroke. Estados aprovados, se existirem. A largura da sidebar e os y dos itens já estão disponíveis. |
| Todas / componentes | Pills, botões e cards | Associação das cores da paleta a cada elemento/estado; raios; espessura de borda; padding; posição dos textos/metadados e indicadores; gradientes/stops existentes. As cores globais já estão disponíveis. |
| Home / `2:2` | Conteúdo interno do Hero | x/y/w/h do título, metadata e sinopse; botões Assistir/Mais informações e seus espaçamentos; composição/gradientes do backdrop. A caixa externa e os tamanhos tipográficos já estão disponíveis. |
| Home / `2:2` | Cards e Séries em Destaque | Posição de textos/progresso nos cards; geometria/posição da seção de Séries e comportamento do conteúdo fora do frame. O handoff diz apenas “conforme capacidade/scroll”, sem uma medida aprovada. |
| TV ao vivo / `2:78` | Painel direito | Altura/posição exata do preview dentro do painel; posições do canal/AO VIVO/programa/progresso; início, altura e linhas do EPG abaixo do preview. Só a caixa conjunta 765×850 está especificada. |
| TV ao vivo / `2:78` | Linhas de categorias e canais | Altura/padding das linhas; tamanho/posição do logo, número, nome, coração e scrollbar; estilos de linha selecionada/focada. Os limites das colunas e os tamanhos de fonte já estão disponíveis. |
| Filmes / `2:193` e Séries / `2:282` | Interior dos cards e pills | Posição do título e metadata em relação ao poster; coração/progresso; clipping/raios e estilos dos estados. Grid, poster e pills já têm as medidas principais. |
| Minha Lista / `2:367` | Cards, filtros e empty | Mesmas propriedades internas dos cards; aparência do estado vazio e dos filtros. Três posições de pills estão documentadas; o filtro Canais existente precisará de adaptação D-pad documentada, preservando a composição aprovada. |
| Buscar / `2:460` | Campo, pills e sugestões | Estilo/borda/raio/padding do campo; ícones; textos/metadata dentro dos cards e aparência dos estados. Campo e sugestões já têm suas caixas principais. Buscas populares podem ser ocultadas sem inventar dados, como autorizado. |
| Configurações / `2:521` | Linhas do painel e Sair | x e dimensões dos títulos/descrições/ícones/chevrons; altura/caixa visual das linhas; fills, raios e estados; estilo do botão Sair. Limites do painel, y das linhas e caixa do botão já estão disponíveis. |

## Como completar a referência

Preferencialmente, fornecer PNGs completos dos sete frames em 1920×1080 e
renderizações dos componentes/estados aprovados quando existirem. Isso permite
inspecionar a composição e fazer a comparação tela a tela exigida no pedido.

Alternativa: exportação completa dos nós com bounding boxes dos filhos, propriedades
de paint/stroke/corner radius/text style e estados de componente que cubram as
lacunas da tabela. Para a decisão posterior do EPG, incluir a composição aprovada
atualizada do painel direito ou suas medidas internas.

Não é necessário reenviar credenciais, conteúdo real do catálogo ou posters do
mockup. Não é necessário fornecer a fonte Inter para obrigar seu uso exato: a
substituição de fonte por limitação real do Roku já está permitida.

## Estado do trabalho

A Fase A permanece integralmente preservada e validada no mesmo workspace.
Nenhum componente visual foi alterado com base em propriedades ausentes.
O handoff agora substitui a falta anterior de acesso ao Figma como fonte oficial,
mas ainda não permite concluir as sete telas com a fidelidade e a comparação
visual exigidas. Sem release, commit ou push v1.6.0 nesta etapa.
