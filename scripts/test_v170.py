#!/usr/bin/env python3
"""v1.7.0: restarted Tasks, incremental disk search and full-screen navigation.
Native SceneGraph/IO boundaries are mocked; no claim of native rendering/physical QA.
"""
import argparse,re,tempfile,xml.etree.ElementTree as ET
from pathlib import Path
import test_v160 as prior
import test_v154 as runner
from test_cloud_regressions import ROOT,ASSERT,brs_common,functions
from test_v151 import TREE

def one(path,name):
 return re.search(r'(?ms)^(?:sub|function) '+name+r'\(.*?^end (?:sub|function)\s*$',(ROOT/path).read_text())[0]+'\n'

SEARCH='''
sub main()
 prepare()
 seedFixture("movies","228",2300):seedFixture("series","275",120)
 m.searchScreen=fakeNode("search"):m.activeView="search"
 m.searchScreen.searchRequest={requestId:51,queryGeneration:1,query:"Fixture",filterType:"movie",page:0}
 m.searchIndexes=ParseJson(FormatJson(m.diskCatalogs))
 for each manifest in m.searchIndexes
  manifest.categoryId="all"
 end for
 m.searchIndexScope=m.scopeKey:m.searchIndexGeneration=m.catalogGeneration:m.searchIndexFailures={}
 m.catalogDirty=true
 onSearchPageRequest()
 check(m.catalogTask.request.mode="search" and m.catalogTask.request.localDirect=true,"search bypasses dirty maintenance with explicit context")
 check(m.catalogTask.request.movies=invalid and m.catalogTask.request.series=invalid,"Xtream search sends no global media arrays")
 m.catalogDirty=false
 runs=0
 while m.catalogBusy
  before=SafeToInt(m.diskReadCalls,0)
  runRestarted()
  check(m.diskReadCalls-before<=16,"incremental search reads at most sixteen compact blocks per RUN")
  check(m.store=invalid,"search never retains or rebuilds worker store")
  runs=runs+1
  check(runs<=5,"search terminates without stale/build cycle")
 end while
 result=m.searchScreen.searchResponse
 check(runs=3 and result.totalCount=2300 and result.items.Count()=6,"three independent RUNs publish six of 2300 matches with exact final count")
 check(result.partial<>true and result.pendingNetwork=false,"completed local search has no global network dependency")
 check(m.maxRows<=64 and m.xtreamQueue.Count()=0,"search remains block bounded and enqueues no global requests")
 m.searchScreen.searchRequest={requestId:52,queryGeneration:2,query:"Fixture",filterType:"series",page:2}
 onSearchPageRequest():runRestarted()
 check(m.searchScreen.searchResponse.totalCount=120 and m.searchScreen.searchResponse.items[0].itemType="series","new query/filter/page resolves without prior Task state")
 m.hiddenCategories.series["275"]=true
 m.searchScreen.searchRequest.requestId=53:onSearchPageRequest():runRestarted()
 check(m.searchScreen.searchResponse.totalCount=0,"hidden series never appear in search")
 m.searchScreen.searchRequest={requestId:54,queryGeneration:4,query:"Fixture",filterType:"movie",page:0}
 onSearchPageRequest()
 m.searchScreen.searchRequest.requestId=55
 runRestarted()
 check(m.searchScreen.searchResponse.requestId=53 and not m.catalogBusy,"superseded query is ignored without continuation or rebuild")
 print "V170 SEARCH REGRESSIONS COMPLETE"
end sub
'''
FAVORITES='''
sub main()
 prepare()
 seedFixture("movies","228",25)
 m.favoritesList=[{id:"10002",itemType:"movie"},{id:"999999",itemType:"series"}]
 openSection("favorites","all")
 check(m.catalogTask.request.localDirect=true,"favorites bypass retained Task store")
 runRestarted()
 check(m.sectionScreen.pageResponse.items.Count()=1 and m.sectionScreen.pageResponse.items[0].id="10002","favorites resolve real ID from compact disk without global list")
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].reqType="series_info" and m.xtreamQueue[0].targetId=999999,"missing favorite resolves one exact ID rather than a global catalog")
 check(m.favoriteAttempted["series:999999"]=true,"unavailable ID is bounded to one attempt per source session")
 m.sectionScreen.pageRequest.requestId=m.sectionScreen.pageRequest.requestId+1
 onSectionPageRequest():runRestarted()
 check(m.xtreamQueue.Count()=1,"repeated personal pages do not retry unresolved ID indefinitely")
 for each op in m.xtreamQueue
  check(op.reqType<>"vod_streams" and op.reqType<>"series_list","favorites cannot trigger global media request")
 end for
 m.currentAccount.isAuthenticated=true
 ensureDiskCategory("movies","all"):ensureDiskCategory("series","all")
 check(m.xtreamQueue.Count()=1,"all is never a network catalog request")
 print "V170 FAVORITES REGRESSIONS COMPLETE"
end sub
'''
NAV='''
sub navigateToView(view as string,push=true as boolean)
 if push then m.navStack.Push(m.activeView)
 m.activeView=view
 updateFigmaChrome()
end sub
sub main()
 m.homeScreen=fakeNode("home"):m.sectionScreen=fakeNode("section"):m.searchScreen=fakeNode("search"):m.settingsScreen=fakeNode("settings")
 m.figmaSidebar=fakeNode("sidebar"):m.globalHeader=fakeNode("header")
 m.activeView="home":m.figmaSidebar.activeIndex=0:m.navStack=[]
 for turn=1 to 100
  for each kind in ["live","movies","series"]
   m.activeView="section":m.currentSectionKey=kind:m.navStack=["home"]
   updateFigmaChrome()
   check(not m.figmaSidebar.visible and m.globalHeader.visible,"full-screen media section hides Home sidebar, retains clock")
   expected=m.figmaSidebar.activeIndex
   onScreenNavigateBack()
   check(m.activeView="home" and m.navStack.Count()=0,"Back returns Home without stack growth")
   check(m.homeScreen.sidebarFocused and m.figmaSidebar.activeIndex=expected,"Back restores matching Home menu focus")
  end for
 end for
 print "V170 NAVIGATION STRESS REGRESSIONS COMPLETE"
end sub
'''
UI='''
sub main()
 prepare():m.top.figmaEnabled=true
 for i=1 to 80
  m.liveCategories.Push({id:(300+i).ToStr(),name:"Category "+i.ToStr()})
 end for
 seedFixture("movies","228",25):openSection("movies","228"):settleRestarted()
 check(m.gridColsCount=4 and m.gridRowsCount=2 and m.posterSlots.Count()=8,"full-screen four by two grid keeps exactly eight reusable posters")
 check(m.top.findNode("categoryContainer").translation[0]=30 and m.top.findNode("itemsContainer").translation[0]=420,"no width is reserved for Home sidebar")
 check(m.catSlots[10].translation[1]>m.catSlots[9].translation[1] and SectionCategoryCapacity()=11,"all category slots form vertical window")
 m.focusZone="sidebar":m.catIndex=0
 for i=1 to 70
  onKeyEvent("down",true)
 end for
 check(m.catIndex=70 and m.catOffset=60,"D-pad traverses all real categories with eleven nodes")
 check(m.catSlots.Count()=11,"category count does not allocate hundreds of nodes")
 check(m.posterSlots[4].translation[1]+m.posterSlots[4].cardHeight<=m.itemsPageLabel.translation[1],"page footer stays below the second poster row")
 print "V170 UI REGRESSIONS COMPLETE"
end sub
'''

