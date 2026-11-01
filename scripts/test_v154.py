#!/usr/bin/env python3
"""v1.5.4 real Root -> worker -> Section rendering, mocked native IO/SceneGraph.
Synthetic disk pages are generated in <=64-row blocks; no 50k metadata array.
"""
import argparse, re, subprocess, tempfile
from pathlib import Path
from test_cloud_regressions import ROOT, ASSERT, brs_common, functions
from test_v151 import TREE

def run(brs, label, source, directory):
 file=directory/(label+'.brs');file.write_text(source)
 lines=[]
 with tempfile.TemporaryFile(mode='w+') as errors:
  child=subprocess.Popen([brs,str(file)],cwd=directory,text=True,stdout=subprocess.PIPE,stderr=errors)
  for line in child.stdout:
   for secret in ['syntheticUser','syntheticPassword','syntheticToken']:
    assert secret not in line, 'Diagnostic secret leak'
   print(line,end='',flush=True);lines.append(line)
  code=child.wait();errors.seek(0);detail=errors.read()
 assert code==0 and not any('FAIL:' in line for line in lines) and any('REGRESSIONS COMPLETE' in line for line in lines), f'{label}: exit={code}\n{detail}'


IO = '''
function DiskRead(path as string) as string
 parts=path.Split("_")
 last=parts[parts.Count()-1]
 index=Val(last.Split(".")[0])
 prefix=Left(path,Len(path)-Len(last)-1)
 source=m.files[prefix]
 if source=invalid then return ""
 rows=[]
 for i=index*64 to index*64+63
  if i>=source.count then exit for
  rows.Push([(source.offset+i).ToStr(), "Fixture "+i.ToStr(), source.category, "", "mp4", i])
 end for
 if rows.Count()>m.maxRows then m.maxRows=rows.Count()
 return FormatJson(rows)
end function
sub DiskRemove(path as string)
 m.removes=m.removes+1
end sub
sub refreshHomeDynamicData()
 m.homeScreen.homeModel={recentMovies:m.catalogViews.recentMovies,recentSeries:m.catalogViews.recentSeries}
end sub
sub refreshOpenSectionIfVisible()
 ' Intentionally no incidental refresh: manifest -> pending page must be explicit.
end sub
sub publishCategoryManager()
end sub
sub processNextXtreamQueueItem()
end sub
sub queueXtreamRequest(reqType as string, catId="all" as string, targetId=0 as integer, forceRefresh=false as boolean)
 m.xtreamQueue.Push({reqType:reqType,catId:catId,targetId:targetId,forceRefresh:forceRefresh})
end sub
sub setup()
 m.top=fakeTree()
 init()
 m.sectionScreen=m.top
 m.homeScreen={}
 m.loginScreen={}
 m.currentAccount={isAuthenticated:true}
 m.activeSourceMode="xtream"
 m.diskCatalogs=[]:m.diskFailures={}:m.files={}:m.xtreamQueue=[]
 m.catalogTask={state:"DONE"}:m.catalogWatchdog={}
 m.catalogQueue=[]:m.catalogBusy=false:m.catalogRevision=1:m.catalogDirty=true
 m.catalogRequestCounter=0:m.navigationEpoch=1:m.catalogGeneration=1:m.scopeKey="fixture"
 m.homeRevision=0:m.homeProjectionRevision=0:m.homeProjectionSnapshot=invalid
 m.homeSeeds={movies:{tried:{a:true,b:true,c:true},pending:""},series:{tried:{a:true,b:true,c:true},pending:""}}
 m.hiddenCategories={live:{},movies:{"9":true},series:{}}
 m.liveStreams=[]:m.vodStreams=[]:m.seriesList=[]:m.favoritesList=[]:m.continueWatchingList=[]
 cats=[{id:"all",name:"All"},{id:"favorites",name:"Favorites"},{id:"1",name:"General"},{id:"2",name:"Other"},{id:"3",name:"Three"},{id:"4",name:"Four"},{id:"8",name:"XXX"},{id:"9",name:"Hidden"}]
 m.liveCategories=ParseJson(FormatJson(cats)):m.vodCategories=ParseJson(FormatJson(cats)):m.seriesCategories=ParseJson(FormatJson(cats))
 for i=1 to 1952
  m.liveStreams.Push({id:i.ToStr(),streamId:i,itemType:"live",title:"Channel",categoryId:"1"})
 end for
 m.maxRows=0:m.removes=0:m.activeView="section":m.isCatalogLoading=false
 m.syncOutcomes={}:m.isXtreamTaskBusy=false:m.diagnosticOverlay=invalid
 m.sectionScreen.navigationGeneration=1:m.sectionScreen.catalogGeneration=1
 m.catalogViews={recentMovies:[],recentSeries:[]}
end sub
sub openSection(kind as string, category="1" as string)
 m.currentSectionKey=kind
 m.top=m.sectionScreen
 m.top.visible=true
 data={section:kind,scopeKey:"fixture",defaultCategoryId:category,isLoading:false,errorMessage:"",title:kind,subtitle:"Fixture",totalCount:0,categories:m.liveCategories}
 applyPagedSectionData(data)
 m.activeFilterCatObj={id:category,name:"Category",categoryId:category,categoryName:"Category"}
 requestCurrentPage()
 onSectionPageRequest()
end sub
sub drain()
 for turn=1 to 12
  if not m.catalogBusy then processCatalogQueue()
  if not m.catalogBusy then exit for
  ' Delayed DONE arrives after response has armed a successor RUN, before thread starts.
  m.catalogTask.state="DONE"
  onCatalogStateChanged()
  check(m.catalogTask.request<>invalid,"delayed DONE preserves active worker request")
  m.catalogTask.request=ParseJson(FormatJson(m.catalogTask.request))
  m.catalogTask.state="RUN"
  m.top=m.catalogTask
  executeIndexOperation()
  m.top=m.sectionScreen
  m.catalogTask.state="DONE"
  onCatalogResponse()
 end for
 check(not m.catalogBusy and m.catalogQueue.Count()=0 and (not m.catalogDirty or m.activeView<>"home"),"worker queue settles without lost requests or rebuild loop")
 if m.sectionScreen.pageResponse<>invalid then onPageResponse()
end sub
sub refreshFixtureHome()
 origin=m.activeView
 m.activeView="home":processCatalogQueue():drain()
 m.activeView=origin
end sub
sub deliver(kind as string, category as string, count as integer, hit=false as boolean)
 prefix=kind+"-"+category
 offset=10000
 reqType="vod_streams"
 if kind="series" then
  offset=20000
  reqType="series_list"
 end if
 manifest={kind:kind,categoryId:category,prefix:prefix,pages:Int((count+63)/64),totalAvailable:count,bytes:count*64,filterIgnored:false,residentCount:0}
 m.files[prefix]={count:count,category:category,offset:offset+Val(category)*1000}
 m.diskCatalogs=DiskCachePut(m.diskCatalogs,manifest)
 m.activeXtreamToken=SafeToInt(m.activeXtreamToken,0)+1
 m.activeXtreamOp={reqType:reqType,catId:category,targetId:0,navEpoch:m.navigationEpoch}
 m.xtreamTask={response:{requestToken:m.activeXtreamToken,requestType:reqType,categoryId:category,isSuccess:true,diskManifest:manifest,diskCatalogs:m.diskCatalogs,cacheHit:hit}}
 m.xtreamQueue=[]
 onXtreamTaskResponse()
end sub
'''
PIPELINE='''
sub main()
 setup()
 openSection("live")
 drain()
 check(m.totalItems=1952 and m.visibleItems.Count()=8,"1952 resident live channels produce and publish eight real card slots")
 check(m.itemSlots[0].visible and m.itemSlots[0].titleText="Channel","live card fields reach actual Section renderGrid")
 check(m.xtreamQueue.Count()=0,"Live never uses category downloads or disk paging")
 openSection("movies")
 drain()
 check(m.sectionScreen.lastMethod="showCategoryLoading" or m.itemsHeaderLabel.text="Carregando categoria...","cache miss shows loading without publishing an empty response")
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].catId="1","50000-server-VOD scenario requests only selected real category")
 deliver("movies","1",350)
 drain()
 check(m.visibleItems.Count()=4 and m.totalItems=350 and m.posterSlots[0].visible,"350-item movie category reaches pageResponse and poster card fields")
 refreshFixtureHome()
 check(m.catalogViews.recentMovies.Count()>0,"movie seed completion populates Home projection on return")
 before=m.catalogRevision
 deliver("movies","1",350,true)
 drain()
 check(m.catalogRevision=before and not m.catalogDirty,"cache hit reads/publishes without dirtying or rebuilding index")
 openSection("series")
 drain()
 deliver("series","1",21000)
 drain()
 check(m.visibleItems.Count()=4 and m.totalItems=21000 and m.visibleItems[0].itemType="series","21000 series paginate into series cards, not episodes")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0 and m.maxRows<=64,"VOD/series pools stay empty with bounded disk read buffers")
 refreshFixtureHome()
 previous=FormatJson(m.catalogViews.recentSeries)
 previousMovies=FormatJson(m.catalogViews.recentMovies)
 for cycle=1 to 100
  for each kind in ["live","movies","series"]
   m.activeView="home"
   refreshHomeDynamicData()
   m.activeView="section"
   openSection(kind)
   drain()
   check(m.visibleItems.Count()>0,"100 navigation cycles keep category pages visible")
  end for
  check(FormatJson(m.catalogViews.recentSeries)=previous and FormatJson(m.catalogViews.recentMovies)=previousMovies,"Home remains deterministic across navigation without new data")
  check(m.xtreamQueue.Count()=0 and m.vodStreams.Count()=0 and m.seriesList.Count()=0,"100 cycles never trigger full sync or global media arrays")
 end for
 for each category in ["2","3","4"]
  openSection("movies",category)
  deliver("movies",category,3)
  drain()
 end for
 movies=0
 for each entry in m.diskCatalogs
  if entry.kind="movies" then movies=movies+1
 end for
 check(movies=3 and m.removes>0,"four movie categories enforce LRU eviction without unlimited cache growth")
 check(m.catalogViews.recentMovies.Count()=6,"LRU eviction does not erase bounded Home launch snapshot")
 openSection("movies","all")
 drain()
 check(m.xtreamQueue.Count()=0 and m.itemsHeaderLabel.text="Selecione uma categoria à esquerda.","All on-demand requires real category without global request")
 m.files.Delete("movies-2")
 openSection("movies","2")
 drain()
 check(m.xtreamQueue.Count()>0 and m.xtreamQueue[m.xtreamQueue.Count()-1].forceRefresh,"missing compact page automatically forces controlled reload")
 m.sectionScreen.categorySelected={section:"movies",categoryId:"2"}
 onSectionCategorySelected()
 check(m.xtreamQueue.Count()>0,"recovery remains queued until missing category completes")
 deliver("movies","2",3)
 drain()
 openSection("movies","2")
 m.activeView="home":m.navigationEpoch=m.navigationEpoch+1
 before=m.sectionScreen.pageResponse.requestId
 deliver("movies","2",3)
 drain()
 check(m.sectionScreen.pageResponse.requestId=before and m.pendingSectionPage=invalid,"late manifest caches data but never publishes to departed section")
 print "V154 PIPELINE REGRESSIONS COMPLETE"
end sub
'''
SEEDS='''
sub main()
 setup()
 m.homeSeeds={}
 m.activeView="home"
 m.xtreamQueue=[]
 seedDiskHome("movies",m.vodCategories)
 check(m.xtreamQueue.Count()=1 and m.xtreamQueue[0].catId="1","Home movie seed selects first permitted real category deterministically")
 seedDiskHome("movies",m.vodCategories)
 check(m.xtreamQueue.Count()=1,"repeated refresh cannot advance or duplicate pending seed")
 m.activeView="home"
 deliver("movies","1",0)
 drain()
 check(m.homeSeeds.movies.pending="2","confirmed empty first movie seed advances once to next permitted category")
 deliver("movies","2",350)
 drain()
 check(m.catalogViews.recentMovies.Count()=6,"non-empty movie seed publishes small Home projection")
 snapshot=FormatJson(m.catalogViews.recentMovies)
 m.catalogDirty=true:processCatalogQueue():drain()
 check(snapshot=FormatJson(m.catalogViews.recentMovies),"same inputs yield identical Home on rebuild")
 check(not m.homeSeeds.movies.tried.DoesExist("8") and not m.homeSeeds.movies.tried.DoesExist("9"),"adult and manually hidden categories cannot seed Home")
 print "V154 SEED REGRESSIONS COMPLETE"
end sub
'''

