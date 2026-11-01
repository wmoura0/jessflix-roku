#!/usr/bin/env python3
"""Phase A v1.6.0: Root -> restarted Task -> compact disk -> actual Section cards.
Native filesystem/SceneGraph boundaries use virtual <=64-row blocks. Each worker
RUN discards m.store, unlike previous tests. No global VOD/series arrays.
"""
import argparse
import re
import subprocess
import tempfile
from pathlib import Path
import test_v155 as v155
import test_v154 as v154
from test_cloud_regressions import ASSERT, ROOT, brs_common, functions
from test_v151 import TREE

LIFECYCLE = '''
sub runRestarted()
 check(m.catalogBusy,"expected dispatched operation")
 m.catalogTask.request=ParseJson(FormatJson(m.catalogTask.request))
 m.catalogTask.state="RUN"
 ' Deliberately model an independent RUN context with no retained index.
 m.store=invalid
 m.top=m.catalogTask
 executeIndexOperation()
 m.top=m.sectionScreen
 m.catalogTask.state="DONE"
 onCatalogResponse()
 if m.sectionScreen.pageResponse<>invalid then onPageResponse()
end sub
sub settleRestarted()
 for turn=1 to 12
  if not m.catalogBusy then processCatalogQueue()
  if not m.catalogBusy then exit for
  runRestarted()
 end for
 check(not m.catalogBusy and m.catalogQueue.Count()=0 and (not m.catalogDirty or m.activeView<>"home"),"restarted Task queue settles without build/page/stale loop")
end sub
sub seedFixture(kind as string, category as string, count as integer)
 prefix=kind+"-"+category
 m.files[prefix]={count:count,category:category,offset:10000}
 manifest={kind:kind,categoryId:category,prefix:prefix,pages:Int((count+63)/64),totalAvailable:count,bytes:count*64,filterIgnored:false,residentCount:0}
 m.diskCatalogs=DiskCachePut(m.diskCatalogs,manifest)
end sub
sub prepare()
 setup()
 m.liveStreams=[]
 m.liveCategories.Push({id:"228",name:"Fixture"})
 m.vodCategories.Push({id:"228",name:"Fixture"})
 m.seriesCategories.Push({id:"275",name:"Fixture"})
 m.liveCategories.Push({id:"275",name:"Fixture"})
 m.sectionScreen.catalogGeneration=1:m.sectionScreen.navigationGeneration=1
end sub
'''
MOVIES = '''
sub main()
 prepare()
 seedFixture("movies","228",25)
 ' First RUN builds revision 17; the following PAGE must not depend on its store.
 m.catalogRevision=17:m.catalogDirty=true:m.activeView="home"
 processCatalogQueue()
 check(m.catalogTask.request.mode="build","reproduce BUILD revision=17")
 runRestarted()
 check(m.catalogBuiltRevision=17,"BUILD -> DONE acknowledged")
 m.store=invalid:m.activeView="section"
 before=m.xtreamQueue.Count()
 m.favoritesList=[{itemType:"movie",id:"10000"},{itemType:"series",id:"10000"}]
 openSection("movies","228")
 request=m.catalogTask.request
 check(request.mode="page" and request.diskDirect=true and request.revision=17,"PAGE has self-contained disk context at revision 17")
 check(request.live=invalid and request.movies=invalid and request.series=invalid,"PAGE payload has no global media pools")
 check(request.favorites=invalid and request.favoriteIds["movie:10000"]=true and not request.favoriteIds.DoesExist("series:10000"),"PAGE carries only IDs for favorites of the selected media type")
 check(request.diskCatalogs.Count()=1 and request.diskCatalogs[0].totalAvailable=25,"PAGE carries selected 25-item manifest, not 50000 server objects")
 runRestarted()
 check(m.visibleItems.Count()=4 and m.totalItems=25 and m.posterSlots[0].visible,"movies/228 reaches real poster cards after store loss between RUNs")
 check(m.xtreamQueue.Count()=before and SafeToInt(m.catalogStaleRetries,0)=0,"valid cache neither redownloads nor consumes stale retry budget")
 check(m.store=invalid,"direct disk PAGE never rebuilds or retains an index")
 check(m.sectionScreen.pageResponse.favoriteIds["movie:10000"]=true,"standalone disk context preserves favorite state")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0 and m.maxRows<=64,"50000 conceptual VOD remain nonresident; <=64 rows read at once")
 ' Every subsequent page is another independent RUN, including clamp.
 m.top=m.sectionScreen:m.itemPage=999
 requestCurrentPage():onSectionPageRequest():runRestarted()
 check(m.sectionScreen.pageResponse.page=6 and m.visibleItems.Count()=1,"out-of-range page clamps within the stored category")
 print "V160 MOVIES LIFECYCLE REGRESSIONS COMPLETE"
end sub
'''
SERIES = '''
sub main()
 prepare()
 seedFixture("series","275",21037)
 openSection("series","275")
 check(m.catalogTask.request.diskDirect=true,"series selected PAGE dispatches before dirty maintenance")
 runRestarted()
 check(m.visibleItems.Count()=4 and m.totalItems=21037 and m.visibleItems[0].itemType="series","21037 disk series publish with no retained Task store")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0 and m.maxRows<=64,"large series category keeps only disk block and hydrated page")
 check(m.xtreamQueue.Count()=0,"valid large series category never triggers redownload")
 ' A background dirty event cannot replace or invalidate the selected page snapshot.
 m.top=m.sectionScreen:requestCurrentPage():onSectionPageRequest()
 for i=1 to 20
  markCatalogDirty(false)
 end for
 ' An already running maintenance build may finish, then direct PAGE must run.
 if m.catalogTask.request.mode="build" then runRestarted()
 check(m.catalogTask.request.diskDirect=true,"PAGE precedes another coalesced build")
 readsBefore=SafeToInt(m.diskReadCalls,0)
 runRestarted()
 check(SafeToInt(m.diskReadCalls,0)-readsBefore=1,"scalar counts preserve one-block repeated paging with no retained Task store")
 check(m.visibleItems.Count()>0 and SafeToInt(m.catalogStaleRetries,0)=0,"background revisions cannot invalidate independent series disk PAGE")
 print "V160 SERIES LIFECYCLE REGRESSIONS COMPLETE"
end sub
'''
NAVIGATION = '''
sub main()
 prepare()
 seedFixture("movies","228",25)
 seedFixture("series","275",127)
 for cycle=1 to 20
  for each kind in ["movies","series"]
   category="228"
   if kind="series" then category="275"
   m.activeView="home":m.navigationEpoch=m.navigationEpoch+1
   m.activeView="section":m.sectionScreen.navigationGeneration=m.navigationEpoch
   openSection(kind,category)
   settleRestarted()
   check(m.visibleItems.Count()>0 and m.xtreamQueue.Count()=0,"Movies/Series/Back/Home reentry publishes from cache with restarted RUN")
  end for
 end for
 ' Simulate rapid selection: completion for old selection must not become current.
 openSection("movies","228")
 m.navigationEpoch=m.navigationEpoch+1:m.sectionScreen.navigationGeneration=m.navigationEpoch
 openSection("series","275")
 settleRestarted()
 check(m.visibleItems[0].itemType="series" and m.totalItems=127,"late movie completion cannot replace new series category")
 ' Missing file gets a controlled reload once; a valid index-stale scenario never did.
 m.files.Delete("movies-228")
 openSection("movies","228")
 settleRestarted()
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].forceRefresh,"only actual missing disk file requests forceRefresh")
 deliver("movies","228",25)
 settleRestarted()
 check(m.visibleItems.Count()>0 and m.totalItems=25,"missing category recovers after on-demand reload")
 ' LRU remains bounded with standalone contexts.
 for each category in ["1","2","3","4"]
  seedFixture("movies",category,3)
 end for
 movies=0
 for each entry in m.diskCatalogs
  if entry.kind="movies" then movies=movies+1
 end for
 check(movies=3 and m.removes>0,"eviction still bounds three movie datasets")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0,"repeated navigation never materializes global VOD or series pools")
 print "V160 NAVIGATION REGRESSIONS COMPLETE"
end sub
'''
FILTERS='''
sub main()
 prepare()
 seedFixture("movies","228",25)
 openSection("movies","228")
 runRestarted()
 check(m.visibleItems.Count()=4,"visible category warms scalar count cache")
 m.hiddenCategories.movies["228"]=true
 m.top=m.sectionScreen:requestCurrentPage():onSectionPageRequest()
 if m.catalogTask.request.mode="build" then runRestarted()
 check(m.catalogTask.request.diskPageStats.Count()=0,"hidden policy invalidates previously visible scalar counts")
 runRestarted()
 check(m.visibleItems.Count()=0,"standalone context respects manually hidden category")
 ' Explicit policy is also independent of old store.
 m.hiddenCategories.movies["228"]=false
 for each category in m.vodCategories
  if category.id="228" then category.name="XXX"
 end for
 m.top=m.sectionScreen:requestCurrentPage():onSectionPageRequest()
 if m.catalogTask.request.mode="build" then runRestarted()
 runRestarted()
 check(m.visibleItems.Count()=0,"standalone context respects adult category policy")
 print "V160 POLICY REGRESSIONS COMPLETE"
end sub
'''
DIAGNOSTIC='''
sub main()
 request={mode:"page",kind:"movies",categoryId:"228",requestId:1,revision:17,scopeKey:"xt_syntheticUser_syntheticPassword",navEpoch:1}
 m.top={request:request}
 m.store=invalid
 executeIndexOperation()
 check(m.top.response.staleReason="store_invalid","lost RUN store is diagnosed separately from disk cache failure")
 m.store={scopeKey:"other",revision:17}
 executeIndexOperation()
 check(m.top.response.staleReason="scope_mismatch","scope mismatch diagnosed independently")
 m.store={scopeKey:request.scopeKey,revision:16}
 executeIndexOperation()
 check(m.top.response.staleReason="revision_mismatch","revision mismatch diagnosed independently")
 print "V160 STORE DIAGNOSTIC REGRESSIONS COMPLETE"
end sub
'''
BASELINE='''
sub main()
 m.top={request:{mode:"build",revision:17,scopeKey:"fixture",live:[],movies:[],series:[],liveCategories:[],vodCategories:[],seriesCategories:[],hidden:{},favorites:[],progress:[]}}
 executeIndexOperation()
 check(m.top.response.isSuccess,"v155 baseline BUILD succeeds")
 m.store=invalid
 m.top.request={mode:"page",revision:17,scopeKey:"fixture",kind:"movies",categoryId:"228",requestId:1,navEpoch:1}
 executeIndexOperation()
 check(m.top.response.stale=true and m.top.response.page=invalid,"v155 baseline reproduces no CATEGORY_PAGE_READ after store loss")
 print "V160 BASELINE REPRODUCTION REGRESSIONS COMPLETE"
end sub
'''

