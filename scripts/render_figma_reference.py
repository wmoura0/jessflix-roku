import json,struct,xml.etree.ElementTree as E
from pathlib import Path
import cairosvg
import argparse
p=argparse.ArgumentParser(description='Render decoded .fig vector paths and glyph outlines; no mocked movie assets are packaged in the app.')
p.add_argument('decoded_canvas',type=Path)
p.add_argument('--output',type=Path,default=Path(__file__).resolve().parents[1]/'docs/figma/v1.6.0/reference')
a=p.parse_args()
j=json.loads(a.decoded_canvas.read_text());nodes=j['nodeChanges'];key=lambda g:f"{g['sessionID']}:{g['localID']}";by={key(n['guid']):n for n in nodes};children={}
for n in nodes:
 if n.get('parentIndex'):children.setdefault(key(n['parentIndex']['guid']),[]).append(n)
blobs=[bytes(b['bytes'].values()) for b in j['blobs']]
def path(i):
 b=blobs[i];off=0;parts=[]
 while off<len(b):
  op=b[off];off+=1;c={0:0,1:2,2:2,3:4,4:6}[op];v=struct.unpack_from('<'+'f'*c,b,off);off+=c*4
  if op==0 and not parts:continue
  parts.append(['Z','M','L','Q','C'][op]+' '.join(f'{x:.5f}' for x in v))
 return ' '.join(parts)
def paint(n):
 paints=[p for p in n.get('fillPaints',[]) if p.get('visible',True)]
 if not paints:return 'none'
 p=paints[0];c=p['color'];return 'rgb('+','.join(str(round(c[k]*255)) for k in ['r','g','b'])+')'
def draw(n,parent,root=False):
 if n.get('visible')==False:return
 t=n['transform'];g=E.SubElement(parent,'g')
 if not root:g.set('transform',f"matrix({t['m00']} {t['m10']} {t['m01']} {t['m11']} {t['m02']} {t['m12']})")
 color=paint(n)
 if n['type']=='TEXT':
  for glyph in n.get('derivedTextData',{}).get('glyphs',[]):
   p=glyph['position'];size=glyph['fontSize'];E.SubElement(g,'path',d=path(glyph['commandsBlob']),fill=color,transform=f"translate({p['x']} {p['y']}) scale({size} {-size})")
 else:
  for shape in n.get('fillGeometry',[]):E.SubElement(g,'path',d=path(shape['commandsBlob']),fill=color)
 child_group=g
 if n['type']=='FRAME' and n.get('frameMaskDisabled')==False and n.get('fillGeometry'):
  clip_id='clip-'+key(n['guid']).replace(':','-')
  defs=E.SubElement(g,'defs');clip=E.SubElement(defs,'clipPath',id=clip_id,clipPathUnits='userSpaceOnUse')
  for shape in n['fillGeometry']:E.SubElement(clip,'path',d=path(shape['commandsBlob']))
  child_group=E.SubElement(g,'g',{'clip-path':'url(#'+clip_id+')'})
 for child in children.get(key(n['guid']),[]):draw(child,child_group)
out=a.output;out.mkdir(parents=True,exist_ok=True)
for id,name in [('2:2','home'),('2:78','live'),('2:193','movies'),('2:282','series'),('2:367','favorites'),('2:460','search'),('2:521','settings')]:
 svg=E.Element('svg',xmlns='http://www.w3.org/2000/svg',width='1920',height='1080',viewBox='0 0 1920 1080');draw(by[id],svg,True)
 xml=E.tostring(svg);(out/(name+'.svg')).write_bytes(xml);cairosvg.svg2png(bytestring=xml,write_to=str(out/(name+'.png')),output_width=1280,output_height=720)
 print(id,name,'rendered from original vector paths and glyph outlines')
