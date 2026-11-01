#!/usr/bin/env python3
"""Off-device v1.5.0 regressions. Requires brs@0.45.0; no network/device/credentials."""
import argparse
import tempfile
from pathlib import Path
import xml.etree.ElementTree as ET
from test_cloud_regressions import ASSERT, ROOT, SCENE_SETUP, functions, run, brs_common

COMMON = brs_common() + (ROOT / "source/services/EpgService.brs").read_text()


LIBRARY = """
sub syncViews()
    m.testIndex = BuildNavigationIndex({revision: 1, scopeKey: m.scopeKey, live: m.liveStreams, movies: m.vodStreams, series: m.seriesList, liveCategories: m.liveCategories, vodCategories: m.vodCategories, seriesCategories: m.seriesCategories, hidden: {}, favorites: m.favoritesList, progress: m.continueWatchingList})
    m.catalogViews = NavigationSummary(m.testIndex)
    m.homeRevision = m.homeRevision + 1
    m.catalogDirty = false
end sub
sub processCatalogQueue()
    syncViews()
end sub
function indexedItems() as object
    result = []
    for each entry in m.testIndex.search
        result.Push(entry.item)
    end for
    return result
end function
sub main()
    resetScene()
    m.activeView = "home"
    m.storageBootstrapped = true
    m.scopeKey = "xt_fixture"
    m.liveCategories = [{id: "1", name: "News"}]
    m.vodCategories = [{id: "1", name: "Cinema"}, {id: "2", name: "XXX"}]
    m.seriesCategories = [{id: "1", name: "Drama"}]
    m.liveStreams = [{id: "1", title: "Live", itemType: "live", categoryId: "1"}]
    m.vodStreams = [{id: "1", title: "Older", itemType: "movie", categoryId: "1", addedTimestamp: 1}, {id: "2", title: "Newer", itemType: "movie", categoryId: "1", addedTimestamp: 9}, {id: "3", title: "Hidden", itemType: "movie", categoryId: "2"}]
    m.seriesList = [{id: "1", title: "Series", itemType: "series", categoryId: "1"}]
    syncViews()
    index = indexedItems()
    check(index.Count() = 4, "global search retains same ID in distinct media types and filters adult")
    refreshHomeDynamicData()
    check(m.homeScreen.homeModel.recentMovies[0].id = "2", "Home recent ordering uses inclusion metadata")
    fav = ToggleItemInFavoritesList(m.scopeKey, [], m.vodStreams[0])
    m.favoritesList = fav.favorites
    syncViews()
    refreshHomeDynamicData()
    check(m.homeScreen.homeModel.continueWatching.Count() = 0 and m.homeScreen.homeModel.recentMovies[0].id = "2", "favoriting does not inject favorites into Home")
    library = buildSectionPayload("playlists", "Minha Lista")
    check(library.section = "favorites" and NavigationPage(m.testIndex, {kind: "favorites", categoryId: "all", page: 0, pageSize: 4}).items.Count() = 1, "Minha Lista contains only favorites")
    check(library.categories.Count() = 4, "personal library exposes all plus channel/movie/series filters")
    fav = ToggleItemInFavoritesList(m.scopeKey, m.favoritesList, m.vodStreams[0])
    m.favoritesList = fav.favorites
    syncViews()
    check(NavigationPage(m.testIndex, {kind: "favorites", categoryId: "all", page: 0, pageSize: 4}).items.Count() = 0, "removing favorite removes library item")
    movie = m.vodStreams[0]
    movie.streamUrl = "https://example.test/movie/syntheticUser/syntheticPassword/1.mp4"
    movie.directSource = movie.streamUrl
    favorite = ToggleItemInFavoritesList(m.scopeKey, [], movie).favorites[0]
    check(favorite.streamUrl = "" and favorite.directSource = "", "Xtream favorite persists stable ID without authenticated stream URLs")
    m.catalogViews = invalid
    m.liveStreams = []
    m.vodStreams = []
    m.seriesList = []
    for i = 1 to 5000
        m.liveStreams.Push({id: i.ToStr(), title: "Item" + i.ToStr(), itemType: "live", categoryId: "1"})
        m.vodStreams.Push({id: i.ToStr(), title: "Item" + i.ToStr(), itemType: "movie", categoryId: "1"})
        m.seriesList.Push({id: i.ToStr(), title: "Item" + i.ToStr(), itemType: "series", categoryId: "1"})
    end for
    syncViews()
    refreshHomeDynamicData()
    index = indexedItems()
    check(index.Count() = 15000 and m.homeScreen.accountInfo.liveCount = 5000 and m.homeScreen.accountInfo.vodCount = 5000 and m.homeScreen.accountInfo.seriesCount = 5000, "scene retains 15000 logical items across three media types")
    check(m.homeScreen.homeModel.recentMovies.Count() = 6 and m.homeScreen.homeModel.recentSeries.Count() = 6 and m.homeScreen.homeModel.continueWatching.Count() = 0, "Home projects bounded movie/series rails and no live highlights from full catalog")
    check(CatalogSearch(index, "Item4999").Count() = 3, "search beyond 200 finds all three media types in full aggregate catalog")
    print "LIBRARY REGRESSIONS COMPLETE"
end sub
"""

