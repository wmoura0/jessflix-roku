#!/usr/bin/env python3
"""v1.7.1 production handlers with restarted Tasks; native IO/SG/HTTP mocked."""
import argparse,re,tempfile,xml.etree.ElementTree as ET
from pathlib import Path
import test_v160 as phase
import test_v154 as runner
import test_v170 as v170
from test_cloud_regressions import ROOT,ASSERT,brs_common,functions
from test_v151 import TREE

def one(p,n):return v170.one(p,n)

CATEGORY='''
sub main()
 prepare():m.catalogDirty=false
 seedFixture("movies","228",25)
 m.homeSeeds.movies.pending="2"
 m.isXtreamTaskBusy=true:m.activeXtreamToken=17
 m.activeXtreamOp={reqType:"vod_streams",catId:"2",targetId:0,homeSeed:true,navEpoch:1}
 m.xtreamTask={state:"RUN"}
 m.xtreamQueue=[{reqType:"vod_streams",catId:"3",homeSeed:true}]
 openSection("movies","228")
 check(m.xtreamTask.cancelRequested=true,"unrelated active Home seed is cooperatively cancelled")
 check(m.xtreamQueue.Count()=1,"cached category requires no download and queued seed is retained/deferred")
 m.xtreamTask.response={requestToken:17,requestType:"vod_streams",categoryId:"2",isSuccess:false,cancelled:true}
 m.xtreamTask.state="DONE":onXtreamTaskResponse()
 check(m.homeSeeds.movies.pending="","cancelled seed can be retried only when Home becomes active again")
 check(m.catalogTask.request.diskDirect=true,"cached category dispatches directly after safe seed release, without BUILD")
 runRestarted()
 check(m.visibleItems.Count()=4 and m.xtreamQueue.Count()=1,"cached category publishes actual cards without a blank page or redownload")
 check(m.categoryVisibleClock=invalid,"first-visible timer is consumed only after real cards")
 before=m.xtreamQueue.Count()
 m.sectionScreen.categorySelected={section:"movies",categoryId:"228"}
 onSectionCategorySelected()
 check(m.xtreamQueue.Count()=before,"selecting a cached category never enters the network Task again")
 m.files.Delete("movies-228")
 m.sectionScreen.pageRequest.requestId=m.sectionScreen.pageRequest.requestId+1
 onSectionPageRequest():runRestarted()
 check(m.diskCatalogs.Count()=0,"missing compact block removes orphan descriptor")
 check(m.xtreamQueue.Count()=2 and m.xtreamQueue[1].forceRefresh,"one targeted cache recovery is queued")
 deliver("movies","228",25)
 if m.catalogBusy then runRestarted()
 check(m.visibleItems.Count()=4,"recovered descriptor reaches cards without global rebuild")
 before=m.xtreamQueue.Count()
 openSection("movies","228"):runRestarted()
 check(m.xtreamQueue.Count()=before,"second opening of recovered category uses cache with zero extra downloads")
 print "V171 CATEGORY PRIORITY REGRESSIONS COMPLETE"
end sub
'''
SEARCH='''
sub searchToEnd(query as string, filter as string)
 m.searchScreen.searchRequest={requestId:SafeToInt(m.searchScreen.searchRequest.requestId,0)+1,queryGeneration:1,query:query,filterType:filter,page:0}
 onSearchPageRequest()
 turns=0
 while m.catalogBusy
  runRestarted():turns=turns+1
  check(m.store=invalid and m.searchScreen.searchResponse.items.Count()<=6,"global search stays independent of retained Task state and publishes <=6 items")
  check(turns<=40,"incremental scan has a finite completion")
 end while
end sub
sub main()
 prepare():m.catalogDirty=false:m.activeView="search":m.fixtureSimpsons=true
 m.searchScreen=fakeNode("search"):m.searchIndexFailures={}:m.searchIndexes=[]
 m.searchScreen.searchRequest={requestId:0}
 searchToEnd("sim","series")
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].reqType="series_list" and m.xtreamQueue[0].searchIndex and m.xtreamQueue[0].catId="all","first Series query requests exactly one global disk series index, no VOD")
 check(m.searchScreen.searchResponse.indexPending="series","missing index reports preparation rather than a final zero")
 seedFixture("series","all",21037)
 m.files["series-all"].category="275"
 manifest=m.diskCatalogs[0]
 m.activeXtreamOp=m.xtreamQueue[0]:m.activeXtreamToken=91
 m.xtreamTask={response:{requestToken:91,requestType:"series_list",isSuccess:true,diskManifest:manifest,diskCatalogs:[manifest]}}
 m.xtreamQueue=[]:m.diskCatalogs=[]
 onXtreamTaskResponse()
 check(m.searchIndexes.Count()=1 and m.diskCatalogs.Count()=0,"global search descriptor is independent of category LRU")
 for each query in ["sim","simp","simpsons"]
  searchToEnd(query,"series")
  check(m.searchScreen.searchResponse.totalCount=1 and m.searchScreen.searchResponse.items[0].title="Os Simpsons 1989","partial case-insensitive query finds Simpsons beyond block 328 in never-opened category")
 end for
 searchToEnd("monica","series")
 check(m.searchScreen.searchResponse.items[0].title="Mônica e Amigos","accent normalization changes comparison only")
 check(m.xtreamQueue.Count()=0,"subsequent queries reuse index and do not download per character")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0 and m.maxRows<=64,"21037 series stay disk-backed with <=64-row read buffer")
 seedFixture("movies","all",50000)
 check(m.vodStreams.Count()=0,"50000 VOD fixture is represented only by scalar disk metadata")
 before=m.xtreamQueue.Count():searchToEnd("Channel","live")
 check(m.xtreamQueue.Count()=before,"Live filter never requests global VOD/Series")
 m.scopeKey="different-source"
 searchToEnd("sim","series")
 check(m.searchIndexes.Count()=0 and m.searchScreen.searchResponse.indexPending="series","different source invalidates previous index instead of reusing its results")
 print "V171 GLOBAL SEARCH REGRESSIONS COMPLETE"
end sub
'''
HERO='''
sub main()
 m.top=fakeTree():m.top.figmaEnabled=true:m.top.visible=true:init()
 a={id:"a",itemType:"movie",title:"Film A",year:"2000",genre:"Drama",backdropUrl:"https://images.example.test/a-wide.jpg"}
 b={id:"b",itemType:"movie",title:"Film B",year:"2001",genre:"Adventure",cover:"https://images.example.test/b-cover.jpg"}
 for turn=1 to 100
  for each item in [a,b]
   applyHeroItem(item)
   check(m.heroTitleLabel.text=item.title and Instr(1,m.heroMetaLabel.text,item.year)>0,"Hero title and metadata share one atomic item")
   m.focusRow=1:m.focusCol=0:onKeyEvent("OK",true)
   check(m.top.selectedAction.item.id=item.id,"Watch uses the currently displayed Hero identity")
   m.focusCol=1:onKeyEvent("OK",true)
   check(m.top.selectedAction.item.id=item.id,"Information uses the currently displayed Hero identity")
  end for
 end for
 applyHeroItem(a)
 check(m.heroBackdropPoster.uri=a.backdropUrl and m.heroBackdropPoster.width=1590 and m.heroBackdropPoster.loadHeight<=720,"real horizontal backdrop composes across the Hero within decode budget")
 applyHeroItem(b)
 check(m.heroBackdropPoster.uri=b.cover and m.heroBackdropPoster.loadDisplayMode="scaleToFit" and m.heroBackdropPoster.loadHeight=420,"vertical-only art stays proportional and below HD texture height")
 applyHeroItem({id:"c",itemType:"movie",title:"Film C"})
 check(m.heroTitleLabel.text="Film C" and m.heroBackdropPoster.uri="" and not m.heroBackdropPoster.visible,"no-image Hero cannot retain artwork from previous identity")
 m.top.visible=false:applyHeroItem(a)
 check(m.heroBackdropPoster.uri="","hidden Hero releases its bitmap URI")
 print "V171 HERO REGRESSIONS COMPLETE"
end sub
'''
WORKER='''
function DiskManifestValid(entry as object) as boolean
 return entry.prefix="valid-category"
end function
sub main()
 entry={kind:"movies",categoryId:"228",prefix:"valid-category",pages:1,totalAvailable:25,bytes:100}
 m.top={diskDescriptors:[entry],catalogGeneration:1}
 for turn=1 to 10
  m.diskCache=invalid:m.diskScope=invalid:m.diskGeneration=invalid
  executeDiskCatalog("https://example.test/catalog","scope","vod_streams","228",turn,1000,false)
  check(m.top.response.cacheHit and m.top.response.diskManifest.prefix="valid-category","download Task restart reuses explicit descriptor without deleting existing files")
 end for
 print "V171 DOWNLOAD CONTEXT REGRESSIONS COMPLETE"
end sub
'''
UI='''
sub main()
 m.top=fakeTree():m.top.figmaEnabled=true:m.top.visible=true:init()
 m.queryText="sim":m.searchRequestId=2
 m.top.searchResponse={requestId:2,items:[],totalCount:0,page:0,indexPending:"series"}
 onSearchResponse()
 check(m.resultsStatusLabel.text="Preparando busca de séries...","UI does not claim zero before Series index is ready")
 m.top.searchResponse.indexPending="":m.top.searchResponse.partial=true:onSearchResponse()
 check(m.resultsStatusLabel.text="Buscando no catálogo...","UI reports scan progress without a premature zero")
 m.top.searchResponse.partial=false:onSearchResponse()
 check(m.resultsStatusLabel.text="Nenhum resultado encontrado.","zero is final only after all requested sources finish")
 applySearchFilter()
 check(m.searchDebounce.control="start","confirmed query/filter changes are debounced")
 m.queryText="previous":m.keyboardInitialQuery="previous":m.isKeyboardOpen=true
 kb=fakeNode("keyboard"):kb.text="sim"
 m.activeSearchKeyboard=kb:m.searchKeyboardMount=invalid
 onSearchDraftChanged()
 check(m.queryText="sim" and m.searchDebounce.control="start","live Keyboard edits debounce without downloading per key")
 closeSearchKeyboard(false)
 check(m.queryText="previous" and m.activeSearchKeyboard=invalid,"cancel restores prior query and tears down Keyboard observer")
 suspendSearch():check(m.searchDebounce.control="stop","leaving Search cancels debounce")
 print "V171 SEARCH UI REGRESSIONS COMPLETE"
end sub
'''

