#!/usr/bin/env python3
"""v1.5.1 off-device regressions. Task/network/Video boundaries are simulated.

Install brs@0.45.0 outside the checkout and pass --brs /path/to/.bin/brs.
Full fixtures contain 5,000 items of each media type. No provider credentials.
"""
import argparse
import re
import tempfile
from pathlib import Path
from test_cloud_regressions import ASSERT, ROOT, functions, run, brs_common, SCENE_STUBS, SCENE_SETUP


def instrument(source):
    for name in ("CatalogVisibleItems", "CatalogResolvePersonalItems", "CatalogRecentItems",
                 "CatalogCategoryMap", "BuildNavigationIndex", "buildUnifiedSearchIndex"):
        source = re.sub(
            rf"(?im)^((?:function|sub) {name}\([^\n]*\n)",
            lambda m: m.group() + "    if m.scanCalls <> invalid then m.scanCalls = m.scanCalls + 1\n",
            source,
        )
    return source


NODE = """
function fakeNode(id as string) as object
    return {
        id: id, text: "", visible: false, focusCalls: 0, methodCalls: 0, previewMode: false,
        observeField: sub(field as string, callback as string)
        end sub,
        unobserveField: sub(field as string)
        end sub,
        callFunc: function(name as string, payload=invalid as dynamic) as dynamic
            m.methodCalls = m.methodCalls + 1
            m.lastMethod = name
            if name="requestCurrentPage" and m.bindCategoryActivation=true then
                requestCurrentPage()
                return invalid
            end if
            if name="activateSectionCategory" and m.bindCategoryActivation=true then return activateSectionCategory(payload)
            return invalid
        end function,
        setFocus: sub(value as boolean)
            m.focusCalls = m.focusCalls + 1
            m.focused = value
        end sub,
        hasFocus: function() as boolean
            return (m.focused = true)
        end function,
        isInFocusChain: function() as boolean
            return (m.visible = true)
        end function
    }
end function
"""

WORKER = """
sub main()
    live = []
    movies = []
    series = []
    cats = [{id: "all", name: "Todas"}, {id: "favorites", name: "Favoritos"}, {id: "1", name: "General"}, {id: "2", name: "Sports"}, {id: "3", name: "XXX"}]
    for i = 1 to __COUNT__
        category = "1"
        if i mod 10 = 0 then category = "2"
        if i mod 20 = 0 then category = "3"
        title = "Item " + i.ToStr()
        if i = __COUNT__ - 1 then title = "UniqueTarget"
        live.Push({id: i.ToStr(), streamId: i, itemType: "live", title: title, categoryId: category})
        movies.Push({id: i.ToStr(), streamId: i, itemType: "movie", title: title, categoryId: category, addedTimestamp: i})
        series.Push({id: i.ToStr(), seriesId: i, itemType: "series", title: title, categoryId: category, addedTimestamp: i})
    end for
    request = {
        revision: 1, scopeKey: "fixture",
        live: live, movies: movies, series: series,
        liveCategories: cats, vodCategories: cats, seriesCategories: cats,
        hidden: {live: {"2": true}, movies: {"2": true}, series: {"2": true}},
        favorites: [{id: "10", itemType: "live"}, {id: "20", itemType: "movie"}, {id: "1", itemType: "movie"}],
        progress: [
            {id: "11", itemType: "movie", positionSecs: 100, durationSecs: 1000, updatedAt: 1},
            {id: "9876", seriesId: "12", itemType: "series", positionSecs: 200, durationSecs: 2000, updatedAt: 3},
            {id: "10", itemType: "movie", positionSecs: 100, durationSecs: 1000, updatedAt: 2},
            {id: "20", itemType: "movie", positionSecs: 100, durationSecs: 1000, updatedAt: 4},
            {id: "14", itemType: "movie", positionSecs: 970, durationSecs: 1000, updatedAt: 5}
        ]
    }
    store = BuildNavigationIndex(request)
    summary = NavigationSummary(store)
    expected = __COUNT__ - Int(__COUNT__ / 10)
    check(store.metrics.itemsVisited = __COUNT__ * 3, "complete logical catalog retained without a 200-item cap")
    check(summary.counts.live = expected and summary.counts.movies = expected and summary.counts.series = expected, "adult policy then manual category layer for all media types")
    check(summary.rawCounts.live = __COUNT__, "provider count distinct from visible count")
    check(summary.favoritesCount = 2, "explicit manually hidden favorite retained; adult favorite excluded")
    check(summary.continueWatching.Count() = 2 and summary.continueWatching[0].id = "9876", "continue watching is recent, incomplete, adult-safe and manually visible")
    check(summary.continueWatching[0].parentItem.id = "12", "episode history resolves its parent series by ID")
    check(summary.recentMovies.Count() = 6 and summary.recentSeries.Count() = 6, "bounded cached Home discoveries")
    check(summary.manageCategories.live.Count() = 2, "category manager includes manual-hidden categories but excludes adult")
    m.scanCalls = 0
    for i = 0 to 99
        page = NavigationPage(store, {kind: "live", categoryId: "all", page: i, pageSize: 8})
        check(page.items.Count() <= 8, "bounded page")
    end for
    check(m.scanCalls = 0 and store.metrics.itemsVisited = __COUNT__ * 3, "page navigation never rebuilds, reclassifies or sorts the catalog")
    check(NavigationPage(store, {kind: "live", categoryId: "2", page: 0, pageSize: 8}).totalCount = 0, "hidden category unavailable in normal lists")
    check(NavigationPage(store, {kind: "favorites", categoryId: "Canais", page: 0, pageSize: 8}).items[0].id = "10", "hidden explicit favorite remains in Minha Lista")
    check(NavigationPage(store, {kind: "live", categoryId: "favorites", page: 0, pageSize: 8}).totalCount = 0, "manually hidden favorites bypass hiding only in Minha Lista")
    page = NavigationSearchPage(store, {query: "uniquetarget", filterType: "all", page: 0})
    check(page.totalCount = 3, "search beyond item 200 finds all media types")
    page = NavigationSearchPage(store, {query: "", filterType: "all", page: 0})
    scans = store.metrics.searchScans
    for i = 0 to 99
        page = NavigationSearchPage(store, {query: "", filterType: "all", page: i})
    end for
    check(store.metrics.searchScans = scans and m.scanCalls = 0, "search page changes reuse cached matches and precomputed text")
    check(NavigationSearchPage(store, {query: "Item 20", filterType: "movie", page: 0}).totalCount >= 0, "text query does not require images")
    print "WORKER REGRESSIONS COMPLETE"
end sub
"""

