#!/usr/bin/env python3
"""Real scanner/query/LRU functions, virtual disk and byte buffers at native IO boundary.
No 50k object array is constructed; virtual pages synthesize at most 64 rows.
"""
import argparse,tempfile,re
from pathlib import Path
from test_cloud_regressions import ROOT,ASSERT,brs_common,functions,run
IO='''
function DiskFileSize(path as string) as integer
 return Len(m.rawFixture)
end function
function DiskReadBytes(path as string, offset as integer, length as integer) as dynamic
 if offset+length>Len(m.rawFixture) then return invalid
 bytes=[]
 for i=offset+1 to offset+length
  bytes.Push(Asc(Mid(m.rawFixture,i,1)))
 end for
 return bytes
end function

function DiskUtf8Size(text as string) as integer
 return Len(text)
end function
function DiskNewBytes() as object
 return {text: "", Push: sub(byte as integer)
 m.text = m.text + Chr(byte)
 end sub, Count: function() as integer
 return Len(m.text)
 end function, ToAsciiString: function() as string
 return m.text
 end function}
end function
function DiskWrite(path as string, text as string) as boolean
 return not m.failWrite
end function
sub DiskRemove(path as string)
 m.removed = m.removed + 1
end sub
function DiskRead(path as string) as string
 m.readCalls=SafeToInt(m.readCalls,0)+1
 ' A virtual dataset is generated page by page; never an array of the whole catalog.
 parts = path.Split("_")
 index = Val(parts[parts.Count()-1].Split(".")[0])
 kind = "movies"
 total = m.movieCount
 if Instr(1,path,"series") > 0 then
  kind = "series"
  total = m.seriesCount
 end if
 rows=[]
 for i=m.baseOffset+index*64 to m.baseOffset+index*64+63
  if i>=total then exit for
  rows.Push([i.ToStr(), "Item " + i.ToStr(), "1", "", "mp4", i])
 end for
 if rows.Count()>m.maxResidentRows then m.maxResidentRows=rows.Count()
 return FormatJson(rows)
end function
sub feedText(state as object, text as string)
 bytes=[]
 for i=1 to Len(text)
  bytes.Push(Asc(Mid(text,i,1)))
 end for
 DiskFeed(state,bytes)
end sub
'''
SCANNER=r'''
sub main()
 m.written=0:m.maxBatch=0:m.removed=0:m.failWrite=false
 row=DiskCompactRow({stream_id:11,series_id:22,name:"Fixture",category_id:"1"},"series")
 check(row[0]="22","series identity uses series_id even when stream_id also exists")
 state=DiskParserState("virtual", "movies", "1")
 feedText(state,"[")
 for i=1 to 1024
  if i>1 then feedText(state,",")
  ' Escapes, nested braces, arrays and block boundaries exercise real state machine.
  text="{""stream_id"":1,""name"":""Title { \""quoted\"""",""category_id"":""1"",""info"":{""nested"":[""}"",""[""]}}"
  for n=1 to Len(text) step 7
   feedText(state,Mid(text,n,7))
  end for
 end for
 feedText(state,"]")
 DiskFlush(state)
 check(not state.failed and state.ended and state.count=1024,"incremental JSON object parsing across quotes, escapes and arbitrary chunk boundaries")
 check(m.written=1024 and m.maxBatch=64 and state.batch.Count()=0,"all items written; resident write buffer never exceeds 64")
 bad=DiskParserState("virtual","movies","1")
 feedText(bad,"{}")
 check(bad.failed,"HTTP 200 object cannot masquerade as a catalog array")
 bad=DiskParserState("virtual","movies","1")
 feedText(bad,"[{"+Chr(34)+"stream_id"+Chr(34)+":1,")
 check(not bad.ended and bad.depth>0,"unfinished JSON cannot be published as a completed manifest")
 mismatch=DiskParserState("virtual","movies","9")
 feedText(mismatch,"[{"+Chr(34)+"stream_id"+Chr(34)+":1,"+Chr(34)+"category_id"+Chr(34)+":"+Chr(34)+"2"+Chr(34)+"}]")
 check(mismatch.mismatch,"ignored category filter detected during scanning")
 m.failWrite=true
 DiskFlush(mismatch)
 check(mismatch.failed,"disk capacity/write error is explicit, not successful truncation")
 m.failWrite=false
 m.rawFixture="["
 for i=1 to 1024
  if i>1 then m.rawFixture=m.rawFixture+","
  m.rawFixture=m.rawFixture+FormatJson({stream_id:i,category_id:"1",name:"Movie"})
 end for
 m.rawFixture=m.rawFixture+"]"
 manifest=DiskBuildFile("raw","virtual","movies","1")
 check(manifest<>invalid and manifest.totalAvailable=1024 and manifest.residentCount=0,"file scanner publishes completed descriptor after exact-size final read")
 m.failWrite=true
 manifest=DiskBuildFile("raw","virtual","movies","1")
 check(manifest=invalid,"file write failure cannot publish a partial successful catalog")
 print "SCANNER REGRESSIONS COMPLETE"
end sub
'''
QUERY='''
sub main()
 m.baseOffset=0:m.movieCount=2048:m.seriesCount=1024:m.maxResidentRows=0:m.removed=0
 store={disk:[{kind:"movies",categoryId:"all",prefix:"movies",pages:32,totalAvailable:2048},{kind:"series",categoryId:"all",prefix:"series",pages:16,totalAvailable:1024}], hidden:{movies:{},series:{}},diskAdultMaps:{movies:{"1":false},series:{"1":false}},favoriteIds:{"movie:49999":true}}
 result=DiskQuery(store,{kind:"movies",categoryId:"all",page:255,pageSize:8})
 check(result.totalCount=2048 and result.items.Count()=8 and result.items[7].id="2047","final page accessible without truncation (bounded native-interpreter fixture)")
 result=DiskQuery(store,{mode:"search",query:"Item 2047",filterType:"all",page:0,pageSize:6})
 check(result.totalCount=1 and result.items[0].id="2047","global search scans persisted rows without a resident object index")
 m.movieCount=128
 m.seriesCount=0
 store.disk=[{kind:"movies",categoryId:"all",prefix:"movies",pages:2,totalAvailable:128}]
 store.favoriteIds={"movie:127":true}
 result=DiskQuery(store,{kind:"movies",categoryId:"9",page:0,pageSize:8})
 check(result.totalCount=0,"unfiltered provider dataset is projected using actual row category IDs")
 store.hidden.movies["1"]=true
 result=DiskQuery(store,{kind:"movies",categoryId:"all",page:0,pageSize:8})
 check(result.totalCount=0,"hidden category excluded from normal disk projection")
 result=DiskQuery(store,{kind:"favorites",categoryId:"Filmes",page:0,pageSize:8})
 check(result.totalCount=1 and result.items[0].id="127","explicit favorite resolves by ID without resident VOD catalog and may bypass manual hiding")
 store.diskAdultMaps.movies["1"]=true
 result=DiskQuery(store,{kind:"favorites",categoryId:"Filmes",page:0,pageSize:8})
 check(result.totalCount=0,"adult policy still overrides favorite")
 check(m.maxResidentRows<=64,"disk query materializes at most one 64-row read buffer plus one result page")
 print "DISK QUERY REGRESSIONS COMPLETE"
end sub
'''
CACHE='''
sub main()
 m.removed=0
 cache=[]
 for cycle=1 to 100
  for each category in ["A","B","C","D","A"]
   cache=DiskCachePut(cache,{kind:"movies",categoryId:category,prefix:"virtual",pages:1,bytes:100,filterIgnored:false})
   check(cache.Count()<=3,"100-cycle category LRU never exceeds three datasets")
  end for
 end for
 check(m.removed>0 and cache[cache.Count()-1].categoryId="A","A reloads after eviction and becomes most recent")
 cache=DiskCachePut(cache,{kind:"movies",categoryId:"9",prefix:"ignored",pages:1,bytes:100,filterIgnored:true})
 check(cache.Count()=1,"ignored filter fallback never retains overlapping full datasets")
 print "CACHE REGRESSIONS COMPLETE"
end sub
'''

