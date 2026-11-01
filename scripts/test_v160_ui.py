#!/usr/bin/env python3
"""Actual Figma-mode SceneGraph controllers; native node/font/texture IO mocked.
Retain unchanged Figma geometry; updated assertions follow explicit v1.7.0 overrides.
Historical source measurements remain in docs/figma/v1.6.0/.
"""
import argparse,json,tempfile,re,xml.etree.ElementTree as ET
from pathlib import Path
from test_cloud_regressions import ASSERT,ROOT,brs_common,functions
from test_v151 import TREE
import test_v154 as prior
import test_v160 as phase_a

PIPELINE='''
sub main()
 prepare()
 m.sectionScreen.figmaEnabled=true
 seedFixture("movies","228",25)
 openSection("movies","228")
 settleRestarted()
 check(m.gridColsCount=4 and SectionPageSize()=8,"Figma four-column geometry preserves eight-item bounded window")
 check(m.visibleItems.Count()=8 and m.totalItems=25,"Figma-mode movie grid publishes eight real items from standalone disk context")
 check(m.posterSlots[0].cardWidth=255 and m.posterSlots[0].cardHeight=445,"v170 movie poster has 2:3 artwork and caption below")
 check(m.posterSlots[4].translation[0]=0 and m.posterSlots[4].translation[1]=450,"second row preserves a bounded four-column grid")
 check(m.top.findNode("itemsContainer").translation[0]=420 and m.top.findNode("itemsContainer").translation[1]=155,"full-screen movie grid follows vertical categories")
 m.focusZone="sidebar":m.catIndex=0
 check(onKeyEvent("left",true) and m.top.globalSidebarRequest<>true,"secondary categories cannot summon Home sidebar")
 m.top.globalSidebarRequest=false
 check(onKeyEvent("down",true) and m.catIndex=1,"vertical categories navigate real categories with D-pad")
 seedFixture("series","275",127)
 openSection("series","275"):settleRestarted()
 check(m.visibleItems.Count()=8 and m.visibleItems[0].itemType="series","Figma series grid preserves restarted Task publication")
 m.favoritesList=[{id:"10000",itemType:"movie",categoryId:"228"}]
 openSection("favorites","Filmes"):settleRestarted()
 check(m.gridColsCount=4 and m.posterSlots[0].cardWidth=240,"favorites retain bounded grid without Home sidebar")
 m.focusZone="grid":m.gridRow=0:m.itemPage=0
 check(onKeyEvent("up",true) and m.focusZone="sidebar","My List grid returns to real filters without hidden controls")
 m.catIndex=0
 check(onKeyEvent("right",true) and m.catIndex=1,"My List filter follows horizontal D-pad geometry")
 m.liveStreams=[]
 m.liveCategories.Push({id:"20",name:"News"})
 for i=1 to 2177
  cat="20"
  if i>1952 then cat="8"
  m.liveStreams.Push({id:i.ToStr(),streamId:i,itemType:"live",title:"Real fixture channel",categoryId:cat})
 end for
 openSection("live","20"):settleRestarted()
 check(m.visibleItems.Count()=8 and m.totalItems=1952,"Figma Live preserves 2177/1952 resolution independent of disk")
 check(m.itemSlots[0].cardWidth=651 and m.itemSlots[0].cardHeight=58,"channel rows expand into released Home sidebar space")
 m.itemPage=125:requestCurrentPage():onSectionPageRequest():settleRestarted()
 check(m.itemSlots[0].itemNumber="1001","channel numbering remains correct beyond 999 without truncating catalog")
 check(m.livePreviewGroup.visible,"live panel becomes visible with EPG below preview; static origin audited against 2:164")
 m.focusZone="grid"
 check(onKeyEvent("right",true) and m.focusZone="epg","D-pad enters visible EPG without starting video")
 check(onKeyEvent("left",true) and m.focusZone="grid","EPG returns focus to channels")
 m.liveEpgEntries=[]:renderLiveEpg()
 check(m.top.findNode("epgRow0").text="Programação indisponível","missing EPG retains approved empty state below preview")
 check(m.vodStreams.Count()=0 and m.seriesList.Count()=0,"Figma navigation never hydrates global catalogs")
 print "V160 FIGMA INTEGRATED UI REGRESSIONS COMPLETE"
end sub
'''
WIDGET='''
sub main()
 m.top=fakeTree()
 m.top.cardWidth=396:m.top.cardHeight=58:m.top.figmaStyle="channel"
 m.top.titleText="Real channel":m.top.subtitleText="":m.top.badgeText="★ AO VIVO":m.top.iconUri=""
 m.top.isFocused=true:m.top.isSelected=false:m.top.isEnabled=true:m.top.isHero=false:m.top.progressRatio=-1:m.top.glyphText="":m.top.accentColor="0xEB040BFF"
 init()
 check(m.titleLabel.translation[0]=123 and m.titleLabel.translation[1]=15,"channel label maps source x135 relative to selected-row x12")
 check(m.top.findNode("figmaOutline").visible,"focused card has a visible red focus boundary")
 check(m.badgeLabel.text="♥","favorite badge is real selected-item state")
 m.top.figmaStyle="landscape":m.top.cardWidth=340:m.top.cardHeight=160:m.top.progressRatio=.5
 onContentChanged()
 check(m.top.findNode("figmaProgressFill").width=170,"Continue Watching bar uses real persisted ratio")
 check(m.titleLabel.translation[0]=8 and m.titleLabel.translation[1]>=m.iconPoster.height,"landscape title stays below artwork")
 m.top.isEnabled=false:onFocusVisualChanged()
 check(m.titleLabel.color="0x777780FF","disabled action is visually distinct")
 print "V160 FIGMA CARD REGRESSIONS COMPLETE"
end sub
'''
HOME='''
sub main()
 m.top=fakeTree():m.top.figmaEnabled=true:m.top.visible=true
 init()
 m.model={recentMovies:[{id:"1",title:"Real movie",itemType:"movie",categoryId:"1",containerExtension:"mp4"}],recentSeries:[],continueWatching:[]}
 onHomeDataChanged()
 check(m.heroTitleLabel.text="Real movie","hero title comes from real catalog model")
 m.model.recentMovies=[{id:"2",title:"Different movie",itemType:"movie"}]
 onHomeDataChanged()
 check(m.heroFeaturedItem.id="1","hero remains deterministic during session across Home projections")
 m.focusRow=1:m.focusCol=0
 check(onKeyEvent("OK",true) and m.top.selectedAction.type="play_item","primary Hero button uses playback route")
 m.focusRow=1:m.focusCol=1
 check(onKeyEvent("OK",true) and m.top.selectedAction.type="open_item","secondary Hero button opens information")
 m.focusRow=1:m.focusCol=0
 check(onKeyEvent("down",true) and m.focusRow=2,"Hero reaches real dynamic rails")
 check(m.moviesRowGroup.translation[0]=365 and m.moviesRowGroup.translation[1]=525,"Home rail compacts absent Continue Watching and leaves room for captions")
 m.focusCol=0
 check(onKeyEvent("left",true) and m.top.globalSidebarRequest=true,"rail boundary returns to global navigation")
 m.top.visible=false:onHomeVisibilityChanged()
 check(m.heroBackdropPoster.uri="" and m.movCards[0].iconUri="","hidden Home releases artwork bindings")
 print "V160 FIGMA HOME REGRESSIONS COMPLETE"
end sub
'''
SETTINGS='''
sub main()
 m.top=fakeTree():m.top.figmaEnabled=true:m.top.visible=true
 init()
 check(m.top.findNode("optManageCategories").translation[1]=292,"category container y292 places its title at source y320")
 onKeyEvent("down",true):onKeyEvent("OK",true)
 check(m.top.settingsAction.action="manage_categories","approved category row opens existing visibility manager")
 m.figmaGroup=0:UiSettingsMain():onKeyEvent("OK",true)
 check(m.inFigmaDetails and m.detailOptions.Count()=4,"account drilldown keeps connection, LAN and logout actions")
 onKeyEvent("down",true):onKeyEvent("down",true):onKeyEvent("OK",true)
 check(m.confirmClearPending,"logout still requires existing deliberate confirmation")
 onKeyEvent("back",true)
 check(not m.inFigmaDetails,"Back restores approved primary settings frame")
 onKeyEvent("left",true)
 check(m.top.globalSidebarRequest=true,"settings reaches shared sidebar")
 print "V160 FIGMA SETTINGS REGRESSIONS COMPLETE"
end sub
'''