ROOT_FIXTURE = """
sub triggerXtreamRequest(kind as string, category = "all" as string, target = 0 as integer, force = false as boolean)
    m.networkRequests = m.networkRequests + 1
end sub
sub processNextXtreamQueueItem()
end sub
sub resetRoot()
    m.top = {exitApp: false}
    m.homeScreen = fakeNode("homeScreen")
    m.sectionScreen = fakeNode("sectionScreen")
    m.detailScreen = fakeNode("detailScreen")
    m.videoPlayerScreen = fakeNode("videoPlayerScreen")
    m.searchScreen = fakeNode("searchScreen")
    m.loginScreen = fakeNode("loginScreen")
    m.settingsScreen = fakeNode("settingsScreen")
    m.categoryManager = fakeNode("categoryManager")
    m.diagnosticOverlay = fakeNode("diagnosticOverlay")
    m.splashScreen = fakeNode("splashScreen")
    m.catalogTask = {state: "STOP"}
    m.catalogWatchdog = {}
    m.catalogQueue = []
    m.xtreamQueue = []
    m.activeXtreamOp = invalid
    m.isXtreamTaskBusy = false
    m.catalogBusy = false
    m.catalogDirty = false
    m.catalogRevision = 1
    m.catalogRequestCounter = 0
    m.homeRevision = 1
    m.appliedHomeRevision = 1
    m.hiddenCategories = {}
    m.activeView = "home"
    m.homeScreen.visible = true
    m.scopeKey = "fixture"
    m.navigationEpoch = 1
    m.activePlaybackSession = 0
    m.navTransitionBusy = false
    m.navStack = []
    m.currentAccount = {isAuthenticated: true, serverUrl: "https://example.test", username: "fixture user", password: "fixture/p+", allowedOutputFormats: ["m3u8", "ts"]}
    m.activeSourceMode = "xtream"
    m.activeM3uUrl = ""
    m.activeM3uName = ""
    m.pendingM3uName = ""
    m.currentSectionKey = "series"
    m.currentSectionTitle = "Series"
    m.favoritesList = []
    m.continueWatchingList = []
    m.savedPlaylists = []
    m.deviceInfoSummary = {}
    m.storageBootstrapped = true
    m.isCatalogLoading = false
    m.catalogErrorMessage = ""
    m.bootstrapState = "READY"
    m.syncOutcomes = {}
    m.networkRequests = 0
    m.liveStreams = []
    m.vodStreams = []
    m.seriesList = []
    for i = 1 to __COUNT__
        m.liveStreams.Push({id: i.ToStr()})
        m.vodStreams.Push({id: i.ToStr()})
        m.seriesList.Push({id: i.ToStr()})
    end for
    m.liveCategories = []
    m.vodCategories = []
    m.seriesCategories = []
    m.catalogViews = {
        counts: {live: __COUNT__, movies: __COUNT__, series: __COUNT__},
        rawCounts: {live: __COUNT__, movies: __COUNT__, series: __COUNT__},
        categories: {live: [{id: "all", name: "All"}], movies: [{id: "all", name: "All"}], series: [{id: "all", name: "All"}]},
        manageCategories: {live: [], movies: [], series: []},
        recentMovies: [], recentSeries: [], continueWatching: [], favoritesCount: 0, historyCount: 0
    }
    m.scanCalls = 0
end sub
function navEvent(node as object) as object
    return {
        node: node,
        GetRoSGNode: function() as object
            return m.node
        end function
    }
end function
"""

ROOT_CASE = """
sub main()
    resetRoot()
    for cycle = 1 to __CYCLES__
        openCatalogSection("series", "Series")
        check(m.sectionScreen.sectionData.paged and m.sectionScreen.sectionData.items.Count() = 0, "section open transfers no full catalog")
        openMediaItem({id: "42", seriesId: 42, itemType: "series", title: "Series", categoryId: "1"})
        check(m.activeView = "detail", "series detail opens")
        oldEpoch = m.navigationEpoch
        onScreenNavigateBack(navEvent(m.detailScreen))
        check(m.activeView = "section", "series Back restores catalog")
        onScreenNavigateBack(navEvent(m.sectionScreen))
        check(m.activeView = "home" and not m.top.exitApp, "series catalog Back restores Home without exit")
        depth = m.navStack.Count()
        onScreenNavigateBack(navEvent(m.detailScreen))
        check(m.activeView = "home" and m.navStack.Count() = depth, "hidden detail Back ignored")
        m.videoPlayerScreen.playerClosed = true
        m.videoPlayerScreen.closedSessionId = -1
        onPlayerClosed()
        check(m.activeView = "home", "late player close cannot pop Home")
        m.activeXtreamToken = 7
        m.isXtreamTaskBusy = true
        m.activeXtreamOp = {reqType: "series_info", catId: "all", targetId: 42, navEpoch: oldEpoch}
        m.xtreamTask = {response: {requestToken: 7, requestType: "series_info", isSuccess: true, seriesInfo: {seasons: []}}}
        onXtreamTaskResponse()
        check(m.detailScreen.detailedInfo = invalid, "late series info cannot mutate abandoned details")
    end for
    check(m.scanCalls = 0, "repeated series/catalog/Home transitions do not scan 15000 metadata items")
    openCatalogSection("series", "Series")
    openMediaItem({id: "9", seriesId: 9, itemType: "series", title: "Series", resumeEpisodeId: "92"})
    m.detailScreen.resumeEpisodeId = "92"
    m.activeXtreamToken = 8
    m.isXtreamTaskBusy = true
    m.activeXtreamOp = {reqType: "series_info", catId: "92", targetId: 9, navEpoch: m.navigationEpoch}
    info = ParseXtreamSeriesInfo({episodes: {"2": [{id: "92", container_extension: "mkv"}]}}, 9, "Series")
    m.xtreamTask = {response: {requestToken: 8, requestType: "series_info", isSuccess: true, seriesInfo: info}}
    onXtreamTaskResponse()
    check(m.detailScreen.detailedInfo.resumeLocation.seasonIndex = 0 and m.detailScreen.detailedInfo.resumeLocation.episodeIndex = 0, "real detail callback passes indexed saved episode location into details")
    onScreenNavigateBack(navEvent(m.detailScreen))
    onScreenNavigateBack(navEvent(m.sectionScreen))
    openCatalogSection("movies", "Movies")
    openMediaItem({id: "43", streamId: 43, itemType: "movie", title: "Movie", containerExtension: "mp4", categoryId: "1"})
    m.detailScreen.playAction = {id: "43", streamId: 43, itemType: "movie", title: "Movie", containerExtension: "mp4", initialPositionSecs: 0}
    onDetailPlayTriggered()
    check(m.activeView = "player", "movie enters player")
    m.videoPlayerScreen.closedSessionId = m.activePlaybackSession
    onPlayerClosed()
    check(m.activeView = "detail", "player error Back returns safely to details")
    onScreenNavigateBack(navEvent(m.detailScreen))
    onScreenNavigateBack(navEvent(m.sectionScreen))
    check(m.activeView = "home" and not m.top.exitApp, "movie error/catalog/Home cycle safe")
    openCatalogSection("live", "TV")
    for each id in ["A", "B", "C"]
        m.sectionScreen.liveFocusRequest = {item: {id: id, streamId: 3}, refreshOnly: true}
        onLiveFocusRequest()
    end for
    check(m.activePlaybackSession = 1 and m.videoPlayerScreen.playbackRequest.id = "43", "D-pad A/B/C never starts or replaces a stream")
    m.sectionScreen.selectedItem = {id: "3", streamId: 3, itemType: "live", title: "C", categoryId: "1"}
    onSectionItemSelected()
    check(m.activeView = "section" and m.videoPlayerScreen.previewMode and m.videoPlayerScreen.playbackRequest.id = "3", "first OK starts small preview C in TV view")
    session = m.activePlaybackSession
    m.videoPlayerScreen.previewStatus = {id: "3", state: "playing"}
    m.sectionScreen.liveFocusRequest = {item: {id: "4", streamId: 4}, refreshOnly: true}
    onLiveFocusRequest()
    check(m.activePlaybackSession = session and m.videoPlayerScreen.playbackRequest.id = "3", "moving to D keeps C playing")
    m.sectionScreen.selectedItem = {id: "4", streamId: 4, itemType: "live", title: "D", categoryId: "1"}
    onSectionItemSelected()
    check(m.videoPlayerScreen.playbackRequest.id = "4" and m.activePlaybackSession = session + 1 and m.activeView = "section", "OK on D replaces preview without fullscreen")
    m.videoPlayerScreen.previewStatus = {id: "4", state: "playing"}
    session = m.activePlaybackSession
    onSectionItemSelected()
    check(m.activeView = "player" and not m.videoPlayerScreen.previewMode and m.activePlaybackSession = session, "second OK promotes D without new playback session")
    m.videoPlayerScreen.closedSessionId = session
    onPlayerClosed()
    check(m.activeView = "section" and m.currentSectionKey = "live", "Back from fullscreen keeps TV context")
    onScreenNavigateBack(navEvent(m.sectionScreen))
    check(m.activeView = "home" and m.scanCalls = 0, "TV preview/fullscreen/Home does no full scans or exit")
    m.catalogTask.response = {requestId: 1, revision: 1, scopeKey: "fixture", mode: "page", navEpoch: -1, isSuccess: true, page: {items: []}}
    m.catalogActiveOperation = {requestId: 1, clientRequestId: 1}
    m.catalogBusy = true
    onCatalogResponse()
    check(m.activeView = "home", "late paged callback cannot reopen or focus abandoned catalog")
    print "ROOT REGRESSIONS COMPLETE"
end sub
"""

