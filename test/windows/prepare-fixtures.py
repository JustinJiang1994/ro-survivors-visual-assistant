from pathlib import Path
from PIL import Image, ImageCms
import io
import struct,json,re
root=Path(__file__).resolve().parents[2]
out=root/'dist/windows-engine';(out/'fixtures').mkdir(parents=True,exist_ok=True)
for p in (root/'test/fixtures').glob('*.png'):
 im=Image.open(p)
 if im.info.get('icc_profile'):
  im=ImageCms.profileToProfile(im,ImageCms.ImageCmsProfile(io.BytesIO(im.info['icc_profile'])),ImageCms.createProfile('sRGB'),outputMode='RGBA')
 else:im=im.convert('RGBA')
 # Match the engine's premultiplied RGBA contract (PNG stores straight alpha).
 (out/'fixtures'/ (p.name+'.rgba')).write_bytes(struct.pack('<II',*im.size)+im.convert('RGBa').tobytes())
s=(root/'test/macos/VisualBattleTests.swift').read_text(encoding="utf-8").replace('import AppKit','import Foundation')
s=s.replace('#filePath',json.dumps(str(root/'test/macos/VisualBattleTests.swift')))
a=s.index('  func interpolationVariant(');b=s.index('  let ochreURL',a)
s=s[:a]+'''  let portableMap=VisualBattle.inspect(samplingImage)
  precondition(portableMap.chests.contains { abs($0.x-0.893)<0.004 && abs($0.y-0.184)<0.004 }, "Portable RGBA scaling preserves visible chest")
'''+s[b:]
s+=r'''
func precondition(_ condition:@autoclosure()->Bool,_ message:@autoclosure()->String="",file:StaticString=#filePath,line:UInt=#line) {
 if !condition() {FileHandle.standardError.write(Data("Regression failed at line \(line): \(message())\n".utf8));exit(1)}
}
// Fixture loader only; production pixels come from WebView2, not AppKit.
struct NSImage {
 let image:CGImage
 init?(contentsOf url:URL) {
   let folder=URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("fixtures")
   guard let data=try? Data(contentsOf:folder.appendingPathComponent(url.lastPathComponent+".rgba")) else{return nil}
   let w=Int(data.withUnsafeBytes {$0.loadUnaligned(as:UInt32.self).littleEndian})
   let h=Int(data.withUnsafeBytes {$0.loadUnaligned(fromByteOffset:4,as:UInt32.self).littleEndian})
   image=CGImage(width:w,height:h,bytes:Array(data.dropFirst(8)))
 }
 init?(contentsOfFile path:String) {self.init(contentsOf:URL(fileURLWithPath:path))}
 func cgImage(forProposedRect:UnsafeMutablePointer<Int>?,context:Int?,hints:Int?)->CGImage? {image}
}
'''
(out/'BattleTests.swift').write_text(s,encoding="utf-8")
args=re.findall(r'"\$root/(test/fixtures/[^" ]+)"',(root/'scripts/test-macos.sh').read_text(encoding="utf-8"))
(out/'battle-args.json').write_text(json.dumps(args),encoding="utf-8")
print('Prepared portable fixture suite:',len(args),'CLI fixtures plus named regression cases')