PROJECTION='''
sub main()
 m.baseOffset=0:m.movieCount=128:m.seriesCount=128:m.maxResidentRows=0
 manifests=[{kind:"movies",categoryId:"all",prefix:"movies",pages:2,totalAvailable:128},{kind:"series",categoryId:"all",prefix:"series",pages:2,totalAvailable:128}]
 store=BuildNavigationIndex({revision:1,scopeKey:"fixture",live:[],movies:[],series:[],liveCategories:[],vodCategories:[{id:"1",name:"Cinema"}],seriesCategories:[{id:"1",name:"Drama"}],hidden:{},diskEnabled:true,diskCatalogs:manifests,favorites:[{id:"127",itemType:"movie"}],progress:[{id:"1",itemType:"movie",categoryId:"1",positionSecs:100,durationSecs:1000,updatedAt:1}]})
 summary=NavigationSummary(store)
 check(store.byId.Count()=0 and store.search.Count()=0,"VOD/series do not enter resident by-ID or search object maps")
 check(summary.recentMovies.Count()=6 and summary.recentMovies[0].id="127" and summary.recentSeries.Count()=6,"Home latest six posters produced by bounded disk scan")
 check(summary.continueWatching.Count()=1 and summary.continueWatching[0].parentItem.id="1","resume resolves from small persisted metadata without resident catalog")
 check(summary.totalAvailable.movies=128 and summary.residentCount.movies=6 and summary.catalogPoolResidentCount.movies=0,"known availability differs from resident count")
 result=NavigationPage(store,{kind:"movies",categoryId:"all",page:15,pageSize:8})
 check(result.totalCount=128 and result.items[7].id="127","scalar page counts support direct last-page retrieval")
 check(store.diskStats.movies.pages.Count()=2 and m.maxResidentRows=64,"only scalar per-page counts persist in the index")
 before=m.readCalls
 channel={id:"9",itemType:"live",title:"Channel"}
 store.search=[{item:channel,kind:"live",text:"channel"}]
 store.favoritesByType.Canais=[channel]
 result=NavigationSearchPage(store,{query:"channel",filterType:"live",page:0})
 check(result.items.Count()=1 and m.readCalls=before,"live search never reads VOD/series disk datasets")
 result=NavigationPage(store,{kind:"favorites",categoryId:"Canais",page:0,pageSize:8})
 check(result.items.Count()=1 and m.readCalls=before,"live favorites never scan VOD/series datasets")
 print "HOME DISK REGRESSIONS COMPLETE"
end sub
'''