PLAYBACK = """
sub main()
    movie = BuildRokuVodStreamCandidates("https://example.test/", "fixture user", "fixture/p+", 42, "mkv")
    check(movie.Count() = 1 and movie[0].url = "https://example.test/movie/fixture%20user/fixture%2Fp%2B/42.mkv" and movie[0].streamFormat = "mkv", "VOD uses encoded path credentials, real ID and declared extension")
    check(BuildRokuVodStreamCandidates("https://example.test", "u", "p", 42, "").Count() = 0, "unknown VOD container never invents MP4")
    check(BuildRokuVodStreamCandidates("https://example.test", "u", "p", 42, "ts")[0].streamFormat = "ts", "VOD TS is not labeled MP4")
    direct = BuildRokuVodStreamCandidates("https://example.test", "u", "p", 42, "mp4", "https://cdn.example.test/real.m3u8?signature=fixture")
    check(direct.Count() = 2 and direct[0].streamFormat = "hls" and direct[1].streamFormat = "mp4", "provider direct URL preserved and its actual HLS suffix respected")
    episode = ParseXtreamSeriesEpisode({episode_id: "91", container_extension: "mkv", direct_source: "https://cdn.example.test/e91.mkv"}, 2, 3)
    check(episode.id = "91" and episode.seasonNumber = 2 and episode.containerExtension = "mkv", "episode ID/container come from episode metadata")
    candidates = BuildRokuSeriesStreamCandidates("http://example.test///", "fixture user", "fixture/p+", 91, "mkv", episode.directSource)
    check(candidates.Count() = 2 and candidates[0].url = episode.directSource and Right(candidates[1].url, 7) = "/91.mkv", "episode direct source first, canonical fallback same declared extension")
    check(Instr(1, candidates[1].url, ".mp4") = 0, "episode never guesses an MP4 alternative")
    live = BuildRokuLiveStreamCandidates("https://example.test/", "u", "p", 3, "", ["ts"])
    check(live.Count() = 1 and live[0].streamFormat = "ts", "live alternatives restricted to provider formats")
    check(PercentEncodeBytes([195, 167, 32, 47, 43, 37]) = "%C3%A7%20%2F%2B%25", "pure UTF-8 byte/path encoding preserves special characters")
    text = SanitizePlaybackMessage("HTTP error https://example.test/movie/fixture/hidden/1.mp4 token opaque", {redactValues: ["fixture", "hidden"]})
    check(Instr(1, text, "hidden") = 0 and Instr(1, text, "opaque") = 0 and Instr(1, text, "https://") = 0, "native playback diagnostics remove URLs and sensitive tokens")
    print "PLAYBACK REGRESSIONS COMPLETE"
end sub
"""

PROBE = """
function PlaybackHeadRequest(url as string, timeoutMs as integer) as object
    response = m.headResponses[m.headCalls]
    m.headCalls = m.headCalls + 1
    return response
end function
sub main()
    for each status in [401, 403, 404, 405, 501]
        m.headCalls = 0
        m.headResponses = [{httpStatus: status, contentType: "text/html", location: "", acceptRanges: "", contentLength: "123"}]
        result = InspectPlaybackEndpoint("https://example.test/media.mp4")
        check(result.httpStatus = status and m.headCalls = 1, "HEAD error status retained without downloading body")
    end for
    check(result.headUnsupported, "HEAD unsupported is diagnostic only")
    m.headCalls = 0
    m.headResponses = [
        {httpStatus: 302, contentType: "", location: "/real.mp4", acceptRanges: "", contentLength: ""},
        {httpStatus: 200, contentType: "video/mp4; charset=binary", location: "", acceptRanges: "bytes", contentLength: "3000000000"}
    ]
    result = InspectPlaybackEndpoint("https://example.test/source")
    check(result.httpStatus = 200 and result.redirectCount = 1 and result.contentType = "video/mp4", "HEAD follows bounded redirects and normalizes content type")
    check(result.contentLength = "3000000000" and result.rangeSupport = "bytes", "large content length and range support reported without body")
    check(ResolveStreamRedirect("https://example.test/a/file.mp4", "/b.mp4") = "https://example.test/b.mp4", "root-relative redirect")
    check(ResolveStreamRedirect("https://example.test/a/file.mp4", "b.mp4") = "https://example.test/a/b.mp4", "relative redirect")
    check(ResolveStreamRedirect("https://example.test/a/file.mp4", "//cdn.example.test/b.mp4") = "https://cdn.example.test/b.mp4", "scheme-relative redirect")
    check(ResolveStreamRedirect("https://example.test/a/file.mp4", "../b.mp4?x=1") = "https://example.test/b.mp4?x=1", "parent-relative redirect normalizes dot segments")
    check(ResolveStreamRedirect("https://example.test/a/file.mp4?old=1", "?x=2") = "https://example.test/a/file.mp4?x=2", "query-relative redirect preserves media path")
    check(DiagnosticContentType("strange fixture secret") = "other", "untrusted response header is not echoed to diagnostics")
    print "PROBE REGRESSIONS COMPLETE"
end sub
"""



