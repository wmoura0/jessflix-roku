#!/usr/bin/env python3
"""Run real BrightScript functions with mocked Task/focus boundaries (no Roku).

Usage: python3 scripts/test_cloud_regressions.py --brs /path/to/node_modules/.bin/brs
Install the test interpreter outside the checkout, for example:
  npm install --prefix /tmp/jessflix-tests --ignore-scripts brs@0.45.0
The harness extracts current production functions without rewriting their bodies.
It models both orderings of response/state notifications, not Roku's renderer.
"""
import argparse
import re
import subprocess
import tempfile
from pathlib import Path
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def functions(file, names):
    names = list(names)
    if "navigateToView" in names and "navCheckpoint" not in names: names.append("navCheckpoint")
    if file == "components/MainScene.brs":
        if any(n in names for n in ["onSearchPageRequest", "onSectionPageRequest", "onSectionCategorySelected"]) and "ensureDiskTypes" not in names: names.append("ensureDiskTypes")
        if "onCatalogResponse" in names and "diskCategoryPending" not in names: names.append("diskCategoryPending")
        if "onXtreamTaskResponse" in names and "seedDiskHome" not in names: names.append("seedDiskHome")
        if any(n in names for n in ["seedDiskHome", "onSectionPageRequest", "onSearchPageRequest", "ensureDiskTypes"]) and "ensureDiskCategory" not in names: names.append("ensureDiskCategory")
    if file == "components/MainScene.brs":
        if any(n in names for n in ["onXtreamTaskResponse", "onCatalogResponse"]) and "resumePendingSectionPage" not in names: names.append("resumePendingSectionPage")
        if "navigateToView" in names and "onSectionPageRequest" not in names: names.append("onSectionPageRequest")
        if any(n in names for n in ["resumePendingSectionPage", "onSectionPageRequest"]) and "queueCatalogQuery" not in names: names.append("queueCatalogQuery")
        if "onSectionPageRequest" in names and "ensureDiskTypes" not in names: names.append("ensureDiskTypes")
        if "ensureDiskTypes" in names and "ensureDiskCategory" not in names: names.append("ensureDiskCategory")
        if "onCatalogResponse" in names and "seedDiskHome" not in names: names.append("seedDiskHome")
        if "seedDiskHome" in names and "ensureDiskCategory" not in names: names.append("ensureDiskCategory")
    if file == "source/services/DiskCatalog.brs" and any(n in names for n in ["DiskQuery", "DiskQuickPage", "DiskDecorateStore"]):
        if "DiskReadJson" not in names: names.append("DiskReadJson")
    if file == "components/MainScene.brs" and any(n in names for n in ["processCatalogQueue","onSectionPageRequest"]) and "catalogPageManifests" not in names:
        names.append("catalogPageManifests")
    if file == "source/services/DiskCatalog.brs" and "DiskQuery" in names and "DiskResolvePage" not in names:
        names.append("DiskResolvePage")
        names.append("DiskRangePage")
        names.append("DiskResolveLocal")
        names.append("DiskFavoritePath")
    if file == "components/MainScene.brs" and "navigateToView" in names and "updateFigmaChrome" not in names:
        names.append("updateFigmaChrome")
    if file == "components/screens/DetailScreen.brs" and "onDetailedInfoChanged" in names and "onAutoPlayMovieChanged" not in names:
        names.append("onAutoPlayMovieChanged")
    if file == "components/MainScene.brs" and "onScreenNavigateBack" in names and "onGlobalSidebarRequested" not in names:
        names.append("onGlobalSidebarRequested")
    if file == "components/MainScene.brs":
        if any(n in names for n in ["navigateToView","onSectionPageRequest"]) and "prioritizeInteractiveCategory" not in names: names.append("prioritizeInteractiveCategory")
        if "onSearchPageRequest" in names and "ensureSearchIndexes" not in names: names.append("ensureSearchIndexes")
        if any(n in names for n in ["processCatalogQueue","onSearchPageRequest"]):
            for n in ["searchIndexPending","searchIndexFailed"]:
                if n not in names:names.append(n)
    if file == "source/services/DiskCatalog.brs":
        if any(n in names for n in ["DiskQuery","DiskResolveLocal","DiskSearchPage"]) and "SearchNormalize" not in names:names.append("SearchNormalize")
    source = (ROOT / file).read_text()
    result = []
    for name in names:
        match = re.search(
            rf"(?im)^(sub|function) {name}\(.*?^end (?:sub|function)\s*$",
            source, re.S | re.M,
        )
        if not match:
            raise AssertionError(f"Missing production function: {name}")
        result.append(match.group())
    return "\n".join(result) + "\n"


