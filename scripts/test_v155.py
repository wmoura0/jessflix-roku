#!/usr/bin/env python3
"""v1.5.5: actual Root/worker/Section code; native IO and SceneGraph are mocked.
Global server sizes are metadata, never resident VOD/series arrays.
"""
import argparse, tempfile, re
from pathlib import Path
import test_v154 as prior
from test_cloud_regressions import ASSERT, brs_common, functions, ROOT
from test_v151 import TREE

NAMES=['processCatalogQueue','onCatalogStateChanged','onCatalogResponse','queueCatalogQuery','onSectionPageRequest','onSectionCategorySelected','markCatalogDirty','onXtreamTaskResponse']
DISK=['DiskHydrate','DiskDelete','DiskCachePut','DiskPreferredFiles','DiskRowAllowed','DiskVisibleItem','DiskQuery','DiskQuickPage','DiskDecorateStore','DiskDecorateSummary','DiskNavigationPage','DiskMemoryPage','DiskMergePage','DiskSearchPage']
STEP='''
sub tickWorker()
 check(m.catalogBusy,"expected worker operation")
 m.catalogTask.state="RUN"
 m.top=m.catalogTask
 executeIndexOperation()
 m.top=m.sectionScreen
 m.catalogTask.state="DONE"
 onCatalogResponse()
 if m.sectionScreen.pageResponse<>invalid then onPageResponse()
end sub
'''
HARDWARE='''
sub main()
 setup()
 m.liveCategories.Push({id:"20",name:"News"})
 for each item in m.liveStreams
  item.categoryId="20"
 end for
 for i=1953 to 2177
  m.liveStreams.Push({id:i.ToStr(),streamId:i,itemType:"live",title:"Blocked",categoryId:"8"})
 end for
 m.homeSeeds={movies:{pending:"1",tried:{"1":true}},series:{pending:"2",tried:{"2":true}}}
 m.isXtreamTaskBusy=true:m.activeXtreamOp={reqType:"vod_streams",catId:"1",homeSeed:true}
 openSection("live","20")
 check(m.catalogTask.request.liveDirect=true and m.catalogTask.request.diskCatalogs=invalid,"Live starts without disk manifest or global build while seed is in flight")
 before=m.catalogRequestCounter
 for i=1 to 100
  onSectionPageRequest()
 end for
 check(m.catalogRequestCounter=before and m.catalogQueue.Count()=0,"100 repeated notifications enqueue logical page exactly once per session/kind/category/page/request")
 deliver("movies","1",451)
 deliver("series","2",127)
 for i=1 to 100
  markCatalogDirty(false)
 end for
 tickWorker()
 check(m.sectionScreen.lastMethod<>"showCategoryError","Live never reports a recoverable internal update as category error")
 check(m.totalItems=1952 and m.visibleItems.Count()=8,"2177 loaded, 1952 visible: category 20 publishes eight Live cards across VOD/series revisions")
 check(m.itemSlots[0].visible and not m.catalogBusy and m.catalogDirty,"interactive Live completes while background maintenance stays deferred")
 check(m.homeSeeds.movies.pending="" and m.homeSeeds.series.pending="","in-flight seeds finish without starting another chain off Home")
 check(m.xtreamQueue.Count()=0,"no background seed starts while user is in Live")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0,"global 50000/21000 server datasets never enter resident pools")
 print "V155 HARDWARE REGRESSIONS COMPLETE"
end sub
'''
LIVE_REVISION='''
sub main()
 setup()
 openSection("live")
 m.liveStreams.Push({id:"new",streamId:9999,itemType:"live",title:"New",categoryId:"1"})
 markCatalogDirty()
 tickWorker()
 check(m.catalogTask.request.liveDirect=true,"relevant Live data revision retries directly before maintenance")
 tickWorker()
 check(m.totalItems=1953 and m.visibleItems.Count()=8,"Live snapshot revision changes reissue without stale policy/data publication")
 print "V155 LIVE REVISION REGRESSIONS COMPLETE"
end sub
'''

