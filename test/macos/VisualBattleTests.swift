import AppKit
@main struct Regression {
 static func main() {
  // A scrolling map keeps the player near the same pixel while a stationary
  // chest moves on screen. Both frames must retain the chest's world identity.
  var scrollingA = BattlePerception()
  scrollingA.minimapPlayer = VisualTarget(x:0.91,y:0.19,pixels:9)
  scrollingA.chests = [VisualTarget(x:0.92,y:0.20,pixels:10)]
  var scrollingB = scrollingA
  let scroll = 10.0*1.35/1561.5654
  scrollingB.chests = [VisualTarget(x:0.92,y:0.20+scroll,pixels:10)]
  scrollingA.anchorScrollingMap(world:[158,190],scale:1.35)
  scrollingB.anchorScrollingMap(world:[158,200],scale:1.35)
  let chestA = VisualMap.world(scrollingA.chests[0]), chestB = VisualMap.world(scrollingB.chests[0])
  precondition(hypot(chestA.x-chestB.x,chestA.y-chestB.y)<0.001,
      "Map scrolling must not move a stationary chest or create a new boss drop")
  let playerA = VisualMap.world(scrollingA.minimapPlayer!), playerB = VisualMap.world(scrollingB.minimapPlayer!)
  precondition(abs(playerB.y-playerA.y-13.5)<0.001,
      "HUD-confirmed movement must survive a screen-stationary minimap arrow")
  var unknownAnchor = BattlePerception()
  unknownAnchor.minimapPlayer = VisualTarget(x:0.91,y:0.19,pixels:9)
  unknownAnchor.anchorScrollingMap(world:[],scale:1.35)
  precondition(unknownAnchor.minimapPlayer == nil,"Unknown HUD anchor must not invent a stable navigation position")
  var hiddenForestMarker = BattlePerception()
  hiddenForestMarker.chests = [VisualTarget(x:0.92,y:0.20,pixels:10)]
  hiddenForestMarker.anchorScrollingMap(world:[112,215],scale:1.35)
  let forestPosition = VisualMap.world(hiddenForestMarker.minimapPlayer!)
  precondition(abs(forestPosition.x-81.2)<0.001 && abs(forestPosition.y-220.25)<0.001)
  precondition(hiddenForestMarker.minimapPlayerFromHUD == true && hiddenForestMarker.chests.isEmpty,
      "HUD fallback locates the player without inventing chest positions")
  var chestEscape=BattlePerception()
  chestEscape.player=VisualTarget(x:0.5,y:0.55,pixels:20)
  chestEscape.minimapPlayer=VisualTarget(x:0.90,y:0.15,pixels:8)
  let eastChest=VisualTarget(x:0.92,y:0.15,pixels:10)
  chestEscape.threats=[VisualTarget(x:0.41,y:0.53,pixels:20)]
  precondition(VisualSteering.safeChestEscape(chestEscape,target:eastChest,health:1,retreating:false),"Enemy behind player must not prevent escaping toward a chest")
  chestEscape.threats=[VisualTarget(x:0.59,y:0.53,pixels:20)]
  precondition(!VisualSteering.safeChestEscape(chestEscape,target:eastChest,health:1,retreating:false),"Cannot cross enemies to open a chest")
  chestEscape.threats=[]
  precondition(!VisualSteering.safeChestEscape(chestEscape,target:eastChest,health:0.4,retreating:false),"Low health retains survival priority")
  precondition(!VisualSteering.safeChestEscape(chestEscape,target:eastChest,health:1,retreating:true),"Chest cannot cancel a measured damage retreat")
  let alternativeURL=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures/cave-blocked-chest-alternative.json")
  let alternatives=try! JSONDecoder().decode(BattlePerception.self,from:Data(contentsOf:alternativeURL))
  let blockedChest=VisualTarget(x:0.8853260869565217,y:0.15153970826580226,pixels:0)
  precondition(!VisualSteering.safeChestEscape(alternatives,target:blockedChest,health:1,retreating:false),"Real remembered target is blocked")
  let alternative=VisualSteering.safeChestRoute(alternatives,preferred:blockedChest,candidates:alternatives.chests,health:1,retreating:false)!
  precondition(VisualSteering.safeChestEscape(alternatives,target:alternative,health:1,retreating:false),"Real alternative chest provides a safe escape route")
  precondition(VisualSteering.safeChestRoute(alternatives,preferred:alternative,candidates:[],health:1,retreating:false)?.x==alternative.x,"Do not churn a safe existing target")
  precondition(VisualSteering.safeChestRoute(alternatives,preferred:blockedChest,candidates:alternatives.chests,health:0.4,retreating:false)==nil,"No low-health pursuit")
  precondition(VisualSteering.safeChestRoute(alternatives,preferred:blockedChest,candidates:alternatives.chests,health:1,retreating:true)==nil,"No alternative cancels damage retreat")
  let samplingURL = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures/minimap-chest-sampling.png")
  func bellFrame(_ name:String) -> CGImage {
    NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent(name+".png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  }
  var surfaceWatch=VisualBattleSurfaceWatchdog()
  let surfaceTime=Date(timeIntervalSince1970:7000)
  let frozenA=VisualBattleSurfaceWatchdog.sample(bellFrame("cave-frozen-world-a"))
  let frozenB=VisualBattleSurfaceWatchdog.sample(bellFrame("cave-frozen-world-b"))
  precondition(!surfaceWatch.observe(frozenA,at:surfaceTime))
  precondition(!surfaceWatch.observe(frozenB,at:surfaceTime.addingTimeInterval(5)),"A short static interval alone must not refresh the game")
  precondition(surfaceWatch.observe(frozenB,at:surfaceTime.addingTimeInterval(9)),"Real frozen battlefield must be caught despite changed HUD timer and kills")
  precondition(!surfaceWatch.observe(VisualBattleSurfaceWatchdog.sample(bellFrame("cave-moon-bell")),at:surfaceTime.addingTimeInterval(10)),"A changed world must clear the frozen-layer timer")
  var bossSurfaceWatch=VisualBattleSurfaceWatchdog()
  _ = bossSurfaceWatch.observe(VisualBattleSurfaceWatchdog.sample(bellFrame("cave-frozen-boss-a")),at:surfaceTime)
  precondition(bossSurfaceWatch.observe(VisualBattleSurfaceWatchdog.sample(bellFrame("cave-frozen-boss-b")),at:surfaceTime.addingTimeInterval(9)),"Faint lighting effects over a frozen boss must not hide a stalled world layer")
  let bell=VisualMoonBell.detect(bellFrame("cave-moon-bell"))!
  precondition(abs(bell.x-0.35)<0.03 && bell.y<0.10,"Visible partial gold ring must lead northwest, not to the orange ground light")
  precondition(VisualMoonBell.detect(bellFrame("cave-bell-forming")) == nil,"Early orange illumination must not masquerade as the still faint gold safety rim")
  precondition(VisualMoonBell.detect(bellFrame("cave-bell-offscreen")) == nil,"Do not invent a safe circle after it leaves the screen")
  for name in ["cave-bell-left-edge","cave-bell-left-clipped"] {
    let leftBell=VisualMoonBell.detect(bellFrame(name))!
    precondition(leftBell.x<0.06 && abs(leftBell.y-0.60)<0.06,"Dim, edge-clipped yellow shelter must be found to the left")
    var leftShelter=VisualMoonBellShelter()
    let keys=leftShelter.update(prompt:true,marker:leftBell,player:VisualTarget(x:0.5,y:0.5568,pixels:44),world:[147,232],at:Date())!
    precondition(keys.contains(0) && !keys.contains(2),"Actual failure frame must override retreat and move left into shelter")
  }
  var formingShelter=VisualMoonBellShelter()
  let formingTime=Date(timeIntervalSince1970:4000)
  precondition(formingShelter.update(prompt:true,marker:nil,player:nil,world:[],at:formingTime)==[],"A warning must release retreat keys even before HUD and gold rim are available")
  precondition(formingShelter.destination == nil,"Waiting for a circle is not proof of reaching safety")
  precondition(formingShelter.update(prompt:false,marker:bell,player:VisualTarget(x:0.5,y:0.5568,pixels:44),world:[174,234],at:formingTime.addingTimeInterval(2))==[0,13],"Acquire the forming circle without an intervening ordinary retreat")
  var shelter=VisualMoonBellShelter()
  let bellTime=Date(timeIntervalSince1970:5000)
  let foot=VisualTarget(x:0.5,y:0.5568,pixels:44)
  precondition(shelter.update(prompt:false,marker:bell,player:foot,world:[174,234],at:bellTime)==nil)
  precondition(shelter.update(prompt:true,marker:bell,player:foot,world:[174,234],at:bellTime)==[0,13])
  let destination=shelter.destination!
  precondition(abs(destination[0]-168)<2 && abs(destination[1]-253)<2)
  precondition(shelter.update(prompt:false,marker:nil,player:foot,world:destination,at:bellTime.addingTimeInterval(8))==[],"Hold shelter through the observed lethal pulse even after the prompt disappears")
  precondition(shelter.update(prompt:false,marker:nil,player:foot,world:destination,at:bellTime.addingTimeInterval(11))==nil,"Normal navigation resumes after the bounded mechanism window")
  var extendedShelter=VisualMoonBellShelter()
  _ = extendedShelter.update(prompt:true,marker:bell,player:foot,world:[174,234],at:bellTime)
  _ = extendedShelter.update(prompt:false,marker:foot,player:foot,world:extendedShelter.destination!,at:bellTime.addingTimeInterval(10))
  precondition(extendedShelter.update(prompt:false,marker:foot,player:foot,world:extendedShelter.destination!,at:bellTime.addingTimeInterval(11))==[],"Visible circle must keep shelter active after the initial window")
  precondition(extendedShelter.update(prompt:false,marker:nil,player:foot,world:extendedShelter.destination!,at:bellTime.addingTimeInterval(14))==nil,"Leave only after the circle observation grace ends")
  let expiredVisibleBell=VisualMoonBell.detect(bellFrame("cave-bell-visible-after-timeout"))!
  var delayedBell=VisualMoonBellShelter()
  _ = delayedBell.update(prompt:true,marker:foot,player:foot,world:[146,195],at:bellTime)
  precondition(delayedBell.hasKnownShelter,"Known circle must remain eligible for image detection after timeout")
  precondition(delayedBell.update(prompt:false,marker:expiredVisibleBell,player:foot,world:[146,195],at:bellTime.addingTimeInterval(12)) != nil,"Actual still-visible circle must reacquire after the timer expired between frames")
  precondition(delayedBell.isActive(at:bellTime.addingTimeInterval(12)),"Reacquired visual shelter must override normal navigation")
  _ = delayedBell.update(prompt:false,marker:nil,player:foot,world:[146,195],at:bellTime.addingTimeInterval(13),sealed:true)
  precondition(delayedBell.update(prompt:false,marker:expiredVisibleBell,player:foot,world:[146,195],at:bellTime.addingTimeInterval(14))==nil,"Visible sealed bell cannot reactivate without reopening prompt")
  precondition(delayedBell.update(prompt:true,marker:foot,player:foot,world:[146,195],at:bellTime.addingTimeInterval(15))==[],"Reopening prompt releases seal suppression")
  let insideBell=VisualMoonBell.detect(bellFrame("cave-bell-player-inside"))!
  var arrivalShelter=VisualMoonBellShelter()
  _ = arrivalShelter.update(prompt:true,marker:VisualTarget(x:0.34,y:0.75,pixels:59),player:foot,world:[176,219],at:bellTime)
  precondition(arrivalShelter.update(prompt:false,marker:insideBell,player:foot,world:[170,213],at:bellTime.addingTimeInterval(1))==[],"Actual arrival frame must stop immediately instead of following the stale first target through the circle")
  precondition(arrivalShelter.update(prompt:false,marker:nil,player:foot,world:[170,213],at:bellTime.addingTimeInterval(2))==[],"A brief rim occlusion must preserve the stopped position")
  precondition(VisualMoonBell.shelterPrompt("使躲到下面。"),"Maintenance overlay corrupts the leading character of the reopened prompt")
  precondition(VisualMoonBell.shelterPrompt("鐘開啟了！快躲到下面"),"Reopened bell after the seal adds must reactivate shelter")
  precondition(!VisualMoonBell.shelterPrompt("鐘被封印了！在20秒內擊殺 狂暴月夜貓"))
  let reopenedBell=VisualMoonBell.detect(bellFrame("cave-bell-reopened"))!
  precondition(abs(reopenedBell.x-0.13)<0.04 && abs(reopenedBell.y-0.29)<0.05,"Reopened shelter is visibly northwest in the fatal second-phase frame")
  precondition(arrivalShelter.update(prompt:false,marker:bell,player:foot,world:[170,213],at:bellTime.addingTimeInterval(3))==[],"Once safely inside, a fit jumping onto the bell body must not move the player out")
  precondition(arrivalShelter.update(prompt:false,marker:nil,player:foot,world:[170,213],at:bellTime.addingTimeInterval(4),sealed:true)==nil,"Sealed bell releases the hold so the summoned boss can be fought")
  precondition(arrivalShelter.update(prompt:true,marker:reopenedBell,player:foot,world:[170,213],at:bellTime.addingTimeInterval(5))==[0,13],"Reopened bell starts a new seek-and-hold cycle")
  precondition(VisualMoonBellShelter.movementDuration(distance:3)<0.4,"Short bell corrections must release before overshooting the narrow safe core")
  precondition(VisualMoonBellShelter.movementDuration(distance:12)==1.2)
  let stalledBellLease=VisualMoonBellShelter.movementDuration(distance:4.4727,frameGap:1.034311056)
  precondition(stalledBellLease>1.034311056 && stalledBellLease<=1.2,"Observed second-pulse correction must bridge the actual frame gap instead of releasing every 0.4 seconds")
  precondition(VisualMoonBellShelter.movementDuration(distance:2,frameGap:3)==1.2,"Slow capture cannot create an unbounded input lease")

  var displacedShelter=VisualMoonBellShelter()
  let actualFoot=VisualTarget(x:0.5,y:0.560064935,pixels:44)
  let beforeDisplacement=VisualTarget(x:0.460869565,y:0.506493506,pixels:72)
  precondition(displacedShelter.update(prompt:true,marker:beforeDisplacement,player:actualFoot,world:[199,248],at:bellTime)==[])
  let afterDisplacement=VisualTarget(x:0.573913043,y:0.389610390,pixels:63)
  precondition(displacedShelter.update(prompt:false,marker:afterDisplacement,player:actualFoot,world:[196,245],at:bellTime.addingTimeInterval(1),warningVisible:true)==[2,13])
  precondition(!displacedShelter.visuallyConfirmed && displacedShelter.destination![1]>251,"HUD displacement plus visible circle shift must reacquire the current safe core, not return to the stale y=248 hold")
  var boundedBell=VisualMoonBellShelter()
  _ = boundedBell.update(prompt:true,marker:foot,player:foot,world:[158,246],at:bellTime)
  precondition(boundedBell.update(prompt:false,marker:nil,player:foot,world:[158,26],at:bellTime.addingTimeInterval(1))==[],"Dropped HUD digit must not send the player across the map")
  precondition(boundedBell.destination == [158,246])
  precondition(boundedBell.update(prompt:false,marker:nil,player:foot,world:[172,232],at:bellTime.addingTimeInterval(4),sealed:true)==[0,13],"Seal adds must not pull the player far from the known bell")
  precondition(boundedBell.update(prompt:true,marker:nil,player:foot,world:[168,236],at:bellTime.addingTimeInterval(6))==[0,13],"Occluded reopened circle uses the previous shelter anchor")
  precondition(VisualMoonBell.warningVisible(bellFrame("cave-bell-last-visible")),"Last visible bell still has the global red pulse warning")
  precondition(VisualMoonBell.warningVisible(bellFrame("cave-bell-half-warning")),"A pulse boundary covering only one side must not end the shelter phase")
  precondition(!VisualMoonBell.warningVisible(bellFrame("cave-bell-ended-hazards")),"Local red attack circles after the bell ends must not count as a global warning")
  var endingBell=VisualMoonBellShelter()
  _ = endingBell.update(prompt:true,marker:foot,player:foot,world:[181,223],at:bellTime)
  precondition(endingBell.update(prompt:false,marker:nil,player:foot,world:[181,223],at:bellTime.addingTimeInterval(8),warningVisible:true)==[],"Rim occlusion while the global pulse remains must preserve shelter")
  precondition(endingBell.update(prompt:false,marker:nil,player:foot,world:[181,223],at:bellTime.addingTimeInterval(9),warningVisible:false)==nil,"After both circle and global warning end, immediately permit ground-hazard escape")
  var longReopen=VisualMoonBellShelter()
  _ = longReopen.update(prompt:true,marker:foot,player:foot,world:[168,139],at:bellTime)
  _ = longReopen.update(prompt:false,marker:nil,player:foot,world:[168,139],at:bellTime.addingTimeInterval(1),sealed:true)
  _ = longReopen.update(prompt:true,marker:nil,player:foot,world:[168,139],at:bellTime.addingTimeInterval(2),warningVisible:true)
  for second in 3...20 {
    precondition(longReopen.update(prompt:false,marker:nil,player:foot,world:[168,139],at:bellTime.addingTimeInterval(Double(second)),warningVisible:true)==[],"Visible reopened warning must outlast the fixed timer without ordinary movement")
  }
  precondition(!longReopen.visuallyConfirmed,"Returning to a remembered coordinate alone is not a visually confirmed safe arrival")
  precondition(longReopen.update(prompt:false,marker:nil,player:foot,world:[168,139],at:bellTime.addingTimeInterval(23),warningVisible:false)==nil,"Disappeared warning releases an unconfirmed fallback after its grace period")
  let pulse=VisualMoonBell.pulseCenter(bellFrame("cave-red-pulse-offscreen-center"))!
  precondition(pulse.x>1 && abs(pulse.y-0.59)<0.1,"Observed contraction arc points offscreen east, not toward the stale shelter to the west")
  precondition(VisualMoonBell.pulseCenter(bellFrame("cave-bell-ended-hazards"))==nil,"Local attack circles must not invent a moon contraction center")
  var pulseSearch=VisualMoonBellShelter()
  _ = pulseSearch.update(prompt:true,marker:foot,player:foot,world:[168,139],at:bellTime)
  _ = pulseSearch.update(prompt:false,marker:nil,player:foot,world:[168,139],at:bellTime.addingTimeInterval(1),sealed:true)
  let pulseKeys=pulseSearch.update(prompt:true,marker:nil,player:foot,world:[169,139],at:bellTime.addingTimeInterval(2),warningVisible:true,pulseCenter:pulse)!
  precondition(pulseKeys.contains(2) && !pulseKeys.contains(0) && !pulseSearch.visuallyConfirmed && pulseSearch.followsPulse,"Red contraction direction must override the remembered coordinate without claiming confirmed safety")
  precondition(pulseSearch.update(prompt:false,marker:foot,player:foot,world:[188,139],at:bellTime.addingTimeInterval(3),warningVisible:true)==[],"Newly found gold shelter terminates red-wave searching")
  precondition(pulseSearch.visuallyConfirmed && !pulseSearch.followsPulse)
  let caveMagnetImage = NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("cave-arrow-magnet-occlusion.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let caveMagnet = VisualBattle.inspect(caveMagnetImage)
  precondition(caveMagnet.minimapPlayer == nil && !caveMagnet.magnets.isEmpty,"Real fatal cave overlap must exercise HUD fallback")
  var caveLocator = VisualFixedMapLocalizer()
  let locTime=Date(timeIntervalSince1970:2000)
  for tick in 0..<3 {
      _ = caveLocator.resolve(marker:VisualTarget(x:0.8984189723320158,y:0.1679456906729634,pixels:11),world:[160,186],at:locTime.addingTimeInterval(Double(tick)))
  }
  let fallback = caveLocator.resolve(marker:caveMagnet.minimapPlayer,world:[156,223],at:locTime.addingTimeInterval(3))
  precondition(fallback != nil,"Magnet overlap must retain calibrated HUD navigation")
  let moved = caveLocator.resolve(marker:nil,world:[156,230],at:locTime.addingTimeInterval(4))!
  precondition(abs(VisualMap.world(moved).y-VisualMap.world(fallback!).y-8.75)<0.001,"HUD fallback must track real movement rather than hold a stale arrow")
  let wrongArrow=VisualBattle.inspect(bellFrame("cave-magnet-false-player"))
  let corrected=caveLocator.resolve(marker:wrongArrow.minimapPlayer,world:[145,111],at:locTime.addingTimeInterval(4.5),alternatives:wrongArrow.minimapPlayerCandidates)!
  precondition(corrected.y>0.22 && corrected.pixels>0,"Reject the northern magnet and locate the actual southern player using calibrated HUD consistency")
  precondition(caveLocator.resolve(marker:nil,world:[],at:locTime.addingTimeInterval(5)) == nil,"No HUD and no arrow must remain unknown")
  let retainedCavePosition=caveLocator.resolve(marker:nil,world:[156,230],at:locTime.addingTimeInterval(20))!
  precondition(abs(VisualMap.world(retainedCavePosition).y-VisualMap.world(moved).y)<0.001,"Fixed map calibration must survive arrow occlusion while fresh HUD remains available")
  let stationaryMagnet=VisualBattle.inspect(bellFrame("cave-expired-calibration-magnet")).minimapPlayer!
  let afterOcclusion=caveLocator.resolve(marker:stationaryMagnet,world:[170,260],at:locTime.addingTimeInterval(40))!
  precondition(afterOcclusion.pixels==0 && abs(afterOcclusion.y-stationaryMagnet.y)>0.02,"Do not recalibrate onto the stationary magnet after the old sample window expires")
  let occludedCliff=VisualBattle.inspect(bellFrame("cave-occluded-player-cliff"))
  precondition(occludedCliff.player==nil,"Real cliff frame must exercise missing-player recovery")
  let cliffRecovery=VisualSteering.choose(occludedCliff,preferred:[1],world:[228,242],keepNearCenter:false,excludingDirection:[1],failedDirections:[[1]],worldUnitScale:1.25)
  precondition(!cliffRecovery.isEmpty && cliffRecovery != [1],"Missing player cannot bypass a failed downward heading")
  let caveEdgeImage = NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("cave-north-edge-pursuit.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let caveEdge = VisualBattle.inspect(caveEdgeImage)
  let cavePosition = VisualMap.world(caveEdge.minimapPlayer!)
  let caveTurn = VisualSteering.choose(caveEdge,preferred:[13],world:[cavePosition.x,cavePosition.y],keepNearCenter:false,worldUnitScale:1.25,patrolBoundary:87.5)
  precondition(!caveTurn.contains(13),"Cave boss retreat must turn before the north boundary traps the player")
  let samplingImage = NSImage(contentsOf:samplingURL)!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  func interpolationVariant(_ enabled: Bool) -> CGImage {
    CGImage(width:samplingImage.width,height:samplingImage.height,bitsPerComponent:samplingImage.bitsPerComponent,
      bitsPerPixel:samplingImage.bitsPerPixel,bytesPerRow:samplingImage.bytesPerRow,space:samplingImage.colorSpace!,
      bitmapInfo:samplingImage.bitmapInfo,provider:samplingImage.dataProvider!,decode:nil,
      shouldInterpolate:enabled,intent:samplingImage.renderingIntent)!
  }
  let liveMap = VisualBattle.inspect(interpolationVariant(false))
  let replayMap = VisualBattle.inspect(interpolationVariant(true))
  precondition(liveMap.chests.contains { abs($0.x-0.893)<0.004 && abs($0.y-0.184)<0.004 }, "Visible chest must survive WebKit snapshot downsampling")
  precondition(liveMap.chests.count == replayMap.chests.count, "Live and replay minimap detection must agree")
  for (a,b) in zip(liveMap.chests,replayMap.chests) { precondition(a.x == b.x && a.y == b.y && a.pixels == b.pixels) }
  let ochreURL = samplingURL.deletingLastPathComponent().appendingPathComponent("minimap-ochre-false-chest.png")
  let ochreImage = NSImage(contentsOf:ochreURL)!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let ochreMap = VisualBattle.inspect(ochreImage)
  precondition(!ochreMap.chests.contains { abs($0.x-0.9113)<0.003 && abs($0.y-0.1948)<0.003 },
    "Ochre terrain below real chest icons must not become a boss baseline target")
  precondition(ochreMap.chests.contains { abs($0.x-0.9047)<0.003 && abs($0.y-0.1791)<0.003 },
    "Palette validation must retain the adjacent visible chest")
  let bossDotImage = NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("boss-dot-touching-player.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let bossGoneImage = NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("boss-dot-gone-victory.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let bossDot = VisualBossMap.detect(bossDotImage)
  precondition(bossDot != nil && abs(bossDot!.x-830.5/920)<0.003 && abs(bossDot!.y-103/617)<0.004,
    "Separate solid boss dot from touching player arrow in actual failed run")
  precondition(VisualBossMap.detect(bossGoneImage) == nil,"Player arrow must not retain a dead boss dot")
  precondition(VisualBattle.inspect(bossDotImage,bossHUD:true).minimapBoss != nil,
    "Runtime perception must expose the independent boss position")
  precondition(VisualBattle.inspect(bossDotImage).minimapBoss == nil,"No boss pursuit outside boss HUD")
  for name in ["minimap-no-chest.png","minimap-chest.png","minimap-magnet.png","east-arrow-not-magnet.png"] {
    let image = NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent(name))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
    precondition(VisualBossMap.detect(image) == nil,"Map icons and edge arrows cannot become boss dots: \(name)")
  }
  var deathRegion = VisualBossRegion()
  let deathTime = Date(timeIntervalSince1970:100)
  deathRegion.observe(bossDot,at:deathTime)
  deathRegion.beginLoot(at:deathTime.addingTimeInterval(1))
  let deathGoal = deathRegion.destination(world:[225,224])!
  precondition(deathGoal.0<215 && deathGoal.1>229,"Failure replay must head northwest, not toward southeast old chest")
  precondition(deathRegion.destination(world:[deathGoal.0,deathGoal.1]) == nil,"Arriving hands control back to local pickup")
  precondition(deathRegion.destination(world:[225,224]) == nil,"Do not bounce back after visiting death region")
  var staleRegion = VisualBossRegion(); staleRegion.observe(bossDot,at:deathTime)
  staleRegion.beginLoot(at:deathTime.addingTimeInterval(6))
  precondition(staleRegion.destination(world:[225,224]) == nil,"Stale boss positions cannot steer victory")
  var locatedTracker = VisualBossLootTracker()
  for tick in 0..<3 { _ = locatedTracker.observe(boss:"波利之王",chests:[],world:[225,224],price:546,now:deathTime.addingTimeInterval(Double(tick)),location:bossDot) }
  let wrongOldBox = VisualTarget(x:0.9184782609,y:0.1850649351,pixels:6)
  for tick in 3..<7 { _ = locatedTracker.observe(boss:nil,chests:[wrongOldBox,bossDot!],world:[225,224],price:546,now:deathTime.addingTimeInterval(Double(tick))) }
  precondition(locatedTracker.records.count == 1 && locatedTracker.records[0].sourceVerified,
    "Only the candidate near independently observed death region can get boss attribution")
  let questImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-quest-route.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let questMarkers=VisualQuestRoute.markers(questImage)
  precondition(questMarkers.count==2,"Real ship room has two visible route chevrons")
  let questTarget=VisualQuestRoute.target(questMarkers,previous:nil)
  precondition(questTarget != nil && questTarget!.x<0.45 && questTarget!.y>0.65,"Recover from east room toward observed southwest arrow")
  precondition(VisualQuestRoute.target([],previous:questTarget)==nil,"Missing arrows cannot retain an unobserved movement target")
  precondition(VisualQuestRoute.target([],previous:questTarget,occlusionAge:1.0) != nil,"A recently observed route can cross brief door occlusion")
  precondition(VisualQuestRoute.target([],previous:questTarget,occlusionAge:1.6)==nil,"Occluded heading must expire rather than drive indefinitely")
  let stairsImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-stairs-arrow.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let stairsTarget=VisualQuestRoute.target(VisualQuestRoute.markers(stairsImage),previous:nil)
  precondition(stairsTarget != nil && stairsTarget!.y<0.5,"Partially occluded arrow at the stairs must remain a northward route target")
  let templeArrowImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("temple-arrow-false-magnet.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let templeArrow=VisualBattle.inspect(templeArrowImage,dungeon:true,temple:true)
  precondition(templeArrow.minimapPlayer != nil && abs(templeArrow.minimapPlayer!.x-0.923)<0.01,"Temple player beside white wall is not a magnet")
  precondition(templeArrow.magnets.isEmpty,"Faint mauve wall pixels cannot become magnet poles")
  let templeImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("temple-blue-wall.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let temple=VisualBattle.inspect(templeImage,dungeon:true,temple:true)
  precondition(temple.drops.isEmpty,"Blue temple masonry must not attract experience pickup")
  precondition(temple.minimapPlayer != nil,"Temple player arrow must be located")
  let templeDropImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("temple-experience.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let templeDrops=VisualBattle.inspect(templeDropImage,dungeon:true,temple:true).drops
  precondition(templeDrops.contains {abs($0.x-360.0/920)<0.01 && abs($0.y-218.0/617)<0.01},"Keep left temple experience gem")
  precondition(templeDrops.contains {abs($0.x-576.0/920)<0.01 && abs($0.y-231.0/617)<0.01},"Keep right temple experience gem")
  precondition(!templeDrops.contains {hypot($0.x-0.5,$0.y-0.56)<0.05},"Player effects must not become nearby pickup targets")

  let templeFloor=VisualMap.world(VisualTarget(x:810.0/920,y:110.0/617,pixels:0))
  let templeWall=VisualMap.world(VisualTarget(x:792.0/920,y:140.0/617,pixels:0))
  precondition(temple.terrain!.cost(world:[templeFloor.x,templeFloor.y])<99,"Grey temple corridor must be traversable")
  precondition(temple.terrain!.cost(world:[templeWall.x,templeWall.y])==99,"White temple wall must block crossing")
  let deckImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-deck-battle.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let deck=VisualBattle.inspect(deckImage,dungeon:true,shipDeck:true)
  precondition(deck.minimapPlayer != nil,"Ship player marker must supply map-space position")
  let deckPoint=VisualMap.world(deck.minimapPlayer!)
  precondition(deckPoint.x>300 && deckPoint.y>300,"Ship world 174,174 is a map edge, not the patrol center")
  precondition(deck.terrain!.cost(world:[200,200])<99,"Tan ship deck center must remain traversable")
  precondition(deck.terrain!.cost(world:[105,280])>=99,"Gray region beyond the manually verified ship railing must not be traversable floor")
  precondition(deck.terrain!.reachableGoal(from:[deckPoint.x,deckPoint.y],near:[200,200]) != nil,"Ship edge must have a route toward map center")
  precondition(deck.threats.contains {abs($0.x-0.359)<0.025 && abs($0.y-0.653)<0.025},"Dim translucent ship ghost must not disappear from threat input")
  let emptyDeckImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-empty-deck.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  precondition(VisualBattle.inspect(emptyDeckImage,dungeon:true,shipDeck:true).threats.isEmpty,"Lit wooden floor must not become ghost threats")
  let swarmImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-ghost-swarm.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let swarm=VisualBattle.inspect(swarmImage,dungeon:true,shipDeck:true)
  precondition(!swarm.hazards.isEmpty,"Ship red area telegraphs must feed hazard escape without requiring boss HUD")
  precondition(VisualBattle.inspect(emptyDeckImage,dungeon:true,shipDeck:true).hazards.isEmpty,"Wood deck must not create red hazards")
  precondition(swarm.threats.contains {abs($0.x-0.364)<0.025 && abs($0.y-0.328)<0.025},"Distant ghost remains visible in a crowded ship scene")
  precondition(!swarm.threats.contains {abs($0.x-0.382)<0.02 && abs($0.y-0.219)<0.02},"Sparse spell ring must not become a filled ghost sprite")
  let pirateImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-dark-pirates.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let pirates=VisualBattle.inspect(pirateImage,dungeon:true,shipDeck:true)
  precondition(pirates.threats.contains {abs($0.x-0.260)<0.025 && abs($0.y-0.523)<0.025},"Dark pirate pack left of player must be detected")
  precondition(pirates.threats.contains {abs($0.x-0.722)<0.025 && abs($0.y-0.549)<0.025},"Isolated dark pirate on right must be detected")
  let experienceImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-dim-experience.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let experience=VisualBattle.inspect(experienceImage,dungeon:true,shipDeck:true)
  precondition(experience.drops.contains {abs($0.x-0.45)<0.01 && abs($0.y-0.737)<0.01},"Dim blue experience stone near player must remain a pickup target")
  precondition(experience.drops.contains {abs($0.x-0.496)<0.01 && abs($0.y-0.277)<0.01},"Second dim blue experience stone must be detected")
  precondition(pirates.drops.isEmpty,"Small pirate cloth fragments must not become experience")
  precondition(VisualBattle.inspect(emptyDeckImage,dungeon:true,shipDeck:true).drops.isEmpty,"Empty wood floor must not create experience")
  let armoredImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("ship-armored-swarm.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let armored=VisualBattle.inspect(armoredImage,dungeon:true,shipDeck:true)
  precondition(armored.threats.contains {abs($0.x-0.495)<0.018 && abs($0.y-0.378)<0.02},"Brown armored ship monster above player must not merge with wooden deck")
  precondition(armored.threats.contains {abs($0.x-0.533)<0.018 && abs($0.y-0.684)<0.02},"Lower armored monster must remain a contact threat")
  var calibration=BattlePerception()
  calibration.player=VisualTarget(x:0.5,y:0.56,pixels:10)
  for distance in [30.0,60.0,100.0] {
    let original=VisualSteering.choose(calibration,preferred:[2],world:[200+distance,200])
    let scaled=VisualSteering.choose(calibration,preferred:[2],world:[200+distance*2.04,200],worldUnitScale:2.04)
    precondition(original==scaled,"Map rescaling must preserve physical return behavior")
  }
  let emptySewerImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("sewer-empty-floor.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let emptySewer=VisualBattle.inspect(emptySewerImage,dungeon:true)
  precondition(emptySewer.threats.allSatisfy { abs($0.x-0.495)<0.02 && abs($0.y-0.600)<0.02 },
    "Empty sewer floor must not become enemies; retain the visible animal below the character")
  let poisonImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("sewer-poison-pools.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let poison=VisualBattle.inspect(poisonImage,bossHUD:true,dungeon:true)
  precondition(poison.hazards.contains {$0.x<0.44 && $0.width>0.10 && $0.y<0.55},"Sewer green poison pools must be recognized separately from red sprite fragments")
  for (x,y) in [(0.608,0.281),(0.583,0.366),(0.755,0.704)] {
    precondition(poison.threats.contains { hypot($0.x-x,$0.y-y)<0.015 },
      "Removing blue-gray floor must preserve the visible lavender sewer rats")
  }
  let occludedImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("sewer-marker-occlusion.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let occluded=VisualBattle.inspect(occludedImage,dungeon:true)
  let occludedStart=VisualMap.world(occluded.minimapPlayer!)
  let occludedGoal=occluded.terrain!.reachableGoal(from:[occludedStart.x,occludedStart.y],near:[200,200])
  precondition(occludedGoal != nil,"Arrow/chest outlines must not isolate the player from the sewer corridor")
  precondition(hypot(occludedGoal![0]-occludedStart.x,occludedGoal![1]-occludedStart.y)>35,"Occlusion repair must connect to the corridor network, not just enlarge an isolated icon island")
  let occludedRoute=occluded.terrain!.route(from:[occludedStart.x,occludedStart.y],to:occludedGoal!)
  precondition(occludedRoute != nil && occludedRoute!.count>4,"Real wall-stall fixture must route beyond the marker footprint")
  let sewerImage=NSImage(contentsOf:samplingURL.deletingLastPathComponent().appendingPathComponent("sewer-truncated-hud.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  precondition(VisualBattle.inspect(sewerImage,bossHUD:true,dungeon:true).player != nil,"Poison detection must preserve a visible green player health bar")
  let sewer=VisualBattle.inspect(sewerImage,dungeon:true)
  precondition(sewer.minimapPlayer != nil,"Sewer player arrow must supply navigation position")
  precondition(sewer.terrain!.costs.contains(17) && sewer.terrain!.costs.contains(1),"Sewer routing must distinguish wall-adjacent floor from corridor interiors")
  let sewerStart=VisualMap.world(sewer.minimapPlayer!)
  let sewerGoal=sewer.terrain!.reachableGoal(from:[sewerStart.x,sewerStart.y],near:[200,200])
  precondition(sewerGoal != nil,"Sewer corridors must have a reachable patrol destination")
  let sewerRoute=sewer.terrain!.route(from:[sewerStart.x,sewerStart.y],to:sewerGoal!)
  precondition(sewerRoute != nil && sewerRoute!.count>3,"Maze route must leave the observed corner through floor cells")
  precondition(sewerRoute!.allSatisfy{sewer.terrain!.cost(world:$0)<99},"Maze route must not cross black walls")
  let gearURL = samplingURL.deletingLastPathComponent().appendingPathComponent("victory-equipment-glow.png")
  let gearImage = NSImage(contentsOf:gearURL)!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
  let bannerMask = CGRect(x:0.26,y:0.29,width:0.49,height:0.07)
  let gearLoot = VisualBattle.inspect(gearImage,excluding:[bannerMask],lootPhase:true)
  precondition(!gearLoot.equipmentDrops.contains { bannerMask.contains(CGPoint(x:$0.x,y:$0.y)) }, "Victory banner text must stay excluded from equipment targets")
  precondition(VisualBattle.inspect(gearImage).equipmentDrops.isEmpty, "Equipment glow pursuit must remain disabled during combat")
  precondition(gearLoot.equipmentDrops.contains { abs($0.x-0.582)<0.012 && abs($0.y-0.486)<0.012 }, "White equipment ground glow must be a post-victory pickup target")
  // A nearer old box must not replace the already selected boss destination.
  let pickupPlayer = VisualTarget(x:0.5,y:0.5568181818,pixels:44)
  let groundBoss = VisualTarget(x:0.3652173913,y:0.3701298701,pixels:196)
  let groundOld = VisualTarget(x:0.62,y:0.56,pixels:100)
  func mapMarker(_ x: Double,_ y: Double) -> VisualTarget {
      VisualTarget(x:(x+1846.4293)/2275.4708,y:(493.4274-y)/1561.5654,pixels:10)
  }
  let confirmedMVP = mapMarker(222,219), inferredOldBox = mapMarker(222,161)
  let confirmedRank = VisualLootPriority.chestRank(confirmedMVP,pending:[confirmedMVP],finalBossPending:[confirmedMVP],victory:true,baseline:[])
  let inferredRank = VisualLootPriority.chestRank(inferredOldBox,pending:[confirmedMVP],finalBossPending:[confirmedMVP],victory:true,baseline:[])
  precondition(confirmedRank < inferredRank,"Confirmed MVP drop must replace a remembered box inferred from an incomplete baseline")
  precondition(VisualLootPriority.chestRank(confirmedMVP,pending:[],finalBossPending:[],victory:false,baseline:[]) == 3,
      "Baseline differences cannot become combat boss targets")
  var groundMemory = VisualGroundChestMemory()
  let memoryTime = Date(timeIntervalSince1970:900)
  let canopyBox = VisualTarget(x:0.6217391304,y:0.6233766234,pixels:62)
  let canopyMarker = mapMarker(239.83,223.89)
  _ = groundMemory.target(observed:canopyBox,player:pickupPlayer,world:[242,219],selected:canopyMarker,at:memoryTime)
  let retained = groundMemory.target(observed:nil,player:pickupPlayer,world:[243,218],selected:canopyMarker,at:memoryTime.addingTimeInterval(0.45))!
  precondition(abs(retained.x-(canopyBox.x-11.0/460))<0.00001 && abs(retained.y-(canopyBox.y-9.0/308))<0.00001,
      "Occluded chest must stay at its world position as the camera moves")
  precondition(groundMemory.target(observed:nil,player:pickupPlayer,world:[243,218],selected:canopyMarker,at:memoryTime.addingTimeInterval(2.1)) == nil,
      "Unconfirmed ground memory must expire rather than persist indefinitely")
  _ = groundMemory.target(observed:canopyBox,player:pickupPlayer,world:[242,219],selected:canopyMarker,at:memoryTime)
  precondition(groundMemory.target(observed:nil,player:pickupPlayer,world:[242,219],selected:mapMarker(200,200),at:memoryTime.addingTimeInterval(0.1)) == nil,
      "Switching boss destination must discard the old ground location")
  let associated = VisualGroundChest.destination([groundOld,groundBoss], player:pickupPlayer,
      world:[210,212],selected:mapMarker(207,213))
  precondition(associated?.x == groundBoss.x, "Selected boss box must beat nearer old box")
  precondition(VisualGroundChest.destination([groundOld],player:pickupPlayer,world:[210,212],
      selected:mapMarker(245,240)) == nil, "Offscreen boss destination must not be replaced by nearby old box")
  precondition(VisualGroundChest.destination([groundOld,groundBoss],player:pickupPlayer,world:[],
      selected:nil)?.x == groundOld.x, "No selected map target retains nearest ground pickup")
  var emptyVictory = BattlePerception()
  emptyVictory.player = pickupPlayer
  precondition(VisualSteering.choose(emptyVictory,preferred:[0],world:[188,248],keepNearCenter:false) == [0],
      "Victory pickup must reach an outer chest instead of being pulled back to arena center")
  precondition(VisualSteering.choose(emptyVictory,preferred:[0],world:[188,248]) != [0],
      "Combat center constraint remains unchanged")
  let bossTestStart = Date(timeIntervalSince1970:1000)
  // Replay the observed MVP timeline: two sightings separated by a chained
  // picker/empty minimap, with the actual coordinates from the saved frames.
  let intermittentDrop = VisualTarget(x:0.9008695652173913,y:0.18961038961038962,pixels:5)
  let existingBox = VisualTarget(x:0.91,y:0.16,pixels:10)
  var intermittent = VisualBossLootTracker()
  for t in [0.0,0.4] { _ = intermittent.observe(boss:"波利之王",chests:[existingBox],world:[200,178],price:487,now:bossTestStart.addingTimeInterval(t)) }
  _ = intermittent.observe(boss:nil,chests:[existingBox],world:[200,178],price:487,now:bossTestStart.addingTimeInterval(1))
  _ = intermittent.observe(boss:nil,chests:[existingBox,intermittentDrop],world:[200,178],price:487,now:bossTestStart.addingTimeInterval(1.4))
  _ = intermittent.observe(boss:nil,chests:[],world:[200,178],price:nil,now:bossTestStart.addingTimeInterval(1.9))
  _ = intermittent.observe(boss:nil,chests:[existingBox],world:[200,178],price:487,now:bossTestStart.addingTimeInterval(4.5))
  precondition(intermittent.pending.isEmpty,"One sighting followed by absence must not confirm a chest")
  _ = intermittent.observe(boss:nil,chests:[existingBox,intermittentDrop],world:[200,178],price:487,now:bossTestStart.addingTimeInterval(5))
  precondition(intermittent.pending.count == 1,"A repeated MVP drop sighting must survive a brief picker/occlusion gap")

  let oldChest = VisualTarget(x:0.90,y:0.20,pixels:12)
  let newChest = VisualTarget(x:0.92,y:0.22,pixels:12)
  var tracker = VisualBossLootTracker()
  for tick in 0..<3 { _ = tracker.observe(boss:"日蝕",chests:[oldChest],world:[200,200],price:30,now:bossTestStart.addingTimeInterval(Double(tick))) }
  _ = tracker.observe(boss:"头目",chests:[],world:[200,200],price:30,now:bossTestStart.addingTimeInterval(2.1))
  _ = tracker.observe(boss:"日蝕",chests:[],world:[200,200],price:30,now:bossTestStart.addingTimeInterval(2.2))
  _ = tracker.observe(boss:nil,chests:[oldChest,newChest],world:[200,200],price:30,now:bossTestStart.addingTimeInterval(3))
  precondition(tracker.pending.isEmpty,"One dropped HUD frame must not register a boss chest")
  _ = tracker.observe(boss:"日蝕",chests:[oldChest],world:[200,200],price:30,now:bossTestStart.addingTimeInterval(4))
  _ = tracker.observe(boss:"日蝕",chests:[oldChest,newChest],world:[200,200],price:30,now:bossTestStart.addingTimeInterval(4.5))
  for tick in 5..<8 { _ = tracker.observe(boss:nil,chests:[oldChest,newChest],world:[200,200],price:30,now:bossTestStart.addingTimeInterval(Double(tick))) }
  precondition(tracker.records.count == 1 && tracker.records[0].boss == "日蝕")
  precondition(tracker.pending.count == 1,"A miniboss chest must persist independently of MVP loot phase")
  for tick in 8..<12 { _ = tracker.observe(boss:nil,chests:[oldChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  precondition(tracker.records[0].status == "pending","Missing marker or wallet change alone is not pickup proof")
  precondition(tracker.noteChestPicker(world:[0,0]).isEmpty,"A distant chest picker must not confirm this target")
  let chestWorld = VisualMap.world(newChest)
  _ = tracker.noteChestPicker(world:[chestWorld.x,chestWorld.y])
  _ = tracker.observe(boss:nil,chests:[oldChest],world:[chestWorld.x,chestWorld.y],price:57,now:bossTestStart.addingTimeInterval(12))
  precondition(tracker.records[0].status == "collected")
  var reusedLocation = tracker
  for tick in 13..<17 { _ = reusedLocation.observe(boss:nil,chests:[oldChest,newChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  precondition(reusedLocation.records.count == 1,"Same encounter must not duplicate a briefly reappearing collected marker")
  for tick in 20..<24 { _ = reusedLocation.observe(boss:nil,chests:[oldChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  for tick in 30..<33 { _ = reusedLocation.observe(boss:"波利之王",chests:[oldChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  for tick in 33..<37 { _ = reusedLocation.observe(boss:nil,chests:[oldChest,newChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  precondition(reusedLocation.records.count == 2 && reusedLocation.records[1].boss == "波利之王" && reusedLocation.records[1].status == "pending",
      "A different boss can drop a new chest at the confirmed-empty location of an earlier collected chest")
  precondition(reusedLocation.records[0].status == "collected" && !reusedLocation.records[1].pickerSeen,
      "Historical pickup proof must never transfer to the replacement chest")
  var sameName = tracker
  _ = sameName.observe(boss:nil,chests:[oldChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(26))
  for tick in 30..<33 { _ = sameName.observe(boss:"日蝕",chests:[oldChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  for tick in 33..<37 { _ = sameName.observe(boss:nil,chests:[oldChest,newChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  precondition(sameName.records.count == 2 && sameName.records[0].encounterID != sameName.records[1].encounterID,
      "Repeated generic or identical boss names must not reserve a collected location across encounters")
  precondition(sameName.encounters.count == 2 && sameName.encounters[0].hudAbsentSince != nil,
      "Every encounter must retain its HUD evidence independently of loot candidates")
  var noDrop = VisualBossLootTracker()
  for tick in 0..<3 { _ = noDrop.observe(boss:"头目",chests:[],world:[],price:nil,now:bossTestStart.addingTimeInterval(Double(tick))) }
  for tick in 3..<7 { _ = noDrop.observe(boss:nil,chests:[],world:[],price:nil,now:bossTestStart.addingTimeInterval(Double(tick))) }
  precondition(noDrop.encounters.count == 1 && noDrop.records.isEmpty && noDrop.encounters[0].regionVisitedAt == nil,
      "No detected chest or boss location must remain explicitly unverified")
  let finalChest = VisualTarget(x:0.93,y:0.24,pixels:12)
  for tick in 30..<33 { _ = tracker.observe(boss:"波利之王",chests:[oldChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  for tick in 33..<36 { _ = tracker.observe(boss:nil,chests:[oldChest,finalChest],world:[200,200],price:57,now:bossTestStart.addingTimeInterval(Double(tick))) }
  precondition(tracker.records.count == 2 && tracker.records[1].boss == "波利之王")
  precondition(tracker.pending.count == 1,"Next boss must preserve earlier pickup history without retargeting it")
  let paths=CommandLine.arguments.dropFirst()
  precondition(paths.count == 27)
  let images=paths.map { NSImage(contentsOfFile:$0)!.cgImage(forProposedRect:nil, context:nil,hints:nil)! }
  let warmRabbit = VisualBattle.inspect(images[26])
  precondition(warmRabbit.threats.contains { abs($0.x-0.509)<0.02 && abs($0.y-0.602)<0.025 }, "Warm Lunatic touching player feet must be detected")
  precondition(warmRabbit.threats.contains { abs($0.x-0.452)<0.02 && abs($0.y-0.385)<0.025 }, "Warm western Lunatic must remain visible")
  precondition(!warmRabbit.threats.contains { $0.x>0.27 && $0.x<0.40 && $0.y>0.53 && $0.y<0.63 }, "Clear ochre road must not become a cream enemy")
  let full=VisualBattle.inspect(images[0])
  let rotatedArrow = VisualBattle.inspect(images[25])
  precondition(rotatedArrow.magnets.isEmpty, "East-facing hollow player arrow must not become a magnet")
  precondition(rotatedArrow.minimapPlayer != nil, "Rotated arrow must retain player localization")
  let storm = VisualBattle.inspect(images[24])
  precondition(storm.threats.contains { $0.x > 0.65 && $0.x < 0.70 && $0.y > 0.63 && $0.y < 0.69 }, "Dusk storm Poring must remain visible to perception")
  precondition(storm.threats.contains { $0.x > 0.57 && $0.x < 0.62 && $0.y > 0.37 && $0.y < 0.49 }, "Nearby storm Poring cluster must not disappear")
  precondition(!storm.threats.contains { $0.x > 0.52 && $0.x < 0.60 && $0.y > 0.20 && $0.y < 0.30 }, "Storm dirt road must not become a threat")
  let casting = VisualBattle.inspect(images[23])
  precondition(!casting.threats.contains { abs($0.x-0.5)<0.035 && abs($0.y-0.355)<0.012 }, "Own casting bar must not invent a northern threat")
  precondition(casting.threats.contains { $0.x > 0.38 && $0.x < 0.44 && $0.y > 0.48 && $0.y < 0.54 }, "Removing own cast bar must retain the nearby western monster")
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
  let grass = VisualBattle.inspect(images[13])
  precondition(grass.player != nil && grass.threats.isEmpty, "Empty grass beside road remains traversable")
  precondition(VisualSteering.choose(grass,preferred:[2],world:[207,233]) == [2], "A brighter road must not pull the player away from a clear gem approach")
  let afternoon = VisualBattle.inspect(images[14])
  precondition(afternoon.threats.contains { abs($0.x-0.72)<0.03 && abs($0.y-0.52)<0.03 }, "Afternoon pink Poring must not fall between orange and pink color masks")
  precondition(afternoon.threats.contains { abs($0.x-0.54)<0.03 && abs($0.y-0.48)<0.03 }, "Adjacent afternoon Poring must be visible to avoidance")
  let boots = VisualBattle.inspect(images[15])
  precondition(!boots.drops.contains { abs($0.x-0.49)<0.025 && abs($0.y-0.54)<0.025 }, "Purple boots inside the player silhouette are not a loot destination")
  let victory = VisualBattle.inspect(images[16])
  precondition(victory.drops.isEmpty, "Bottom equipment icons must not pull victory loot movement downward")
  precondition(!victory.chests.contains { abs($0.x-0.9065)<0.002 && abs($0.y-0.213)<0.002 }, "Gold player-arrow fragment is not a new boss chest")
  precondition(victory.chests.contains { abs($0.x-0.8993)<0.002 && abs($0.y-0.2193)<0.01 }, "Nearby genuine chest remains visible")
  let gold = VisualBattle.inspect(images[17],lootPhase:true)
  precondition(!VisualBattle.inspect(images[7],lootPhase:true).equipmentDrops.contains { $0.x < 0.30 && $0.y > 0.40 && $0.y < 0.70 }, "Bare tan road region must not create equipment glow targets")
  let toast = CGRect(x:0.27,y:0.33,width:0.46,height:0.085)
  let hidden = VisualBattle.inspect(images[19],excluding:[toast])
  precondition(hidden.threats.contains { $0.x > 0.35 && $0.x < 0.41 && $0.y > 0.51 && $0.y < 0.56 }, "Yellow enemy bar through canopy must produce a threat")
  precondition(!hidden.threats.contains { abs($0.x-0.5)<0.035 && $0.y>0.49 && $0.y<0.58 }, "Player bar must not become its own threat")
  let obscured = VisualBattle.inspect(images[18], excluding:[toast])
  precondition(obscured.player != nil, "Toast mask must retain visible player health bar")
  precondition(!obscured.drops.contains { toast.contains(CGPoint(x:$0.x,y:$0.y)) }, "Announcement text is not collectible")
  precondition(!obscured.threats.contains { toast.contains(CGPoint(x:$0.x,y:$0.y)) }, "Announcement panel is not an enemy")
  precondition(obscured.threats.contains { $0.x > 0.37 && $0.x < 0.43 && $0.y < 0.3 }, "Actual Poring above toast remains visible")
  precondition(gold.drops.contains { $0.x > 0.69 && $0.x < 0.74 && $0.y > 0.54 && $0.y < 0.60 }, "Visible nearby gold coin must be collectible after victory")
  precondition(!gold.drops.contains { $0.x>0.34 && $0.x<0.66 && $0.y>0.78 }, "Gold loot mode still excludes equipment HUD")
  let merged = VisualBattle.inspect(images[20])
  precondition(merged.threats.contains { $0.x > 0.535 && $0.x < 0.59 && $0.y > 0.50 && $0.y < 0.60 }, "Merged contact swarm must retain its eastern occupied edge")
  precondition(merged.threats.contains { $0.x > 0.45 && $0.x < 0.55 && $0.y > 0.585 && $0.y < 0.64 }, "Merged swarm below player must not disappear at component size limit")
  let swarmEscape = VisualSteering.choose(merged,preferred:[2,1],world:[155,202])
  precondition(!swarmEscape.contains(1) && !swarmEscape.contains(2), "Escape must not enter the visible southeastern contact swarm")
  let treeStall = VisualBattle.inspect(images[21])
  let treeRecovery = VisualSteering.choose(treeStall,preferred:[0],world:[145,157],excludingDirection:[0])
  precondition(treeRecovery.contains(0) && treeRecovery.count == 2, "Blocked westward route should recover diagonally into the open western side")
  let blockedExit = VisualBattle.inspect(images[22],excluding:[CGRect(x:0.27,y:0.33,width:0.46,height:0.085)],bossHUD:true)
  let safeExits = blockedExit.hazards.compactMap { VisualSteering.hazardExit(blockedExit,$0) }
  precondition(!safeExits.isEmpty && !safeExits.contains(13), "Red-circle escape must not run north into the visible pursuing pack")
  // Real victory trace: 965 coins, 487 chest cost, two known markers and
  // loose gems kept overriding chest navigation for the entire loot window.
  precondition(VisualLootPriority.pursueChest(victory:true, hasLooseDrops:true, affordable:965 >= 487))
  precondition(!VisualLootPriority.pursueChest(victory:true, hasLooseDrops:true, affordable:96 >= 377))
  precondition(VisualLootPriority.pursueChest(victory:false, hasLooseDrops:true, affordable:true))
  precondition(VisualLootPriority.canApproachChest(victory:true, hasLooseDrops:false, affordable:653 >= 674), "Do not waste the final timer standing still while delayed gold is pending")
  precondition(!VisualLootPriority.canApproachChest(victory:true, hasLooseDrops:true, affordable:false), "Collect available gold first when the chest cannot yet be purchased")
  precondition(!VisualLootPriority.canApproachChest(victory:false, hasLooseDrops:false, affordable:false), "Combat must retain its affordability gate")
  var approach = VisualChestApproach()
  let approachStart = Date(timeIntervalSince1970: 1000)
  precondition(!approach.update(distance: 6, pursuing: true, at: approachStart))
  precondition(approach.update(distance: 6, pursuing: true, at: approachStart.addingTimeInterval(5)))
  precondition(!approach.update(distance: 6, pursuing: false, at: approachStart.addingTimeInterval(6)))
  precondition(!approach.update(distance: 6, pursuing: true, at: approachStart.addingTimeInterval(20)), "Retreat time must not trigger immediate stale spiral search")
  precondition(approach.update(distance: 11, pursuing: true, at: approachStart.addingTimeInterval(25)), "The outer spiral must retain local search")
  precondition(!approach.update(distance: 20, pursuing: true, at: approachStart.addingTimeInterval(26)))
  precondition(!approach.update(distance: 6, pursuing: true, at: approachStart.addingTimeInterval(30)), "Returning from far away must reacquire the chest center")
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
  var groundHazard=BattlePerception()
  groundHazard.player=VisualTarget(x:0.5,y:0.56,pixels:20)
  groundHazard.hazards=[VisualHazard(x:0.52,y:0.50,width:0.07,height:0.12)]
  precondition(!VisualSteering.choose(groundHazard,preferred:[2],world:[200,200]).contains(2),"Final steering must not enter a detected ground hazard toward loot")
  groundHazard.hazards=[VisualHazard(x:0.48,y:0.52,width:0.10,height:0.10)]
  let overlapExit=VisualSteering.choose(groundHazard,preferred:[2],world:[200,200])
  let exitX=(overlapExit.contains(2) ? 1.0 : 0)-(overlapExit.contains(0) ? 1.0 : 0)
  let exitY=(overlapExit.contains(1) ? 1.0 : 0)-(overlapExit.contains(13) ? 1.0 : 0)
  let exitLength=max(1,hypot(exitX,exitY))
  let nextX=0.5+exitX/exitLength*0.065, nextY=0.56+exitY/exitLength*0.065/0.67
  precondition(nextX<0.465 || nextX>0.595 || nextY<0.505 || nextY>0.635,"Already-overlapping player must leave the padded hazard rather than deepen the overlap")
  groundHazard.hazards=[]
  precondition(VisualSteering.choose(groundHazard,preferred:[2],world:[200,200])==[2],"Cleared ground hazard must not permanently suppress the pickup goal")
  var corridor = BattlePerception()
  corridor.player = VisualTarget(x:0.5,y:0.56,pixels:20)
  corridor.threats = [VisualTarget(x:0.555,y:0.54,pixels:100)]
  precondition(VisualSteering.requiresRetreat(corridor,critical:false), "Contact still overrides patrol")
  let avoid = VisualSteering.choose(corridor,preferred:[2],world:[200,200])
  precondition(!avoid.contains(2), "A loot goal must not cross a close threat")
  corridor.threats = [VisualTarget(x:0.70,y:0.54,pixels:100)]
  precondition(!VisualSteering.requiresRetreat(corridor,critical:false), "Distant enemies must not continuously rotate the patrol route")
  precondition(VisualSteering.requiresRetreat(corridor,critical:true), "Low health retains wider retreat range")
  precondition(VisualSteering.choose(corridor,preferred:[2],world:[200,200]) == [2], "Safe approach toward experience must not be defeated by unlimited distance reward")
  corridor.threats = []
  let center = VisualSteering.choose(corridor,preferred:[13],world:[200,330])
  precondition(center.contains(1), "An empty northern border should turn toward the interior")
  let pursue = VisualSteering.choose(corridor,preferred:[2,1],world:[200,200])
  precondition(pursue == [2,1], "A clear central loot path keeps its diagonal goal")
  let returnFromTrees = VisualSteering.choose(corridor,preferred:[0],world:[128,228])
  precondition(returnFromTrees.contains(2), "Outer west corridor must turn inward before hard map boundary")
  corridor.threats = [VisualTarget(x:0.555,y:0.54,pixels:100)]
  let escapeAtEdge = VisualSteering.choose(corridor,preferred:[0],world:[128,228])
  precondition(!escapeAtEdge.contains(2), "Center pull must not drive through a contact enemy")
  corridor.threats = []
  let recovery = VisualSteering.choose(corridor,preferred:[2],world:[200,200],excludingDirection:[2])
  precondition(recovery != [2] && recovery.count == 2, "Blocked cardinal heading must allow a diagonal recovery")
  corridor.threats = [VisualTarget(x:0.54,y:0.58,pixels:100)]
  let freshRecovery = VisualSteering.choose(corridor,preferred:[2,1],world:[200,200],excludingDirection:[0])
  precondition(!freshRecovery.contains(2), "Recovery must abandon its old heading when a new contact arrives")
  var shipEdge=BattlePerception()
  shipEdge.player=VisualTarget(x:0.5,y:0.56,pixels:30)
  shipEdge.threats=[VisualTarget(x:0.5,y:0.61,pixels:100)]
  let turnAlongEdge=VisualSteering.choose(shipEdge,preferred:[13],world:[200,350],worldUnitScale:2.04,patrolBoundary:102)
  precondition(!turnAlongEdge.contains(13) && !turnAlongEdge.contains(1),"Ship retreat near the upper end wall should turn sideways, not continue outward or reverse into pursuers")
  shipEdge.terrain=VisualTerrain(width:5,height:5,costs:[Int](repeating:1,count:25),minX:0,maxY:400,stepX:80,stepY:80)
  let finalEdgeTurn=VisualSteering.choose(shipEdge,preferred:[13],world:[200,350],restrictToTerrain:true,worldUnitScale:2.04,patrolBoundary:102)
  precondition(!finalEdgeTurn.contains(13),"Final terrain pass must not restore an outward hazard exit merely because that segment is still traversable")
  let beforeNarrowDeck=VisualSteering.choose(shipEdge,preferred:[13],world:[200,280],restrictToTerrain:true,worldUnitScale:2.04,patrolBoundary:51)
  precondition(!beforeNarrowDeck.contains(13),"Ship turn must occur before the observed northern narrow passage, not only at the outer map wall")
  let start = Date(timeIntervalSince1970:0)
  corridor.threats = []
  let previousFailures: [Set<UInt16>] = [[2],[2,1],[2,13]]
  let alternate = VisualSteering.choose(corridor,preferred:[2,1],world:[200,200],excludingDirection:[2],failedDirections:previousFailures)
  precondition(!previousFailures.contains(alternate), "Recovery must try a new clear heading instead of alternating previous failures")
  corridor.threats = [VisualTarget(x:0.46,y:0.51,pixels:80),VisualTarget(x:0.50,y:0.49,pixels:80),VisualTarget(x:0.54,y:0.51,pixels:80)]
  let safeRetried = VisualSteering.choose(corridor,preferred:[13],world:[200,200],failedDirections:[[1],[0,1],[2,1]])
  precondition(safeRetried.contains(1),"Contact escape must allow a previously tried southern exit instead of forcing a fresh route into northern attackers")
  precondition(!VisualMotion.isStalled([(start,100,100),(start.addingTimeInterval(1.8),100,100)]), "Ordinary casting pause must not trigger recovery")
  precondition(VisualMotion.isStalled([(start,100,100),(start.addingTimeInterval(2.7),101,100)]), "Sustained blocked movement still triggers recovery")
  precondition(!VisualMotion.isStalled([(start,100,100),(start.addingTimeInterval(2.7),110,100)]), "Progressing movement is not stalled")
  precondition(!VisualMotion.isStalled([(start,100,100),(start.addingTimeInterval(1.3),120,100),(start.addingTimeInterval(2.7),101,100)],tolerance:6),"Kiting out and back must not become a false blocked-heading recovery")
  precondition(VisualMotion.isStalled([(start,100,100),(start.addingTimeInterval(2.7),103,102)],tolerance:6), "Sewer arrow rotation jitter must not count as walking")
  precondition(!VisualMotion.isStalled([(start,100,100),(start.addingTimeInterval(2.7),110,100)],tolerance:6), "Actual sewer movement must clear the stall detector")
  let oscillation=[(start,100.0,100.0),(start.addingTimeInterval(2),108.0,104.0),(start.addingTimeInterval(4),96.0,104.0),(start.addingTimeInterval(6.5),105.0,100.0)]
  precondition(VisualMotion.isTrapped(oscillation), "Repeated small wall oscillations must trigger recovery even when endpoints move")
  precondition(!VisualMotion.isTrapped(oscillation+[(start.addingTimeInterval(6.8),125.0,110.0)]), "Leaving the local corner must clear trapped detection")
  var lootRecovery = VisualLootRecovery()
  precondition(lootRecovery.allowsPursuit(retreating:false,critical:false,at:start))
  precondition(!lootRecovery.allowsPursuit(retreating:true,critical:false,at:start.addingTimeInterval(1)))
  precondition(!lootRecovery.allowsPursuit(retreating:false,critical:false,at:start.addingTimeInterval(3)), "Ending short retreat must not immediately resume chest pursuit")
  precondition(!lootRecovery.allowsPursuit(retreating:false,critical:true,at:start.addingTimeInterval(15)), "Low health still suspends strategic loot after cooldown")
  precondition(lootRecovery.allowsPursuit(retreating:false,critical:false,at:start.addingTimeInterval(16)), "Recovered character must be able to collect chests again")
  var retreat = VisualRetreat()
  precondition(retreat.observe(health:1,world:[185,151],at:start) == nil)
  precondition(retreat.observe(health:0.9,world:[181,145],at:start.addingTimeInterval(2)) == nil, "Small damage must not cause oscillating retreats")
  precondition(retreat.observe(health:0.65,world:[178,138],at:start.addingTimeInterval(4)) == [185,151], "Rapid damage under canopy must return toward a recently safe traversed point")
  precondition(retreat.observe(health:nil,world:[180,143],at:start.addingTimeInterval(4.5)) == [185,151], "One OCR dropout must not resume chest pursuit")
  precondition(retreat.observe(health:nil,world:[184,150],at:start.addingTimeInterval(5)) == nil, "Reaching safe point ends retreat")
  precondition(retreat.observe(health:0.3,world:[170,130],at:start.addingTimeInterval(12)) == nil, "Stale higher-health history must not choose an old destination")
  var wallCosts = [Int](repeating:1,count:25)
  for y in 0..<4 { wallCosts[y*5+2]=99 }
  let wall = VisualTerrain(width:5,height:5,costs:wallCosts,minX:0,maxY:5,stepX:1,stepY:1)
  precondition(!wall.clearSegment(from:[0.5,4.5],dx:1,dy:0,distance:4), "An open endpoint beyond a thin wall must not permit crossing")
  precondition(wall.clearSegment(from:[0.5,4.5],dx:0,dy: -1,distance:4), "An open corridor remains traversable")
  let detour = wall.route(from:[0.5,4.5],to:[4.5,4.5])!
  precondition(detour.contains { $0[1] == 0.5 }, "Route must use the wall opening instead of the direct blocked segment")
  precondition(detour.allSatisfy { wall.cost(world:$0)<99 }, "Every routed cell must be traversable")
  wallCosts[22]=99
  let sealed = VisualTerrain(width:5,height:5,costs:wallCosts,minX:0,maxY:5,stepX:1,stepY:1)
  precondition(sealed.route(from:[0.5,4.5],to:[4.5,4.5]) == nil, "Unreachable goals must not produce a straight-line fallback path")
  var routedReturn = BattlePerception()
  routedReturn.player=VisualTarget(x:0.5,y:0.55,pixels:40)
  precondition(VisualSteering.choose(routedReturn,preferred:[2],world:[100,300],returnPoint:[100,320]) == [13], "Outer-map return must follow the corridor waypoint even when it initially goes away from the center")
  var wallHugging = BattlePerception()
  wallHugging.player=VisualTarget(x:0.5,y:0.55,pixels:40)
  wallHugging.terrain=VisualTerrain(width:9,height:9,costs:(0..<81).map {$0%9<4 ? 17 : 1},minX:0,maxY:90,stepX:10,stepY:10)
  precondition(!VisualSteering.choose(wallHugging,preferred:[0],world:[45,45],keepNearCenter:false).contains(0),"Local steering must avoid a wall-hugging direction when open corridor alternatives exist")
  var masked = BattlePerception()
  masked.player = VisualTarget(x:0.5,y:0.55,pixels:40)
  masked.terrain = VisualTerrain(width:5,height:5,costs:[Int](repeating:99,count:25),minX:0,maxY:5,stepX:1,stepY:1)
  precondition(VisualSteering.choose(masked,preferred:[2,1],world:[2.5,2.5],keepNearCenter:false,excludingDirection:[13],restrictToTerrain:true) == [2,1], "An obscured minimap must preserve the selected recovery, not return to the blocked heading")
  let corner = VisualTerrain(width:2,height:2,costs:[1,99,99,1],minX:0,maxY:2,stepX:1,stepY:1)
  precondition(corner.route(from:[0.5,1.5],to:[1.5,0.5]) == nil, "Diagonal movement cannot cut a blocked corner")
  let mapStart = VisualMap.world(map.minimapPlayer!)
  let mapGoal = VisualMap.world(map.chests[0])
  let actualPath = map.terrain!.route(from:[mapStart.x,mapStart.y],to:[mapGoal.x,mapGoal.y])
  precondition(actualPath != nil && actualPath!.count > 1, "Visible chest fixture must yield a minimap route")
  print("Real-frame regression checks (27 fixtures), movement keys, steering, chest search, stall recovery, damage retreat and terrain routing passed")
 }
}