SEARCH='''
sub main()
 m.top=fakeTree():m.top.figmaEnabled=true:m.top.visible=true
 init()
 m.focusZone="results":m.visibleResults=[{id:"1"},{id:"2"},{id:"3"},{id:"4"},{id:"5"},{id:"6"}]
 m.resIndex=4:m.totalResultsKnown=6
 check(onKeyEvent("right",true) and m.resIndex=5,"sixth bounded search result scrolls into five-slot Figma rail")
 check(m.resSlots[5].visible and not m.resSlots[0].visible,"search rail releases off-window slot visibility")
 check(onKeyEvent("up",true) and m.focusZone="tabs","horizontal search rail returns to filters with Up")
 m.focusZone="top":m.topIndex=1
 check(onKeyEvent("left",true) and m.top.globalSidebarRequest=true,"search reaches global navigation without reopening keyboard")
 print "V160 FIGMA SEARCH REGRESSIONS COMPLETE"
end sub
'''
SIDEBAR='''
sub main()
 m.top=fakeTree():m.top.activeIndex=2
 init():restoreSidebarFocus()
 check(m.cursor=2,"global sidebar restores active section cursor")
 onKeyEvent("down",true):onKeyEvent("OK",true)
 check(m.top.selectedIndex=3,"shared sidebar selects Series through D-pad")
 onKeyEvent("right",true)
 check(m.top.dismiss=true,"right returns to preserved screen focus")
 print "V160 FIGMA SIDEBAR REGRESSIONS COMPLETE"
end sub
'''
AUTOPLAY='''
sub main()
 m.top=fakeTree():m.top.visible=true
 init()
 m.top.itemData={id:"77",streamId:77,itemType:"movie",title:"Real fixture",containerExtension:""}
 m.top.continueWatchingItems=[]:m.top.favoriteItems=[]
 onItemDataChanged()
 m.savedPositionSecs=120
 m.top.detailsLoading=true:m.top.autoPlayMovie=true
 onAutoPlayMovieChanged()
 check(m.top.playAction=invalid and m.top.autoPlayMovie=true,"Hero watch waits for missing real container metadata")
 m.top.detailedInfo={requestTargetId:77,containerExtension:"mp4",streamId:77}
 onDetailedInfoChanged()
 check(m.top.playAction.initialPositionSecs=120 and m.top.playAction.containerExtension="mp4","Hero watch reuses validated resume-aware detail path")
 m.top.autoPlayMovie=true:suspendDetails()
 check(m.top.autoPlayMovie=false,"leaving details cancels deferred Hero playback")
 print "V160 FIGMA HERO PLAYBACK REGRESSIONS COMPLETE"
end sub
'''