ASSERT = """
sub check(ok as boolean, label as string)
    if not ok then
        print "FAIL: " + label
        stop
    end if
    print "PASS: " + label
end sub
"""

def brs_common():
    # Native UTF-8 -> roByteArray remains a device boundary. The byte encoder
    # itself is production code and can run with ASCII fixture bytes off-device.
    urls = functions("source/utils/UrlSanitizer.brs", [
        "SanitizeUrl", "SanitizeErrorMessage", "NormalizeServerUrl", "NormalizeM3uUrl",
        "BuildAccountScopeKey", "BuildM3uScopeKey", "PercentEncodeBytes", "SanitizePlaybackMessage",
    ])
    return urls + """
function PercentEncodeComponent(value as dynamic) as string
    text = SafeToString(value, "")
    bytes = []
    for i = 1 to Len(text)
        bytes.Push(Asc(Mid(text, i, 1)))
    end for
    return PercentEncodeBytes(bytes)
end function
""" + "\n".join((ROOT / path).read_text() for path in [
        "source/utils/AppTheme.brs", "source/utils/FigmaUI.brs", "source/utils/PerfDiagnostics.brs", "source/models/CatalogModels.brs",
        "source/services/CatalogPolicy.brs", "source/services/NavigationIndex.brs",
    ])


SCENE_STUBS = """
' Execute the real worker projection synchronously at this test's Task boundary.
' Production dispatch is asynchronous; separate v1.5.1 tests cover its state protocol.
sub processCatalogQueue()
    m.catalogQueue = []
    if m.catalogDirty = true then
        m.testIndex = BuildNavigationIndex({revision: m.catalogRevision, scopeKey: m.scopeKey, live: m.liveStreams, movies: m.vodStreams, series: m.seriesList, liveCategories: m.liveCategories, vodCategories: m.vodCategories, seriesCategories: m.seriesCategories, hidden: {}, favorites: m.favoritesList, progress: m.continueWatchingList})
        m.catalogViews = NavigationSummary(m.testIndex)
        m.catalogDirty = false
        m.homeRevision = m.homeRevision + 1
    end if
end sub
sub queuePersonalProjection()
end sub
sub refreshOpenSectionIfVisible()
end sub
sub syncInMemoryPersistenceToScreens()
end sub
sub dispatchStorageAction(payload as object)
    m.storageWrites = m.storageWrites + 1
end sub
sub navigateToView(viewName as string, pushCurrent = true as boolean)
    m.activeView = viewName
end sub
"""

