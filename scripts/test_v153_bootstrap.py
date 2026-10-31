#!/usr/bin/env python3
"""Real Root queue/bootstrap, simulated native file-download boundary."""
import ast,re,tempfile,argparse
from pathlib import Path
import test_cloud_regressions as old
TEST='''
sub main()
 bootstrapAccount()
 authenticate()
 before=m.xtreamQueue.Count()
 m.activeView="section":m.catalogQueue=[]
 m.sectionScreen.pageRequest={requestId:1,kind:"movies",categoryId:"all",page:0,pageSize:4}
 onSectionPageRequest()
 check(m.xtreamQueue.Count()=before,"early navigation before category metadata cannot request global VOD")
 m.activeView="home"
 for each expected in ["live_categories","vod_categories","series_categories","live_streams"]
  check(m.xtreamTask.requestType=expected,"minimal bootstrap dispatch "+expected)
  m.xtreamTask.state="RUN"
  response={requestToken:m.activeXtreamToken,requestType:expected,isSuccess:true,categoryId:"all"}
  if expected="live_streams" then
   live=[]
   for i=1 to 2000
    live.Push({id:i.ToStr(),streamId:i,itemType:"live",title:"Channel",categoryId:"1"})
   end for
   response.items=live
  else
   response.categories=[{id:"all",name:"All"},{id:"favorites",name:"Favorites"},{id:"1",name:"General"}]
  end if
  m.xtreamTask.response=response
  onXtreamTaskResponse()
  m.xtreamTask.state="DONE"
  onXtreamTaskStateChanged()
 end for
 check(m.activeView="home" and not m.isCatalogLoading,"Home usable before optional media category data is materialized")
 check(m.liveStreams.Count()=2000 and m.vodStreams.Count()=0 and m.seriesList.Count()=0,"bootstrap retains live only; no VOD/series object arrays")
 manifests=[]
 for each kind in ["movies","series"]
  check(m.xtreamTask.categoryId="1","Home seed asks one real category, never a global list")
  count=50000
  if kind="series" then count=20000
  manifest={kind:kind,categoryId:"1",prefix:"virtual",pages:782,totalAvailable:count,filterIgnored:true,residentCount:0}
  manifests.Push(manifest)
  m.xtreamTask.state="RUN"
  m.xtreamTask.response={requestToken:m.activeXtreamToken,requestType:m.xtreamTask.requestType,isSuccess:true,categoryId:"1",diskManifest:manifest,diskCatalogs:manifests}
  onXtreamTaskResponse()
  m.xtreamTask.state="DONE"
  onXtreamTaskStateChanged()
 end for
 check(m.diskCatalogs.Count()=2 and m.vodStreams.Count()=0 and m.seriesList.Count()=0,"ignored category filters with 50000 VOD and 20000 series publish descriptors only")
 data=buildSectionPayload("movies","Movies")
 check(data.defaultCategoryId="1","entering Movies selects a real category instead of global download")
 check(not m.isCatalogLoading and m.xtreamQueue.Count()=0,"category discovery finishes without restarting bootstrap")
 m.activeView="search"
 m.searchScreen={}
 m.catalogQueue=[]
 m.searchScreen.searchRequest={requestId:0,query:"Channel",queryGeneration:0,filterType:"live",page:0}
 onSearchPageRequest()
 check(m.xtreamQueue.Count()=0 and not m.isXtreamTaskBusy,"live-only search never downloads VOD or series")
 m.searchScreen.searchRequest={requestId:1,query:"Item 49999",queryGeneration:1,filterType:"all",page:0}
 onSearchPageRequest()
 check(m.xtreamTask.requestType="vod_streams" and m.xtreamTask.categoryId="all","explicit global text search can request complete disk-backed discovery")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0,"global search request does not allocate full resident media pools")
 for cycle=1 to 100
  for each category in ["3","4","5","6"]
   ensureDiskCategory("movies",category)
  end for
  queued=0
  for each op in m.xtreamQueue
   if op.reqType="vod_streams" and op.catId<>"all" then queued=queued+1
  end for
  check(queued<=1,"rapid category choices coalesce instead of accumulating full downloads")
 end for
 print "V153 BOOTSTRAP REGRESSIONS COMPLETE"
end sub
'''
def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);a=p.parse_args()
 names=ast.literal_eval(re.search(r'scene = functions\("components/MainScene.brs", (\[.*?\])\)',(old.ROOT/'scripts/test_cloud_regressions.py').read_text(),re.S)[1])
 names+=['buildSectionPayload','onSearchPageRequest','onSectionPageRequest','queueCatalogQuery']
 fixture=old.SCENE_SETUP[:old.SCENE_SETUP.index('sub main()')]
 text=old.ASSERT+old.brs_common()+old.functions('components/MainScene.brs',names)+old.SCENE_STUBS+fixture+TEST
 with tempfile.TemporaryDirectory() as d:old.run(a.brs,'bootstrap153',text,Path(d))
if __name__=='__main__':main()