def source():
 return ASSERT+brs_common()+functions('components/MainScene.brs',v155.NAMES)+functions('components/tasks/CatalogIndexTask.brs',['executeIndexOperation'])+functions('source/services/DiskCatalog.brs',v155.DISK)+(ROOT/'components/screens/SectionPreviewScreen.brs').read_text()+(ROOT/'source/services/EpgService.brs').read_text()+TREE+v154.IO.replace(' parts=path.Split', ' m.diskReadCalls=SafeToInt(m.diskReadCalls,0)+1\n parts=path.Split')+LIFECYCLE

def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);p.add_argument('--case',default='all');a=p.parse_args()
 cases={'movies':MOVIES,'series':SERIES,'navigation':NAVIGATION,'filters':FILTERS,'diagnostics':DIAGNOSTIC,'live':v155.HARDWARE}
 with tempfile.TemporaryDirectory() as tmp:
  for name,case in cases.items():
   if a.case in ['all',name]:v154.run(a.brs,'v160-'+name,source()+v155.STEP+case,Path(tmp))
  if a.case in ['all','baseline']:
   old=subprocess.check_output(['git','show','3791c066e9545c4d6bae92e9c989fcc12a11bb20:components/tasks/CatalogIndexTask.brs'],cwd=ROOT,text=True)
   old=re.search(r'(?ms)^sub executeIndexOperation\(\).*?^end sub',old)[0]
   v154.run(a.brs,'v160-baseline',ASSERT+brs_common()+old+'\n'+BASELINE,Path(tmp))
if __name__=='__main__':main()