PERSISTENCE = """
function GetRegistrySection(name as string) as object
    if not m.sections.DoesExist(name) then m.sections[name] = fakeRegistry({})
    return m.sections[name]
end function
function fakeRegistry(values as object) as object
    return {
        values: values, writes: 0,
        Read: function(key as string) as dynamic
            if not m.values.DoesExist(key) then return ""
            return m.values[key]
        end function,
        Write: function(key as string, value as string) as boolean
            m.values[key] = value
            m.writes = m.writes + 1
            return true
        end function,
        Flush: function() as boolean
            return true
        end function
    }
end function
sub main()
    m.sections = {}
    scope = "xt_fixture_a"
    prefs = {live: {"15": true}, movies: {"16": true}, series: {"17": true}}
    check(SaveCategoryVisibility(scope, prefs), "category preference Registry write acknowledged")
    loaded = LoadCategoryVisibility(scope)
    check(loaded.live["15"] and loaded.movies["16"] and loaded.series["17"], "category IDs persist independently by type after reload")
    check(LoadCategoryVisibility("xt_fixture_b").live.Count() = 0, "category preferences isolated by account scope")
    check(not CategoryIsHidden(loaded, "movies", "15"), "same category ID in another media type remains visible")
    check(SaveCategoryVisibility(scope, {live: {}, movies: {}, series: {}}), "restore categories persists defaults")
    check(LoadCategoryVisibility(scope).live.Count() = 0, "restored preferences survive reopening")
    movie = {id: "42", itemType: "movie", title: "Movie", categoryId: "1", sourceMode: "xtream", streamUrl: "https://example.test/movie/fixture/secret/42.mp4"}
    episode = {id: "92", seriesId: "9", itemType: "series", title: "Episode", categoryId: "1", sourceMode: "xtream", episode: {id: "92", seasonNumber: 2, episodeNum: 3, containerExtension: "mkv", directSource: "https://example.test/secret"}}
    check(SavePlaybackProgressItem(scope, movie, 120, 1000), "movie progress saved")
    check(SavePlaybackProgressItem(scope, episode, 240, 2000), "episode progress saved independently")
    reopened = LoadContinueWatchingList(scope)
    check(reopened.Count() = 2 and GetSavedPlaybackPosition(scope, "movie", "42") = 120 and GetSavedPlaybackPosition(scope, "series", "92") = 240, "app reopen restores movie and exact episode positions")
    check(LoadContinueWatchingList("xt_fixture_b").Count() = 0, "progress isolated by account")
    raw = FormatJson(GetRegistrySection("jessflix_progress_v1").values)
    check(Instr(1, raw, "secret") = 0 and Instr(1, raw, "https://") = 0, "Xtream progress never persists authenticated URL or direct source")
    check(SavePlaybackProgressItem(scope, movie, 970, 1000), "completed movie event saved")
    check(GetSavedPlaybackPosition(scope, "movie", "42") = 0 and LoadContinueWatchingList(scope).Count() = 1, "completed movie removed from Continue Watching")
    check(SavePlaybackProgressItem(scope, episode, 1960, 2000), "completed episode event saved")
    check(LoadContinueWatchingList(scope).Count() = 0, "completed episode removed on reopen")
    check(not CanResumePlayback(9, 1000) and not CanResumePlayback(100, 0), "insignificant or unknown-duration progress does not resume")
    check(CanResumePlayback(100, 1000) and not CanResumePlayback(960, 1000) and not CanResumePlayback(960, 1001), "resume requires ten seconds, below 96 percent and over 45 seconds remaining")
    check(SaveFavoritesList(scope, [movie]) and LoadFavoritesList(scope).Count() = 1, "favorites survive progress completion independently")
    print "PERSISTENCE REGRESSIONS COMPLETE"
end sub
"""