PAGES='''
sub main()
 setup()
 openSection("movies")
 drain()
 deliver("movies","1",451)
 ' Snapshot contains the selected category; unrelated background dirtying during build must not starve PAGE.
 for i=1 to 20
  markCatalogDirty(false)
 end for
 check(m.catalogTask.request.diskDirect=true,"disk PAGE dispatches before any maintenance rebuild")
 tickWorker()
 check(not m.catalogBusy and m.catalogDirty,"disk PAGE completes while dirty maintenance is deferred off Home")
 check(m.visibleItems.Count()>0 and m.totalItems=451,"50000 VOD server: selected 451-item disk category publishes posters")
 drain()
 openSection("series","2")
 deliver("series","2",127)
 drain()
 check(m.visibleItems.Count()>0 and m.totalItems=127 and m.visibleItems[0].itemType="series","21000+ series server: only selected category downloads and publishes")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0 and m.maxRows<=64,"disk scanner stays bounded to 64 compact rows and eight results")
 ' Genuine store revision mismatch is recoverable, unlike account/navigation staleness.
 m.top=m.sectionScreen
 requestCurrentPage():onSectionPageRequest()
 if m.store=invalid then m.store={}
 m.store.revision=-1
 tickWorker()
 check(SafeToInt(m.catalogStaleRetries,0)=0,"disk PAGE never consumes stale retry budget for volatile index")
 drain()
 check(m.visibleItems.Count()>0,"invalid index revision cannot prevent selected disk series publication")
 ' A manifest still exists but its page vanished. Auto reload once, then real failure if still missing.
 m.files.Delete("series-2")
 requestCurrentPage():onSectionPageRequest()
 drain()
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].forceRefresh,"missing page invalidates category and forces one controlled network reload")
 deliver("series","2",127)
 drain()
 check(m.visibleItems.Count()>0 and m.totalItems=127,"reloaded missing category recovers UI")
 print "V155 PAGES REGRESSIONS COMPLETE"
end sub
'''
BUDGET='''
sub main()
 setup():m.liveStreams=[]
 ' Legacy in-memory/M3U index still has a bounded stale retry protocol.
 m.activeSourceMode="m3u"
 m.vodStreams=[{id:"1",title:"Fixture",categoryId:"1",itemType:"movie"}]
 openSection("movies")
 drain()
 m.top=m.sectionScreen
 requestCurrentPage():onSectionPageRequest()
 for attempt=1 to 3
  if m.store=invalid then m.store={}
 m.store.revision=-1
  tickWorker()
  if attempt<=2 then
   check(m.catalogTask.request.mode="build","recoverable stale uses a bounded rebuild")
   tickWorker()
   check(m.catalogTask.request.mode="page","bounded retry preserves original logical request")
  end if
 end for
 check(m.catalogStaleRetries=3 and not m.catalogBusy and m.catalogErrorMessage<>"","persistent index failure stops after two retries, never loops indefinitely")
 print "V155 RETRY BUDGET REGRESSIONS COMPLETE"
end sub
'''

HOME='''
sub main()
 setup()
 m.homeSeeds={}:m.xtreamQueue=[]
 seedDiskHome("movies",m.vodCategories)
 check(m.xtreamQueue.Count()=0,"off-Home discovery is deferred before queueing")
 m.activeView="home"
 seedDiskHome("movies",m.vodCategories)
 check(m.xtreamQueue.Count()=1,"return to Home resumes one permitted seed")
 m.xtreamQueue[0].homeSeed=true
 m.activeView="section"
 ensureDiskCategory("movies","1")
 check(m.xtreamQueue[0].homeSeed<>true,"user selecting queued seed category promotes it to interactive")
 print "V155 HOME REGRESSIONS COMPLETE"
end sub
'''
SAFE='''
function DiskRead(path as string) as string
 if not m.files.DoesExist(path) then
  print "[JESSFLIX_LOG][DISK_FILE_MISSING]"
  return ""
 end if
 return m.files[path]
end function
sub main()
 m.files={empty:"",space:"   ",wrong:"{}",badrow:"[{}]",valid:"[["+Chr(34)+"1"+Chr(34)+","+Chr(34)+"Title"+Chr(34)+","+Chr(34)+"20"+Chr(34)+","+Chr(34)+Chr(34)+","+Chr(34)+"mp4"+Chr(34)+",1]]"}
 for each path in ["missing","empty","space","wrong","badrow"]
  check(DiskReadJson(path)=invalid,"safe JSON returns controlled failure for "+path)
 end for
 rows=DiskReadJson("valid")
 check(rows.Count()=1 and rows[0][0]="1","valid compact rows survive schema validation")
 print "V155 SAFE IO REGRESSIONS COMPLETE"
end sub
'''


DISPATCH="""
sub main()
 setup()
 m.requestCounter=1:m.xtreamTask={state:"DONE"}:m.xtreamWatchdog=invalid
 m.xtreamQueue=[{reqType:"vod_streams",catId:"1",targetId:0,homeSeed:true},{reqType:"series_list",catId:"2",targetId:0,homeSeed:false}]
 m.catalogBusy=true
 processNextXtreamQueueItem()
 check(m.xtreamQueue.Count()=2 and not m.isXtreamTaskBusy,"disk writer/eviction cannot overlap active catalog reader")
 m.catalogBusy=false:m.catalogQueue=[{mode:"page"}]
 processNextXtreamQueueItem()
 check(m.xtreamQueue.Count()=2,"pending interactive page precedes next disk operation")
 m.catalogQueue=[]
 processNextXtreamQueueItem()
 check(m.activeXtreamOp.catId="2" and m.xtreamQueue.Count()=1,"interactive category dispatches before older Home seed")
 m.isXtreamTaskBusy=false:m.activeXtreamOp=invalid:m.xtreamTask.state="DONE"
 processNextXtreamQueueItem()
 check(m.xtreamQueue.Count()=1 and not m.isXtreamTaskBusy,"queued Home seed remains paused outside Home")
 m.activeView="home"
 processNextXtreamQueueItem()
 check(m.isXtreamTaskBusy and m.activeXtreamOp.homeSeed=true,"Home resumes deferred seed")
 print "V155 DISPATCH REGRESSIONS COMPLETE"
end sub
"""
RENDER="""
sub ensureCatalogViews()
end sub
sub updateBootstrapState()
end sub
function buildHomeAccountSnapshot() as object
 return {liveCount:1952}
end function
sub main()
 m.homeScreen={accountInfo:{sentinel:true},homeModel:{sentinel:true}}
 m.activeView="section":m.homeRevision=2:m.appliedHomeRevision=1
 refreshHomeDynamicData()
 check(m.homeScreen.accountInfo.sentinel and m.homeScreen.homeModel.sentinel and m.appliedHomeRevision=1,"hidden Home receives no account/model SceneGraph notifications")
 m.activeView="home":m.activeSourceMode="xtream"
 m.catalogViews={recentMovies:[],recentSeries:[],continueWatching:[]}
 refreshHomeDynamicData()
 check(m.homeScreen.accountInfo.liveCount=1952 and m.appliedHomeRevision=2,"returning Home publishes latest deferred snapshot")
 print "V155 RENDER REGRESSIONS COMPLETE"
end sub
"""