SCENE_SETUP = """
sub resetScene()
    m.catalogViews = invalid
    m.catalogTask = {state: "DONE"}
    m.catalogQueue = []
    m.catalogBusy = false
    m.catalogRevision = 0
    m.catalogDirty = false
    m.homeRevision = 0
    m.appliedHomeRevision = -1
    m.navigationEpoch = 0
    m.hiddenCategories = {}
    m.currentAccount = {isAuthenticated: false, isAuthorized: false, serverUrl: "", username: "", password: ""}
    m.xtreamTask = {state: "STOP", response: invalid, control: "STOP"}
    m.m3uTask = {control: "STOP"}
    m.storageTask = {}
    m.loginScreen = {m3uUrl: ""}
    m.homeScreen = {}
    m.sectionScreen = {}
    m.settingsScreen = {}
    m.diagnosticOverlay = invalid
    m.requestCounter = 100
    m.activeXtreamToken = 0
    m.activeM3uToken = 0
    m.xtreamQueue = []
    m.isXtreamTaskBusy = false
    m.activeXtreamOp = invalid
    m.xtreamPipelineActive = false
    m.isCatalogLoading = false
    m.catalogErrorMessage = ""
    m.activeSourceMode = "none"
    m.activeM3uUrl = ""
    m.activeM3uName = "Saved playlist"
    m.pendingM3uUrl = ""
    m.pendingM3uName = ""
    m.pendingServerUrl = ""
    m.pendingUsername = ""
    m.pendingPassword = ""
    m.rememberPending = true
    m.scopeKey = "unconfigured_scope"
    m.liveCategories = []
    m.vodCategories = []
    m.seriesCategories = []
    m.liveStreams = []
    m.vodStreams = []
    m.seriesList = []
    m.favoritesList = []
    m.continueWatchingList = []
    m.savedPlaylists = []
    m.deviceInfoSummary = {}
    m.splashFinished = false
    m.storageBootstrapped = false
    m.startupTransitionDone = false
    m.pendingLaunchProvision = invalid
    m.activeView = "splash"
    m.syncOutcomes = {}
    m.bootstrapState = "RESTORING_CREDENTIALS"
    m.storageWrites = 0
end sub

sub bootstrapAccount()
    resetScene()
    m.storageTask.response = {
        op: "bootstrap", activeSourceMode: "m3u",
        activeM3uUrl: "https://example.test/huge.m3u",
        credentials: {
            hasCredentials: true, serverUrl: "https://example.test",
            username: "syntheticUser", password: "syntheticPassword",
            scopeKey: "synthetic_scope"
        }
    }
    onStorageTaskResponse()
    check(m.activeSourceMode = "xtream", "Xtream credentials take priority over saved M3U")
    check(not m.currentAccount.isAuthenticated, "restored credentials are not a successful authentication")
    m.splashFinished = true
    tryCompleteStartupTransition()
    check(m.xtreamTask.requestType = "auth" and m.m3uTask.control = "STOP", "startup dispatches only Xtream")
end sub

sub authenticate()
    m.xtreamTask.state = "RUN"
    m.xtreamTask.response = {
        requestToken: m.activeXtreamToken, requestType: "auth", isSuccess: true,
        account: {isAuthorized: true, serverUrl: "https://example.test", username: "syntheticUser"}
    }
    onXtreamTaskResponse()
    check(m.currentAccount.isAuthenticated and m.isCatalogLoading, "authentication does not claim loaded catalog")
    check(m.xtreamTask.requestType = "auth" and m.xtreamQueue.Count() = 4, "response while RUN cannot dispatch next request")
    check(m.storageWrites = 0, "startup authentication does not rewrite Registry credentials")
    m.xtreamTask.state = "DONE"
    onXtreamTaskStateChanged()
    check(m.xtreamTask.requestType = "live_categories" and m.isXtreamTaskBusy, "DONE resumes queued catalog request")
end sub

sub deliverCatalog(failLast as boolean, doneFirst as boolean)
    expectedTypes = ["live_categories", "vod_categories", "series_categories", "live_streams"]
    for i = 0 to 3
        reqType = expectedTypes[i]
        check(m.xtreamTask.requestType = reqType, "sequential dispatch " + reqType)
        m.xtreamTask.state = "RUN"
        if doneFirst then
            m.xtreamTask.state = "DONE"
            onXtreamTaskStateChanged()
            check(m.isXtreamTaskBusy, "DONE waits for response consumption")
        end if
        resp = {requestToken: m.activeXtreamToken, requestType: reqType, isSuccess: true, categoryId: "all"}
        if i < 3 then
            resp.categories = [{id: "1", name: "Test category"}]
        else if reqType = "series_list" then
            resp.items = [{id: "3", title: "Test series"}]
        else
            resp.items = [{streamId: 1, title: "Test stream", containerExtension: "mp4"}]
        end if
        if failLast and i = 2 then
            resp.isSuccess = false
            resp.message = "Failure https://example.test/player_api.php?username=syntheticUser&password=syntheticPassword&token=syntheticToken"
        end if
        m.xtreamTask.response = resp
        onXtreamTaskResponse()
        if not doneFirst then
            check(not m.isXtreamTaskBusy, "response releases semaphore before DONE")
            m.xtreamTask.state = "DONE"
            onXtreamTaskStateChanged()
        end if
    end for
    check(not m.isCatalogLoading and not m.homeScreen.accountInfo.isLoading, "final loading=false reaches Home snapshot")
    check(m.homeScreen.accountInfo.liveCount = 1 and m.homeScreen.accountInfo.vodCount = 0, "valid Xtream items reach Home")
    check(m.homeScreen.homeModel.recentMovies.Count() = 0 and m.vodStreams.Count() = 0, "bootstrap does not materialize VOD")
    if failLast then
        check(m.catalogErrorMessage <> "" and m.seriesList.Count() = 0, "last request failure preserved without erasing successful catalog")
    else
        check(m.homeScreen.homeModel.recentSeries.Count() = 0 and m.catalogErrorMessage = "", "series success delivered")
        check(m.homeScreen.accountInfo.bootstrapState = "READY", "automatic sync reaches READY")
    end if
end sub

sub main()
    bootstrapAccount()
    authenticate()
    savedRequestId = m.activeXtreamToken
    m.xtreamTask.response = {requestToken: savedRequestId - 1}
    onXtreamTaskResponse()
    check(m.isXtreamTaskBusy and m.activeXtreamToken = savedRequestId, "stale request cannot release active semaphore")
    m.xtreamTask.response = {}
    onXtreamTaskResponse()
    check(m.isXtreamTaskBusy, "response without request ID is ignored")
    deliverCatalog(false, false)

    bootstrapAccount()
    authenticate()
    deliverCatalog(true, true)

    for scenario = 0 to 1
        bootstrapAccount()
        authenticate()
        for i = 0 to 3
            m.xtreamTask.state = "RUN"
            resp = {
                requestToken: m.activeXtreamToken, requestType: m.xtreamTask.requestType,
                isSuccess: true, categoryId: "all", categories: [], items: []
            }
            if scenario = 1 and i = 0 then
                resp.isSuccess = false
                resp.message = "Category unavailable"
            end if
            m.xtreamTask.response = resp
            onXtreamTaskResponse()
            m.xtreamTask.state = "DONE"
            onXtreamTaskStateChanged()
        end for
        check(not m.homeScreen.accountInfo.isLoading and m.catalogErrorMessage <> "", "empty catalog ends with visible error")
        check(m.liveStreams.Count() = 0 and m.vodStreams.Count() = 0 and m.seriesList.Count() = 0 and not m.homeScreen.accountInfo.isDemoMode, "no demo fallback for empty or failed catalog")
        if scenario = 1 then check(m.catalogErrorMessage = "Category unavailable", "later empty successes do not erase first category failure")
    end for

    bootstrapAccount()
    authenticate()
    m.xtreamTask.state = "RUN"
    startXtreamAuthValidation("https://new.example.test", "newSyntheticUser", "newSyntheticPassword", false)
    m.xtreamTask.response = {requestToken: m.activeXtreamToken, requestType: "live_categories", isSuccess: false}
    onXtreamTaskResponse()
    m.xtreamTask.state = "DONE"
    onXtreamTaskStateChanged()
    check(m.xtreamTask.requestType = "auth" and m.xtreamTask.password = "newSyntheticPassword", "replacement auth waits for old Task and uses requested credentials")
    m.xtreamTask.response = {
        requestToken: m.activeXtreamToken, requestType: "auth", isSuccess: true,
        account: {isAuthorized: true, serverUrl: "https://new.example.test", username: "newSyntheticUser"}
    }
    m.xtreamTask.state = "RUN"
    onXtreamTaskResponse()
    check(m.currentAccount.password = "newSyntheticPassword", "validated credentials are not mixed with previous password")

    startM3uLoad("Explicit playlist", "https://example.test/manual.m3u")
    onXtreamTaskStateChanged()
    check(m.isCatalogLoading and m.m3uTask.control = "RUN", "obsolete Xtream completion cannot stop explicit M3U loading")

    resetScene()
    m.currentAccount = {isAuthenticated: false, serverUrl: "https://example.test", username: "syntheticUser", password: "syntheticPassword"}
    m.activeSourceMode = "xtream"
    m.pendingM3uUrl = "https://example.test/huge.m3u"
    retryActiveCatalogLoad()
    check(m.xtreamTask.requestType = "auth" and m.m3uTask.control = "STOP", "retry prioritizes Xtream over stale pending M3U")
    m.xtreamTask.state = "RUN"
    m.xtreamTask.response = {requestToken: m.activeXtreamToken, requestType: "auth", isSuccess: false, message: "Account unavailable"}
    onXtreamTaskResponse()
    m.xtreamTask.state = "DONE"
    onXtreamTaskStateChanged()
    check(not buildHomeAccountSnapshot().isLoading and m.catalogErrorMessage <> "", "auth failure ends loading in model while hidden Home stays deferred")

    m.xtreamTask.state = "DONE"
    m.activeView = "section"
    queueXtreamRequest("live_streams", "42", 0, false)
    m.xtreamTask.state = "RUN"
    m.xtreamTask.response = {requestToken: m.activeXtreamToken, requestType: "live_streams", isSuccess: false, message: "Timeout"}
    onXtreamTaskResponse()
    check(m.sectionScreen.categoryContent.categoryId = "42" and not m.sectionScreen.categoryContent.isLoading, "category failure without categoryId releases correct section spinner")
    m.xtreamTask.state = "DONE"
    onXtreamTaskStateChanged()
    queueXtreamRequest("live_categories", "all", 0, false)
    m.xtreamTask.state = "RUN"
    savedRequestId = m.activeXtreamToken
    clearAllActiveSessionState()
    m.xtreamTask.response = {requestToken: savedRequestId, requestType: "live_categories", isSuccess: true, categories: []}
    onXtreamTaskResponse()
    check(m.activeSourceMode = "none" and m.liveCategories.Count() = 0 and not m.isCatalogLoading, "late response cannot resurrect cleared session")
    print "SCENE REGRESSIONS COMPLETE"
end sub
"""