FAVCACHE='''
sub main()
 prepare():seedFixture("movies","228",25)
 m.snapshot=["999999","Actual series title","275","https://images.example.test/cover.jpg","",0]
 m.favoritesList=[{id:"10002",itemType:"movie"},{id:"999999",itemType:"series"}]
 openSection("favorites","all"):runRestarted()
 check(m.sectionScreen.pageResponse.items.Count()=2,"compact snapshot resolves missing ID alongside existing catalog ID")
 check(m.sectionScreen.pageResponse.items[1].title="Actual series title" and m.xtreamQueue.Count()=0,"cached real metadata needs no repeated network request")
 print "V170 FAVORITE SNAPSHOT REGRESSIONS COMPLETE"
end sub
'''
API='''
function DiskWrite(path as string, value as string) as boolean
 m.savedPath=path:rows=ParseJson(value):m.savedRow=rows[0]
 return true
end function
sub main()
 m.top={requestToken:42,requestType:"vod_info",serverUrl:"https://example.test",username:"syntheticUser",password:"syntheticPassword",categoryId:"favorite",targetId:77,forceRefresh:true,timeoutMs:10000,favoriteScopeKey:"scope-a"}
 m.testBody=FormatJson({info:{name:"Actual movie",movie_image:"https://images.example.test/a.jpg"},movie_data:{stream_id:77,container_extension:"mp4",category_id:"228"}})
 executeXtreamRequest()
 check(m.top.response.isSuccess and m.savedRow.Count()=6 and m.savedRow[0]="77","one movie-info request saves exactly one compact six-field row")
 check(m.savedRow[1]="Actual movie" and m.savedRow[4]="mp4","favorite snapshot preserves actual metadata for validated playback")
 check(Instr(1,m.savedPath,"scope-a")=0,"snapshot filename hashes account scope")
 m.top.requestType="series_info":m.top.targetId=88
 m.testBody=FormatJson({info:{name:"Actual series",cover:"https://images.example.test/b.jpg"},episodes:{}})
 executeXtreamRequest()
 check(m.top.response.isSuccess and m.savedRow[0]="88" and m.top.response.seriesInfo=invalid,"favorite series lookup discards episodes and returns only compact snapshot status")
 print "V170 FAVORITE API REGRESSIONS COMPLETE"
end sub
'''

