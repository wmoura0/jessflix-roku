' =============================================================================
' DemoCatalogService.brs — Provedor isolado de dados de teste/demonstração
' IMPORTANTE: Este módulo NUNCA deve ser usado como fallback automático de listas
' reais vazias ou com erro. Só é utilizado quando o usuário ativa explicitamente
' o Modo de Teste na tela de conexão, com todos os itens marcados com isDemo=true.
' =============================================================================
function GetDemoHomeSections() as object
    return {
        continueWatching: [
            {
                id: "cw_101",
                isDemo: true,
                itemType: "movie",
                contentType: "movie",
                title: "[TESTE] Horizonte de Eventos",
                subtitle: "Modo de Teste • Restam 38 min (01:12:40)",
                badge: "DEMO",
                progressRatio: 0.68,
                positionSecs: 4360,
                durationSecs: 6400
            },
            {
                id: "cw_102",
                isDemo: true,
                itemType: "series",
                contentType: "series",
                title: "[TESTE] Crônicas de Titã",
                subtitle: "Modo de Teste • T1:E4",
                badge: "DEMO",
                progressRatio: 0.45,
                positionSecs: 1242,
                durationSecs: 2760
            },
            {
                id: "cw_103",
                isDemo: true,
                itemType: "movie",
                contentType: "movie",
                title: "[TESTE] Código Submerso",
                subtitle: "Modo de Teste • Restam 54 min (00:34:15)",
                badge: "DEMO",
                progressRatio: 0.32,
                positionSecs: 2055,
                durationSecs: 5300
            }
        ],
        recentMovies: [
            { id: "vod_201", isDemo: true, itemType: "movie", contentType: "movie", title: "[TESTE] Nebulosa Azul", rating: "8.9", year: "2026", genre: "Ficção Científica", meta: "Conteúdo de Teste • Sci-Fi", badge: "DEMO" },
            { id: "vod_202", isDemo: true, itemType: "movie", contentType: "movie", title: "[TESTE] Operação Ártico", rating: "8.4", year: "2026", genre: "Ação / Suspense", meta: "Conteúdo de Teste • Ação", badge: "DEMO" },
            { id: "vod_203", isDemo: true, itemType: "movie", contentType: "movie", title: "[TESTE] O Último Maestro", rating: "9.1", year: "2025", genre: "Drama", meta: "Conteúdo de Teste • Drama", badge: "DEMO" }
        ],
        recentSeries: [
            { id: "ser_301", isDemo: true, itemType: "series", contentType: "series", title: "[TESTE] Protocolo Zero", rating: "9.3", seasons: "2 Temporadas", genre: "Suspense", meta: "Conteúdo de Teste • Série", badge: "DEMO" },
            { id: "ser_302", isDemo: true, itemType: "series", contentType: "series", title: "[TESTE] Império das Estrelas", rating: "8.8", seasons: "2 Temporadas", genre: "Sci-Fi", meta: "Conteúdo de Teste • Série", badge: "DEMO" }
        ]
    }
end function

function GetContinueWatchingDemo() as object
    sections = GetDemoHomeSections()
    return sections.continueWatching
end function

function GetRecentMediaDemo() as object
    sections = GetDemoHomeSections()
    return [
        sections.recentMovies[0],
        sections.recentSeries[0],
        sections.recentMovies[1],
        sections.recentSeries[1],
        sections.recentMovies[2]
    ]
end function

function GetDemoCatalogBySection(sectionKey as string) as object
    if sectionKey = "live" then
        return {
            title: "TV ao Vivo (Modo de Teste)",
            subtitle: "Conteúdo demonstrativo isolado para validação de navegação e player",
            categories: ["Todos os Canais", "Favoritos", "Notícias", "Esportes"],
            items: [
                { id: "live_1", isDemo: true, itemType: "live", contentType: "live", categoryId: "Notícias", title: "[TESTE] JessFlix Stream HLS 1", subtitle: "Stream de teste público Apple HLS", badge: "DEMO", meta: "HLS Teste" },
                { id: "live_2", isDemo: true, itemType: "live", contentType: "live", categoryId: "Esportes", title: "[TESTE] JessFlix Stream HLS 2", subtitle: "Stream de teste público Apple HLS", badge: "DEMO", meta: "HLS Teste" }
            ]
        }
    else if sectionKey = "movies" then
        return {
            title: "Filmes VOD (Modo de Teste)",
            subtitle: "Conteúdo demonstrativo isolado — não substitui sua lista M3U real",
            categories: ["Todos", "Favoritos", "Ficção Científica", "Ação"],
            items: [
                { id: "vod_201", isDemo: true, itemType: "movie", contentType: "movie", categoryId: "Ficção Científica", rating: "8.9", title: "[TESTE] Nebulosa Azul", subtitle: "Stream de teste HLS • Retomada ativa", badge: "DEMO", meta: "HLS Teste" },
                { id: "vod_202", isDemo: true, itemType: "movie", contentType: "movie", categoryId: "Ação", rating: "8.4", title: "[TESTE] Operação Ártico", subtitle: "Stream de teste HLS • Retomada ativa", badge: "DEMO", meta: "HLS Teste" }
            ]
        }
    else if sectionKey = "series" then
        return {
            title: "Séries (Modo de Teste)",
            subtitle: "Conteúdo demonstrativo isolado — não substitui sua lista M3U real",
            categories: ["Todas", "Favoritos", "Suspense"],
            items: [
                { id: "ser_301", isDemo: true, itemType: "series", contentType: "series", categoryId: "Suspense", rating: "9.3", title: "[TESTE] Protocolo Zero", subtitle: "2 Temporadas Demonstrativas", badge: "DEMO", meta: "Série Teste" }
            ]
        }
    else if sectionKey = "favorites" then
        return {
            title: "Meus Favoritos (Modo de Teste)",
            subtitle: "Favoritos salvos no escopo isolado de demonstração",
            categories: ["Todos", "Canais", "Filmes", "Séries"],
            items: []
        }
    else
        return {
            title: "Gerenciador de Listas M3U",
            subtitle: "Adicione sua lista M3U/M3U8 real para substituir o modo de teste",
            categories: ["Ações"],
            items: [
                { id: "m3u_add", itemType: "action_add_m3u", contentType: "action_add_m3u", categoryId: "Ações", title: "+ Configurar Lista M3U Real por URL", subtitle: "Pressione OK para abrir a tela de configuração de URL M3U", badge: "CONFIGURAR", meta: "Lista Real" }
            ]
        }
    end if
end function
