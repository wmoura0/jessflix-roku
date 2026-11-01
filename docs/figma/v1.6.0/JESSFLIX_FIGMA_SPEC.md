# JessFlix — Figma Handoff para Roku SceneGraph

Fonte visual oficial: Figma `JessFlix — UI Roku`
File key: `T2cE0F7TMquPKyqf5mZKPh`
Base: 1920x1080 (16:9). Roku alvo: 1280x720, escala proporcional 2/3 (0,6666667).

## Regras globais
- Figma é a fonte de verdade visual; adaptar apenas limitações reais do Roku SceneGraph, D-pad, safe area e desempenho.
- Fundo principal: #030303. Texto primário: #F7F7FA. Vermelho JessFlix: #EB040B. Texto secundário: #9E9EA8. Superfícies: #121214 / #29292E / tons vinho #1F0004, #29090E.
- Tipografia: Inter (Bold, Semi Bold, Medium, Regular). No Roku, usar equivalente disponível preservando peso/tamanho relativo.
- Sidebar global: 330x1080 no Figma => 220x720 no Roku. Logo em x40/y40 => ~27/27. Itens em y 180,252,324,396,468,540,612 => 120,168,216,264,312,360,408 no Roku. Fonte 24 => 16 px lógicos.
- Cabeçalhos padrão: título x380/y42, 46 Bold => Roku ~253/28, ~31. Subtítulo x382/y98, 21 Regular => Roku ~255/65, ~14.
- Top-right: busca, perfil, relógio/data. NÃO implementar sino/notificações.
- Conteúdo do mockup é placeholder visual. Dados de catálogo/EPG/favoritos/progresso devem ser reais.
- Não reintroduzir catálogo VOD/Séries global na RAM.

## 01 — Home — node 2:2
Frame 1920x1080. Sidebar 330x1080. Hero x330/y0/w1590/h505 => Roku x220/y0/w1060/h337.
Top-right: Search x1580/y38; Profile x1660/y38; Clock x1772/y34; Date x1760/y69.
Continuar assistindo: título x365/y525, 28 Bold. Cards: 340x160 em x365,735,1105,1475; y575. Roku: ~227x107, y383.
Novos Filmes: título x365/y755, 28 Bold. Cards: 275x150 em x365,665,965,1265,1565; y805. Roku: ~183x100, y537.
Hero typography: eyebrow 18 Semi Bold; título 56 Bold; metadata 20 Medium; sinopse 21 Regular; botões 20.
Observação funcional: Hero real/determinístico; Continuar assistindo real; Novos Filmes reais; Série em destaque conforme capacidade/scroll do layout aprovado; sem Live Highlights.

## 02 — TV ao vivo — node 2:78
Frame 1920x1080. Sidebar 330.
Título x380/y42; subtítulo x382/y98.
Categorias: x355/y155/w300/h850 => Roku ~237/103/200/567.
Canais: x675/y155/w420/h850 => Roku ~450/103/280/567.
Preview e EPG: x1120/y155/w765/h850 => Roku ~747/103/510/567.
Cabeçalhos internos 27 Bold. Categorias 18. Canal: número 17 Medium; nome 19 Semi Bold; favorito 25.
Comportamento obrigatório: D-pad muda seleção/info/EPG sem trocar vídeo; 1º OK inicia preview; mover foco não muda preview; 2º OK no mesmo canal fullscreen; Back retorna.
EPG deve ficar VISÍVEL abaixo do preview no painel direito; programa atual destacado em vermelho; sem EPG => “Programação indisponível”.

## 03 — Filmes — node 2:193
Frame 1920x1080. Sidebar 330.
Título Filmes x380/y42 46 Bold; subtítulo x382/y98 21 Regular.
Pills y150 h48; x380,545,710,875,1040,1205,1370; w145. Roku: y100 h32; w~97.
Grid: posters 210x310. Colunas x380,625,870,1115,1360,1605. Linhas y230 e y590. Roku: cards ~140x207; x~253,417,580,743,907,1070; y~153 e 393.
Card title 21 Bold; metadata 15 Medium.
Categorias/filtros devem vir do servidor quando aplicável; não inventar categorias inexistentes. Páginas sob demanda/disk-backed.

## 04 — Séries — node 2:282
Frame 1920x1080. Sidebar 330.
Título x380/y42; subtítulo x382/y98.
Pills y150 h48, w170 em x380,570,760,950,1140 => Roku w~113.
Grid idêntico a Filmes: 210x310, 6 colunas, duas linhas y230/y590.
Card title 21 Bold; metadata 15 Medium. Dados reais e on-demand.

## 05 — Minha Lista — node 2:367
Frame 1920x1080. Sidebar 330.
Título x380/y42; subtítulo x382/y98.
Pills: x380/560/740, y150, 160x48 => Roku ~107x32.
Cards: 245x325. Colunas x380,665,950,1235,1520; linhas y235/y605. Roku: ~163x217; x253,443,633,823,1013; y157/403.
Card title 21 Bold; metadata 15 Medium; coração 23 Bold.
Minha Lista = favoritos. Filtros Todos/Filmes/Séries e Canais se suportado pela implementação funcional; não virar histórico.

## 06 — Buscar — node 2:460
Frame 1920x1080. Sidebar 330.
Título x380/y42; subtítulo x382/y98.
Campo de busca: x380/y160/w1450/h70 => Roku ~253/107/967/47.
Buscas populares: x380/y270, 28 Bold. Pills y325, 170x48, x380,570,760,950,1140,1330,1520.
Sugestões: x380/y440, 28 Bold. Cards landscape 265x165 em x380,670,960,1250,1540; y495 => Roku ~177x110.
Não hardcodar “buscas populares” do mockup se não houver fonte real; usar estado/termos reais ou ocultar a seção preservando composição sem inventar dados.
Busca disk-backed/incremental; sem catálogo global VOD/Séries em RAM.

## 07 — Configurações — node 2:521
Frame 1920x1080. Sidebar 330.
Título x380/y42; subtítulo x382/y98.
Painel principal: x380/y160/w1100/h760 => Roku ~253/107/733/507.
Itens: Conta y28; Categorias ocultas y160; Reprodução y292; Aparência y424; Diagnóstico y556 (coordenadas internas do painel). Título item 24 Bold; descrição 18 Regular; chevron 34.
Botão Sair: x1510/y820/w320/h72 => Roku ~1007/547/213/48.
Preservar configurações existentes; nunca exibir senha; categorias ocultas separadas TV/Filmes/Séries.

## Node IDs oficiais
- Home: 2:2
- TV ao vivo: 2:78
- Filmes: 2:193
- Séries: 2:282
- Minha Lista: 2:367
- Buscar: 2:460
- Configurações: 2:521

## Assets
A inspeção dos sete frames não encontrou fills do tipo IMAGE nos mockups. Portanto, não existem posters/backdrops raster fixos do Figma a serem copiados como assets estáticos. As áreas visuais são placeholders de composição. Posters, backdrops, logos de canais e demais imagens devem continuar sendo carregados dinamicamente dos dados reais do aplicativo. Não hardcodar os títulos/imagens demonstrativos do Figma.

## Critério de fidelidade
Comparar tela por tela com os PNGs exportados do Figma. Preservar proporções e hierarquia. Toda divergência necessária deve ser documentada como FIGMA_DEVIATION com tela, elemento, valor no Figma, adaptação Roku e motivo técnico.