FOCUS_TEST = """
function focusNode() as object
    return {
        focused: false, calls: 0,
        setFocus: sub(value as boolean)
            m.focused = value
            m.calls = m.calls + 1
        end sub,
        hasFocus: function() as boolean
            return m.focused
        end function
    }
end function
sub refreshDiagnosticPanel()
    m.showingLanGuide = false
end sub
sub showLanTransferGuide()
    m.showingLanGuide = true
end sub
sub main()
    m.top = {
        chain: false,
        isInFocusChain: function() as boolean
            return m.chain
        end function
    }
    m.btnBack = focusNode()
    m.options = [focusNode(), focusNode(), focusNode(), focusNode(), focusNode(), focusNode()]
    m.focusIndex = 0
    m.showingLanGuide = false
    m.confirmClearPending = false
    m.feedbackBannerLabel = {}
    updateVisualFocus()
    check(m.options[0].calls = 0, "background visual update cannot steal focus")
    restoreFocus()
    check(m.options[0].focused, "entry explicitly focuses first focusable option")
    m.top.chain = true
    for i = 1 to 5
        check(onKeyEvent("down", true), "down consumed")
        check(m.focusIndex = i and m.options[i].focused and m.options[i].isFocused, "actual and visual focus reach option " + i.ToStr())
    end for
    onKeyEvent("OK", true)
    check(m.top.settingsAction.action = "exit_app", "sixth option emits exit_app")
    restoreFocus()
    check(m.focusIndex = 5 and m.options[5].focused, "modal return restores exit selection")
    for i = 4 to -1 step -1
        onKeyEvent("up", true)
        check(m.focusIndex = i, "up reaches selection " + i.ToStr())
    end for
    check(m.btnBack.focused, "back card receives actual focus")
    onKeyEvent("down", false)
    check(m.focusIndex = -1, "key release does not move focus")
    onKeyEvent("back", true)
    check(m.top.navigateBack, "back navigation preserved")
    print "FOCUS REGRESSIONS COMPLETE"
end sub
"""