URLS='''
sub executeDiskCatalog(url as string, scope as string, reqType as string, category as string, token as integer, timeoutMs as integer, force as boolean)
 m.capturedUrl=url:m.capturedScope=scope:m.capturedCategory=category
end sub
sub main()
 m.top={requestToken:7,requestType:"vod_streams",serverUrl:"https://example.test/",username:"syntheticUser",password:"syntheticPassword",categoryId:"123",targetId:0,forceRefresh:false,timeoutMs:15000}
 executeXtreamRequest()
 check(Instr(1,m.capturedUrl,"action=get_vod_streams&category_id=123")>0 and m.capturedCategory="123","movie request passes real selected category through file-download route")
 check(m.capturedScope<>"" and Instr(1,m.capturedScope,"syntheticUser")=0,"disk scope is derived without plaintext credentials")
 m.top.requestType="series_list":m.top.categoryId="456"
 executeXtreamRequest()
 check(Instr(1,m.capturedUrl,"action=get_series&category_id=456")>0,"series category uses get_series, not series_info or episodes")
 recent=CatalogRecentItems([{id:"z",addedTimestamp:7},{id:"a",addedTimestamp:7}])
 reverse=CatalogRecentItems([{id:"a",addedTimestamp:7},{id:"z",addedTimestamp:7}])
 check(FormatJson(recent)=FormatJson(reverse) and recent[0].id="a","equal timestamps use stable ID ordering independent of file/cache traversal")
 print "V154 URL REGRESSIONS COMPLETE"
end sub
'''

