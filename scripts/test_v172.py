#!/usr/bin/env python3
"""v1.7.2 regression: real category activation, bounded source windows and personal pages."""
import argparse,tempfile
from pathlib import Path
import test_v160 as phase
import test_v154 as runner
from test_cloud_regressions import ROOT
CATEGORY='''
sub main()
 prepare():m.catalogDirty=false:m.sectionScreen.bindCategoryActivation=true
 seedFixture("movies","1",25):seedFixture("movies","2",20):seedFixture("movies","3",12)
 openSection("movies","1"):runRestarted()
 check(m.visibleItems.Count()>0,"initial category publishes")
 m.top=m.sectionScreen:m.catIndex=2:m.focusZone="sidebar"
 applyCategoryFilter({id:"2",categoryId:"2",name:"Comédia",categoryName:"Comédia"}):onSectionCategorySelected()
 check(m.activeFilterCatObj.id="2" and m.itemPage=0,"explicit selection activates category 2 and resets page")
 check(m.catalogTask.request.categoryId="2","explicit Root selection dispatches the new category without focus side effects")
 runRestarted()
 check(m.sectionScreen.pageResponse.categoryId="2" and m.visibleItems.Count()>0,"new category reaches matching UI cards")
 print "V172 CATEGORY REGRESSIONS COMPLETE"
end sub
'''

