#!/usr/bin/env python3
"""Off-device stability stress; real Root handlers, mocked node/Task boundaries."""
import ast,re,tempfile,argparse
from pathlib import Path
import test_v151 as prior
from test_cloud_regressions import functions,run,ASSERT,brs_common,ROOT

STRESS='''
sub main()
    resetRoot()
    original = m.catalogViews.counts.live
    nodesBefore = m.nodeCreations
    for cycle = 1 to 100
        for each kind in ["live", "movies", "series"]
            openCatalogSection(kind, kind)
            onScreenNavigateBack(navEvent(m.sectionScreen))
            check(m.activeView = "home" and m.navStack.Count() = 0, "100-cycle section loop returns with empty stack")
        end for
        openCatalogSection("movies", "Movies")
        openMediaItem({id: "42", itemType: "movie", streamId: 42, containerExtension: "mp4"})
        onScreenNavigateBack(navEvent(m.detailScreen))
        onScreenNavigateBack(navEvent(m.sectionScreen))
        openCatalogSection("series", "Series")
        openMediaItem({id: "9", itemType: "series", seriesId: 9})
        m.detailScreen.playAction = {id: "92", streamId: 92, seriesId: "9", itemType: "series", containerExtension: "mkv"}
        onDetailPlayTriggered()
        m.videoPlayerScreen.closedSessionId = m.activePlaybackSession
        onPlayerClosed()
        onScreenNavigateBack(navEvent(m.detailScreen))
        onScreenNavigateBack(navEvent(m.sectionScreen))
        check(m.activeView = "home" and m.navStack.Count() = 0, "100-cycle detail/episode/player/back loop remains balanced")
        check(not m.isCatalogLoading and m.bootstrapState = "READY", "ready navigation never returns to syncing")
    end for
    check(m.scanCalls = 0 and m.liveStreams.Count() = 5000 and m.vodStreams.Count() = 5000 and m.seriesList.Count() = 5000, "15000 metadata items retained without full navigation scans")
    check(m.nodeCreations = nodesBefore, "visual node factory allocations remain fixed over 100 cycles")
    check(m.fullSyncStarts = 0 and m.catalogTask.request = invalid and m.xtreamQueue.Count() = 0, "ZERO auth/sync or projection rebuilds during navigation")
    m.catalogDirty = true
    refreshHomeDynamicData()
    check(not m.homeScreen.accountInfo.isLoading and m.catalogTask.request = invalid, "dirty local projection does not advertise network sync or start work from Home")
    processCatalogQueue()
    check(not m.catalogActiveOperation.DoesExist("live") and not m.catalogActiveOperation.DoesExist("movies"), "active correlation does not retain full catalog payload")
    m.catalogTask.state = "DONE"
    onCatalogStateChanged()
    check(m.catalogTask.request <> invalid and m.catalogBusy, "delayed DONE cannot erase an active successor request; response owns payload release")
    print "V152 STABILITY REGRESSIONS COMPLETE"
end sub
'''
def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);a=p.parse_args()
 source=(ROOT/'scripts/test_v151.py').read_text()
 names=ast.literal_eval(re.search(r'"root":\s*\(\s*functions\("components/MainScene.brs", (\[.*?\])\)',source,re.S)[1])
 names.append('onCatalogStateChanged')
 fixture=prior.ROOT_FIXTURE.replace('m.networkRequests = m.networkRequests + 1','m.networkRequests = m.networkRequests + 1\n    if kind = "auth" or Instr(1, kind, "categories") > 0 or kind = "live_streams" or kind = "vod_streams" or kind = "series_list" then m.fullSyncStarts = m.fullSyncStarts + 1').replace('m.networkRequests = 0','m.networkRequests = 0\n    m.fullSyncStarts = 0')
 text=ASSERT+prior.instrument(brs_common())+functions('components/MainScene.brs',names)+prior.NODE.replace('    return {', '    m.nodeCreations = SafeToInt(m.nodeCreations, 0) + 1\n    return {',1)+fixture+STRESS
 with tempfile.TemporaryDirectory() as tmp:run(a.brs,'stability',text.replace('__COUNT__','5000'),Path(tmp))
 # Registration never occurs in restoreFocus/navigation/key paths.
 for path in (ROOT/'components').rglob('*.brs'):
  body=path.read_text()
  for match in re.finditer(r'(?ms)^(?:sub|function) (\w+)\(.*?^end (?:sub|function)',body):
   if re.search(r'\.observeField\(',match[0]):
    dynamic_keyboard=path.name=='SearchScreen.brs' and match[1]=='openSearchKeyboardModal' and 'kbNode.observeField("text","onSearchDraftChanged")' in match[0] and 'm.activeSearchKeyboard.unobserveField("text")' in body
    assert match[1]=='init' or dynamic_keyboard,(path,match[1])
 print('PASS: screen observers stay in init; dynamic Keyboard observer has explicit teardown; no registration during 100-cycle navigation paths')
if __name__=='__main__':main()