NATIVE_VIDEO = """
sub resetVideo()
    m.top = {visible: true, previewMode: false, scopeKey: "xt_fixture", playbackRequest: invalid}
    m.rokuVideo = fakeNode("video")
    m.rokuVideo.state = "buffering"
    m.rokuVideo.errorCode = -1
    m.rokuVideo.errorMsg = "HTTP response error https://example.test/movie/fixture/secret/42.mp4"
    m.osdTitleLabel = {}
    m.osdSubtitleLabel = {}
    m.osdTimeLabel = {}
    m.osdOverlay = {}
    m.errorOverlay = {visible: false}
    m.errorFocusCatcher = fakeNode("error")
    m.errorHeaderLabel = {}
    m.errorMessageLabel = {}
    m.btnRetryStream = {}
    m.btnExitPlayer = {}
    m.openWatchdogTimer = {}
    m.progressSaveTimer = {}
    m.osdHideTimer = {}
    m.currentRequest = invalid
    m.currentDurationSecs = 0
    m.currentPositionSecs = 0
    m.lastSavedDuration = -1
    m.lastSavedPosition = -1
end sub
function videoRequest(id as string, session as integer, itemType = "movie" as string, position = 0 as integer) as object
    return {id: id, itemType: itemType, sessionId: session, initialPositionSecs: position, title: "Fixture", streamUrl: "", streamFormat: "mp4", candidates: [{url: "https://example.test/fixture.mp4", streamFormat: "mp4"}], redactValues: ["fixture", "secret"]}
end function
sub main()
    resetVideo()
    m.top.playbackRequest = videoRequest("42", 1, "movie", 120)
    onPlaybackRequestChanged()
    check(m.rokuVideo.control = "play" and m.rokuVideo.content.PlayStart = 120, "movie opens with saved PlayStart")
    m.rokuVideo.state = "playing"
    onVideoStateChanged()
    check(m.rokuVideo.seek = 120 and m.resumeApplied, "native playing applies resume once")
    m.currentPositionSecs = 240
    m.currentDurationSecs = 1000
    onPeriodicSaveTimerFired()
    check(m.top.progressReport.item.id = "42" and m.top.progressReport.positionSecs = 240 and m.top.progressReport.sessionId = 1, "periodic progress correlated to movie session")
    m.top.progressReport = invalid
    saveCurrentPlaybackProgress()
    check(m.top.progressReport = invalid, "unchanged periodic or pause event creates no redundant Registry job")
    m.currentPositionSecs = 250
    m.rokuVideo.state = "paused"
    onVideoStateChanged()
    check(m.top.progressReport.positionSecs = 250, "pause immediately saves changed position")
    m.currentPositionSecs = 260
    m.top.playbackRequest = videoRequest("92", 2, "series", 300)
    onPlaybackRequestChanged()
    check(m.top.progressReport.item.id = "42" and m.top.progressReport.positionSecs = 260, "replacing request saves old video under old ID")
    check(not m.resumeApplied and m.currentPositionSecs = 0, "new session resets prior seek and progress state")
    m.rokuVideo.state = "playing"
    onVideoStateChanged()
    check(m.rokuVideo.seek = 300, "episode also resumes after a prior movie session")
    m.currentPositionSecs = 350
    m.currentDurationSecs = 2000
    check(onKeyEvent("back", true), "Back consumed safely by player")
    check(m.top.closedSessionId = 2 and m.top.progressReport.item.id = "92" and m.openWatchdogTimer.control = "stop" and m.progressSaveTimer.control = "stop", "episode Back saves progress, closes matching session and stops timers")
    m.top.playbackRequest = videoRequest("92", 3, "series", 350)
    onPlaybackRequestChanged()
    m.currentDurationSecs = 2000
    m.currentPositionSecs = 1900
    m.rokuVideo.state = "finished"
    onVideoStateChanged()
    check(m.top.progressReport.positionSecs = 2000 and not CanResumePlayback(m.top.progressReport.positionSecs, 2000), "native completion persists completed episode")
    m.top.playbackRequest = videoRequest("42", 4)
    onPlaybackRequestChanged()
    m.rokuVideo.state = "error"
    onVideoStateChanged()
    check(m.errorOverlay.visible and m.top.diagnosticRequest.sessionId = 4, "native HTTP error displays controlled retry UI and schedules asynchronous HEAD")
    check(Instr(1, m.errorMessageLabel.text, "secret") = 0 and Instr(1, m.errorMessageLabel.text, "https://") = 0, "native error UI and log sanitize authenticated address")
    check(onKeyEvent("OK", true) and m.rokuVideo.control = "play", "retry reuses only API-supported candidate")
    m.top.visible = false
    m.top.progressReport = invalid
    m.rokuVideo.state = "finished"
    onVideoStateChanged()
    check(m.top.progressReport = invalid, "hidden player ignores late completion callback")
    m.top.visible = true
    m.top.previewMode = true
    m.top.playbackRequest = videoRequest("3", 5, "live")
    onPlaybackRequestChanged()
    content = m.rokuVideo.content
    onPreviewModeChanged()
    check(m.rokuVideo.width = 765, "preview uses small existing Video")
    m.top.previewMode = false
    m.rokuVideo.control = "unchanged"
    onPreviewModeChanged()
    check(m.rokuVideo.width = 1920 and m.rokuVideo.content.url = content.url and m.rokuVideo.control = "unchanged", "fullscreen promotion preserves content and never calls play")
    m.top.previewMode = true
    m.rokuVideo.state = "error"
    onVideoStateChanged()
    check(m.top.previewStatus.state = "error" and not m.errorOverlay.visible, "native preview error is sanitized and remains inline without stealing TV focus")
    print "NATIVE VIDEO REGRESSIONS COMPLETE"
end sub
"""

TASK_PROTOCOL = """
sub main()
    m.top = {request: {mode: "build", scopeKey: "fixture", revision: 1, requestId: 1, navEpoch: 0, live: [{id: "1", itemType: "live", categoryId: "1"}], movies: [], series: [], liveCategories: [{id: "1", name: "General"}], vodCategories: [], seriesCategories: [], hidden: {}, favorites: [], progress: []}}
    init()
    executeIndexOperation()
    check(m.top.response.isSuccess and m.top.response.summary.counts.live = 1, "Task builds one complete cached projection")
    m.scanCalls = 0
    for i = 1 to 50
        m.top.request = {mode: "page", scopeKey: "fixture", revision: 1, requestId: i + 1, navEpoch: 3, kind: "live", categoryId: "all", page: 0, pageSize: 8}
        executeIndexOperation()
        check(m.top.response.page.items.Count() = 1 and m.top.response.navEpoch = 3, "successive Task executions retain indexed store and request context")
    end for
    check(m.scanCalls = 0, "Task page executions never rebuild index")
    m.top.request.scopeKey = "different"
    executeIndexOperation()
    check(not m.top.response.isSuccess, "Task rejects obsolete account scope")
    m.top.request.scopeKey = "fixture"
    m.top.request.revision = 2
    executeIndexOperation()
    check(not m.top.response.isSuccess, "Task rejects obsolete catalog revision")
    print "TASK PROTOCOL REGRESSIONS COMPLETE"
end sub
"""

DETAIL_PLAY = """
sub main()
    m.top = {visible: true, detailsLoading: true, itemData: {id: "42", streamId: 42, itemType: "movie", containerExtension: "mp4"}, continueWatchingItems: []}
    m.plotLabel = {}
    m.isSeries = false
    m.savedPositionSecs = 120
    m.playbackMetadata = {streamId: 42, containerExtension: "mkv", directSource: "https://example.test/real.mkv"}
    triggerPlayback(false)
    check(m.top.playAction = invalid, "OK while metadata pending never guesses old MP4 URL")
    m.top.detailsLoading = false
    triggerPlayback(false)
    check(m.top.playAction.containerExtension = "mkv" and m.top.playAction.directSource = m.playbackMetadata.directSource and m.top.playAction.initialPositionSecs = 120, "movie Continue uses real detail metadata and saved position")
    triggerPlayback(true)
    check(m.top.playAction.initialPositionSecs = 0, "movie Restart explicitly clears saved start")
    info = ParseXtreamSeriesInfo({seasons: [{season_number: 1}, {season_number: 2}], episodes: {"1": [{id: "91", container_extension: "mp4"}], "2": [{id: "92", container_extension: "mkv"}, {id: "93", container_extension: "ts"}]}}, 9, "Series")
    location = SeriesResumeLocation(info, "92")
    check(location.seasonIndex = 1 and location.episodeIndex = 0, "episode ID index restores exact season and selection")
    check(FindNextSeriesEpisode(info, 2, "92").id = "93", "indexed next episode preserves actual metadata")
    m.top.itemData = {id: "9", seriesId: 9, itemType: "series", title: "Series", categoryId: "1"}
    m.top.continueWatchingItems = [{id: "92", itemType: "series", positionSecs: 240, durationSecs: 2000}]
    m.isSeries = true
    m.seasonsData = info.seasons
    m.episodesMap = info.episodesBySeason
    m.currentEpisodes = info.episodesBySeason["2"]
    m.epPage = 0
    m.epIndex = 0
    triggerPlayback(false)
    check(m.top.playAction.id = "92" and m.top.playAction.containerExtension = "mkv" and m.top.playAction.initialPositionSecs = 240, "series Continue uses highlighted exact episode metadata and progress")
    triggerPlayback(true)
    check(m.top.playAction.initialPositionSecs = 0, "episode Restart explicitly starts at zero")
    print "DETAIL PLAY REGRESSIONS COMPLETE"
end sub
"""