POLICY='''
sub main()
 m.savedFiles={}:m.failWrite=false:m.removed=0:m.diskReads=0:m.maxRows=0
 hidden={movies:{"9":true}}
 m.top={cancelRequested:false,compactPolicy:{kind:"movies",categoryId:"228",adult:{"8":true,"228":false,"2":false,"9":false},hidden:hidden,key:"policy",rangeKey:"ranges"}}
 m.rawFixture="[":expected=0
 for i=0 to 129
  if i>0 then m.rawFixture=m.rawFixture+","
  cat="228"
  if i mod 17=0 then cat="8"
  if i mod 19=0 then cat="9"
  if i mod 13=0 then cat="2"
  if cat="228" then expected=expected+1
  m.rawFixture=m.rawFixture+FormatJson({stream_id:i+1,name:"Actual film",category_id:cat,container_extension:"mp4"})
 end for
 m.rawFixture=m.rawFixture+"]"
 manifest=DiskBuildFile("raw","compact","movies","228")
 check(manifest<>invalid and manifest.pageStats.pages.Count()=3 and manifest.pageStats.total=expected,"incremental download emits policy-specific numeric counts without a second catalog scan")
 stats={compact:manifest.pageStats}
 request={mode:"page",kind:"movies",categoryId:"228",requestId:1,diskCatalogs:[manifest],categories:[{id:"228",name:"Films"},{id:"8",name:"XXX"},{id:"9",name:"Hidden"}],hidden:hidden,diskPageStats:stats,page:0,pageSize:8}
 result=DiskResolvePage(request)
 check(result.items.Count()=8 and result.totalCount=expected and m.diskReads=1,"fresh cached category uses one compact block for first visible page")
 check(m.maxRows<=64 and manifest.residentCount=0,"policy counts preserve bounded blocks and zero resident catalog")
 request.categoryId="2":request.diskPageStats={}:request.diskRangePolicyKey="ranges"
 request.categories.Push({id:"2",name:"Second category"})
 before=m.diskReads:result=DiskResolvePage(request)
 check(result.items.Count()=8 and result.totalCount=manifest.categoryRanges["2"].count and m.diskReads-before<=2,"ignored category filter fallback uses numeric category ranges instead of rescanning or downloading the full dataset")
 request.diskRangePolicyKey="changed"
 before=m.diskReads:result=DiskResolvePage(request)
 check(m.diskReads-before=3,"policy changes invalidate range counts and recompute from bounded compact blocks")
 m.top.cancelRequested=true
 cancelled=DiskBuildFile("raw","interrupted","movies","228")
 check(cancelled=invalid,"cancelled compact build cannot publish a partial manifest")
 print "V171 COMPACTION POLICY REGRESSIONS COMPLETE"
end sub
'''
QUEUE='''
sub main()
 prepare():m.catalogDirty=false:m.requestCounter=0:m.xtreamTask={state:"DONE"}
 m.sectionScreen.pageRequest={kind:"movies",categoryId:"228"}
 m.xtreamQueue=[{reqType:"series_list",catId:"275",homeSeed:false},{reqType:"vod_streams",catId:"1",homeSeed:true},{reqType:"vod_streams",catId:"228",homeSeed:false}]
 processNextXtreamQueueItem()
 check(m.activeXtreamOp.catId="228" and m.activeXtreamOp.reqType="vod_streams","current visible category dispatches ahead of older categories and Home seed")
 check(m.xtreamTask.diskDescriptors<>invalid and m.xtreamTask.compactPolicy.categoryId="228","download Task receives explicit descriptors and selected policy")
 m.activeXtreamOp={reqType:"series_list",catId:"all",searchIndex:true}
 m.xtreamTask.cancelRequested=false
 prioritizeInteractiveCategory("movies","228")
 check(m.xtreamTask.cancelRequested=true,"interactive category cancels an unrelated global index cooperatively")
 m.activeXtreamOp={reqType:"vod_streams",catId:"228",homeSeed:true}
 m.xtreamTask.cancelRequested=false
 prioritizeInteractiveCategory("movies","228")
 check(not m.xtreamTask.cancelRequested and m.activeXtreamOp.homeSeed=false,"seed for exactly the requested category is promoted rather than cancelled")
 m.activeView="home":m.activeXtreamOp=invalid:m.isXtreamTaskBusy=false:m.catalogBusy=false:m.catalogQueue=[]:m.xtreamTask.state="DONE"
 m.xtreamQueue=[{reqType:"series_list",catId:"all",searchIndex:true}]
 processNextXtreamQueueItem()
 check(not m.isXtreamTaskBusy,"deferred global index is not accidentally dispatched as a Home seed")
 print "V171 NETWORK PRIORITY REGRESSIONS COMPLETE"
end sub
'''