TASK_TEST = """
function ReadTempSessionCache(key as string) as dynamic
    return invalid
end function
sub WriteTempSessionCache(key as string, value as object)
end sub
function PerformHttpGetWithRedirects(url as string, timeout as integer) as object
    return {isOk: true, httpCode: 200, contentType: "application/json", body: m.testBody}
end function
function InspectHttpResponsePayload(body as string, code as integer, contentType as string, extra as string, count as integer, label as string) as object
    return {isHtml: false}
end function
sub main()
    m.top = {
        requestToken: 42, requestType: "live_streams", serverUrl: "https://example.test",
        username: "syntheticUser", password: "syntheticPassword", categoryId: "all",
        targetId: 0, forceRefresh: true, timeoutMs: 10000
    }
    for each reqType in ["live_categories", "vod_categories", "series_categories", "live_streams"]
        m.top.requestType = reqType
        m.testBody = "{}"
        executeXtreamRequest()
        check(not m.top.response.isSuccess and m.top.response.requestToken = 42, "HTTP 200 object rejected for " + reqType)
        m.testBody = "[]"
        executeXtreamRequest()
        check(m.top.response.isSuccess, "valid empty array accepted for " + reqType)
    end for
    m.top.requestType = "live_streams"
    m.testBody = "[{""stream_id"":1,""name"":""Test channel"",""category_id"":""1""}]"
    executeXtreamRequest()
    check(m.top.response.isSuccess and m.top.response.items.Count() = 1, "valid stream JSON reaches Task response")
    raw = []
    for i = 1 to 5000
        raw.Push({stream_id: i, series_id: i, name: "Fixture " + i.ToStr(), category_id: "1"})
    end for
    for each kind in ["live_streams"]
        m.top.requestType = kind
        m.testBody = FormatJson(raw)
        executeXtreamRequest()
        check(m.top.response.items.Count() = 5000 and m.top.response.totalCount = 5000, "full 5000-item endpoint parsed " + kind)
        check(not m.top.response.isTruncated, "no application truncation " + kind)
    end for
    check(CatalogPage(m.top.response.items, 624, 8).Count() = 8, "last page beyond first 200 is available")
    check(CatalogSearch(m.top.response.items, "Fixture 4999").Count() = 1, "text search beyond item 200")
    print "TASK REGRESSIONS COMPLETE"
end sub
"""

