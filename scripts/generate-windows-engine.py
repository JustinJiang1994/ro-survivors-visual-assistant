#!/usr/bin/env python3
"""Reuse the macOS decision methods verbatim; replace only platform I/O.
Generated files live in dist. Unexpected source drift fails the build.
"""
from pathlib import Path
import re
root=Path(__file__).resolve().parents[1]
s=(root/'macos/ROSurvivorsApp.swift').read_text(encoding="utf-8")
out=root/'dist/windows-engine';out.mkdir(parents=True,exist_ok=True)
def method(name):
    start=s.index('    private func '+name+'(')
    end=s.index('\n    }',start)+6
    return s[start:end]
# State variables contain no platform UI or capture objects.
a=s.index('    private var difficultyValues');b=s.index('\n    @objc private func togglePin',a)
lines=s[a:b].splitlines()
skip=['accessButton','muteButton','isMuted','timer:','runActivity','releaseWork','buildVersion','flowLogURL']
state='\n'.join(l for l in lines if not any(x in l for x in skip))
methods=[]
for name in ['navigationPosition','moveFromFrame','resetDifficulty','applyDifficulty','resetRunState','act','returnToCaptain','advanceRun']:
    m=method(name)
    m=m.replace('''        guard let window, window.isVisible, !window.isMiniaturized else {
            stopRun("移动需要游戏窗口保持显示")
            return
        }''','')
    m=re.sub(r'^\s*window\??\.makeFirstResponder\(webView\)\n','\n',m,flags=re.M)
    m=m.replace('webView.reload()', 'emit("reload")').replace('webView.needsDisplay=true','recoverSurface()').replace('window?.orderFrontRegardless()','')
    m=m.replace('releaseWork?.cancel()','')
    # Replace the native async key-release timer with an explicit host lease.
    m=re.sub(r'        movementLease\s*\+=\s*1\n        let lease\s*=\s*movementLease\n        let work\s*=\s*DispatchWorkItem.*?DispatchQueue\.main\.asyncAfter\(deadline:\s*\.now\(\)\s*\+\s*([^,]+),\s*execute:\s*work\)',r'        holdSeconds=\1',m,flags=re.S)
    m=re.sub(r'            movementLease\s*\+=\s*1\n            let lease\s*=\s*movementLease\n            let work\s*=\s*DispatchWorkItem.*?DispatchQueue\.main\.asyncAfter\(deadline:\s*\.now\(\)\s*\+\s*([^,]+),\s*execute:\s*work\)',r'            holdSeconds=\1',m,flags=re.S)
    if any(t in m for t in ['DispatchWorkItem','window.','window?','webView','releaseWork']):
        raise RuntimeError('Unported platform call in '+name)
    methods.append(m)
header='import Foundation\ntypealias CGKeyCode = UInt16\nfinal class StatusText { var stringValue="" }\nfinal class PortableController {\n    private let status=StatusText()\n'
footer=(root/'windows/Engine/ControllerIO.swift.inc').read_text(encoding="utf-8")
(out/'Controller.swift').write_text(header+state+'\n'+'\n'.join(methods)+'\n'+footer+'\n}\n',encoding="utf-8")
classifier=(root/'macos/VisualClassifier.swift').read_text(encoding="utf-8").replace('import Vision','')
a=classifier.index('enum VisualOCR {');b=classifier.index('\n enum VisualPosition',a)
classifier=classifier[:a]+classifier[b:]
(out/'VisualClassifier.swift').write_text(classifier,encoding="utf-8")
battle=(root/'macos/VisualBattle.swift').read_text(encoding="utf-8").replace('import CoreGraphics','')
# Portable CGContext uses the same cubic kernel for low and high quality.
# Quartz needs the second render, but the Windows implementation produces the
# identical pixels twice. Keep one immutable buffer for both consumers.
a=battle.index('        var minimapBytes = [UInt8](repeating: 0, count: w*h*4)')
b=battle.index('        if !mapRendered { minimapBytes = bytes }',a)+len('        if !mapRendered { minimapBytes = bytes }')
block=battle[a:b]
if block.count('ctx.draw(image,')!=1 or 'ctx.interpolationQuality = .high' not in block:
    raise RuntimeError('Portable minimap render reuse requires review')
battle=battle[:a]+'        let minimapBytes = bytes // Portable low/high cubic output is identical.'+battle[b:]
(out/'VisualBattle.swift').write_text(battle,encoding="utf-8")
print(out)