GRID = """
sub renderSidebar()
end sub
sub updateVisualFocus()
end sub
sub main()
    m.top = {sectionData: {}, favoriteItems: []}
    m.livePreviewGroup = {}
    m.currentSectionKey = "movies"
    m.sectionScope = "fixture"
    m.activeFilterCatObj = {id: "all"}
    m.favoriteItems = []
    m.sectionTitleLabel = {}
    m.sectionSubtitleLabel = {}
    m.itemsHeaderLabel = {}
    m.itemsPageLabel = {}
    m.detailTitleLabel = {}
    m.detailBodyLabel = {}
    m.posterGridContainer = {}
    m.channelGridContainer = {}
    m.posterSlots = [{},{},{},{},{},{},{},{}]
    m.itemSlots = [{},{},{},{},{},{},{},{}]
    m.catIndex = 0
    m.catOffset = 0
    m.itemPage = 63
    m.gridRow = 0
    m.gridCol = 2
    m.focusZone = "grid"
    items = []
    for i = 1 to 1024
        items.Push({id: i.ToStr(), title: "Item " + i.ToStr(), itemType: "movie", iconUrl: "https://example.test/poster.jpg", categoryId: "1"})
    end for
    m.top.sectionData = {section: "movies", scopeKey: "fixture", categories: [{id: "all", name: "Todos"}, {id: "1", name: "Cinema"}], items: items}
    onSectionDataChanged()
    check(m.itemPage = 63 and m.gridRow = 0 and m.gridCol = 2, "catalog refresh preserves page and selected slot in same scope")
    check(m.visibleItems.Count() = 4 and m.visibleItems[0].id = "253", "real renderGrid exposes four larger posters beyond first 200")
    check(m.posterSlots[0].iconUri <> "" and m.posterSlots.Count() = 8, "poster slots are reused; only current page receives image URIs")
    m.itemPage = 255
    renderGrid()
    check(m.visibleItems[3].id = "1024", "last logical item is accessible")
    m.top.sectionData.scopeKey = "other_account"
    onSectionDataChanged()
    check(m.itemPage = 0, "account change resets previous account position")
    m.filteredItems = []
    renderGrid()
    check(not m.posterSlots[0].visible and m.posterSlots[0].iconUri = "", "empty page releases hidden poster URI")
    m.currentSectionKey = "live"
    syncGridModeDimensions()
    check(m.gridColsCount = 1 and m.gridRowsCount = 8, "live TV uses a vertical channel list")
    print "GRID REGRESSIONS COMPLETE"
end sub
"""

EPG = """
sub main()
    check(ParseShortEpg({}).Count() = 0 and ParseShortEpg({epg_listings: []}).Count() = 0, "missing and empty EPG are valid empty states")
    data = EpgPresentation([], 1000)
    check(data.progress = -1 and data.currentTitle = "Programação não informada", "no EPG needs no fabricated program/progress")
    data = EpgPresentation([{title: "Now", start: 900, finish: 1100}, {title: "Later", start: 1100, finish: 1300}], 1000)
    check(data.currentTitle = "Now" and data.progress = 0.5 and Instr(1, data.nextTitle, "Later") = 1, "current/next/progress use valid timestamp intervals")
    check(EpgPresentation([{title: "Bad", start: 0, finish: 0}], 1000).progress = -1, "invalid timestamps do not invent progress")
    parsed = ParseShortEpg({epg_listings: [{title: "News program", start_timestamp: "900", stop_timestamp: "1100"}]})
    check(parsed.Count() = 1 and parsed[0].title = "News program", "plain EPG metadata reaches parser output")
    print "SKIP: native roByteArray base64 decoder requires Roku runtime"
    check(EpgValidUtf8([78, 101, 119, 115]) and EpgValidUtf8([78, 111, 116, 195, 173, 99, 105, 97, 115]), "EPG accepts valid ASCII and UTF-8 title bytes")
    check(not EpgValidUtf8([53, 236, 44]) and not EpgValidUtf8([237, 160, 128]), "plain words misread as base64 and invalid UTF-8 retain original text")
    print "EPG REGRESSIONS COMPLETE"
end sub
"""

