import AppKit
@main struct Regression {
 static func main() {
  let paths=CommandLine.arguments.dropFirst()
  precondition(paths.count == 6)
  let images=paths.map { NSImage(contentsOfFile:$0)!.cgImage(forProposedRect:nil, context:nil,hints:nil)! }
  let full=VisualBattle.inspect(images[0])
  precondition(full.player != nil && abs(full.player!.x-0.5)<0.02)
  precondition(full.threats.contains { $0.x>0.65 && $0.y<0.5 }, "Visible pink Poring must be detected")
  precondition(!full.threats.contains { $0.y>0.78 }, "HUD must be excluded")
  let danger=VisualBattle.inspect(images[1])
  precondition(danger.threats.contains { $0.x>0.46 && $0.x<0.56 && $0.y>0.59 && $0.y<0.7 }, "Adjacent rabbit/Poring group must be detected")
  let map = VisualBattle.inspect(images[2])
  precondition(map.minimapPlayer != nil, "Minimap player arrow must be found")
  precondition(map.chests.contains { abs($0.x-0.908)<0.01 && abs($0.y-0.188)<0.01 }, "Gold chest icon must be found")
  let emptyMap = VisualBattle.inspect(images[3])
  precondition(emptyMap.minimapPlayer != nil && emptyMap.chests.isEmpty, "Arrow border is not a chest")
  precondition(emptyMap.drops.contains { abs($0.x-0.36)<0.02 && abs($0.y-0.676)<0.02 }, "Ground gem must be detected")
  precondition(!emptyMap.drops.contains { abs($0.x-0.47)<0.02 && abs($0.y-0.48)<0.02 }, "Tiny player projectile pixels are not loot")
  let magnetMap = VisualBattle.inspect(images[4])
  precondition(magnetMap.magnets.contains { abs($0.y-0.195)<0.01 })
  precondition(abs(magnetMap.minimapPlayer!.y-0.210)<0.01)
  let elite = VisualBattle.inspect(images[5])
  precondition(elite.threats.contains { $0.x > 0.92 && $0.y > 0.74 && $0.pixels > 100 }, "Orange elite Poring must be detected")
  print("12 real-frame sprite/minimap/loot regression checks passed")
 }
}
