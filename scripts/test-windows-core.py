#!/usr/bin/env python3
"""Run on macOS or Windows; tests the actual no-Apple implementation."""
from pathlib import Path
import subprocess,sys,json,os,tempfile,time
root=Path(__file__).resolve().parents[1];os.chdir(root)
def run(*args):
 if args[0]=="swiftc":args=(args[0],"-module-cache-path",str(root/"dist/module-cache"),*args[1:])
 subprocess.run(args,check=True)
run(sys.executable,'scripts/generate-windows-engine.py')
run(sys.executable,'test/windows/prepare-fixtures.py')
out=root/'dist/windows-engine';suffix='.exe' if os.name=='nt' else ''
shared=['windows/Engine/Raster.swift',str(out/'VisualClassifier.swift'),str(out/'VisualBattle.swift')]
run('swiftc','-O',*shared[:2],'test/macos/VisualClassifierTests.swift','-o',str(out/('classifier-tests'+suffix)))
run(str(out/('classifier-tests'+suffix)))
run('swiftc','-O',shared[0],shared[2],str(out/'BattleTests.swift'),'-o',str(out/('battle-tests'+suffix)))
run(str(out/('battle-tests'+suffix)),*json.loads((out/'battle-args.json').read_text(encoding="utf-8")))
run('swiftc','-O',*shared,str(out/'Controller.swift'),'windows/Engine/Main.swift','-o',str(out/('ro-engine'+suffix)))
with tempfile.TemporaryDirectory() as d:
 p=subprocess.Popen([str(out/('ro-engine'+suffix))],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True,encoding='utf-8')
 def send(x):
  p.stdin.write(json.dumps(x,ensure_ascii=False)+'\n');p.stdin.flush();line=p.stdout.readline();assert line,'engine exited';return json.loads(line)
 r=send(dict(command='start',stage='斐揚洞穴',difficulty=[350,175,250,175,250],directory=d,version='test'))
 assert r['active']
 # Existing login fixture text must yield a scoped click; stop cannot emit held movement.
 raw=out/'fixtures/minimap-chest.png.rgba';data=raw.read_bytes();import struct
 w,h=struct.unpack('<II',data[:8]);rgba=Path(d)/'frame.rgba';rgba.write_bytes(data[8:])
 frame=dict(command='frame',rgbaPath=str(rgba),pngPath=str(root/'test/fixtures/minimap-chest.png'),width=w,height=h,observations=[dict(text='開始遊戲！',confidence=1,x=.4,y=.4,width=.2,height=.08)])
 # An expired request must release input and leave the next fresh frame usable.
 r=send(dict(frame,capturedAt=time.time()-2))
 assert r['active'] and not r['keys'] and all(a['kind']=='release' for a in r['actions']),r
 # Evidence failure must precede UI planning: no speculative login click.
 r=send(dict(frame,pngPath=str(Path(d)/'missing.png'),capturedAt=time.time()))
 assert not r['active'] and not r['keys'] and not any(a['kind']=='click' for a in r['actions']),r
 r=send(dict(command='start',stage='斐揚洞穴',difficulty=[350,175,250,175,250],directory=d,version='test'))
 assert r['active']
 r=send(dict(frame,capturedAt=time.time()))
 assert any(a['kind']=='click' for a in r['actions']),r
 r=send(dict(command='stop'));assert not r['active'] and not r['keys']
 # The actual dash-heading resume modal must win over the plaza behind it.
 r=send(dict(command='start',stage='斐揚森林',difficulty=[325,175,250,175,250],directory=d,version='test'))
 resume=json.loads((root/'test/fixtures/windows-resume-dash-heading.json').read_text(encoding='utf-8'))['observations']
 r=send(dict(frame,observations=resume,capturedAt=time.time()))
 clicks=[a for a in r['actions'] if a['kind']=='click']
 assert r['scene']=='resume' and len(clicks)==1 and .66<clicks[0]['x']<.70 and .57<clicks[0]['y']<.62,r
 r=send(dict(command='stop'));assert not r['active'] and not r['keys']
 # Real Wuying plaza OCR loses the button caption but keeps its space keycap.
 r=send(dict(command='start',stage='斐揚森林',difficulty=[325,175,250,175,250],directory=d,version='test'))
 plaza=json.loads((root/'test/fixtures/windows-plaza-space-keycap.json').read_text(encoding='utf-8'))['observations']
 r=send(dict(frame,observations=plaza,capturedAt=time.time()))
 clicks=[a for a in r['actions'] if a['kind']=='click']
 assert r['scene']=='lobby' and len(clicks)==1 and .53<clicks[0]['x']<.57 and .88<clicks[0]['y']<.93,r
 r=send(dict(command='stop'));assert not r['active'] and not r['keys']
 r=send(dict(command='start',stage='斐揚森林',difficulty=[325,175,250,175,250],directory=d,version='test'))
 stats=json.loads((root/'test/fixtures/windows-stats-missing-columns.json').read_text(encoding='utf-8'))['observations']
 r=send(dict(frame,observations=stats,capturedAt=time.time()))
 drags=[a for a in r['actions'] if a['kind']=='drag']
 assert r['scene']=='runStats' and len(drags)==1 and .29<drags[0]['x']<.30 and .25<drags[0]['fromY']<.28 and .65<drags[0]['y']<.68,r
 r=send(dict(command='stop'));assert not r['active'] and not r['keys']
 p.stdin.close();assert p.wait(timeout=5)==0
print('Portable core, real screenshots, login protocol and stop checks passed')