CONTROL='''
sub main()
 prepare():m.catalogDirty=false:m.activeView="search"
 for i=1 to 20
  m.liveStreams.Push({id:i.ToStr(),title:"Channel",itemType:"live",categoryId:"1"})
 end for
 m.searchScreen=fakeNode("search"):m.searchScreen.searchRequest={requestId:1,query:"Channel",filterType:"live",page:0}
 ensureSearchIndexes("series"):ensureSearchIndexes("series")
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].searchIndex,"rapid requests deduplicate a required global index")
 m.activeXtreamOp=m.xtreamQueue.Pop():m.activeXtreamToken=9:m.isXtreamTaskBusy=true:m.xtreamTask={state:"RUN"}
 onSearchPageRequest()
 check(m.xtreamTask.cancelRequested=true and m.xtreamQueue.Count()=0,"switching from Series to Live cancels unwanted index without queuing another")
 m.xtreamTask.response={requestToken:9,requestType:"series_list",cancelled:true,isSuccess:false}
 onXtreamTaskResponse()
 check(m.searchScreen.lastMethod="requestSearchPage","returning during cancellation receives a fresh current query event")
 runRestarted()
 check(m.searchScreen.searchResponse.items.Count()=6,"Live results publish while the unrelated global index is cancelled")
 m.activeXtreamOp={reqType:"series_list",catId:"all",searchIndex:true,obsolete:true}:m.activeXtreamToken=10
 m.xtreamTask.response={requestToken:10,requestType:"series_list",isSuccess:true,diskManifest:{kind:"series",categoryId:"all"},diskCatalogs:[{kind:"series",categoryId:"all"}]}
 onXtreamTaskResponse()
 check(m.searchIndexes.Count()=0,"late obsolete global callback cannot install an index for a previous source")
 m.xtreamQueue=[]
 ensureSearchIndexes("movie")
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].reqType="vod_streams","Movies filter requests only its global index")
 ensureSearchIndexes("all")
 check(m.xtreamQueue.Count()=2 and m.xtreamQueue[1].reqType="series_list","All adds the second global source without duplicating the first")
 m.activeXtreamOp=m.xtreamQueue[0]:m.xtreamTask.cancelRequested=false
 m.searchScreen.searchRequest={requestId:2,query:"",filterType:"all",page:0}
 onSearchPageRequest()
 check(m.xtreamQueue.Count()=0 and m.xtreamTask.cancelRequested,"clearing query cancels pending indexing without a per-character restart")
 print "V171 SEARCH CANCELLATION REGRESSIONS COMPLETE"
end sub
'''