DEBOUNCE = """
sub renderLiveEpg()
end sub
sub main()
    m.top = {
        visible: true, focusedLiveId: "", label: {},
        findNode: function(id as string) as object
            return m.label
        end function
    }
    m.currentSectionKey = "live"
    m.epgDebounce = {}
    m.epgRefresh = {}
    for i = 1 to 100
        scheduleLiveSelection({id: i.ToStr(), streamId: i, itemType: "live"})
    end for
    check(m.top.liveFocusRequest = invalid and m.epgDebounce.control = "start", "100 rapid D-pad selections restart timer without starting streams")
    onEpgDebounceFired()
    check(m.top.liveFocusRequest.item.id = "100", "debounce emits only stable final selection")
    m.top.visible = false
    m.top.liveFocusRequest = invalid
    onEpgDebounceFired()
    check(m.top.liveFocusRequest = invalid, "hidden live view cannot start preview")
    suspendPreview()
    check(m.epgDebounce.control = "stop" and m.epgRefresh.control = "stop", "leaving live TV stops selection and EPG timers")
    print "DEBOUNCE REGRESSIONS COMPLETE"
end sub
"""

PREVIEW = """
sub main()
    m.top = {previewMode: true, playbackRequest: {id: "1", title: "Channel", itemType: "live", initialPositionSecs: 0}}
    m.currentRequest = m.top.playbackRequest
    m.rokuVideo = {
        state: "playing", control: "play", errorCode: -1, errorMsg: "Synthetic decoder failure", focusCalls: 0,
        setFocus: sub(value as boolean)
            m.focusCalls = m.focusCalls + 1
        end sub
    }
    m.osdOverlay = {}
    m.errorOverlay = {}
    m.osdSubtitleLabel = {}
    m.openWatchdogTimer = {}
    m.progressSaveTimer = {}
    m.candidates = [{url: "https://example.test/fixture.m3u8", streamFormat: "hls", isLive: true}]
    onPreviewModeChanged()
    startCandidateStream(0)
    check(m.rokuVideo.width = 720 and m.rokuVideo.focusCalls = 0, "preview uses same Video without stealing section focus")
    m.rokuVideo.content.title = "Retained content marker"
    m.top.previewMode = false
    onPreviewModeChanged()
    check(m.rokuVideo.width = 1920 and m.rokuVideo.content.title = "Retained content marker" and m.rokuVideo.control = "play", "promotion resizes existing stream without replacing content")
    m.top.previewMode = true
    m.rokuVideo.state = "error"
    onVideoStateChanged()
    check(not m.errorOverlay.visible and m.top.previewStatus.state = "error", "preview decoder failure stays inline")
    check(m.top.playerClosed = invalid, "preview failure cannot navigate away from channel browser")
    m.top.visible = false
    m.top.previewMode = false
    m.top.previewStatus = {state: "unchanged"}
    onVideoStateChanged()
    check(m.top.previewStatus.state = "unchanged" and not m.errorOverlay.visible, "late video event after leaving view cannot steal focus or show modal")
    print "PREVIEW REGRESSIONS COMPLETE"
end sub
"""

