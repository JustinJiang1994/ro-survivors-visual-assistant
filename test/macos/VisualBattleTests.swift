import AppKit
@main struct Regression {
 static func main() {
  let paths=CommandLine.arguments.dropFirst()
  precondition(paths.count == 2)
  let images=paths.map { NSImage(contentsOfFile:$0)!.cgImage(forProposedRect:nil, context:nil,hints:nil)! }
  let full=VisualBattle.inspect(images[0])
  precondition(full.player != nil && abs(full.player!.x-0.5)<0.02)
  precondition(full.threats.contains { $0.x>0.65 && $0.y<0.5 }, "Visible pink Poring must be detected")
  precondition(!full.threats.contains { $0.y>0.78 }, "HUD must be excluded")
  let danger=VisualBattle.inspect(images[1])
  precondition(danger.threats.contains { $0.x>0.46 && $0.x<0.56 && $0.y>0.59 && $0.y<0.7 }, "Adjacent rabbit/Poring group must be detected")
  print("4 real-frame sprite regression checks passed")
 }
}