MYLIST='''
sub navigateToView(view as string,push=true as boolean)
 m.activeView=view:updateFigmaChrome()
end sub
sub main()
 prepare():m.catalogDirty=false:m.top.figmaEnabled=true:m.currentSectionKey="favorites"
 m.figmaSidebar=fakeNode("sidebar"):m.globalHeader=fakeNode("header"):m.homeScreen=fakeNode("home")
 m.allCategories=[{id:"all",name:"Todos"},{id:"Canais",name:"Canais"},{id:"Filmes",name:"Filmes"},{id:"Séries",name:"Séries"}]
 m.activeFilterCatObj=m.allCategories[0]:m.catIndex=0:m.catOffset=0:m.paged=true:m.totalItems=1:m.pageFavoriteIds={}
 m.filteredItems=[{id:"77",title:"Actual favorite",itemType:"movie"}]
 m.applyingPage=true:renderSidebar():renderGrid():m.applyingPage=false
 m.focusZone="sidebar":updateFigmaChrome()
 check(m.figmaSidebar.visible and m.figmaSidebar.activeIndex=4 and m.top.findNode("itemsContainer").translation[0]>=380,"My List sidebar is active and cannot overlap the content")
 check(onKeyEvent("left",true) and m.top.globalSidebarRequest,"left from first internal filter reaches global navigation")
 onGlobalSidebarRequested():check(m.top.sidebarFocused,"global sidebar receives explicit focus")
 onGlobalSidebarDismissed():restoreFocus()
 m.top.pageResponse={requestId:m.pageRequestId,items:m.filteredItems,totalCount:1,page:0,favoriteIds:{}}
 onPageResponse()
 check(m.focusZone="sidebar" and m.catIndex=0,"return from global navigation preserves internal filter after page refresh")
 onKeyEvent("right",true):check(m.catIndex=1,"internal filters stay separate from global menu")
 onKeyEvent("down",true):check(m.focusZone="grid","D-pad reaches favorite cards from internal filters")
 m.navStack=[]:onGlobalSidebarBack()
 check(m.activeView="home" and m.navStack.Count()=0,"Back from My List sidebar returns Home deterministically")
 print "V171 MY LIST FOCUS REGRESSIONS COMPLETE"
end sub
'''