LAZY='''
sub main()
 m.top=fakeTree():m.top.figmaEnabled=true:m.top.visible=true:init()
 movies=[]:series=[]:history=[]
 for i=1 to 5
  movies.Push({id:i.ToStr(),title:"Actual movie",itemType:"movie",iconUrl:"https://images.example.test/movie.jpg"})
  series.Push({id:i.ToStr(),title:"Actual series",itemType:"series",iconUrl:"https://images.example.test/series.jpg"})
  if i<=4 then history.Push({id:i.ToStr(),title:"Actual progress",itemType:"movie",iconUrl:"https://images.example.test/history.jpg",positionSecs:120,durationSecs:1800})
 end for
 m.model={recentMovies:movies,recentSeries:series,continueWatching:history}:onHomeDataChanged()
 check(m.cwCards[0].iconUri<>"" and m.movCards[0].iconUri<>"" and m.serCards[0].iconUri="","Home loads artwork only in visible rails")
 check(m.movCards[0].cardHeight=420 and m.cwCards[0].cardHeight=230,"vertical movie and landscape progress cards reserve separate caption area")
 m.focusRow=4:m.focusCol=0:updateViewportScroll()
 check(m.cwCards[0].iconUri="" and m.serCards[0].iconUri<>"" and m.heroBackdropPoster.uri="","scroll releases offscreen rail and Hero bitmaps")
 m.focusRow=1:updateViewportScroll()
 check(m.cwCards[0].iconUri<>"" and m.serCards[0].iconUri="" and m.heroBackdropPoster.uri<>"","returning Home focus restores artwork without losing Hero")
 m.top.visible=false:onHomeVisibilityChanged()
 check(m.movCards[0].iconUri="" and m.cwCards[0].iconUri="","leaving Home releases all poster URI bindings")
 print "V170 LAZY ARTWORK REGRESSIONS COMPLETE"
end sub
'''