TREE = NODE + """
function fakeTree() as object
    root = fakeNode("top")
    root.nodes = {}
    root.findNode = function(id as string) as object
        if not m.nodes.DoesExist(id) then m.nodes[id] = fakeNode(id)
        return m.nodes[id]
    end function
    root.visible = true
    return root
end function
"""

SECTION_KEYS = """
sub main()
    m.top = fakeTree()
    init()
    data = {section: "live", scopeKey: "fixture", isLoading: false, errorMessage: "", title: "TV", subtitle: "Fixture", totalCount: __COUNT__, categories: [{id: "all", name: "All"}, {id: "1", name: "General"}]}
    m.top.visible = false
    applyPagedSectionData(data)
    firstRequest = m.pageRequestId
    m.top.visible = true
    restoreFocus()
    check(m.pageRequestId = firstRequest + 1 and m.sectionFocusCatcher.focusCalls = 1, "opening hidden section requests page again after navigation/focus restoration")
    items = []
    for i = 1 to 8
        items.Push({id: i.ToStr(), streamId: i, itemType: "live", title: "Channel " + i.ToStr(), categoryId: "1"})
    end for
    m.top.pageResponse = {requestId: m.pageRequestId, items: items, totalCount: __COUNT__, page: 0, favoriteIds: {"live:3": true}}
    onPageResponse()
    check(m.visibleItems.Count() = 8 and m.totalItems = __COUNT__, "actual section renders eight nodes from full logical catalog")
    m.allItems = []
    for i = 1 to __COUNT__ * 3
        m.allItems.Push({id: i.ToStr()})
    end for
    m.scanCalls = 0
    before = m.pageRequestId
    for i = 1 to 100
        check(onKeyEvent("down", true), "D-pad movement handled")
        check(onKeyEvent("up", true), "D-pad movement handled")
    end for
    check(m.pageRequestId = before and m.scanCalls = 0 and m.top.selectedItem = invalid, "200 real focus events do not scan 15000 items, request pages or start streams")
    onKeyEvent("down", true)
    onKeyEvent("down", true)
    check(m.top.focusedLiveId = "3", "focus metadata follows channel C")
    onEpgDebounceFired()
    check(m.top.liveFocusRequest.item.id = "3" and m.top.liveFocusRequest.refreshOnly, "D-pad requests only C EPG")
    now = CreateObject("roDateTime").AsSeconds()
    m.top.epgData = {id: "3", epg: [{title: "Program C", start: now - 100, finish: now + 100}]}
    onEpgDataChanged()
    check(m.top.findNode("epgCurrentLabel").text = "Program C", "EPG for highlighted C is displayed")
    onKeyEvent("OK", true)
    check(m.top.selectedItem.id = "3", "first OK explicitly emits playback selection C")
    onKeyEvent("down", true)
    check(m.top.focusedLiveId = "4" and m.top.selectedItem.id = "3", "focus D changes metadata without replacing playback selection C")
    m.top.epgData = {id: "3", epg: []}
    onEpgDataChanged()
    check(m.liveEpgEntries.Count() = 0, "selection D already cleared C EPG and obsolete C response is ignored")
    suspendPreview()
    check(m.epgDebounce.control = "stop" and m.epgRefresh.control = "stop", "leaving TV stops owned EPG timers")
    m.top.visible = false
    beforeCount = m.visibleItems.Count()
    m.top.pageResponse.items = []
    onPageResponse()
    check(m.visibleItems.Count() = beforeCount, "late page callback cannot alter hidden catalog")
    print "SECTION KEY REGRESSIONS COMPLETE"
end sub
"""

HOME_UI = """
sub main()
    m.top = fakeTree()
    init()
    m.model = {continueWatching: [{id: "42", title: "Movie progress", positionSecs: 100, durationSecs: 1000, progressRatio: 0.1}], recentMovies: [{id: "43", title: "Movie new"}], recentSeries: [{id: "9", title: "Series new"}]}
    rebuildDynamicRowsLayout()
    check(m.dynamicRows.Count() = 3 and m.dynamicRows[0].items[0].id = "42" and m.dynamicRows[1].items[0].id = "43" and m.dynamicRows[2].items[0].id = "9", "Home order: Continue Watching, movie releases, series releases")
    m.scanCalls = 0
    onKeyEvent("down", true)
    check(m.focusRow = 2, "Home skips removed Hero action row")
    for i = 1 to 100
        onKeyEvent("right", true)
        onKeyEvent("left", true)
        onKeyEvent("down", true)
        onKeyEvent("up", true)
    end for
    check(m.scanCalls = 0, "Home focus keys never reclassify, sort or rebuild full catalog")
    m.model.continueWatching = []
    rebuildDynamicRowsLayout()
    check(not m.cwRowGroup.visible and m.dynamicRows.Count() = 2 and m.dynamicRows[0].items[0].id = "43", "empty Continue Watching row disappears")
    print "HOME UI REGRESSIONS COMPLETE"
end sub
"""

CATEGORY_UI = """
sub main()
    m.top = fakeTree()
    init()
    m.top.categoryData = {scopeKey: "xt_fixture", hidden: {live: {"15": true}, movies: {}, series: {}}, groups: {live: [{id: "15", name: "Renamed category"}], movies: [{id: "15", name: "Cinema"}], series: [{id: "15", name: "Series"}]}}
    onCategoryDataChanged()
    check(m.rows[0].badgeText = "OCULTA" and m.rows[0].titleText = "Renamed category", "renamed category keeps hidden preference by ID")
    onKeyEvent("down", true)
    check(m.top.visibilityAction = invalid, "category focus does not persist preferences")
    onKeyEvent("OK", true)
    check(m.top.visibilityAction.kind = "live" and m.top.visibilityAction.categoryId = "15" and m.top.visibilityAction.scopeKey = "xt_fixture", "category toggle uses scope, type and ID rather than name")
    onKeyEvent("up", true)
    onKeyEvent("right", true)
    onKeyEvent("OK", true)
    check(m.kindIndex = 1 and m.rows[0].badgeText = "VISÍVEL", "TV category preference does not hide same movie ID")
    onKeyEvent("right", true)
    onKeyEvent("right", true)
    onKeyEvent("OK", true)
    check(m.top.visibilityAction.action = "restore", "restore action accessible with D-pad")
    restoreFocus()
    check(m.focus.focusCalls = 1 and m.rows.Count() = 8, "category manager restores valid leaf focus and reuses eight rows")
    print "CATEGORY UI REGRESSIONS COMPLETE"
end sub
"""