RAPID='''
sub selectCategory(id as string)
 m.focusZone="sidebar"
 before=m.pageRequestId
 applyCategoryFilter({id:id,categoryId:id,name:"Category "+id,categoryName:"Category "+id})
 onSectionCategorySelected()
 check(m.pageRequestId=before+1,"one confirmation emits exactly one first-page request")
 onSectionPageRequest()
 check(m.catalogQueue.Count()=0,"repeated observer cannot duplicate the explicit request")
end sub
sub main()
 for each kind in ["movies","series"]
  prepare():m.catalogDirty=false:m.top.figmaEnabled=true:m.sectionScreen.bindCategoryActivation=true
  for each id in ["1","2","3"]
   seedFixture(kind,id,25)
  end for
  openSection(kind,"1"):runRestarted()
  for each id in ["2","3","2"]
   selectCategory(id):runRestarted()
   check(m.sectionScreen.pageResponse.categoryId=id and m.visibleItems[0].categoryId=id,"movie/series category publishes only matching rows")
  end for
  check(m.xtreamQueue.Count()=0,"returning to cached category uses no downloads")
  for turn=1 to 30
   id=((turn mod 3)+1).ToStr()
   old=m.catalogTask.request
   selectCategory(id)
   if old<>invalid then
    m.catalogTask.response={requestId:old.requestId,mode:"page",kind:kind,categoryId:old.categoryId}
    onCatalogResponse()
    check(m.catalogBusy and m.catalogTask.request.categoryId=id,"late page cannot clear loading or replace current request")
   end if
  end for
  runRestarted()
  check(m.visibleItems.Count()=8 and m.visibleItems[0].categoryId=id,"30 rapid changes settle on the final category")
  current=m.sectionScreen.pageResponse
  current.categoryContext=current.categoryContext-1
  m.top.pageResponse=current:onPageResponse()
  check(m.visibleItems[0].categoryId=id,"old selection context is rejected even with a matching page ID")
 end for
 prepare():m.catalogDirty=false:m.sectionScreen.bindCategoryActivation=true
 seedFixture("movies","1",25):openSection("movies","1"):runRestarted()
 selectCategory("2")
 check(not m.catalogBusy and m.xtreamQueue.Count()=1,"uncached new category waits for its one targeted network request")
 deliver("movies","2",25):runRestarted()
 check(m.visibleItems[0].categoryId="2","network manifest resumes the exact activated selection")
 print "V172 RAPID CATEGORY REGRESSIONS COMPLETE"
end sub
'''
SEARCH='''
sub main()
 prepare():m.catalogDirty=false:m.fixtureSimpsons=true
 for i=1 to 2000
  m.liveStreams.Push({id:i.ToStr(),title:"Os Simpsons TV",itemType:"live",categoryId:"1"})
 end for
 seedFixture("movies","1",50000):seedFixture("series","275",21037)
 m.diskCatalogs[0].categoryId="all":m.diskCatalogs[1].categoryId="all"
 request={mode:"search",localDirect:true,globalSearch:true,query:"Os Simpsons",filterType:"all",page:0,scopeKey:"fixture",requestId:1,revision:1,live:m.liveStreams,liveCategories:m.liveCategories,vodCategories:m.vodCategories,seriesCategories:m.seriesCategories,hidden:m.hiddenCategories,diskCatalogs:m.diskCatalogs,favorites:[]}
 turns=0
 while true
  m.store=invalid:m.top={request:request}:executeIndexOperation()
  result=m.top.response.page
  check(result.groups.live.Count()<=6 and result.groups.movies.Count()<=6 and result.groups.series.Count()<=6,"each source has its own bounded result window")
  check(result.items.Count()<=18 and m.maxRows<=64,"multisource query stays bounded to eighteen results and one disk block")
  if not result.hasContinuation then exit while
  request.searchCursors=result.searchCursors:request.sourceResults=result.sourceResults
  turns=turns+1:check(turns<55,"all source scans terminate")
 end while
 check(result.groups.live.Count()=6 and result.groups.movies.Count()=1 and result.groups.series.Count()=1,"six Live matches cannot suppress matching Movie and Series")
 check(result.groups.series[0].title="Os Simpsons 1989" and result.allSourcesComplete,"final completion includes the actual series beyond the first blocks")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0,"50000 movies and 21037 series never become resident pools")
 request.filterType="series":request.query="sim":request.searchCursors=invalid:request.sourceResults=invalid
 while true
  m.top.request=request:executeIndexOperation():result=m.top.response.page
  if not result.hasContinuation then exit while
  request.searchCursors=result.searchCursors:request.sourceResults=result.sourceResults
 end while
 check(result.groups.series.Count()=1 and result.groups.live.Count()=0,"Series-only sim finds Simpsons independently")
 m.fixtureSmallSimpsons=true
 for each manifest in m.diskCatalogs
  m.files[manifest.prefix].count=1:manifest.pages=1:manifest.totalAvailable=1
 end for
 request.filterType="all":request.query="sim":request.searchCursors=invalid:request.sourceResults=invalid:request.diskCatalogs=m.diskCatalogs
 m.top.request=request:executeIndexOperation():result=m.top.response.page
 check(result.groups.live.Count()>0 and result.groups.movies.Count()>0 and result.groups.series.Count()>0,"All partial sim finds all three sources")
 print "V172 MULTISOURCE SEARCH REGRESSIONS COMPLETE"
end sub
'''
STRESS='''
sub main()
 prepare():m.catalogDirty=false:m.top.figmaEnabled=true:m.sectionScreen.bindCategoryActivation=true
 m.liveStreams=[{id:"1",streamId:1,itemType:"live",title:"Channel",categoryId:"1"}]
 m.vodCategories.Push({id:"5",name:"Five"}):m.seriesCategories.Push({id:"5",name:"Five"}):m.liveCategories.Push({id:"5",name:"Five"})
 m.favoritesList=[{id:"1",itemType:"live"}]
 for cycle=1 to 100
  m.activeView="home"
  for each kind in ["movies","series"]
   m.activeView="section":m.currentSectionKey=kind
   seedFixture(kind,"1",8):openSection(kind,"1"):runRestarted()
   for each category in ["1","2","3","4","5"]
    seedFixture(kind,category,8)
    m.catIndex=0:m.focusZone="sidebar"
    applyCategoryFilter({id:category,categoryId:category,name:category,categoryName:category}):onSectionCategorySelected():runRestarted()
    check(m.visibleItems.Count()>0 and m.visibleItems[0].categoryId=category,"stress category stays deterministic")
   end for
   m.activeView="home"
  end for
  m.activeView="search"
  result=DiskResolveSearch({kind:"search",query:"Channel",filterType:"live",page:0,pageSize:6,live:m.liveStreams,liveCategories:m.liveCategories,vodCategories:m.vodCategories,seriesCategories:m.seriesCategories,hidden:m.hiddenCategories,favorites:m.favoritesList,diskCatalogs:[]})
  check(result.items.Count()=1,"stress search remains available")
  m.activeView="section":openSection("favorites","all"):runRestarted()
  check(m.visibleItems.Count()=1,"stress personal page remains available")
  openSection("live","1"):runRestarted():m.activeView="home"
  check(m.diskCatalogs.Count()<=6 and m.maxRows<=64 and m.vodStreams.Count()=0 and m.seriesList.Count()=0 and m.xtreamQueue.Count()=0,"100-cycle path retains bounded cache, pages and empty global pools")
 end for
 print "V172 FULL NAVIGATION STRESS REGRESSIONS COMPLETE"
end sub
'''
MYLIST='''
sub queuePersonalProjection()
end sub
sub syncInMemoryPersistenceToScreens()
end sub
sub dispatchStorageAction(payload as object)
 m.persistedAction=payload
end sub
sub main()
 prepare():m.catalogDirty=false:m.top.figmaEnabled=true:m.sectionScreen.bindCategoryActivation=true
 seedFixture("movies","1",25):seedFixture("series","1",25)
 m.liveStreams=[{id:"1",streamId:1,itemType:"live",title:"Actual channel",categoryId:"1"}]
 m.favoritesList=[{id:"1",itemType:"live"},{id:"10002",itemType:"movie"},{id:"10003",itemType:"series"}]
 for each filter in ["all","Canais","Filmes","Séries"]
  openSection("favorites",filter):runRestarted()
  expected=1
  if filter="all" then expected=3
  check(m.visibleItems.Count()=expected,"personal filter resolves only saved IDs from real source types")
 end for
 openSection("favorites","Filmes"):runRestarted()
 handleToggleFavoriteInMemoryAndPersist(m.visibleItems[0]):runRestarted()
 check(m.visibleItems.Count()=0 and m.totalItems=0,"unfavorite immediately refreshes the active personal page")
 check(m.favoritesList.Count()=2 and m.persistedAction.op="toggle_favorite","unfavorite persists without losing other source favorites")
 check(m.xtreamQueue.Count()=0 and m.vodStreams.Count()=0 and m.seriesList.Count()=0,"all personal filters and removal require no global download or resident VOD")
 print "V172 MY LIST REGRESSIONS COMPLETE"
end sub
'''
UI='''
sub main()
 m.top=fakeTree():m.top.figmaEnabled=true:m.top.visible=true:init()
 m.queryText="Os Simpsons":m.searchRequestId=1
 groups={live:[{id:"l",title:"Actual channel",itemType:"live"}],movies:[{id:"m",title:"Actual movie",itemType:"movie"}],series:[{id:"s",title:"Actual series",itemType:"series"}]}
 m.top.searchResponse={requestId:1,items:[],groups:groups,sourceTotals:{live:1,movies:1,series:1},totalCount:3,page:0,allSourcesComplete:false,indexPending:"series"}
 onSearchResponse()
 check(m.visibleResults.Count()=3 and m.groupRows.Count()=3,"All filter renders separate source groups")
 check(m.resultsStatusLabel.text="Buscando também em Filmes e Séries...","Live results never imply premature global completion")
 m.focusZone="results":m.resIndex=0:onKeyEvent("down",true)
 check(m.visibleResults[m.resIndex].id="m","D-pad navigates between source rows")
 onKeyEvent("down",true):onKeyEvent("OK",true)
 check(m.top.selectedResult.id="s","selecting Series opens the Series item, not the first Live match")
 m.searchGroups.movies=[]:renderSearchGroups()
 check(m.groupRows.Count()=2,"empty groups are omitted")
 print "V172 GROUPED UI REGRESSIONS COMPLETE"
end sub
'''