def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);p.add_argument('--case',default='all');p.add_argument('--quick',action='store_true');a=p.parse_args()
 names=['processCatalogQueue','onCatalogStateChanged','onCatalogResponse','queueCatalogQuery','onSectionPageRequest','onSectionCategorySelected','markCatalogDirty','onXtreamTaskResponse']
 disk=['DiskHydrate','DiskDelete','DiskCachePut','DiskPreferredFiles','DiskRowAllowed','DiskVisibleItem','DiskQuery','DiskQuickPage','DiskDecorateStore','DiskDecorateSummary','DiskNavigationPage','DiskMemoryPage','DiskMergePage','DiskSearchPage']
 source=ASSERT+brs_common()+functions('components/MainScene.brs',names)+functions('components/tasks/CatalogIndexTask.brs',['executeIndexOperation'])+functions('source/services/DiskCatalog.brs',disk)+(ROOT/'components/screens/SectionPreviewScreen.brs').read_text()+(ROOT/'source/services/EpgService.brs').read_text()+TREE+IO
 cases={'pipeline':PIPELINE,'seeds':SEEDS,'urls':URLS}
 if a.quick:cases={k:v.replace('21000','128').replace('for cycle=1 to 100','for cycle=1 to 2') for k,v in cases.items()}
 with tempfile.TemporaryDirectory() as tmp:
  for name,test in cases.items():
   if a.case in ['all',name]:
    unit=source+test
    if name=='urls':unit=ASSERT+brs_common()+functions('components/tasks/XtreamApiTask.brs',['executeXtreamRequest'])+test
    run(a.brs,name,unit,Path(tmp))
  baseline=subprocess.check_output(['git','show','7018de8:components/MainScene.brs'],cwd=ROOT,text=True)
  old=re.search(r'(?ms)^sub onCatalogStateChanged\(\).*?^end sub',baseline)[0]
  test='''
sub processCatalogQueue()
end sub
sub main()
 m.catalogBusy=true:m.catalogTask={state:"DONE",request:{requestId:2}}
 onCatalogStateChanged()
 check(m.catalogTask.request=invalid,"v1.5.3 reproduced: delayed DONE erases armed successor request")
 print "V153 BASELINE RACE REGRESSIONS COMPLETE"
end sub
'''
  run(a.brs,'baseline-race',ASSERT+old+test,Path(tmp))
if __name__=='__main__':main()