HOME_TEST = """
sub main()
    m.top = {accountInfo: {activeSourceMode: "xtream", isLoading: true, liveCount: 0, vodCount: 0, seriesCount: 0}}
    m.headerBar = {}
    updateHeaderCounters()
    check(m.headerBar.isSyncing and m.headerBar.syncStatusText = "Sincronizando...", "Home shows syncing after auth, not waiting for list")
    m.top.accountInfo = {activeSourceMode: "xtream", isLoading: false, liveCount: 1, vodCount: 1, seriesCount: 1}
    updateHeaderCounters()
    check(not m.headerBar.isSyncing and Instr(1, m.headerBar.syncStatusText, "1 canais") > 0, "Home callback removes loading and displays received counts")
    m.top.accountInfo.errorMessage = "Catalog failure"
    updateHeaderCounters()
    check(m.headerBar.syncStatusText = "Atenção na conexão", "Home reports catalog error instead of demo fallback")
    print "HOME REGRESSIONS COMPLETE"
end sub
"""

MODAL_TEST = """
function buildSettingsStateSnapshot() as object
    return {}
end function
sub onScreenNavigateBack()
end sub
sub main()
    m.top = {exitApp: false}
    m.activeView = "settings"
    m.navigationEpoch = 0
    m.navTransitionBusy = false
    m.navStack = []
    m.homeScreen = {}
    m.sectionScreen = {callFunc: sub(name as string)
    end sub}
    m.loginScreen = {}
    m.detailScreen = {}
    m.searchScreen = {}
    m.videoPlayerScreen = {}
    m.splashScreen = {}
    m.diagnosticOverlay = {}
    m.settingsScreen = {
        callFunc: sub(name as string)
            m.restored = (name = "restoreFocus")
        end sub
    }
    m.exitModalGroup = {}
    m.btnExitCancel = focusNode()
    m.btnExitConfirm = focusNode()
    m.exitCancelBorder = {}
    m.exitCancelBg = {}
    m.exitCancelLabel = {}
    m.exitConfirmBorder = {}
    m.exitConfirmBg = {}
    m.exitConfirmLabel = {}
    showExitModal()
    check(m.isExitModalOpen and m.btnExitCancel.focused, "exit modal takes focus on cancel")
    check(onKeyEvent("down", true) and m.isExitModalOpen, "modal consumes D-pad without moving underlying settings")
    onKeyEvent("back", true)
    check(not m.isExitModalOpen and m.settingsScreen.restored, "cancel routes actual navigation through settings restoreFocus")
    check(not m.top.exitApp, "cancel does not exit")
    showExitModal()
    onKeyEvent("right", true)
    check(m.exitFocusIndex = 1 and m.btnExitConfirm.focused, "right focuses exit confirmation")
    onKeyEvent("left", true)
    check(m.exitFocusIndex = 0, "left returns to cancel")
    onKeyEvent("right", true)
    onKeyEvent("OK", true)
    check(m.top.exitApp, "confirmed exit reaches Scene exitApp field")
    print "MODAL REGRESSIONS COMPLETE"
end sub
"""