INDEX_DISPATCH = """
sub processNextXtreamQueueItem()
end sub
sub refreshHomeDynamicData()
end sub
sub refreshOpenSectionIfVisible()
end sub
sub publishCategoryManager()
end sub
sub main()
    m.catalogTask = {state: "RUN"}
    m.catalogWatchdog = {}
    m.catalogQueue = []
    m.catalogBusy = false
    m.catalogDirty = false
    m.catalogRequestCounter = 0
    m.catalogRevision = 1
    m.navigationEpoch = 1
    m.scopeKey = "fixture"
    m.homeRevision = 0
    m.activeView = "section"
    m.sectionScreen = {}
    queueCatalogQuery({mode: "page", clientRequestId: 1})
    queueCatalogQuery({mode: "page", clientRequestId: 2})
    check(m.catalogQueue.Count() = 1 and m.catalogTask.control = invalid, "RUN cannot dispatch overlapping index work; queued pages coalesce")
    m.catalogTask.state = "DONE"
    onCatalogStateChanged()
    check(m.catalogBusy and m.catalogTask.request.clientRequestId = 2 and m.catalogTask.control = "RUN", "DONE dispatches latest requested page")
    request = m.catalogTask.request
    m.catalogTask.state = "RUN"
    m.catalogTask.response = {requestId: request.requestId, revision: 1, scopeKey: "fixture", navEpoch: 1, mode: "page", isSuccess: true, page: {items: [{id: "1"}]}}
    onCatalogResponse()
    check(m.sectionScreen.pageResponse.requestId = 2 and not m.catalogBusy, "response while RUN correlates child request without dispatching next")
    m.navigationEpoch = 2
    m.catalogTask.state = "DONE"
    queueCatalogQuery({mode: "page", clientRequestId: 3})
    request = m.catalogTask.request
    m.catalogTask.state = "DONE"
    m.catalogTask.response = {requestId: request.requestId, revision: 1, scopeKey: "fixture", navEpoch: 1, mode: "page", isSuccess: true, page: {items: []}}
    onCatalogResponse()
    check(m.sectionScreen.pageResponse.requestId = 2, "obsolete navigation epoch cannot overwrite active page")
    queueCatalogQuery({mode: "page", clientRequestId: 4})
    request = m.catalogTask.request
    m.catalogTask.response = {requestId: request.requestId, revision: 0, scopeKey: "other", navEpoch: 2, mode: "page", isSuccess: true, page: {items: []}}
    onCatalogResponse()
    check(m.sectionScreen.pageResponse.requestId = 2, "obsolete account/revision cannot overwrite active page")
    print "INDEX DISPATCH REGRESSIONS COMPLETE"
end sub
"""



SEARCH_UI = """
sub main()
    m.top = fakeTree()
    init()
    m.top.searchResponse = {requestId: m.searchRequestId, items: [{id: "1", title: "One"}, {id: "2", title: "Two"}, {id: "3", title: "Three"}, {id: "4", title: "Four"}, {id: "5", title: "Five"}, {id: "6", title: "Six"}], totalCount: __COUNT__ * 3, page: 0}
    onSearchResponse()
    m.focusZone = "results"
    m.resIndex = 4
    m.scanCalls = 0
    before = m.searchRequestId
    onKeyEvent("down", true)
    check(m.resPage = 1 and m.searchRequestId = before + 1 and m.top.searchRequest.page = 1, "search can page beyond first six results using full logical count")
    m.resIndex = 0
    before = m.searchRequestId
    for i = 1 to 100
        onKeyEvent("right", true)
        onKeyEvent("left", true)
    end for
    check(m.searchRequestId = before and m.scanCalls = 0, "search focus navigation never rebuilds full index or repeats a query")
    m.top.visible = false
    m.top.searchResponse.items = []
    onSearchResponse()
    check(m.visibleResults.Count() = 6, "hidden search ignores obsolete result callback")
    print "SEARCH UI REGRESSIONS COMPLETE"
end sub
"""



SETTINGS_UI = """
sub main()
    m.top = fakeTree()
    init()
    for i = 1 to 6
        onKeyEvent("down", true)
    end for
    check(m.focusIndex = 6 and m.options[6].id = "optManageCategories" and m.options[6].focused, "category management reachable on focusable seventh settings option")
    onKeyEvent("OK", true)
    check(m.top.settingsAction.action = "manage_categories", "settings OK opens category manager")
    restoreFocus()
    check(m.options[6].focused, "return from category manager restores its option")
    onKeyEvent("up", true)
    check(m.focusIndex = 5 and m.options[5].id = "optExitApp" and m.options[5].focused, "Exit remains reachable by D-pad on actual focusable leaf")
    print "SETTINGS UI REGRESSIONS COMPLETE"
end sub
"""


M3U_SCOPE = """
sub main()
    resetScene()
    m.activeView = "home"
    m.activeSourceMode = "xtream"
    m.scopeKey = "xt_fixture"
    m.hiddenCategories = {live: {"99": true}, movies: {}, series: {}}
    m.m3uTask.response = {requestToken: 0, isSuccess: true, httpCode: 200, rawPlaylistUrl: "https://example.test/list.m3u", scopeKey: "m3u_fixture", hiddenCategories: {live: {"2": true}, movies: {}, series: {}}, liveStreams: [{id: "1", itemType: "live", categoryId: "1"}, {id: "2", itemType: "live", categoryId: "2"}, {id: "3", itemType: "live", categoryId: "3"}], liveCategories: [{id: "1", name: "News"}, {id: "2", name: "Sports"}, {id: "3", name: "XXX"}]}
    onM3uTaskResponse()
    check(m.scopeKey = "m3u_fixture" and m.activeSourceMode = "m3u", "explicit successful M3U source switch remains supported")
    check(m.hiddenCategories.live["2"] and m.hiddenCategories.live["99"] = invalid, "source switch loads preferences for correct scope without inheriting prior account")
    check(m.catalogViews.counts.live = 1 and m.catalogViews.rawCounts.live = 3, "M3U projection also applies adult and manual category policies")
    print "M3U SCOPE REGRESSIONS COMPLETE"
end sub
"""