OPEN='''
sub ensureCatalogViews()
end sub
sub navigateToView(view as string,push=true as boolean)
 m.activeView=view
 if view="section" then applyPagedSectionData(m.sectionScreen.sectionData)
end sub
sub main()
 prepare()
 m.catalogViews={counts:{live:0,movies:0,series:0},rawCounts:{live:0,movies:0,series:0},categories:{live:m.liveCategories,movies:m.vodCategories,series:m.seriesCategories},favoritesCount:0}
 m.activeView="home":m.currentAccount.isAuthenticated=true
 openCatalogSection("movies","Filmes")
 check(m.sectionScreen.sectionData.defaultCategoryId="1","opening Movies defaults to an actual provider category")
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].reqType="vod_streams" and m.xtreamQueue[0].catId="1","opening Movies requests only selected category")
 m.xtreamQueue=[]
 openCatalogSection("series","Séries")
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].reqType="series_list" and m.xtreamQueue[0].catId="1","opening Series requests only selected category")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0,"opening media sections cannot hydrate global catalogs")
 print "V170 SECTION OPEN REGRESSIONS COMPLETE"
end sub
'''

def audit():
 assert 'out\\jessflix_roku_v1.7.1.zip' in (ROOT/'scripts/deploy_roku.ps1').read_text()
 assert '$OutputZipName = "jessflix_roku_v1.7.1.zip"' in (ROOT/'scripts/package_roku.ps1').read_text()
 header=(ROOT/'components/widgets/HeaderBar.xml').read_text()
 assert 'searchGlyph' not in header and 'profileGlyph' not in header
 settings=ET.parse(ROOT/'components/screens/SettingsScreen.xml').getroot()
 assert all(n.get('titleText') not in ['Reprodução','Aparência'] for n in settings.iter())
 assert len(ET.parse(ROOT/'components/screens/SectionPreviewScreen.xml').getroot().findall('.//PosterItemCard'))==8
 assert len(ET.parse(ROOT/'components/screens/VideoPlayerScreen.xml').getroot().findall('.//Video'))==1
 for path in (ROOT/'components').rglob('*.xml'):ET.parse(path)
 print('PASS: XML, no decorative header controls, no removed Settings labels, bounded poster/Video nodes')

def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);a=p.parse_args();audit()
 with tempfile.TemporaryDirectory() as tmp:
  source=prior.source()+one('components/MainScene.brs','onSearchPageRequest')+one('components/MainScene.brs','ensureSearchIndexes')
  for name,case in [('search',SEARCH),('favorites',FAVORITES),('ui',UI)]:runner.run(a.brs,'v170-'+name,source+case,Path(tmp))
  opening=source+one('components/MainScene.brs','buildSectionPayload')+one('components/MainScene.brs','openCatalogSection')
  runner.run(a.brs,'v170-open',opening+OPEN,Path(tmp))
  cached=source.replace('function DiskRead(path as string) as string','function DiskRead(path as string) as string\n if Left(path,12)="tmp:/jf_fav_" and m.snapshot<>invalid then return FormatJson([m.snapshot])')
  runner.run(a.brs,'v170-fav-cache',cached+FAVCACHE,Path(tmp))
  runner.run(a.brs,'v170-lazy',ASSERT+brs_common()+(ROOT/'components/screens/HomeScreen.brs').read_text()+TREE+LAZY,Path(tmp))
  from test_cloud_regressions import TASK_TEST
  api=ASSERT+brs_common()+one('components/tasks/XtreamApiTask.brs','executeXtreamRequest')+functions('source/services/DiskCatalog.brs',['DiskCompactRow','DiskFavoritePath'])+TASK_TEST.split('sub main()')[0]+API
  runner.run(a.brs,'v170-fav-api',api,Path(tmp))
  nav=functions('components/MainScene.brs',['onScreenNavigateBack','navigationNode','updateFigmaChrome','onGlobalSidebarRequested'])
  runner.run(a.brs,'v170-nav',ASSERT+brs_common()+TREE+nav+NAV,Path(tmp))
if __name__=='__main__':main()