def main():
 from test_cloud_regressions import ASSERT,brs_common,functions
 from test_v151 import TREE
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);p.add_argument('--case',default='all');a=p.parse_args()
 home=(ROOT/'components/screens/HomeScreen.brs').read_text()+(ROOT/'components/screens/HomeScreen.xml').read_text()
 assert 'hero' not in home.lower()
 assert not list((ROOT/'images').glob('hero_blend*'))
 source=phase.source()
 source=source.replace('rows.Push([(source.offset+i).ToStr(), "Fixture "+i.ToStr(), source.category, "", "mp4", i])','''title="Fixture "+i.ToStr()
 if m.fixtureSimpsons=true and (i=21000 or m.fixtureSmallSimpsons=true) then title="Os Simpsons 1989"
 rows.Push([(source.offset+i).ToStr(),title,source.category,"","mp4",i])''')
 with tempfile.TemporaryDirectory() as tmp:
  for name,case in [('category',CATEGORY),('rapid',RAPID),('search',SEARCH),('stress',STRESS)]:
   if a.case in ['all',name]:runner.run(a.brs,'v172-'+name,source+case,Path(tmp))
  if a.case in ['all','mylist']:runner.run(a.brs,'v172-mylist',source+functions('components/MainScene.brs',['handleToggleFavoriteInMemoryAndPersist'])+MYLIST,Path(tmp))
  if a.case in ['all','ui']:runner.run(a.brs,'v172-ui',ASSERT+brs_common()+(ROOT/'components/screens/SearchScreen.brs').read_text()+TREE+UI,Path(tmp))
if __name__=='__main__':main()