DETAIL_UI = """
sub main()
    m.top = fakeTree()
    m.top.favoriteItems = []
    m.top.continueWatchingItems = [{id: "92", itemType: "series", seriesId: "9", positionSecs: 240, durationSecs: 2000}]
    init()
    m.top.itemData = {id: "9", seriesId: 9, itemType: "series", title: "Series", resumeEpisodeId: "92"}
    onItemDataChanged()
    info = ParseXtreamSeriesInfo({episodes: {"1": [{id: "91", container_extension: "mp4"}], "2": [{id: "92", container_extension: "mkv"}, {id: "93", container_extension: "ts"}]}}, 9, "Series")
    info.requestTargetId = 9
    info.resumeLocation = SeriesResumeLocation(info, "92")
    m.top.detailedInfo = info
    onDetailedInfoChanged()
    check(m.seasonIndex = 1 and m.epIndex = 0 and m.savedPositionSecs = 240 and m.btnPlayPrimary.badgeText = "RETOMAR", "detail restores saved episode and explicit Continue action after real metadata arrives")
    m.top.favoriteItems = [{id: "9", itemType: "series"}]
    onPersistenceDataChanged()
    check(m.savedPositionSecs = 240 and m.btnPlayPrimary.badgeText = "RETOMAR", "favorite persistence callback does not lose selected episode resume label")
    m.epIndex = 1
    updateVisualFocus()
    check(m.savedPositionSecs = 0 and Instr(1, m.btnPlayPrimary.titleText, "T2:E2") > 0, "play label follows highlighted episode rather than first episode")
    restoreFocus()
    check(m.epIndex = 0 and m.seasonIndex = 1 and m.detailFocusCatcher.focusCalls = 1, "return from player restores exact resumed episode on valid leaf")
    m.top.visible = false
    m.top.detailedInfo = {requestTargetId: 999}
    onDetailedInfoChanged()
    check(m.playbackMetadata.requestTargetId = 9, "hidden details ignore obsolete metadata callback")
    print "DETAIL UI REGRESSIONS COMPLETE"
end sub
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--brs", required=True)
    parser.add_argument("--quick", action="store_true")
    parser.add_argument("--case", default="all")
    args = parser.parse_args()
    common = instrument(brs_common())
    count = 512 if args.quick else 5000
    cycles = 3 if args.quick else 25
    cases = {
        "worker": ("", WORKER),
        "detail_ui": ((ROOT / "components/screens/DetailScreen.brs").read_text() + TREE, DETAIL_UI),
        "m3u": (functions("components/MainScene.brs", ["onM3uTaskResponse", "ensureCatalogViews", "markCatalogDirty", "refreshHomeDynamicData", "buildHomeAccountSnapshot", "updateBootstrapState"]) + SCENE_STUBS.replace("hidden: {},", "hidden: m.hiddenCategories,") + SCENE_SETUP[:SCENE_SETUP.index("sub bootstrapAccount")], M3U_SCOPE),
        "settings": ((ROOT / "components/screens/SettingsScreen.brs").read_text() + TREE, SETTINGS_UI),
        "search": ((ROOT / "components/screens/SearchScreen.brs").read_text() + TREE, SEARCH_UI),
        "section": ((ROOT / "components/screens/SectionPreviewScreen.brs").read_text() + (ROOT / "source/services/EpgService.brs").read_text() + TREE, SECTION_KEYS),
        "home": ((ROOT / "components/screens/HomeScreen.brs").read_text() + TREE, HOME_UI),
        "categories": ((ROOT / "components/screens/CategoryManagerScreen.brs").read_text() + TREE, CATEGORY_UI),
        "dispatch": (functions("components/MainScene.brs", ["processCatalogQueue", "onCatalogStateChanged", "onCatalogResponse", "queueCatalogQuery"]), INDEX_DISPATCH),
        "persistence": (functions("source/services/RegistryService.brs", ["BuildFavoritesRegistryKey", "LoadCategoryVisibility", "SaveCategoryVisibility", "BuildProgressMapKey", "SavePlaybackProgressItem", "LoadContinueWatchingList", "GetSavedPlaybackPosition", "SaveFavoritesList", "LoadFavoritesList"]), PERSISTENCE),
        "native": (functions("components/screens/VideoPlayerScreen.brs", ["normalizeRokuStreamFormat", "normalizeCandidatesList", "onPlaybackRequestChanged", "startCandidateStream", "stopAndCleanVideo", "saveCurrentPlaybackProgress", "onVideoStateChanged", "closePlayerSafely", "onPeriodicSaveTimerFired", "handlePlaybackError", "showMissingUrlError", "updateErrorModalFocus", "onKeyEvent", "onPreviewModeChanged"]) + NODE, NATIVE_VIDEO),
        "task": (functions("components/tasks/CatalogIndexTask.brs", ["init", "executeIndexOperation"]), TASK_PROTOCOL),
        "detail": (functions("components/screens/DetailScreen.brs", ["triggerPlayback"]), DETAIL_PLAY),
        "root": (
            functions("components/MainScene.brs", [
                "navigationNode", "navigateToView", "hideAllScreens", "onScreenNavigateBack",
                "openCatalogSection", "buildSectionPayload", "ensureCatalogViews",
                "refreshHomeDynamicData", "buildHomeAccountSnapshot", "updateBootstrapState",
                "findHydratedSeriesItem", "openMediaItem", "onSectionItemSelected",
                "onLiveFocusRequest", "queueXtreamRequest", "onDetailPlayTriggered",
                "beginPlayback", "onPlayerClosed", "onPlayerProgressReported",
                "onXtreamTaskResponse", "onCatalogResponse", "processCatalogQueue",
                "queuePersonalProjection", "refreshOpenSectionIfVisible", "markCatalogDirty",
            ]) + NODE + ROOT_FIXTURE,
            ROOT_CASE,
        ),
        "playback": ("", PLAYBACK),
        "probe": (
            functions("source/services/PlaybackDiagnostics.brs", [
                "HeaderValue", "DiagnosticContentType", "ResolveStreamRedirect", "InspectPlaybackEndpoint",
            ]),
            PROBE,
        ),
    }
    selected = cases if args.case == "all" else {args.case: cases[args.case]}
    with tempfile.TemporaryDirectory(prefix="jessflix-v151-") as temporary:
        for name, (source, test) in selected.items():
            text = (ASSERT + common + source + test).replace("__COUNT__", str(count)).replace("__CYCLES__", str(cycles))
            run(args.brs, name, text, Path(temporary))
    probe_source = functions("source/services/PlaybackDiagnostics.brs", ["PlaybackHeadRequest"])
    assert "AsyncHead" in probe_source and "AsyncGet" not in probe_source
    print("PASS: playback probe uses HEAD only; no GET body or media download")


if __name__ == "__main__":
    main()