def run_native(brs, directory):
    # Only OS calls are replaced, so the production Exists/empty-read guards execute.
    native=functions('source/services/DiskCatalog.brs',['DiskRead','DiskReadJson'])
    native=native.replace('CreateObject("roFileSystem")', 'fakeFilesystem()').replace('ReadAsciiFile(path)', 'readBoundary(path)')
    test='''
function fakeFilesystem() as object
 return {Exists:function(path as string) as boolean
  return path="present"
 end function}
end function
function readBoundary(path as string) as string
 check(path="present","native ReadAsciiFile never sees nonexistent file")
 m.nativeReads=m.nativeReads+1
 return "[]"
end function
sub DiskRemove(path as string)
 m.removed.Push(path)
end sub
sub main()
 m.nativeReads=0:m.removed=[]
 check(DiskReadJson("missing")=invalid and m.nativeReads=0,"missing page returns before native read and ParseJSON")
 rows=DiskReadJson("present")
 check(rows.Count()=0 and m.nativeReads=1,"existing file reaches native read exactly once")
 DiskDelete({prefix:"fixture",pages:2})
 check(m.removed[0]="fixture_manifest.json" and m.removed.Count()=3,"eviction removes visible manifest before any page")
 print "V155 NATIVE BOUNDARY REGRESSIONS COMPLETE"
end sub
'''
    prior.run(brs,'v155-native',ASSERT+native+functions('source/services/DiskCatalog.brs',['DiskDelete'])+test,directory)

def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);a=p.parse_args()
 source=ASSERT+brs_common()+functions('components/MainScene.brs',NAMES)+functions('components/tasks/CatalogIndexTask.brs',['executeIndexOperation'])+functions('source/services/DiskCatalog.brs',DISK)+(ROOT/'components/screens/SectionPreviewScreen.brs').read_text()+(ROOT/'source/services/EpgService.brs').read_text()+TREE+prior.IO+STEP
 with tempfile.TemporaryDirectory() as tmp:
  for label,case in [('hardware',HARDWARE),('live-revision',LIVE_REVISION),('pages',PAGES),('retry-budget',BUDGET),('home',HOME)]:prior.run(a.brs,'v155-'+label,source+case,Path(tmp))
  dispatch_source=re.sub(r'(?ms)^sub processNextXtreamQueueItem\(\).*?^end sub', '', source)
  prior.run(a.brs,'v155-dispatch',dispatch_source+functions('components/MainScene.brs',['processNextXtreamQueueItem','nextXtreamToken'])+DISPATCH,Path(tmp))
  prior.run(a.brs,'v155-render',ASSERT+brs_common()+functions('components/MainScene.brs',['refreshHomeDynamicData'])+RENDER,Path(tmp))
  prior.run(a.brs,'v155-safe',ASSERT+functions('source/services/DiskCatalog.brs',['DiskReadJson'])+SAFE,Path(tmp))
  run_native(a.brs,Path(tmp))
 disk=(ROOT/'source/services/DiskCatalog.brs').read_text()
 assert not re.search(r'ParseJson\(DiskRead\(',disk,re.I)
 read=functions('source/services/DiskCatalog.brs',['DiskRead'])
 assert read.index('.Exists(path)')<read.index('ReadAsciiFile(path)')
 delete=functions('source/services/DiskCatalog.brs',['DiskDelete'])
 assert delete.index('_manifest.json')<delete.index('for page')
 build=functions('source/services/DiskCatalog.brs',['DiskBuildFile'])
 assert build.index('DiskFlush(state)')<build.index('DiskWrite(prefix + "_manifest.json"')
 print('PASS: native Exists precedes ReadAsciiFile; all JSON disk reads guarded; pages written before manifest; manifest removed before pages')
if __name__=='__main__':main()