RELEASE='''
sub main()
 m.top={detailedInfo:{episodes:[1,2]},itemData:{id:"1"}}
 m.playbackMetadata={seasons:[1]}
 m.seasonsData=[1]:m.episodesMap={"1":[1]}:m.currentEpisodes=[1]:m.visibleEpisodes=[1]
 m.coverPoster={uri:"https://example.test/cover.png"}
 releaseDetails()
 check(m.playbackMetadata=invalid and m.top.detailedInfo=invalid and m.top.itemData=invalid,"leaving detail releases copied API metadata")
 check(m.seasonsData.Count()=0 and m.episodesMap.Count()=0 and m.currentEpisodes.Count()=0 and m.coverPoster.uri="","episode lists and cover references are released")
 print "DETAIL RELEASE REGRESSIONS COMPLETE"
end sub
'''

def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);p.add_argument('--quick',action='store_true');p.add_argument('--case',default='all');a=p.parse_args()
 names=['DiskParserState','DiskCompactRow','DiskHydrate','DiskFlush','DiskFeed','DiskDelete','DiskCachePut','DiskPreferredFiles','DiskVisibleItem','DiskRowAllowed','DiskQuery','DiskQuickPage','DiskBuildFile','DiskDecorateStore','DiskDecorateSummary','DiskNavigationPage','DiskMergePage','DiskSearchPage','DiskMemoryPage']
 source=ASSERT+brs_common()+functions('source/services/DiskCatalog.brs',names)+functions('components/screens/DetailScreen.brs',['releaseDetails'])+IO
 source=source.replace('    text = FormatJson(state.batch)', '    if state.batch.Count() > m.maxBatch then m.maxBatch = state.batch.Count()\n    m.written = m.written + state.batch.Count()\n    text = FormatJson(state.batch)')
 cases={'release':RELEASE,'scanner':SCANNER,'projection':PROJECTION,'cache':CACHE,'query':QUERY, 'query20k':QUERY.replace('m.movieCount=2048:m.seriesCount=1024','m.movieCount=50000:m.seriesCount=20000').replace('pages:32,totalAvailable:2048','pages:782,totalAvailable:50000').replace('pages:16,totalAvailable:1024','pages:313,totalAvailable:20000').replace('page:255','page:6249').replace('result.totalCount=2048','result.totalCount=50000').replace('2047','49999'), 'query50k':QUERY.replace('m.movieCount=2048:m.seriesCount=1024','m.movieCount=50000:m.seriesCount=50000').replace('pages:32,totalAvailable:2048','pages:782,totalAvailable:50000').replace('pages:16,totalAvailable:1024','pages:782,totalAvailable:50000').replace('page:255','page:6249').replace('result.totalCount=2048','result.totalCount=50000').replace('2047','49999').replace('result.totalCount=1 and result.items[0].id="49999"','result.totalCount=2 and result.items[0].id="49999"')}
 if a.quick:cases={k:v for k,v in cases.items() if not k.startswith('query')}
 if a.case not in ['all','scale']:cases={a.case:cases[a.case]}
 if a.case=='scale':cases={}
 with tempfile.TemporaryDirectory() as tmp:
  for name,test in cases.items():run(a.brs,name,source+test,Path(tmp))
 prod=(ROOT/'components/tasks/XtreamApiTask.brs').read_text();assert prod.index('executeDiskCatalog(url')<prod.index('httpResult = PerformHttpGet')
 assert 'queueXtreamRequest("vod_streams", "all"' not in (ROOT/'components/MainScene.brs').read_text()
 assert 'queueXtreamRequest("series_list", "all"' not in (ROOT/'components/MainScene.brs').read_text()
 print('PASS: production VOD/series take file path before giant ParseJson; bootstrap has no global list requests')
if __name__=='__main__':main()