REQUESTS = """
sub openMediaItem(item as object, asPreview = false as boolean)
    m.lastPreview = item.id
end sub
sub processNextXtreamQueueItem()
end sub
sub renderLiveEpg()
    m.epgRenderCalls = m.epgRenderCalls + 1
end sub
sub main()
    m.currentAccount = {isAuthenticated: true, serverUrl: "https://example.test", username: "syntheticUser", password: "syntheticPassword"}
    m.sectionScreen = {}
    m.activeView = "section"
    m.activeSourceMode = "xtream"
    m.currentSectionKey = "live"
    m.xtreamQueue = []
    m.activeXtreamOp = {reqType: "auth", catId: "all", targetId: 0}
    for i = 1 to 100
        m.sectionScreen.liveFocusRequest = {item: {id: i.ToStr(), streamId: i}, refreshOnly: false}
        onLiveFocusRequest()
    end for
    check(m.xtreamQueue.Count() = 1 and m.xtreamQueue[0].targetId = 100, "EPG requests coalesce behind shared Xtream queue")
    m.sectionScreen.liveFocusRequest = {item: {id: "100", streamId: 100}, refreshOnly: true}
    m.lastPreview = ""
    onLiveFocusRequest()
    check(m.lastPreview = "", "EPG refresh never restarts stream")
    m.epgRenderCalls = 0
    m.liveEpgEntries = []
    m.top = {focusedLiveId: "100", epgData: {id: "99", epg: [{title: "Old"}]}}
    onEpgDataChanged()
    check(m.epgRenderCalls = 0 and m.liveEpgEntries.Count() = 0, "late EPG for old channel ignored")
    m.top.epgData.id = "100"
    onEpgDataChanged()
    check(m.epgRenderCalls = 1, "current channel EPG reaches view")
    m.storageBootstrapped = true
    m.xtreamOperationClock = invalid
    m.xtreamTask = {}
    m.activeXtreamToken = 123
    m.activeXtreamOp = {reqType: "live_streams", catId: "all"}
    onXtreamWatchdogFired()
    check(m.xtreamTask.control = "STOP" and m.xtreamTask.response.requestToken = 123 and not m.xtreamTask.response.isSuccess, "watchdog terminates hung request with correlated failure response")
    print "REQUESTS REGRESSIONS COMPLETE"
end sub
"""

REGISTRY = """
function GetRegistrySection(name as string) as object
    if name = "jessflix_auth_v1" then return m.authReg
    return m.favReg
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
function LoadSavedM3uPlaylists() as object
    return []
end function
function LoadContinueWatchingList(scope as string) as object
    return []
end function
function GetSafeDeviceInfoSummary() as object
    return {}
end function
sub main()
    m.authReg = fakeRegistry({server_url: "https://example.test", username: "syntheticUser", password: "syntheticPassword", active_source_mode: "m3u", active_m3u_url: "https://example.test/huge.m3u"})
    m.favReg = fakeRegistry({})
    m.top = {requestPayload: {op: "bootstrap"}}
    executeStorageOperation()
    check(m.top.response.activeSourceMode = "xtream" and m.top.response.credentials.hasCredentials, "actual Registry/StorageTask bootstrap restores saved Xtream ahead of M3U")
    check(m.authReg.writes = 0 and m.top.response.credentials.password = "syntheticPassword", "Registry bootstrap preserves existing credentials without writes")
    favorites = []
    for i = 1 to 300
        favorites.Push({id: i.ToStr(), itemType: "movie", title: "Not persisted", streamUrl: "https://example.test/movie/syntheticUser/syntheticPassword/1.mp4"})
    end for
    check(SaveFavoritesList("xt_fixture", favorites), "compact favorite references persist")
    loaded = LoadFavoritesList("xt_fixture")
    check(loaded.Count() = 300 and loaded[299].id = "300", "favorites are not silently truncated at 60")
    raw = m.favReg.values[BuildFavoritesRegistryKey("xt_fixture")]
    check(Instr(1, raw, "syntheticUser") = 0 and Instr(1, raw, "http") = 0, "Registry favorite records contain IDs/types, not stream credentials")
    refs = DecodeFavoriteRefs(["m:1", "l:1", "s:1"])
    check(refs.Count() = 3 and refs[1].itemType = "live", "same ID in three media types survives compact roundtrip")
    legacy = DecodeFavoriteRefs([{id: "9", itemType: "movie", title: "Legacy"}])
    check(legacy[0].title = "Legacy", "legacy favorite records remain readable")
    visible = CatalogResolvePersonalItems(DecodeFavoriteRefs(["m:1"]), [], [{id: "1", itemType: "movie", categoryId: "1", title: "Hydrated"}], [], [], [{id: "1", name: "Cinema"}], [])
    check(visible.Count() = 1 and visible[0].title = "Hydrated", "compact favorite references hydrate from full synchronized metadata")
    print "REGISTRY REGRESSIONS COMPLETE"
end sub
"""