def audit():
 s=(ROOT/'components/tasks/XtreamApiTask.brs').read_text()
 body=one('components/tasks/XtreamApiTask.brs','executeDiskCatalog')
 assert 'type(m.top.diskDescriptors)' in body and 'fs.Find("tmp:/", "jf_153_")' not in body
 assert s.index('executeDiskCatalog(url')<s.index('httpResult = PerformHttpGet')
 assert 'AsyncGetToFile' in (ROOT/'source/services/DiskCatalog.brs').read_text()
 home=ET.parse(ROOT/'components/screens/HomeScreen.xml').getroot()
 for n in ['heroVignetteLeft','heroVignetteBottom']:assert home.find(f".//*[@id='{n}']").get('uri','').startswith('pkg:/images/hero_blend_')
 assert home.find(".//*[@id='cwCountLabel']").get('visible')=='false'
 for p in (ROOT/'components').rglob('*.xml'):ET.parse(p)
 print('PASS: incremental file API path, explicit Task context, unified Hero overlays, XML')

def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);p.add_argument('--case',default='all');a=p.parse_args();audit()
 source=phase.source()+one('components/MainScene.brs','onSearchPageRequest')+one('components/MainScene.brs','ensureSearchIndexes')
 source=source.replace('rows.Push([(source.offset+i).ToStr(), "Fixture "+i.ToStr(), source.category, "", "mp4", i])','''title="Fixture "+i.ToStr()
 if m.fixtureSimpsons=true and i=21000 then title="Os Simpsons 1989"
 if m.fixtureSimpsons=true and i=21001 then title="Mônica e Amigos"
 rows.Push([(source.offset+i).ToStr(),title,source.category,"","mp4",i])''')
 with tempfile.TemporaryDirectory() as tmp:
  if a.case in ['all','policy']:
   import test_v153 as parser
   names=['DiskParserState','DiskCompactRow','DiskHydrate','DiskFlush','DiskFeed','DiskDelete','DiskCachePut','DiskPreferredFiles','DiskRowAllowed','DiskQuery','DiskQuickPage','DiskBuildFile','DiskNavigationPage','DiskMemoryPage','DiskMergePage']
   io=re.sub(r'(?ms)^function DiskWrite\(.*?^end function','''function DiskWrite(path as string,text as string) as boolean
 m.savedFiles[path]=text
 return true
end function''',parser.IO)
   io=re.sub(r'(?ms)^function DiskRead\(.*?^end function','''function DiskRead(path as string) as string
 m.diskReads=m.diskReads+1
 text=m.savedFiles[path]
 if text=invalid then return ""
 rows=ParseJson(text)
 if rows.Count()>m.maxRows then m.maxRows=rows.Count()
 return text
end function''',io)
   unit=ASSERT+brs_common()+functions('source/services/DiskCatalog.brs',names)+io+POLICY
   runner.run(a.brs,'v171-policy',unit,Path(tmp))
  if a.case in ['all','queue']:
   unit=re.sub(r'(?ms)^sub processNextXtreamQueueItem\(.*?^end sub',one('components/MainScene.brs','processNextXtreamQueueItem'),source)
   runner.run(a.brs,'v171-queue',unit+one('components/MainScene.brs','nextXtreamToken')+QUEUE,Path(tmp))
  if a.case in ['all','category']:runner.run(a.brs,'v171-category',source+CATEGORY,Path(tmp))
  if a.case in ['all','control']:
   unit=re.sub(r'(?ms)^sub queueXtreamRequest\(.*?^end sub',one('components/MainScene.brs','queueXtreamRequest'),source)
   runner.run(a.brs,'v171-control',unit+CONTROL,Path(tmp))
  if a.case in ['all','search']:
   search=re.sub(r'(?ms)^sub queueXtreamRequest\(.*?^end sub',one('components/MainScene.brs','queueXtreamRequest'),source)
   runner.run(a.brs,'v171-search',search+SEARCH,Path(tmp))
  if a.case in ['all','hero']:runner.run(a.brs,'v171-hero',ASSERT+brs_common()+(ROOT/'components/screens/HomeScreen.brs').read_text()+TREE+HERO,Path(tmp))
  if a.case in ['all','worker']:runner.run(a.brs,'v171-worker',ASSERT+brs_common()+one('components/tasks/XtreamApiTask.brs','executeDiskCatalog')+WORKER,Path(tmp))
  if a.case in ['all','ui']:runner.run(a.brs,'v171-search-ui',ASSERT+brs_common()+(ROOT/'components/screens/SearchScreen.brs').read_text()+TREE+UI,Path(tmp))
  if a.case in ['all','mylist']:
   nav=functions('components/MainScene.brs',['updateFigmaChrome','navigationNode','onGlobalSidebarRequested','onGlobalSidebarDismissed','onGlobalSidebarBack','onScreenNavigateBack'])
   runner.run(a.brs,'v171-mylist',source+nav+MYLIST,Path(tmp))
  if a.case in ['all','navigation']:
   nav=functions('components/MainScene.brs',['onScreenNavigateBack','navigationNode','updateFigmaChrome','onGlobalSidebarRequested','onGlobalSidebarDismissed'])
   case=v170.NAV.replace('["live","movies","series"]','["live","movies","series","favorites"]').replace('not m.figmaSidebar.visible and m.globalHeader.visible','m.figmaSidebar.visible=(kind="favorites") and m.globalHeader.visible')
   runner.run(a.brs,'v171-nav',ASSERT+brs_common()+TREE+nav+case,Path(tmp))
if __name__=='__main__':main()