def run(brs, label, source, directory):
    file = directory / f"{label}.brs"
    file.write_text(source)
    result = subprocess.run([brs, str(file)], text=True, capture_output=True, cwd=directory)
    # The interpreter is not a substitute for the Roku compiler/runtime.
    for secret in ("syntheticUser", "syntheticPassword", "syntheticToken", "newSyntheticPassword"):
        assert secret not in result.stdout, f"Credential leaked in {label} stdout"
    print(result.stdout, end="")
    if result.returncode or "FAIL:" in result.stdout or "REGRESSIONS COMPLETE" not in result.stdout:
        raise AssertionError(f"{label} failed (exit {result.returncode}):\n{result.stderr}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--brs", required=True)
    parser.add_argument("--quick", action="store_true", help="512-item fixtures; full run uses 5000")
    args = parser.parse_args()
    settings = ET.parse(ROOT / "components/screens/SettingsScreen.xml").getroot()
    ids = ["btnBack", "optManageConnection", "optSyncCatalog", "optLanTransfer", "optClearTempCache", "optLogout", "optExitApp"]
    for node_id in ids:
        assert settings.find(f".//*[@id='{node_id}']").get("focusable") == "true"
    assert settings.find("./interface/function[@name='restoreFocus']") is not None
    print("PASS: all seven settings targets explicitly focusable; restoreFocus exported")
    common = brs_common()
    scene = functions("components/MainScene.brs", [
        "onStorageTaskResponse", "tryCompleteStartupTransition", "processNextStorageQueueItem",
        "buildCategoryLookupMap", "buildHomeAccountSnapshot", "refreshHomeDynamicData", "updateBootstrapState", "ensureCatalogViews",
        "nextXtreamToken", "nextM3uToken", "startM3uLoad", "startXtreamAuthValidation",
        "queueXtreamRequest", "processNextXtreamQueueItem", "onXtreamTaskStateChanged",
        "triggerXtreamRequest", "onXtreamTaskResponse", "retryActiveCatalogLoad", "hasUsableCatalogOrSource",
        "clearAllActiveSessionState", "markCatalogDirty",
    ])
    focus = functions("components/screens/SettingsScreen.brs", [
        "restoreFocus", "focusSelectedOption", "updateVisualFocus", "executeSelectedOption", "onKeyEvent",
    ])
    task = functions("components/tasks/XtreamApiTask.brs", ["executeXtreamRequest"])
    with tempfile.TemporaryDirectory(prefix="jessflix-regressions-") as temp:
        directory = Path(temp)
        run(args.brs, "scene", ASSERT + common + scene + SCENE_STUBS + SCENE_SETUP, directory)
        run(args.brs, "focus", ASSERT + focus + FOCUS_TEST, directory)
        policy_tests = """
sub main()
    cats = [{id: "1", name: "Cinema"}, {id: "2", name: "XXX | 18+"}, {id: "3", name: "Filmes", isAdult: true}]
    items = [{id: "1", title: "Adultos na sala", categoryId: "1", itemType: "movie"}, {id: "2", title: "Neutral title", categoryId: "2", itemType: "movie"}, {id: "3", title: "Unknown", categoryId: "99", itemType: "movie"}]
    visible = CatalogVisibleItems(items, cats)
    check(visible.Count() = 1 and visible[0].id = "1", "reliable category beats individual title; adult and unknown categories hidden")
    check(CatalogVisibleCategories(cats).Count() = 1, "adult category metadata hidden consistently")
    for each name in ["XXX", "Adult", "Adulto", "Adultos", "18+", "PORNO", "ERÓTICO"]
        check(IsAdultCategoryText(name), "adult pattern " + name)
    end for
    check(not IsAdultCategoryText("Adulthood") and not IsAdultCategoryText("Hot Wheels"), "avoid substring false positives")
    check(CatalogVisiblePersonalItems(items, [], cats, []).Count() = 1, "personal library uses same adult policy")
    recent = CatalogRecentItems([{id: "old", addedTimestamp: 2}, {id: "new", addedTimestamp: 9}, {id: "unknown"}], 2)
    check(recent.Count() = 2 and recent[0].id = "new", "bounded recent selection uses inclusion timestamp")
    check(CatalogRecentItems([{id: "first"}, {id: "second"}], 2)[0].id = "first", "missing timestamps retain server order")
    print "POLICY REGRESSIONS COMPLETE"
end sub
"""
        run(args.brs, "policy", ASSERT + common + policy_tests, directory)
        task_tests = TASK_TEST
        if args.quick:
            task_tests = task_tests.replace("5000", "512").replace("624", "63").replace("4999", "511")
        run(args.brs, "task", ASSERT + common + task + task_tests, directory)
        home = functions("components/screens/HomeScreen.brs", ["updateHeaderCounters"])
        run(args.brs, "home", ASSERT + common + home + HOME_TEST, directory)
        modal = functions("components/MainScene.brs", [
            "showExitModal", "hideExitModal", "updateExitModalFocus", "onKeyEvent",
            "navigateToView", "hideAllScreens", "navigationNode",
        ])
        modal = re.sub(r"(?ms)^sub navCheckpoint\(.*?^end sub", 'sub navCheckpoint(stage as string, destination as string)\nend sub', modal)
        focus_node = FOCUS_TEST[FOCUS_TEST.index("function focusNode"):FOCUS_TEST.index("sub refreshDiagnosticPanel")]
        run(args.brs, "modal", ASSERT + functions("source/models/CatalogModels.brs", ["SafeToString"]) + modal + focus_node + MODAL_TEST, directory)


if __name__ == "__main__":
    main()
