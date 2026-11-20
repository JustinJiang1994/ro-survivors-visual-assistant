import AppKit
@main struct Regression {
 static func main() {
  let paths=CommandLine.arguments.dropFirst()
  precondition(paths.count == 13)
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
  let night = VisualBattle.inspect(images[6], bossHUD: true)
  precondition(night.hazards.contains { $0.x > 0.62 && $0.y > 0.5 && $0.width > 0.05 }, "Boss charge telegraph must be detected")
  precondition(night.threats.contains { abs($0.x-0.645)<0.03 && abs($0.y-0.513)<0.03 && $0.pixels > 100 }, "Blue night boss is a threat, not loot")
  precondition(elite.minimapClearance.count == 4 && elite.minimapClearance[1] < elite.minimapClearance[2], "Eastern rock edge is darker than the northern path")
  let road = VisualBattle.inspect(images[7])
  precondition(!road.threats.contains { $0.x > 0.1 && $0.x < 0.30 && $0.y > 0.4 && $0.y < 0.75 }, "Empty tan road is not orange enemies")
  precondition(road.threats.contains { abs($0.x-0.394)<0.02 && abs($0.y-0.444)<0.02 }, "Road filtering must retain visible Poring")
  precondition(!night.threats.contains { $0.x > 0.25 && $0.x < 0.75 && $0.y < 0.26 }, "Boss HUD is not an enemy")
  precondition(night.bossHealthFraction! > 0.3 && night.bossHealthFraction! < 0.5, "Visible boss bar is about forty percent")
  let trapped = VisualBattle.inspect(images[8])
  precondition(trapped.minimapClearance[3] > trapped.minimapClearance[1]+40, "Visible south escape is clearer than the blocked eastern trees")
  let world = VisualMap.world(map.minimapPlayer!)
  precondition(abs(world.x-223)<6 && abs(world.y-213)<6, "Minimap calibration agrees with visible HUD coordinates")
  precondition(night.blueThreats.contains { abs($0.x-0.645)<0.04 && abs($0.y-0.513)<0.04 }, "Charging Eclipse provides a blue visual target")
  let dusk = VisualBattle.inspect(images[9], bossHUD:true)
  precondition(dusk.hazards.isEmpty, "Warm dusk ground and player effects are not charge telegraphs")
  let sunset = VisualBattle.inspect(images[10])
  precondition(sunset.player != nil && abs(sunset.player!.x-0.5)<0.02, "Critical red health bar still locates the player")
  precondition(!sunset.threats.contains { $0.x > 0.52 && $0.x < 0.72 && $0.y > 0.17 && $0.y < 0.38 }, "Warm empty road is not a dense monster cluster")
  precondition(!sunset.threats.contains { abs($0.x-0.5)<0.035 && $0.y>0.4 && $0.y<0.58 }, "Critical-health player is not an enemy")
  let aura = VisualBattle.inspect(images[11],bossHUD:true)
  precondition(aura.player != nil && abs(aura.player!.x-0.5)<0.005 && aura.player!.y>0.55, "Green aura and casting bars must not displace the player anchor")
  precondition(aura.groundClearance.count == 8 && aura.groundClearance[3]>aura.groundClearance[0], "Ground south of the player is clearer than the western tree canopy")
  let frog = VisualBattle.inspect(images[12],bossHUD:true)
  let frogExit = frog.hazards.compactMap { VisualSteering.hazardExit(frog,$0) }.first
  precondition(frogExit == 2, "Frog jump must exit east onto ground, not south into the cliff")
  let offsets = VisualMap.chestSearchOffsets
  for x in -6...6 { for y in -6...6 {
    var distance = Double.infinity
    for i in 1..<offsets.count {
      let a=offsets[i-1], b=offsets[i], dx=b.0-a.0, dy=b.1-a.1
      let t=max(0,min(1,((Double(x)-a.0)*dx+(Double(y)-a.1)*dy)/(dx*dx+dy*dy)))
      distance=min(distance,hypot(Double(x)-a.0-t*dx,Double(y)-a.1-t*dy))
    }
    precondition(distance<=2, "Chest search must cover local calibration error, not only its perimeter")
  }}
  var input = MovementKeyState()
  let diagonal = input.update(to: [2,13])
  precondition(diagonal.down == [2,13] && diagonal.up.isEmpty)
  let renewed = input.update(to: [2,13])
  precondition(renewed.down.isEmpty && renewed.up.isEmpty, "Fresh frames keep keys held without repeats")
  let turn = input.update(to: [1,2])
  precondition(turn.up == [13] && turn.down == [1], "Diagonal turn releases old axis")
  let stop = input.update(to: [])
  precondition(stop.up == [1,2] && input.pressed.isEmpty, "Stop releases both keys")
  var corridor = BattlePerception()
  corridor.player = VisualTarget(x:0.5,y:0.56,pixels:20)
  corridor.threats = [VisualTarget(x:0.555,y:0.54,pixels:100)]
  let avoid = VisualSteering.choose(corridor,preferred:[2],world:[200,200])
  precondition(!avoid.contains(2), "A loot goal must not cross a close threat")
  corridor.threats = []
  let center = VisualSteering.choose(corridor,preferred:[13],world:[200,330])
  precondition(center.contains(1), "An empty northern border should turn toward the interior")
  let pursue = VisualSteering.choose(corridor,preferred:[2,1],world:[200,200])
  precondition(pursue == [2,1], "A clear central loot path keeps its diagonal goal")
  print("29 real-frame checks and 4 local movement-key checks and 3 steering checks plus chest-search coverage passed")
 }
}