ROOT_NAV='''
sub navigateToView(view as string,push=true as boolean)
 m.activeView=view
 updateFigmaChrome()
end sub
sub openCatalogSection(kind as string,title as string)
 m.currentSectionKey=kind:m.activeView="section"
 updateFigmaChrome()
end sub
sub main()
 m.homeScreen=fakeNode("home"):m.sectionScreen=fakeNode("section"):m.searchScreen=fakeNode("search"):m.settingsScreen=fakeNode("settings")
 m.figmaSidebar=fakeNode("sidebar"):m.globalHeader=fakeNode("header")
 m.activeView="section":m.currentSectionKey="movies"
 updateFigmaChrome()
 check(m.figmaSidebar.activeIndex=2 and not m.figmaSidebar.visible,"root chrome selects Movies without rebuilding catalog")
 onGlobalSidebarRequested()
 check(m.sectionScreen.sidebarFocused<>true,"secondary screen does not transfer focus to hidden sidebar")
 onGlobalSidebarDismissed()
 check(not m.sectionScreen.sidebarFocused and m.sectionScreen.lastMethod="restoreFocus","sidebar dismissal restores prior section leaf focus")
 m.figmaSidebar.selectedIndex=4:onGlobalSidebarSelected()
 check(m.currentSectionKey="favorites" and m.figmaSidebar.activeIndex=4,"My List maps to existing favorites data path")
 m.figmaSidebar.selectedIndex=5:onGlobalSidebarSelected()
 check(m.activeView="search" and m.figmaSidebar.activeIndex=5,"shared Search entry routes correctly")
 m.activeView="player":updateFigmaChrome()
 check(not m.figmaSidebar.visible and not m.globalHeader.visible,"fullscreen hides shared navigation and clock")
 print "V160 FIGMA ROOT NAVIGATION REGRESSIONS COMPLETE"
end sub
'''

