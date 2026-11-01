#!/usr/bin/env python3
"""Decode the supplied Figma ZIP/Kiwi container without Figma API access.
Tools are installed outside the application checkout. Preserve the source file;
only canvas.fig is read. Optional decoded intermediate is needed by the vector
renderer; use a /tmp path for it. Normalized output omits editing/account metadata.
"""
import argparse,json,struct,subprocess,tempfile,zipfile,zlib
from pathlib import Path

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('fig',type=Path)
 p.add_argument('--kiwi',type=Path,default=Path('/workspace/.tools/jessflix-fig-reader/node_modules/kiwi-schema'))
 p.add_argument('--output',type=Path,required=True)
 p.add_argument('--decoded',type=Path)
 a=p.parse_args()
 with zipfile.ZipFile(a.fig) as z:
  assert z.testzip() is None
  canvas=z.read('canvas.fig')
 assert canvas[:8]==b'fig-kiwi','Unsupported Figma canvas format'
 offset=12;chunks=[]
 while offset+4<=len(canvas):
  size=struct.unpack_from('<I',canvas,offset)[0];offset+=4
  assert offset+size<=len(canvas)
  b=canvas[offset:offset+size];offset+=size
  if b.startswith(b'\x28\xb5\x2f\xfd'):
   import zstandard
   b=zstandard.ZstdDecompressor().decompress(b)
  else:b=zlib.decompress(b,-15)
  chunks.append(b)
 assert offset==len(canvas) and len(chunks)==2
 with tempfile.TemporaryDirectory() as d:
  d=Path(d);schema=d/'schema.bin';message=d/'message.bin';decoded=d/'decoded.json'
  schema.write_bytes(chunks[0]);message.write_bytes(chunks[1])
  code='''const fs=require('fs'),k=require(process.argv[1]);const s=k.decodeBinarySchema(fs.readFileSync(process.argv[2]));const c=k.compileSchema(s);fs.writeFileSync(process.argv[4],JSON.stringify(c.decodeMessage(fs.readFileSync(process.argv[3]))));'''
  subprocess.run(['node','-e',code,str(a.kiwi),str(schema),str(message),str(decoded)],check=True)
  data=json.loads(decoded.read_text())
 key=lambda g:f"{g['sessionID']}:{g['localID']}"
 normalized=[]
 for n in data['nodeChanges']:
  if n['guid']['sessionID']!=2:continue
  t=n.get('transform',{});s=n.get('size',{})
  normalized.append({'id':key(n['guid']),'parent':key(n['parentIndex']['guid']),'type':n['type'],'name':n['name'],'box':[t.get('m02',0),t.get('m12',0),s.get('x',0),s.get('y',0)],'radius':n.get('cornerRadius',0),'font':n.get('fontSize'),'weight':n.get('fontName',{}).get('style'),'text':n.get('textData',{}).get('characters'),'fills':n.get('fillPaints',[]),'strokes':n.get('strokePaints',[])})
 a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(normalized,ensure_ascii=False,indent=2))
 if a.decoded:a.decoded.write_text(json.dumps(data))
 print(f"PASS: {len(data['nodeChanges'])} original nodes; {len(normalized)} normalized design nodes")
if __name__=='__main__':main()