STORAGE_QUEUE = """
sub queuePersonalProjection()
end sub
sub syncInMemoryPersistenceToScreens()
end sub
sub refreshHomeDynamicData()
end sub
sub main()
    m.storageQueue = []
    m.storageTask = {state: "STOP"}
    m.isStorageTaskBusy = false
    m.storageRequestCounter = 0
    m.scopeKey = "fixture"
    m.settingsScreen = {}
    m.diagnosticOverlay = invalid
    dispatchStorageAction({op: "toggle_favorite", item: {id: "1"}})
    m.storageTask.state = "RUN"
    dispatchStorageAction({op: "toggle_favorite", item: {id: "2"}})
    check(m.storageQueue.Count() = 1 and m.storageTask.requestPayload.item.id = "1", "rapid favorites queue without stopping Registry writer")
    m.storageTask.response = {requestToken: 99, op: "toggle_favorite", scopeKey: "fixture", isSuccess: true, favorites: []}
    onStorageTaskResponse()
    check(m.isStorageTaskBusy, "stale Registry response cannot release current writer")
    m.storageTask.response.requestToken = 1
    onStorageTaskResponse()
    check(not m.isStorageTaskBusy and m.storageQueue.Count() = 1, "Registry response waits for Task DONE before next write")
    m.storageTask.state = "DONE"
    onStorageTaskStateChanged()
    check(m.storageTask.requestPayload.item.id = "2" and m.activeStorageToken = 2, "next Registry write resumes after DONE")
    m.storageTask.response.requestToken = 2
    onStorageTaskResponse()
    check(not m.isStorageTaskBusy and m.storageQueue.Count() = 0, "queued Registry writes complete")
    print "STORAGE_QUEUE REGRESSIONS COMPLETE"
end sub
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--brs", required=True)
    parser.add_argument("--quick", action="store_true")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="jessflix-experience-") as temp:
        directory = Path(temp)
        scene = functions("components/MainScene.brs", [
            "buildUnifiedSearchIndex", "buildSectionPayload", "refreshHomeDynamicData",
            "buildHomeAccountSnapshot", "updateBootstrapState", "ensureCatalogViews",
        ])
        reset = SCENE_SETUP[:SCENE_SETUP.index("sub bootstrapAccount")]
        library = LIBRARY
        if args.quick:
            library = library.replace("15000", "1536").replace("5000", "512").replace("4999", "511")
        run(args.brs, "library", ASSERT + COMMON + scene + reset + library, directory)
        grid = functions("components/screens/SectionPreviewScreen.brs", [
            "onSectionDataChanged", "recomputeFilteredItems", "syncGridModeDimensions",
            "isPosterModeSection", "clampGridFocusAfterChange", "renderGrid",
        ])
        run(args.brs, "grid", ASSERT + COMMON + grid + GRID, directory)
        run(args.brs, "epg", ASSERT + COMMON + EPG, directory)
        debounce = functions("components/screens/SectionPreviewScreen.brs", [
            "scheduleLiveSelection", "onEpgDebounceFired", "suspendPreview",
        ])
        run(args.brs, "debounce", ASSERT + COMMON + debounce + DEBOUNCE, directory)
        preview = functions("components/screens/VideoPlayerScreen.brs", [
            "onPreviewModeChanged", "startCandidateStream", "normalizeRokuStreamFormat",
            "onVideoStateChanged", "handlePlaybackError",
        ])
        run(args.brs, "preview", ASSERT + COMMON + preview + PREVIEW, directory)
        requests = functions("components/MainScene.brs", ["onLiveFocusRequest", "queueXtreamRequest", "onXtreamWatchdogFired"])
        requests += functions("components/screens/SectionPreviewScreen.brs", ["onEpgDataChanged"])
        run(args.brs, "requests", ASSERT + COMMON + requests + REQUESTS, directory)
        registry = functions("source/services/RegistryService.brs", [
            "LoadXtreamCredentials", "LoadActiveSourceConfig", "LoadFavoritesList",
            "SaveFavoritesList", "BuildFavoritesRegistryKey", "LoadCategoryVisibility",
        ])
        registry += functions("components/tasks/StorageTask.brs", ["executeStorageOperation"])
        run(args.brs, "registry", ASSERT + COMMON + registry + REGISTRY, directory)
        storage_queue = functions("components/MainScene.brs", [
            "dispatchStorageAction", "processNextStorageQueueItem",
            "onStorageTaskStateChanged", "onStorageTaskResponse", "processCatalogQueue",
        ])
        run(args.brs, "storage_queue", ASSERT + COMMON + storage_queue + STORAGE_QUEUE, directory)
    root = ET.parse(ROOT / "components/screens/VideoPlayerScreen.xml").getroot()
    assert len(root.findall(".//Video")) == 1
    assert not ET.parse(ROOT / "components/screens/SectionPreviewScreen.xml").getroot().findall(".//Video")
    print("PASS: XML confirms one shared Video node for preview/fullscreen")


if __name__ == "__main__":
    main()