POSTER='''
sub main()
 m.top=fakeTree()
 m.top.cardWidth=210:m.top.cardHeight=310:m.top.figmaStyle="poster":m.top.titleText="Real title"
 m.top.metaText="2024":m.top.badgeText="FILME":m.top.iconUri="":m.top.ratingText="★":m.top.isFocused=true:m.top.progressRatio=.25
 init()
 check(m.titleLabel.translation[1]>=m.coverPoster.height and m.titleLabel.vertAlign="top","poster caption is below entire image")
 check(not m.metaLabel.visible,"optional metadata stays hidden when there is no room")
 check(m.top.findNode("figmaHeartCircle").visible and m.ratingLabel.text="♥","favorite circle is bound to actual favorite state")
 check(m.coverPoster.loadWidth=210 and m.coverPoster.loadHeight=315,"poster decode dimensions match rendered artwork")
 print "V160 FIGMA POSTER REGRESSIONS COMPLETE"
end sub
'''

def audit():
 nodes=json.loads((ROOT/'docs/figma/v1.6.0/FIGMA_EXTRACTED_NODES.json').read_text());by={n['id']:n for n in nodes}
 cases=[('HomeScreen','heroBillboardGroup','2:23'),('SectionPreviewScreen','livePreviewGroup','2:164'),('SearchScreen','searchInputCard','2:487'),('SettingsScreen','optExitApp','2:568')]
 for component,id,node in cases:
  el=ET.parse(ROOT/f'components/screens/{component}.xml').getroot().find(f".//*[@id='{id}']")
  xy=json.loads(el.get('translation'));box=by[node]['box'];assert xy==box[:2],(id,xy,box)
  if el.get('cardWidth'):assert [float(el.get('cardWidth')),float(el.get('cardHeight'))]==box[2:],id
 sidebar=ET.parse(ROOT/'components/widgets/Sidebar.xml').getroot()
 assert float(sidebar.find(".//*[@id='activePill']").get('width'))==by['2:6']['box'][2]
 assert len(ET.parse(ROOT/'components/screens/SectionPreviewScreen.xml').getroot().findall('.//PosterItemCard'))==8
 assert len(ET.parse(ROOT/'components/screens/VideoPlayerScreen.xml').getroot().findall('.//Video'))==1
 for p in (ROOT/'components').rglob('*.xml'):
  text=p.read_text().lower();assert 'notification' not in text and '🔔' not in text
 for script in (ROOT/'components').rglob('*.brs'):
  xml=script.with_suffix('.xml')
  if not xml.exists():continue
  ids={n.get('id') for n in ET.parse(xml).getroot().iter() if n.get('id')}
  refs=set(re.findall(r'(?:m\.top|m\.\w+)\.findNode\("([^"+]+)"\)',script.read_text()))
  assert not refs-ids,(script,sorted(refs-ids))
 print('PASS: all literal controller node references exist in actual XML')
 print('PASS: static SceneGraph mappings agree with original .fig nodes; eight poster slots; one Video; no notifications')

def main():
 p=argparse.ArgumentParser();p.add_argument('--brs',required=True);a=p.parse_args()
 audit()
 with tempfile.TemporaryDirectory() as tmp:
  prior.run(a.brs,'figma-pipeline',phase_a.source()+PIPELINE,Path(tmp))
  root=functions('components/MainScene.brs',['updateFigmaChrome','navigationNode','onGlobalSidebarRequested','onGlobalSidebarDismissed','onGlobalSidebarSelected'])
  prior.run(a.brs,'figma-root',ASSERT+brs_common()+root+TREE+ROOT_NAV,Path(tmp))
  for name,component,case in [('home','screens/HomeScreen',HOME),('settings','screens/SettingsScreen',SETTINGS),('card','widgets/FocusableCard',WIDGET),('search','screens/SearchScreen',SEARCH),('sidebar','widgets/Sidebar',SIDEBAR),('autoplay','screens/DetailScreen',AUTOPLAY),('poster','widgets/PosterItemCard',POSTER)]:
   prior.run(a.brs,'figma-'+name,ASSERT+brs_common()+(ROOT/f'components/{component}.brs').read_text()+TREE+case,Path(tmp))
if __name__=='__main__':main()
