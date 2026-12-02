import AppKit
import ApplicationServices
import Vision
import WebKit
import ScreenCaptureKit
import CoreImage

// Keep a capture session alive so WebKit's composed window remains a capture
// source between OCR requests. Only this process's selected window is included.
final class OwnWindowFrameStream: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var latest: CVPixelBuffer?
    private let context = CIContext(options: [.cacheIntermediates:false])
    private var identity = ""
    private var failure: Error?

    func image(window: SCWindow, configuration: SCStreamConfiguration, completion: @escaping (CGImage?,Error?)->Void) {
        let key="\(window.windowID):\(configuration.width)x\(configuration.height)"
        if key != identity {
            stop(); identity=key
            let next=SCStream(filter:SCContentFilter(desktopIndependentWindow:window),configuration:configuration,delegate:self)
            stream=next
            do { try next.addStreamOutput(self,type:.screen,sampleHandlerQueue:.main) }
            catch { failure=error }
            if failure == nil {
                next.startCapture { [weak self,weak next] error in
                    DispatchQueue.main.async {
                        guard let self, self.stream === next else {return}
                        self.failure=error
                    }
                }
            }
        }
        deliver(completion,attempts:8)
    }
    private func deliver(_ completion:@escaping (CGImage?,Error?)->Void, attempts:Int) {
        if let failure {completion(nil,failure);return}
        if let latest {
            let image=CIImage(cvPixelBuffer:latest)
            completion(context.createCGImage(image,from:image.extent),nil);return
        }
        guard attempts>0 else {
            completion(nil,NSError(domain:"ROCapture",code:4,userInfo:[NSLocalizedDescriptionKey:"本窗口画面流尚未提供新帧"]));return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.1) {[weak self] in self?.deliver(completion,attempts:attempts-1)}
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sampleBuffer:CMSampleBuffer,of type:SCStreamOutputType) {
        guard self.stream === stream, type == .screen, sampleBuffer.isValid,
              let attachments=CMSampleBufferGetSampleAttachmentsArray(sampleBuffer,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
              let raw=attachments.first?[.status] as? Int, raw == SCFrameStatus.complete.rawValue,
              let buffer=sampleBuffer.imageBuffer else {return}
        latest=buffer
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.stream === stream else {return};self.failure=error
        }
    }
    func stop() {
        stream?.stopCapture(completionHandler:nil);stream=nil;latest=nil
        identity="";failure=nil
    }
}

private let gameURL = URL(string: "https://ro-survivors.com/")!

final class GameWindow: NSWindowController, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    private let frameStream=OwnWindowFrameStream()
    private var captureBackend="ScreenCaptureKit-own-window-stream"
    private let webView: WKWebView
    private let status = NSTextField(labelWithString: "正在载入游戏…")
    private let visionButton = NSButton(title: "视觉观察：关", target: nil, action: nil)
    private let sampleLabel = NSPopUpButton(frame: .zero, pullsDown: false)
    private let saveButton = NSButton(title: "存样本", target: nil, action: nil)
    private let stepButton = NSButton(title: "测试取消", target: nil, action: nil)
    private let runButton = NSButton(title: "开始", target: nil, action: nil)
    private let stagePicker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let stopButton = NSButton(title: "停止", target: nil, action: nil)
    private let difficultyButton = NSButton(title: "出征设置", target: nil, action: nil)
    private var difficultyValues = [100,100,100,100,100]
    private var difficultyIndex = 0
    private var difficultySearch = VisualDifficultySearch()
    private var difficultySince: Date?
    private var difficultyActionAt = Date.distantPast
    private var immediateConfirmed = false
    private var questMarkers: [VisualTarget] = []
    private var questPrevious: VisualTarget?
    private var storyRoute=VisualStoryRoute()
    private var questSeenAt = Date.distantPast
    private var questMissingSince: Date?
    private var dialogueAt = Date.distantPast
    private var festivalSelected: Bool { selectedStage == VisualLanternFestival.map }
    private var festivalPatrolCenter: (Double, Double)?
    private var festivalCrossedSouthSide = false
    private var selectedStage = VisualStage.names[0]
    private var stageConfirmed = false
    private var sessionGeneration = 0
    private let accessButton = NSButton(title: "权限", target: nil, action: nil)
    private let muteButton = NSButton(checkboxWithTitle: "静音", target: nil, action: nil)
    private var isMuted = UserDefaults.standard.bool(forKey: "gameWindowMuted")
    private var timer: Timer?
    private var observing = false
    private var pending = false
    private var runActive = false
    private var runActivity: NSObjectProtocol?
    private var flowEvents: [String] = []
    private var flowLogURL: URL?
    private var lastSurfaceRecovery = Date.distantPast
    private var surfaceRecoveryUntil = Date.distantPast
    private var battleSurfaceWatchdog = VisualBattleSurfaceWatchdog()
    private var battleSurfaceReloads = 0
    private var lastBattlePixels: Data?
    private var battlePixelsChangedAt = Date()
    private var bossLoot = VisualBossLootTracker()
    private var victoryLoot = false
    private var chestsBeforeMVP: [VisualTarget]?
    private var lastMVPRegion: (Double,Double)?
    private var finalBossRegion = VisualBossRegion()
    private var caveLocalizer = VisualFixedMapLocalizer()
    private var moonBellShelter = VisualMoonBellShelter()
    private let buildVersion = (try? String(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/build-version.txt"), encoding: .utf8)) ?? "unknown"
    private var lobbyRecoverySince: Date?
    private var lobbyRecoverySteps = 0
    private var lobbyReentries = 0
    private var lobbyRefreshes = 0
    private var menuUnclearSince: Date?
    private var tooltipDismissedAt = Date.distantPast
    private var unknownRecovery=VisualUnknownRecovery()
    private var completedRuns = 0
    private var chosenCards: [String] = []
    private var lastPickerSignature=""
    private var treasureTools=VisualTreasureTools()
    private var farmReadiness=VisualFarmReadiness()
    private var survivalFoundation = Set<String>()
    private var pendingFoundation = Set<String>()
    private var treasureAuditAt = Date.distantPast
    private var statsClosedAt = Date.distantPast
    private var statsAuditPendingUntil: Date?
    private var statsScrollAt = Date.distantPast
    private var resumeActionAt = Date.distantPast
    private var resumeUnclearSince: Date?
    private var runOrigin = "unknown"
    private var lastAction = ""
    private var actionAttempts = 0
    private var actionRecoveryUsed = false
    private var actionAt = Date.distantPast
    private var enteredBattle = false
    private var resultSaved = false
    private var pickerSince: Date?
    private var pickerOCRRecovery=false
    private var movementKeys = MovementKeyState()
    private var releaseWork: DispatchWorkItem?
    private var movementLease = 0
    private var previousFrameAt = Date()
    private var frameGap = 0.0
    private var frameLatency = 0.0
    private var movementStep = 0
    private var patrolCorner = 0
    private var lastPosition: String?
    private var positionTrail: [(Date, Double, Double)] = []
    private var stationaryFrames = 0
    private var damageRetreat = VisualRetreat()
    private var healthState = VisualHealthState()
    private var lootRecovery = VisualLootRecovery()
    private var lastCapture = Date.distantPast
    private var latestFrame: CGImage?
    private var perception = BattlePerception()
    private var rememberedChest: VisualTarget?
    private var groundChestMemory = VisualGroundChestMemory()
    private var chestSeenAt = Date.distantPast
    private var chestApproach = VisualChestApproach()
    private var chestSearchIndex = 0
    private var chestSearchStepAt = Date.distantPast
    private var lastChestCost: Int?
    private var candidateChestCost: Int?
    private var chestCostFrames = 0
    private var lastEvidenceScene: VisualScene?
    private var dangerEvidenceUntil = Date.distantPast
    private var lastPlayer: VisualTarget?
    private var playerSeenAt = Date.distantPast
    private var lootDiagnostic: [String: String] = [:]
    private var movementReason = "baseline"
    private var recoveryUntil = Date.distantPast
    private var recoveryDirection = Set<UInt16>()
    private var stalledDirection = Set<UInt16>()
    private var failedHeadings: [(Date, Set<UInt16>)] = []
    private var bossDodgeUntil = Date.distantPast
    private var bossDodgeKey: CGKeyCode = 13
    private var directionUntil = Date.distantPast
    private var lastMovementSecondaryKey: CGKeyCode?
    private var lastMovementKey: CGKeyCode = 2

    @objc private func togglePin(_ sender: NSButton) {
        window?.level = sender.state == .on ? .floating : .normal
    }

    @objc private func toggleMute(_ sender: NSButton) {
        isMuted = sender.state == .on
        UserDefaults.standard.set(isMuted, forKey: "gameWindowMuted")
        // Change output gain, not playback state. Suspending Web Audio can
        // leave a game's awaited resume promise pending and freeze rendering.
        webView.configuration.userContentController.removeAllUserScripts()
        if let script = Self.audioScript(isMuted) {
            webView.configuration.userContentController.addUserScript(script)
        }
        webView.evaluateJavaScript("window.__roVisualMute.setMuted(\(isMuted ? "true" : "false"))") { [weak self] _, error in
            if let error { self?.status.stringValue = "静音更新失败：\(error.localizedDescription)" }
        }
        window?.makeFirstResponder(webView)
    }

    private func releaseMovement() {
        movementLease += 1
        releaseWork?.cancel()
        releaseWork = nil
        let changes = movementKeys.update(to: [])
        for key in changes.up { sendKey(key, down: false) }
    }

    private func navigationPosition(_ observations: [TextObservation]) -> String? {
        guard ["普隆德拉地下水道","失事輪","柏伊亞嵐島","斐揚森林","斐揚洞穴"].contains(selectedStage) else { return VisualPosition.read(observations) }
        // Map-space units are internal navigation coordinates, not sewer HUD
        // world coordinates. Use the same transform for all map-based targets.
        guard let marker=perception.minimapPlayer else { return nil }
        let p=VisualMap.world(marker)
        return "(\(Int(p.x.rounded())),\(Int(p.y.rounded())))"
    }
    private func moveFromFrame(_ observations: [TextObservation]) {
        var movementHoldDuration=1.2
        guard let window, window.isVisible, !window.isMiniaturized else {
            stopRun("移动需要游戏窗口保持显示")
            return
        }
        // Coordinates are read from rendered text, never game objects.
        let dungeon = ["普隆德拉地下水道","失事輪","柏伊亞嵐島","斐揚森林","斐揚洞穴"].contains(selectedStage)
        let position = navigationPosition(observations)
        guard let position else { releaseMovement(); movementReason = "定位暂缺：未取得可靠角色坐标"; return }
        if position == lastPosition { stationaryFrames += 1 } else { stationaryFrames = 0 }
        lastPosition = position
        if stationaryFrames >= 40 { stopRun("多次换向后仍未确认移动") ; return }
        // Stay near early kills when no loot or threat supplies a destination.
        // The former nine-second legs carried ranged drops off screen.
        let world = position.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            .split(separator: ",").compactMap { Double($0) }
        if let marker = perception.minimapPlayer, world.count == 2 {
            let measured = VisualMap.world(marker)
            if hypot(measured.x-world[0],measured.y-world[1]) > 16 { perception.terrain = nil }
        } else { perception.terrain = nil }
        let health = VisualHealth.fraction(observations)
        healthState.observe(health)
        let retreatTarget = victoryLoot ? nil : damageRetreat.observe(health: health, world: world, at: Date())
        // Measured from three ship HUD/minimap pairs: one game-world
        // unit spans about 2.04 navigation units on this smaller map.
        let navigationScale = selectedStage == "失事輪" ? 2.04 : (selectedStage == "斐揚森林" ? 1.35 : (selectedStage == "斐揚洞穴" ? 1.25 : 1.0))
        // Cave pursuit at y≈280 reached the north wall and forced a turn
        // back through the boss pack. Begin a lateral turn before that edge.
        let patrolBoundary: Double? = victoryLoot ? nil :
            (selectedStage == "斐揚洞穴" ? 70*navigationScale :
             (selectedStage == "斐揚森林" ? 60*navigationScale :
              (["失事輪","柏伊亞嵐島"].contains(selectedStage) ? 25*navigationScale : nil)))
        let radius=18*navigationScale
        if festivalSelected, festivalPatrolCenter == nil, world.count == 2 {
            festivalPatrolCenter = (world[0], world[1])
        }
        let (cx, cy) = festivalPatrolCenter ?? (200, 200)
        let desiredCorners = [(cx+radius,cy+radius),(cx+radius,cy-radius),(cx-radius,cy-radius),(cx-radius,cy+radius)]
        let corners = desiredCorners.map { goal -> (Double,Double) in
            if dungeon, let p=perception.terrain?.reachableGoal(from:world,near:[goal.0,goal.1]) {return (p[0],p[1])}
            return goal
        }
        // In sewer navigation space the map center is meaningful, but a
        // straight pull can cross walls. Return via a reachable path waypoint.
        let dungeonReturnPoint: [Double]? = {
            guard dungeon, world.count==2, let terrain=perception.terrain,
                  let center=terrain.reachableGoal(from:world,near:[200,200]) else {return nil}
            return terrain.waypoint(from:world,to:center)
        }()
        let keepNearNavigationCenter = !festivalSelected && !victoryLoot && (!dungeon || dungeonReturnPoint != nil)
        var key: CGKeyCode = 2
        if world.count == 2 {
            if hypot(corners[patrolCorner].0-world[0],corners[patrolCorner].1-world[1]) < 4 {
                patrolCorner = (patrolCorner+1)%corners.count
            }
            let dx = corners[patrolCorner].0-world[0], dy = world[1]-corners[patrolCorner].1
            key = abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
        }
        var routeGoal: [Double]?
        var plannedPrimary = key
        var secondary: CGKeyCode?
        func diagonal(_ dx: Double, _ dy: Double, _ primary: CGKeyCode) -> CGKeyCode? {
            guard min(abs(dx),abs(dy)) > max(abs(dx),abs(dy))*0.35 else { return nil }
            return (primary == 0 || primary == 2) ? (dy > 0 ? 1 : 13) : (dx > 0 ? 2 : 0)
        }
        movementReason = "出生点附近循环收集"
        let criticalHealth = !victoryLoot && (retreatTarget != nil || healthState.critical)
        let lootRecovered = lootRecovery.allowsPursuit(retreating: retreatTarget != nil,
            critical: healthState.critical, at: Date())
        let pursueMapLoot = victoryLoot || lootRecovered
        if let player = perception.player {
            let nearby = perception.threats.filter { hypot($0.x-player.x, ($0.y-player.y)*0.67) < 0.23 }
            var vx = 0.0, vy = 0.0
            for threat in nearby {
                let dx = player.x-threat.x, dy = (player.y-0.04-threat.y)*0.67
                let distance = max(0.025, hypot(dx,dy))
                vx += dx / pow(distance,3); vy += dy / pow(distance,3)
            }
            // Distant enemies must not continuously rotate the global route.
            // Keep collecting near spawn; swept-path steering still avoids
            // enemies along the chosen route, and contact/low HP still retreats.
            if !nearby.isEmpty && VisualSteering.requiresRetreat(perception, critical: criticalHealth) {
                key = abs(vx) > abs(vy) ? (vx > 0 ? 2 : 0) : (vy > 0 ? 1 : 13)
                plannedPrimary = key; secondary = diagonal(vx,vy,key)
                movementReason = criticalHealth ? "低血量拉开距离：\(nearby.count) 候选" : "避险 \(nearby.count) 候选"
            }
        }
        // Minimap targets are visual landmarks; urgent contact overrides loot.
        let urgent = !victoryLoot && (retreatTarget != nil || VisualSteering.requiresRetreat(perception, critical: criticalHealth))
        if !urgent, let player = perception.player {
            let safeDrops = perception.drops.filter { drop in
                let dx = drop.x-player.x, dy = (drop.y-player.y)*0.67
                let length2 = dx*dx + dy*dy
                guard length2 > 0.00001 else { return false }
                return !perception.threats.contains { threat in
                    let tx = threat.x-player.x, ty = (threat.y+0.02-player.y)*0.67
                    let t = max(0, min(1, (tx*dx+ty*dy)/length2))
                    return hypot(tx-t*dx, ty-t*dy) < 0.055
                }
            }
            if let drop = safeDrops.min(by: { hypot($0.x-player.x,$0.y-player.y) < hypot($1.x-player.x,$1.y-player.y) }) {
                let dx = drop.x-player.x, dy = (drop.y-player.y)*0.67
                key = abs(dx) > abs(dy) ? (dx > 0 ? 2 : 0) : (dy > 0 ? 1 : 13)
                plannedPrimary = key; secondary = diagonal(dx,dy,key)
                movementReason = "沿无贴近威胁路线拾取经验"
            }
        }
        let money = VisualWallet.read(observations, knownChestPrice: lastChestCost)
        let finalBossPending = bossLoot.records.filter { $0.status == "pending" && $0.boss == "波利之王" }.map(\.marker)
        func chestRank(_ chest: VisualTarget) -> Int {
            VisualLootPriority.chestRank(chest, pending: bossLoot.pending, finalBossPending: finalBossPending,
                victory: victoryLoot, baseline: chestsBeforeMVP)
        }
        let affordableChest = money.count == 2 && money[0] >= money[1]
        let bestChestRank = (perception.chests + bossLoot.pending).map(chestRank).min() ?? 3
        let hasNewBossChest = affordableChest && bestChestRank < 3
        if hasNewBossChest, let old = rememberedChest, chestRank(old) > bestChestRank { rememberedChest = nil }
        if money.count == 2 {
            let cost = money[1]
            chestCostFrames = candidateChestCost == cost ? chestCostFrames+1 : 1
            candidateChestCost = cost
            if chestCostFrames >= 2 {
                // A confirmed price increase is evidence of opening a chest.
                // Noisy wallet OCR alone must not keep replacing its destination.
                if let previous = lastChestCost, cost > previous { rememberedChest = nil }
                lastChestCost = cost
            }
        }
        if world.count == 2 {
            if Date().timeIntervalSince(chestSeenAt) > 90 { rememberedChest = nil }
            if rememberedChest == nil, let seen = (perception.chests + bossLoot.pending).min(by: {
                let a = VisualMap.world($0), b = VisualMap.world($1)
                if chestRank($0) != chestRank($1) { return chestRank($0) < chestRank($1) }
                // A newly appeared marker is stronger evidence than a guessed
                // sprite death coordinate. Otherwise search the last MVP region.
                let anchor = victoryLoot ? (lastMVPRegion ?? (world[0],world[1])) : (world[0],world[1])
                return hypot(a.x-anchor.0,a.y-anchor.1) < hypot(b.x-anchor.0,b.y-anchor.1)
            }) {
                rememberedChest = seen
                chestSeenAt = Date()
                chestApproach = VisualChestApproach()
                chestSearchIndex = 0
                chestSearchStepAt = Date()
            }
            if urgent, pursueMapLoot, affordableChest {
                let candidates=(perception.chests+bossLoot.pending).sorted {a,b in
                    if chestRank(a) != chestRank(b) {return chestRank(a)<chestRank(b)}
                    let x=VisualMap.world(a),y=VisualMap.world(b)
                    return hypot(x.x-world[0],x.y-world[1])<hypot(y.x-world[0],y.y-world[1])
                }
                if let safe=VisualSteering.safeChestRoute(perception,preferred:rememberedChest,candidates:candidates,
                    health:health,retreating:retreatTarget != nil),
                   rememberedChest.map({hypot($0.x-safe.x,$0.y-safe.y)>0.0001}) ?? true {
                    rememberedChest=safe;chestSeenAt=Date()
                    chestApproach=VisualChestApproach();chestSearchIndex=0;chestSearchStepAt=Date()
                    traceFlow("chest route: blocked remembered target replaced by safe visible alternative")
                }
            }
            let chestIsSafeEscape=rememberedChest.map {VisualSteering.safeChestEscape(perception,target:$0,health:health,retreating:retreatTarget != nil)} ?? false
            let pursuingChest = (!urgent || chestIsSafeEscape) && pursueMapLoot && VisualLootPriority.pursueChest(victory: victoryLoot, hasLooseDrops: !perception.drops.isEmpty, affordable: affordableChest)
                && VisualLootPriority.canApproachChest(victory: victoryLoot, hasLooseDrops: !perception.drops.isEmpty, affordable: affordableChest)
            let chestDistance = rememberedChest.map { chest -> Double in
                let target = VisualMap.world(chest)
                return hypot(target.x-world[0],target.y-world[1])
            } ?? Double.infinity
            let searching = chestApproach.update(distance: chestDistance, pursuing: pursuingChest, at: Date())
            if !pursuingChest || chestDistance > 12 {
                chestSearchIndex = 0
                chestSearchStepAt = Date()
            }
            // Retain the destination in memory, but suspend its pull during contact.
            // Resume collection after the nearby threat has cleared.
            if pursuingChest, let chest = rememberedChest {
                let target = VisualMap.world(chest)
                if hypot(target.x-world[0],target.y-world[1]) > 12 { routeGoal = [target.x,target.y] }
                var dx = target.x-world[0], dy = world[1]-target.y
                if searching {
                    var offset = VisualMap.chestSearchOffsets[chestSearchIndex]
                    let reached = hypot(target.x+offset.0-world[0],target.y+offset.1-world[1]) < 1.5
                    if reached || Date().timeIntervalSince(chestSearchStepAt) > 3 {
                        chestSearchIndex = (chestSearchIndex+1) % VisualMap.chestSearchOffsets.count
                        chestSearchStepAt = Date()
                        offset = VisualMap.chestSearchOffsets[chestSearchIndex]
                    }
                    dx = target.x+offset.0-world[0]; dy = world[1]-target.y-offset.1
                } else if hypot(dx,dy) < 8, let marker = perception.minimapPlayer {
                    dx = (chest.x-marker.x)*2275.4708
                    dy = (chest.y-marker.y)*1561.5654
                }
                key = abs(dx) > abs(dy) ? (dx > 0 ? 2 : 0) : (dy > 0 ? 1 : 13)
                plannedPrimary = key; secondary = diagonal(dx,dy,key)
                movementReason = searching ? "小地图宝箱：近点搜索第\(chestSearchIndex)步" : "小地图宝箱：持续前往(\(Int(target.x)),\(Int(target.y)))"
            }
        }
        // Record pickup gates separately from the final steering reason: a
        // safety override must not look like a missing minimap detection.
        lootDiagnostic = [
            "position": position,
            "positionSource": dungeon ? "minimap navigation space" : "HUD world coordinates",
            "visibleChestCount": String(perception.chests.count),
            "pendingBossChestCount": String(bossLoot.pending.count),
            "wallet": money.map { String($0) }.joined(separator: ","),
            "urgent": String(urgent),
            "damageRetreat": String(retreatTarget != nil),
            "criticalHealth": String(criticalHealth),
            "recoveryAllowsPursuit": String(pursueMapLoot),
            "victoryLoot": String(victoryLoot),
            "bossChestPriority": String(hasNewBossChest),
            "pickupPlan": movementReason
        ]
        if let chest = rememberedChest {
            let target = VisualMap.world(chest)
            lootDiagnostic["targetWorld"] = "\(target.x),\(target.y)"
            lootDiagnostic["targetMarker"] = "\(chest.x),\(chest.y)"
            lootDiagnostic["targetAgeSeconds"] = String(Date().timeIntervalSince(chestSeenAt))
        }
        // A nearby magnet recovers experience already left behind. Do not let
        // a farther affordable chest hide that opportunity indefinitely.
        if !urgent, pursueMapLoot, !hasNewBossChest, (!victoryLoot || perception.drops.isEmpty), world.count == 2, let magnet = perception.magnets.min(by: {
            let a = VisualMap.world($0), b = VisualMap.world($1)
            return hypot(a.x-world[0],a.y-world[1]) < hypot(b.x-world[0],b.y-world[1])
        }) {
            let target = VisualMap.world(magnet)
            let distance = hypot(target.x-world[0],target.y-world[1])
            let chestDistance = rememberedChest.map { chest -> Double in
                let point = VisualMap.world(chest)
                return hypot(point.x-world[0],point.y-world[1])
            } ?? Double.infinity
            let affordable = money.count == 2 && money[0] >= money[1]
            if !affordable || distance < chestDistance*1.2 {
                routeGoal = distance > 12 ? [target.x,target.y] : nil
                var dx = target.x-world[0], dy = world[1]-target.y
                if distance < 8, let marker = perception.minimapPlayer {
                    dx = (magnet.x-marker.x)*2275.4708
                    dy = (magnet.y-marker.y)*1561.5654
                }
                key = abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
                plannedPrimary = key; secondary = diagonal(dx,dy,key)
                movementReason = "小地图磁铁：回收落下的经验"
            }
        }
        // Avoid frame-to-frame left/right oscillation while the committed
        // direction still has clearance. Immediate danger can always turn.
        if !urgent, !movementReason.hasPrefix("小地图宝箱"), !movementReason.hasPrefix("小地图磁铁"), Date() < directionUntil, let player = perception.player {
            let dx = lastMovementKey == 2 ? 0.045 : (lastMovementKey == 0 ? -0.045 : 0)
            let dy = lastMovementKey == 1 ? 0.067 : (lastMovementKey == 13 ? -0.067 : 0)
            let safe = !perception.threats.contains {
                hypot($0.x-player.x-dx, ($0.y+0.02-player.y-dy)*0.67) < 0.075
            }
            if safe { key = lastMovementKey }
        }
        let mapKeys: [CGKeyCode] = [0,2,13,1]
        if !urgent, perception.groundClearance.isEmpty, perception.minimapClearance.count == 4,
           let planned = mapKeys.firstIndex(of: key), perception.minimapClearance[planned] < 125 {
            let options = mapKeys.indices.filter { index in
                guard perception.minimapClearance[index] > 145, let player = perception.player else { return false }
                let dx = index == 0 ? -0.045 : (index == 1 ? 0.045 : 0)
                let dy = index == 2 ? -0.067 : (index == 3 ? 0.067 : 0)
                return !perception.threats.contains { hypot($0.x-player.x-dx,($0.y+0.02-player.y-dy)*0.67) < 0.075 }
            }
            if let open = options.max(by: { perception.minimapClearance[$0] < perception.minimapClearance[$1] }) {
                key = mapKeys[open]
                movementReason = "小地图绕开暗色障碍"
            }
        }
        var approachingBossRegion = false
        if victoryLoot {
            let observedGroundChest = perception.player.flatMap { player in
                VisualGroundChest.destination(perception.groundChests,player:player,world:world,selected:rememberedChest)
            }
            let groundChestTarget = groundChestMemory.target(observed:observedGroundChest,player:perception.player,
                world:world,selected:rememberedChest,at:Date())
            // Victory has no living enemies: do not flee lingering spell colors,
            // patrol, or preserve a stale chest-search heading during the short loot timer.
            if let destination = finalBossRegion.destination(world:world) {
                approachingBossRegion = true
                let dx = destination.0-world[0], dy = world[1]-destination.1
                key = abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
                secondary = diagonal(dx,dy,key); plannedPrimary = key
                movementReason = "战后拾取：先到尾王最后可见位置"
            } else if let player = perception.player, let gear = perception.equipmentDrops.min(by: {
                hypot($0.x-player.x,($0.y-player.y)*0.67) < hypot($1.x-player.x,($1.y-player.y)*0.67)
            }) {
                let dx = gear.x-player.x, dy = (gear.y-player.y)*0.67
                key = abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
                secondary = diagonal(dx,dy,key); plannedPrimary = key
                movementReason = "战后拾取：优先地面装备光圈"
            } else if affordableChest, let player = perception.player, let chest = groundChestTarget {
                let dx = chest.x-player.x, dy = (chest.y-player.y)*0.67
                key = abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
                secondary = diagonal(dx,dy,key); plannedPrimary = key
                movementReason = observedGroundChest == nil ? "战后拾取：沿短时地面箱位置继续接近" : "战后拾取：地面宝箱直接接近"
            } else if movementReason.contains("小地图宝箱") {
                movementReason = hasNewBossChest ? "战后拾取：优先头目战后新增宝箱" : (affordableChest ? "战后拾取：优先可购买宝箱" : "战后拾取：靠近已知宝箱等待金币")
            } else if let player = perception.player, let drop = perception.drops.min(by: {
                hypot($0.x-player.x,($0.y-player.y)*0.67) < hypot($1.x-player.x,($1.y-player.y)*0.67)
            }) {
                let dx = drop.x-player.x, dy = (drop.y-player.y)*0.67
                key = abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
                secondary = diagonal(dx,dy,key)
                plannedPrimary = key
                movementReason = "战后拾取：优先可见掉落"
            } else if movementReason.contains("小地图宝箱") || movementReason.contains("小地图磁铁") {
                movementReason = "战后拾取：" + movementReason
            } else {
                releaseMovement()
                movementReason = "战后拾取：未见可达目标，等待新画面"
                return
            }
        }
        if !victoryLoot, let retreatTarget, world.count == 2 {
            let dx = retreatTarget[0]-world[0], dy = world[1]-retreatTarget[1]
            key = abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
            plannedPrimary = key
            secondary = diagonal(dx,dy,key)
            movementReason = "短时失血：沿已走路线撤退"
        }
        if !urgent && !victoryLoot, world.count == 2 {
            if movementReason == "出生点附近循环收集" { routeGoal = [corners[patrolCorner].0,corners[patrolCorner].1] }
            else if routeGoal == nil && hypot(world[0]-200,world[1]-200)>45*navigationScale && !movementReason.contains("拾取") {
                routeGoal = [200,200]
            }
            if let routeGoal, let terrain=perception.terrain,
               let waypoint=terrain.waypoint(from:world,to:routeGoal) {
                let dx=waypoint[0]-world[0],dy=world[1]-waypoint[1]
                key=abs(dx)>abs(dy) ? (dx>0 ? 2 : 0) : (dy>0 ? 1 : 13)
                plannedPrimary=key;secondary=diagonal(dx,dy,key)
                movementReason="小地图地形绕行："+movementReason
            }
        }
        let preferred = Set([Optional(key), secondary].compactMap { $0 })
        // A forest wall stall can persist while the short-range floor mask
        // favors a tangent. Try the interior heading using visible HUD motion.
        let forestStallRecovery = selectedStage == "斐揚森林" && !victoryLoot &&
            stationaryFrames >= 12 && world.count == 2 &&
            !healthState.critical && !movementReason.contains("危险区")
        // A canopy is visual occlusion, not proof of a blocking trunk. Near
        // a known post-victory chest, try the goal heading; measured stalls
        // still invoke normal obstacle-aware recovery below.
        let closeVictoryChest = victoryLoot && world.count == 2 && rememberedChest.map {
            let target = VisualMap.world($0)
            return hypot(target.x-world[0],target.y-world[1]) < 12
        } == true
        let steered = VisualSteering.choose(perception, preferred: preferred, world: world,
            keepNearCenter: keepNearNavigationCenter, avoidVisualOcclusion: !closeVictoryChest && !approachingBossRegion, returnPoint:dungeonReturnPoint,worldUnitScale:navigationScale,patrolBoundary:patrolBoundary)
        if steered != preferred {
            let ordered = steered.sorted()
            key = ordered[0]
            secondary = ordered.count > 1 ? ordered[1] : nil
            plannedPrimary = key
            movementReason = "短路径避险与边缘回转：" + movementReason
        }
        let coordinates = position.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            .split(separator: ",").compactMap { Double($0) }
        var lowDisplacement = false
        if coordinates.count == 2 {
            let x = coordinates[0], y = coordinates[1]
            let now = Date()
            positionTrail.append((now,x,y))
            positionTrail.removeAll { now.timeIntervalSince($0.0) > (dungeon ? 7 : 3.2) }
            lowDisplacement = VisualMotion.isStalled(positionTrail, tolerance:dungeon ? 6 : 2) || (dungeon && VisualMotion.isTrapped(positionTrail))
            if !dungeon && ((x < 80 && key == 0) || (x > 320 && key == 2)) { key = y < 200 ? 13 : 1 }
            if !dungeon && ((y < 80 && key == 1) || (y > 320 && key == 13)) { key = x < 200 ? 2 : 0 }
        }
        if (stationaryFrames >= 6 || lowDisplacement) && Date() > recoveryUntil {
            positionTrail.removeAll()
            stalledDirection = movementKeys.pressed
            failedHeadings.removeAll { Date().timeIntervalSince($0.0) > 12 }
            if !stalledDirection.isEmpty { failedHeadings.append((Date(),stalledDirection)) }
            recoveryDirection = VisualSteering.choose(perception,
                preferred: preferred, world: world, keepNearCenter: keepNearNavigationCenter, excludingDirection: stalledDirection,
                failedDirections: failedHeadings.map { $0.1 }, returnPoint:dungeonReturnPoint,worldUnitScale:navigationScale,patrolBoundary:patrolBoundary)
            // A caster can stand still for ~1.8 seconds before walking.
            // Sewer recovery must outlast casting to produce measurable escape.
            recoveryUntil = Date().addingTimeInterval(dungeon ? 3 : 1)
        }
        if Date() < recoveryUntil {
            // Re-evaluate every new frame: a recovery heading is not a lease
            // to keep walking into newly arrived enemies for a full second.
            recoveryDirection = VisualSteering.choose(perception,
                preferred: recoveryDirection, world: world, keepNearCenter: keepNearNavigationCenter, excludingDirection: stalledDirection,
                failedDirections: failedHeadings.filter { Date().timeIntervalSince($0.0) <= 12 }.map { $0.1 }, returnPoint:dungeonReturnPoint,worldUnitScale:navigationScale,patrolBoundary:patrolBoundary)
            let ordered = recoveryDirection.sorted()
            if let primary = ordered.first {
                key = primary
                secondary = ordered.count > 1 ? ordered[1] : nil
                plannedPrimary = key
            }
            movementReason = "卡住恢复：逐帧八方向避险"
        }
        // Hazard exits must remain traversable: the shortest exit can be a cliff.
        for hazard in perception.hazards {
            if let escape = VisualSteering.hazardExit(perception,hazard) {
                key = escape
                secondary = nil
                movementReason = "沿较明亮出口离开地面危险区"
                break
            }
        }
        if observations.contains(where: { $0.text.contains("衝鋒") }), Date() > bossDodgeUntil,
           let player = perception.player,
           let boss = perception.blueThreats.min(by: { hypot($0.x-player.x,$0.y-player.y) < hypot($1.x-player.x,$1.y-player.y) }) {
            let dx = boss.x-player.x, dy = (boss.y-player.y)*0.67
            let options: [CGKeyCode] = abs(dx) > abs(dy) ? [13,1] : [0,2]
            func dodgeScore(_ direction: CGKeyCode) -> Double {
                let px = player.x + (direction == 2 ? 0.06 : (direction == 0 ? -0.06 : 0))
                let py = player.y + (direction == 1 ? 0.09 : (direction == 13 ? -0.09 : 0))
                var distance = 0.3
                for threat in perception.threats {
                    distance = min(distance,hypot(threat.x-px,(threat.y+0.02-py)*0.67))
                }
                return distance
            }
            bossDodgeKey = options.max { dodgeScore($0) < dodgeScore($1) }!
            bossDodgeUntil = Date().addingTimeInterval(1.2)
        }
        if Date() < bossDodgeUntil {
            key = bossDodgeKey
            secondary = nil
            movementReason = "头目冲锋预告：垂直冲锋方向躲避"
        }
        if forestStallRecovery, Date() >= bossDodgeUntil,
           !movementReason.contains("危险区") {
            let dx = 200-world[0], dy = world[1]-200
            let horizontal: CGKeyCode = dx > 0 ? 2 : 0
            let vertical: CGKeyCode = dy > 0 ? 1 : 13
            let oppositeHorizontal: CGKeyCode = horizontal == 2 ? 0 : 2
            let oppositeVertical: CGKeyCode = vertical == 1 ? 13 : 1
            // Try every cardinal direction with sustained input. Local
            // steering already failed and can repeatedly favor the same wall.
            let directions = abs(dx) > abs(dy)
                ? [horizontal, vertical, oppositeVertical, oppositeHorizontal]
                : [vertical, horizontal, oppositeHorizontal, oppositeVertical]
            let probe = (stationaryFrames - 12) / 7
            key = directions[probe]
            secondary = nil
            plannedPrimary = key
            movementReason = "森林原地脱困：尝试方向 \(probe + 1)/4"
        } else if dungeon {
            let proposed=Set([Optional(key),secondary].compactMap {$0})
            let constrained=VisualSteering.choose(perception,preferred:proposed,world:world,
                keepNearCenter:false,
                excludingDirection:Date()<recoveryUntil ? stalledDirection : [],
                failedDirections:failedHeadings.filter {Date().timeIntervalSince($0.0)<=12}.map {$0.1},
                restrictToTerrain:true,worldUnitScale:navigationScale,patrolBoundary:patrolBoundary)
            if constrained != proposed {
                let ordered=constrained.sorted()
                key=ordered[0]; secondary=ordered.count>1 ? ordered[1] : nil
                plannedPrimary=key
                movementReason="下水道最终通道约束："+movementReason
            }
        }
        if selectedStage == "斐揚洞穴", !victoryLoot {
            let hud=(VisualPosition.read(observations) ?? "").trimmingCharacters(in:CharacterSet(charactersIn:"()"))
                .split(separator:",").compactMap {Double($0)}
            let prompt=observations.contains { VisualMoonBell.shelterPrompt($0.text) }
            if let shelter=moonBellShelter.update(prompt:prompt,marker:perception.moonBell,
                player:perception.player,world:hud,at:Date(),sealed:observations.contains {VisualMoonBell.sealedPrompt($0.text)},
                warningVisible:perception.moonBellWarningVisible,pulseCenter:perception.moonPulseCenter) {
                recoveryUntil = .distantPast
                positionTrail.removeAll(); stationaryFrames=0
                movementReason=moonBellShelter.isActive(at:Date()) ? "月之钟机制：前往金色安全圈并停留" : "月之钟机制：封印阶段保持钟附近"
                if moonBellShelter.followsPulse { movementReason="月之钟机制：沿红纹收缩方向寻找金圈" }
                if shelter.isEmpty {
                    movementReason=moonBellShelter.destination == nil
                        ? "月之钟机制：等待安全圈显现，暂停普通避险"
                        : (moonBellShelter.visuallyConfirmed
                            ? "月之钟机制：视觉确认圈内，释放移动并等待"
                            : "月之钟机制：已到记忆坐标，等待金圈视觉确认")
                    releaseMovement(); return
                }
                if moonBellShelter.isActive(at:Date()), let target=moonBellShelter.destination, hud.count==2 {
                    movementHoldDuration=VisualMoonBellShelter.movementDuration(distance:hypot(target[0]-hud[0],target[1]-hud[1]),frameGap:frameGap)
                }
                let ordered=shelter.sorted(); key=ordered[0]; secondary=ordered.count>1 ? ordered[1]:nil
                plannedPrimary=key
            }
        }
        if key != lastMovementKey { directionUntil = Date().addingTimeInterval(1.2) }
        lastMovementKey = key
        movementStep += 1
        window.makeFirstResponder(webView)
        if key != plannedPrimary { secondary = nil }
        let desired = Set([Optional(key),secondary].compactMap { $0 })
        let changes = movementKeys.update(to: desired)
        for oldKey in changes.up { sendKey(oldKey, down: false) }
        for newKey in changes.down { sendKey(newKey, down: true) }
        lastMovementSecondaryKey = secondary
        releaseWork?.cancel()
        movementLease += 1
        let lease = movementLease
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.movementLease == lease else { return }
            self.releaseMovement()
        }
        releaseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + movementHoldDuration, execute: work)
    }

    private static func audioScript(_ muted: Bool) -> WKUserScript? {
        guard let url = Bundle.main.url(forResource: "WindowAudio", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return WKUserScript(source: source + "\nwindow.__roVisualMute.setMuted(\(muted ? "true" : "false"));",
                            injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        if let script = Self.audioScript(UserDefaults.standard.bool(forKey: "gameWindowMuted")) {
            configuration.userContentController.addUserScript(script)
        }
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        if #available(macOS 14.0, *) { configuration.preferences.inactiveSchedulingPolicy = .none }
        webView = WKWebView(frame: .zero, configuration: configuration)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 650),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "RO Survivors 视觉助手"
        // Normal window by default; the user can opt into pinning.
        window.level = .normal
        window.center()
        window.minSize = NSSize(width: 920, height: 650)
        // Allow inspection at larger sizes; retain the calibrated initial size.
        super.init(window: window)
        window.delegate = self
        let pinButton = NSButton(checkboxWithTitle: "置顶", target: self, action: #selector(togglePin(_:)))
        pinButton.frame = NSRect(x: 0, y: 0, width: 70, height: 24)
        pinButton.state = .off
        muteButton.target = self
        muteButton.action = #selector(toggleMute(_:))
        muteButton.state = isMuted ? .on : .off
        muteButton.toolTip = "仅静音这个游戏窗口；再次点击恢复声音"
        muteButton.frame = NSRect(x: 0, y: 0, width: 70, height: 24)
        let titleControls = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 24))
        pinButton.frame.origin.x = 70
        titleControls.addSubview(muteButton)
        titleControls.addSubview(pinButton)
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = titleControls
        accessory.layoutAttribute = .right
        window.addTitlebarAccessoryViewController(accessory)



        webView.navigationDelegate = self
        webView.uiDelegate = self
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        webView.translatesAutoresizingMaskIntoConstraints = false
        stagePicker.addItems(withTitles: VisualStage.names + [VisualLanternFestival.option])
        if let saved = UserDefaults.standard.string(forKey: "selectedStage") {
            stagePicker.selectItem(withTitle: saved)
        }
        stagePicker.toolTip = "选择刷关地图；未解锁的关卡会停止并提示"
        stagePicker.target = self
        stagePicker.action = #selector(refreshStageSettings)
        refreshStageSettings()
        difficultyButton.target = self
        difficultyButton.action = #selector(editDifficulty)
        if let saved = UserDefaults.standard.array(forKey: "difficultyValues") as? [Int],
           VisualDifficulty.valid(saved) { difficultyValues = saved }
        runButton.target = self
        runButton.action = #selector(toggleRun)
        runButton.toolTip = "无限刷所选关卡，直到点击停止或遇到异常"
        stopButton.target = self
        stopButton.action = #selector(userStop)
        stopButton.isEnabled = false
        let more = NSPopUpButton(frame: .zero, pullsDown: true)
        more.addItem(withTitle: "更多")
        for (title, action) in [("刷新游戏", #selector(reloadPage)), ("辅助使用权限", #selector(openAccessibilitySettings))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            more.menu?.addItem(item)
        }
        // Developer sampling controls are intentionally absent from the user toolbar.
        sampleLabel.addItems(withTitles: ["标题", "大厅", "战斗", "选卡", "结算", "菜单"])
        status.lineBreakMode = .byTruncatingMiddle
        for view in [webView, status, stagePicker, difficultyButton, runButton, stopButton, more] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -8),
            status.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            status.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -9),
            status.trailingAnchor.constraint(equalTo: stagePicker.leadingAnchor, constant: -10),
            stagePicker.widthAnchor.constraint(equalToConstant: 170),
            stagePicker.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            stagePicker.trailingAnchor.constraint(equalTo: difficultyButton.leadingAnchor, constant: -8),
            difficultyButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            difficultyButton.trailingAnchor.constraint(equalTo: runButton.leadingAnchor, constant: -8),
            more.widthAnchor.constraint(equalToConstant: 70),
            runButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            runButton.trailingAnchor.constraint(equalTo: stopButton.leadingAnchor, constant: -8),
            stopButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            stopButton.trailingAnchor.constraint(equalTo: more.leadingAnchor, constant: -8),
            more.centerYAnchor.constraint(equalTo: status.centerYAnchor),
            more.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
        ])
        window.contentView = container
        webView.load(URLRequest(url: gameURL))
    }

    func windowDidResize(_ notification: Notification) {
        if runActive && Date()>surfaceRecoveryUntil { stopRun("窗口尺寸已改变；重新开始将恢复视觉校准尺寸") }
    }

    func windowWillMiniaturize(_ notification: Notification) { stopRun("窗口已最小化") }
    func windowWillClose(_ notification: Notification) { frameStream.stop(); stopRun("窗口已关闭") }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    @objc private func editDifficulty() {
        guard !runActive, let window else { return }
        let alert = NSAlert()
        alert.messageText = "出征设置"
        alert.informativeText = "每局出发前自动应用。系数越高，难度越高。升级选卡使用「立即」。"
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        var pickers: [NSPopUpButton] = []
        for (i, name) in VisualDifficulty.names.enumerated() {
            let picker = NSPopUpButton(frame: NSRect(x:0,y:0,width:130,height:26))
            let values = VisualDifficulty.values(i)
            picker.addItems(withTitles: values.map { "\($0)%" })
            picker.selectItem(withTitle: "\(difficultyValues[i])%")
            let row = NSStackView(views: [NSTextField(labelWithString:name),picker])
            row.spacing = 20
            stack.addArrangedSubview(row)
            pickers.append(picker)
        }
        stack.frame = NSRect(x:0,y:0,width:340,height:190)
        alert.accessoryView = stack
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "恢复100%")
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, !self.runActive else { return }
            if response == .alertFirstButtonReturn {
                self.difficultyValues = pickers.enumerated().map { VisualDifficulty.values($0.offset)[$0.element.indexOfSelectedItem] }
            } else if response == .alertThirdButtonReturn { self.difficultyValues = [100,100,100,100,100] }
            else { return }
            UserDefaults.standard.set(self.difficultyValues,forKey:"difficultyValues")
            self.status.stringValue = "出征系数：" + self.difficultyValues.map { "\($0)%" }.joined(separator:" / ")
        }
    }

    private func resetDifficulty() {
        difficultyIndex = 0
        difficultySearch = VisualDifficultySearch()
        difficultySince = nil
        difficultyActionAt = .distantPast
        immediateConfirmed = false
    }

    private func applyDifficulty(_ observations: [TextObservation]) -> Bool {
        if difficultySince == nil { difficultySince = Date() }
        guard Date().timeIntervalSince(difficultySince!) < 60 else {
            stopRun("出征系数未能核对成功，未出发"); return false
        }
        guard Date().timeIntervalSince(difficultyActionAt) > 1.5 else { return false }
        // Check every row again before departure, including previously applied rows.
        if difficultyIndex == VisualDifficulty.names.count {
            guard VisualDifficulty.names.indices.allSatisfy({ VisualDifficulty.row(observations,index:$0)?.value == difficultyValues[$0] }) else {
                difficultyIndex = 0; difficultySearch = VisualDifficultySearch(); return false
            }
            if observations.contains(where: { $0.text.contains("每次升級") && $0.text.contains("寶箱") }) { immediateConfirmed = true }
            if !immediateConfirmed {
                act("立即升级", observations: observations) { $0 == "立即" }
                return false
            }
            return true
        }
        guard let row = VisualDifficulty.row(observations,index:difficultyIndex) else { return false }
        let desired = difficultyValues[difficultyIndex]
        if row.value == desired {
            traceFlow("difficulty verified: \(VisualDifficulty.names[difficultyIndex])=\(desired)%")
            difficultyIndex += 1; difficultySearch = VisualDifficultySearch(); return false
        }
        guard let fraction = difficultySearch.next(current:row.value,target:desired) else {
            stopRun("无法设置\(VisualDifficulty.names[difficultyIndex])为\(desired)%"); return false
        }
        let x = row.label.x + (row.valueLabel.x-row.label.x)*fraction
        let target = TextObservation(text:"difficulty",confidence:1,x:x,y:row.label.y,width:0,height:row.label.height)
        traceFlow("difficulty adjust: row=\(difficultyIndex) current=\(row.value) target=\(desired) fraction=\(fraction) x=\(x) y=\(row.label.y)")
        let thumbFraction = 0.68 + 0.24 * Double(row.value-100) / Double(VisualDifficulty.maxima[difficultyIndex]-100)
        let thumbX = row.label.x + (row.valueLabel.x-row.label.x)*thumbFraction
        if clickVisual(target, dragFromX: thumbX) { difficultyActionAt = Date() }
        status.stringValue = "设置\(VisualDifficulty.names[difficultyIndex])：\(row.value)% → \(desired)%"
        return false
    }

    @objc private func reloadPage() { stopRun("已刷新游戏"); webView.reload() }

    @objc private func refreshStageSettings() {
        let festival = stagePicker.titleOfSelectedItem == VisualLanternFestival.option
        difficultyButton.isEnabled = !runActive && !festival
        difficultyButton.toolTip = festival ? "燈籠節使用遊戲內的活動設定" : nil
    }

    @objc private func userStop() { stopRun("已停止操作；游戏本身不会自动暂停") }

    @objc private func openAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        status.stringValue = "请在辅助使用中开启 RO Survivors 视觉助手，然后回到本窗口"
    }

    // Session counters and user settings persist; transient run state must not.
    // Use the same initialization for an explicit Start and every automatic loop.
    private func resetRunState() {
        storyRoute=VisualStoryRoute();questMarkers=[];questPrevious=nil;questSeenAt = .distantPast;questMissingSince=nil;dialogueAt = .distantPast
        releaseMovement()
        runOrigin = "unknown"
        festivalPatrolCenter = nil
        festivalCrossedSouthSide = false
        enteredBattle = false
        resultSaved = false
        chosenCards = []
        survivalFoundation = []; pendingFoundation = []
        resumeActionAt = .distantPast
        resumeUnclearSince = nil
        treasureAuditAt = .distantPast; statsClosedAt = .distantPast
        statsAuditPendingUntil = nil
        statsScrollAt = .distantPast
        lastPickerSignature=""
        treasureTools=VisualTreasureTools()
        farmReadiness=VisualFarmReadiness()
        dangerEvidenceUntil = .distantPast
        victoryLoot = false
        groundChestMemory = VisualGroundChestMemory()
        bossLoot = VisualBossLootTracker()
        chestsBeforeMVP = nil
        lastMVPRegion = nil
        finalBossRegion = VisualBossRegion()
        caveLocalizer = VisualFixedMapLocalizer()
        moonBellShelter = VisualMoonBellShelter()
        movementStep = 0
        patrolCorner = 0
        lastPosition = nil
        positionTrail.removeAll()
        stationaryFrames = 0
        damageRetreat = VisualRetreat()
        healthState = VisualHealthState()
        lootRecovery = VisualLootRecovery()
        rememberedChest = nil
        chestSeenAt = .distantPast
        chestApproach = VisualChestApproach()
        chestSearchIndex = 0
        chestSearchStepAt = .distantPast
        lastChestCost = nil
        candidateChestCost = nil
        chestCostFrames = 0
        lastPlayer = nil
        playerSeenAt = .distantPast
        perception = BattlePerception()
        movementReason = "baseline"
        lootDiagnostic = [:]
        recoveryUntil = .distantPast
        recoveryDirection = []
        stalledDirection = []
        failedHeadings.removeAll()
        bossDodgeUntil = .distantPast
        bossDodgeKey = 13
        directionUntil = .distantPast
        lastMovementSecondaryKey = nil
        lastMovementKey = 2
        battleSurfaceWatchdog = VisualBattleSurfaceWatchdog()
        lastBattlePixels = nil
        battlePixelsChangedAt = Date()
        lastAction = ""
        actionAttempts = 0
        actionRecoveryUsed = false
        actionAt = Date()
        pickerSince = nil
        lobbyRecoverySince = nil
        lobbyRecoverySteps = 0
        lobbyReentries = 0
        lobbyRefreshes = 0
        menuUnclearSince = nil
        unknownRecovery.reset()
        stageConfirmed = false
        resetDifficulty()
        traceFlow("per-run state reset: patrol, movement leases, recovery, player, loot, selection and departure")
    }

    @objc private func toggleRun() {
        guard !runActive else { return }
        // Minimap recognition is calibrated to this CSS viewport. Large-window
        // inspection is allowed, but must not silently shift navigation regions.
        window?.setContentSize(NSSize(width:920,height:650))
        let option = stagePicker.titleOfSelectedItem ?? VisualStage.names[0]
        selectedStage = option == VisualLanternFestival.option ? VisualLanternFestival.map : option
        UserDefaults.standard.set(option, forKey: "selectedStage")
        sessionGeneration += 1
        runActive = true
        stagePicker.isEnabled = false
        difficultyButton.isEnabled = false
        runButton.isEnabled = false
        stopButton.isEnabled = true
        if #available(macOS 14.0, *) { webView.configuration.preferences.inactiveSchedulingPolicy = .none }
        flowEvents = []
        flowLogURL = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("visual-samples/flow-\(Int(Date().timeIntervalSince1970*1000)).json")
        traceFlow("\(ISO8601DateFormatter().string(from: Date())) start automatic flow; version \(buildVersion.components(separatedBy: "\n").first ?? "unknown")")
        lastSurfaceRecovery = .distantPast
        runActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
            reason: "RO visual battle validation")
        completedRuns = 0
        battleSurfaceReloads = 0
        resetRunState()
        runButton.title = "运行中"
        if !observing { toggleObservation() }
        status.stringValue = "准备刷\(selectedStage) · 无限循环"
        traceFlow("selected stage: \(selectedStage); repeat: unlimited")
    }

    private func stopRun(_ reason: String) {
        traceFlow("\(ISO8601DateFormatter().string(from: Date())) stopped: \(reason)")
        runActive = false
        sessionGeneration += 1
        observing = false
        timer?.invalidate(); timer = nil
        visionButton.title = "视觉观察：关"
        stagePicker.isEnabled = true
        refreshStageSettings()
        runButton.isEnabled = true
        stopButton.isEnabled = false
        if let activity = runActivity { ProcessInfo.processInfo.endActivity(activity); runActivity = nil }
        releaseMovement()
        runButton.title = "开始"
        status.stringValue = "已停止：\(reason)"
    }

    private func traceFlow(_ event: String) {
        flowEvents.append(event)
        guard let flowLogURL else { return }
        do {
            try FileManager.default.createDirectory(at: flowLogURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(flowEvents).write(to: flowLogURL, options: .atomic)
        } catch { status.stringValue = "流程日志保存失败：\(error.localizedDescription)" }
    }

    private func recoverSurface() {
        guard let window, Date()>surfaceRecoveryUntil else { return }
        releaseMovement()
        window.orderFrontRegardless()
        let size=window.contentRect(forFrameRect:window.frame).size
        surfaceRecoveryUntil=Date().addingTimeInterval(0.4)
        // A bounded native resize invalidates WebKit's stale compositor surface.
        // Restore the calibrated viewport before accepting another observation.
        window.setContentSize(NSSize(width:size.width+1,height:size.height))
        DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { [weak self] in
            guard let self else { return }
            self.window?.setContentSize(size)
            self.webView.needsDisplay=true
        }
    }

    private func act(_ name: String, observations: [TextObservation], preferredTarget: TextObservation? = nil, match: (String) -> Bool) {
        guard runActive else { return }
        // A selected card animates out before battle resumes. OCR names may
        // change during that animation; do not send another column key then.
        if name.hasPrefix("选卡 "), lastAction.hasPrefix("选卡 "), Date().timeIntervalSince(actionAt) < 1.2 { return }
        if name.hasPrefix("选卡 ") {
            let signature=observations.filter {$0.y>0.18 && $0.y<0.74}.map(\.text).sorted().joined(separator:"|")
            if signature != lastPickerSignature {
                // Consecutive chests can legitimately select the same keyword.
                // Retry limits belong to one visible set of cards, not its label.
                actionAttempts=0;actionRecoveryUsed=false;lastPickerSignature=signature
            }
        }
        if lastAction == name {
            guard Date().timeIntervalSince(actionAt) > 2 else { return }
            if actionAttempts >= 3 {
                if !actionRecoveryUsed {
                    releaseMovement()
                    recoverSurface()
                    actionRecoveryUsed = true
                    actionAttempts = 0
                    actionAt = Date()
                    traceFlow("\(ISO8601DateFormatter().string(from: Date())) automatic action recovery: \(name)")
                    status.stringValue = "自动恢复窗口后重新识别 \(name)"
                } else { stopRun("\(name) 恢复窗口并重试后画面未变化") }
                return
            }
        } else { actionAttempts = 0; actionRecoveryUsed = false }
        guard let target = preferredTarget ?? observations.first(where: { $0.confidence >= 0.25 && (!name.hasPrefix("选卡 ") || $0.y < 0.74) && match($0.text) }) else {
            if Date().timeIntervalSince(actionAt) > 20 { stopRun("持续无法定位 \(name)") }
            return
        }
        let sent: Bool
        if name.hasPrefix("选卡 ") {
            if let latestFrame, !captureEvidence(latestFrame, scene: .picker, observations: observations) { return }
            if VisualPickerReadiness.isDeityPicker(observations) {
                // Deity cards can wrap onto a second row or use two columns.
                // The visible title supplies the click point for either layout.
                sent = clickVisual(target)
            } else {
                // The picker visibly documents 1–3. Use its OCR column to select
                // locally without relying on inactive-window mouse acceptance.
                let center = target.x + target.width / 2
                let key: CGKeyCode = center < 0.37 ? 18 : (center < 0.63 ? 19 : 20)
                window?.makeFirstResponder(webView)
                sendKey(key, down: true)
                sendKey(key, down: false)
                sent = true
            }
        } else { sent = clickVisual(target) }
        if sent {
            traceFlow("\(ISO8601DateFormatter().string(from: Date())) action: \(name)")
            actionAttempts += 1; lastAction = name; actionAt = Date()
            // Chained chests/upgrades can remain in picker for many seconds.
            // Give the next card its own OCR/animation window after each input;
            // act() still independently bounds retries on an unchanged card.
            if name.hasPrefix("选卡 ") { pickerSince = actionAt }
            status.stringValue = "已发送 \(name)，等待画面确认"
        }
        else { stopRun("无法发送 \(name)") }
    }

    private func approachLobbyNPC(_ observations: [TextObservation]) {
        let npc = festivalSelected ? VisualLanternFestival.host : "遠征隊長"
        let now = Date()
        if lobbyRecoverySince == nil {
            lobbyRecoverySince = now
            traceFlow("\(ISO8601DateFormatter().string(from: now)) automatic lobby homing: \(npc)")
        }
        lobbyRecoverySteps += 1
        // Only fresh observed homing steps count. Frozen frames and modal
        // loading time must not exhaust the navigation budget.
        if lobbyRecoverySteps > (festivalSelected ? 85 : 40) {
            if lobbyReentries >= 1 {
                guard lobbyRefreshes < 1 else { stopRun("大厅重新进入及页面刷新后仍未找到\(npc)"); return }
                lobbyRefreshes += 1
                festivalCrossedSouthSide = false
                lobbyRecoverySteps=0; lobbyRecoverySince=nil
                releaseMovement(); actionAt=now; lastAction="大厅页面刷新"
                traceFlow("automatic lobby page reload after failed reentry")
                webView.reload()
                status.stringValue="大厅归位失败 · 刷新页面重新进入"
                return
            }
            lobbyReentries += 1
            festivalCrossedSouthSide = false
            traceFlow("\(ISO8601DateFormatter().string(from: now)) automatic lobby reentry")
            lobbyRecoverySince = nil
            window?.makeFirstResponder(webView)
            sendKey(7, down: true) // Visible plaza shortcut X: character selection, not logout.
            sendKey(7, down: false)
            lastAction = "大厅重新进入"
            actionAt = now
            status.stringValue = "大厅归位超时 · 返回角色选择重新进入"
            return
        }
        let keys = festivalSelected
            ? VisualLanternFestival.approach(observations, crossedSouthSide: &festivalCrossedSouthSide)
            : VisualLobby.heading(observations)
        guard let keys, !keys.isEmpty else {
            status.stringValue = "大厅归位：等待\(npc)位置或交谈提示"
            return
        }
        window?.makeFirstResponder(webView)
        let changes = movementKeys.update(to: keys)
        for key in changes.down { sendKey(key, down: true) }
        movementLease += 1
        let lease = movementLease
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.movementLease == lease else { return }
            self.releaseMovement()
        }
        releaseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28, execute: work)
        status.stringValue = "大厅归位：按视觉位置靠近\(npc)"
    }

    private func advanceRun(scene: VisualScene, observations: [TextObservation]) {
        guard runActive else { return }
        if VisualResume.waitsForTransition(scene:scene,elapsed:Date().timeIntervalSince(resumeActionAt)) {
            releaseMovement()
            status.stringValue="续局切换中 · 等待战斗画面，暂缓大厅操作"
            return
        }
        let all = observations.map(\.text).joined(separator: " ")
        if scene != .battle && scene != .quest { releaseMovement() }
        if scene != .picker {pickerOCRRecovery=false}
        if scene != .resume { resumeUnclearSince = nil }
        if scene != .menu { menuUnclearSince = nil }
        if scene != .unknown { unknownRecovery.reset() }
        if scene != .lobby { lobbyRecoverySince = nil; lobbyRecoverySteps = 0 }
        switch scene {
        case .storyReward:
            act("领取剧情通关奖励", observations:observations) {$0.contains("完成後")}
        case .dialogue:
            questPrevious=nil
            actionAt=Date()
            guard Date().timeIntervalSince(dialogueAt)>1.0 else {return}
            window?.makeFirstResponder(webView)
            sendKey(49,down:true);sendKey(49,down:false)
            dialogueAt=Date()
            traceFlow("story continue: " + all)
        case .quest:
            enteredBattle=true;pickerSince=nil;lastAction="";actionAt=Date()
            let routeDirection=storyRoute.direction(observations)
            let routeTarget=routeDirection.map { VisualTarget(x:0.5+max(-0.15,min(0.15,$0.0*0.04)),y:0.56-max(-0.15,min(0.15,$0.1*0.04)),pixels:0) }
            let observedTarget=routeTarget ?? VisualQuestRoute.target(questMarkers,previous:questPrevious)
            if observedTarget != nil {questSeenAt=Date()}
            guard let target=observedTarget ?? VisualQuestRoute.target([],previous:questPrevious,occlusionAge:Date().timeIntervalSince(questSeenAt)) else {
                releaseMovement()
                if questMissingSince == nil {questMissingSince=Date()}
                if Date().timeIntervalSince(questMissingSince!)>12 {stopRun("剧情路线箭头未确认，已停止移动")}
                return
            }
            questMissingSince=nil;questPrevious=target
            var keys=Set<CGKeyCode>()
            if abs(target.x-0.5)>0.025 {keys.insert(target.x>0.5 ? 2 : 0)}
            if abs(target.y-0.56)>0.035 {keys.insert(target.y>0.56 ? 1 : 13)}
            window?.makeFirstResponder(webView)
            let changes=movementKeys.update(to:keys)
            for key in changes.up {sendKey(key,down:false)}
            for key in changes.down {sendKey(key,down:true)}
            movementReason=routeTarget == nil ? "剧情路线箭头" : "剧情已验证通道";lastMovementKey=keys.sorted().first ?? 0
            movementLease+=1
            let lease=movementLease
            let work=DispatchWorkItem {[weak self] in
                guard let self,self.movementLease==lease else {return};self.releaseMovement()
            }
            releaseWork=work
            DispatchQueue.main.asyncAfter(deadline:.now()+0.8,execute:work)
        case .runStats:
            guard Date().timeIntervalSince(statsClosedAt)>1.5 else { return }
            if VisualTreasureRate.read(observations)==nil,
               let anchor=VisualStatsAudit.scrollAnchor(observations),
               statsScrollAt == .distantPast {
                statsScrollAt=Date()
                statsAuditPendingUntil=Date().addingTimeInterval(6)
                dragStatsScrollbar(anchor)
                traceFlow("run stats: scroll visible table to treasure row")
                return
            }
            guard Date().timeIntervalSince(statsScrollAt)>1 else { return }
            if let latestFrame, !captureEvidence(latestFrame,scene:.runStats,observations:observations) { return }
            if let rate=VisualTreasureRate.read(observations) {
                traceFlow("treasure rate audit: \(rate)%; target >300%; \(rate>300 ? "target met" : "below target")")
            } else { traceFlow("treasure rate audit: OCR unresolved; no claim of target reached") }
            treasureAuditAt=Date(); statsClosedAt=Date()
            statsAuditPendingUntil=nil
            sendKey(8,down:true);sendKey(8,down:false) // Visible C shortcut toggles run stats.
        case .offline:
            stopRun("游戏连接已断开，无法出征；请刷新并确认登录后重新开始")
        case .maintenance:
            stopRun("服务器维护中；本次中断不计入完整局，恢复后可重新启动")
        case .queue:
            // The server admits this existing session automatically. Never
            // cancel, refresh or spam login while its queue is progressing.
            actionAt = Date()
            status.stringValue = "服务器已满 · 保持当前排队，入场后自动继续"
        case .rewardReceipt:
            act("确认上一局战利品已补发", observations: observations) { $0.trimmingCharacters(in: .whitespacesAndNewlines) == "接受" }
        case .away:
            act("确认闲置返回首页", observations: observations) { $0 == "接受" }
        case .expiredRun:
            act("确认遗留局已结束", observations: observations) { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "OK" }
        case .resume:
            guard let savedStage = VisualStage.recognizedName(in: all) else {
                let now = Date()
                if resumeUnclearSince == nil {
                    resumeUnclearSince = now
                    traceFlow("resume map unreadable; waiting for a stable frame")
                }
                if let since = resumeUnclearSince, now.timeIntervalSince(since) > 12 {
                    stopRun("续局地图持续无法确认，未继续旧存档")
                } else {
                    status.stringValue = "等待续局地图名称显示完整"
                }
                return
            }
            resumeUnclearSince = nil
            guard savedStage == selectedStage else {
                stopRun("续局地图\(savedStage)与所选\(selectedStage)不符，请舍弃旧局或切换目标地图"); return
            }
            runOrigin = VisualResume.originAfterPrompt(current: runOrigin, resultSaved: resultSaved)
            act("继续未完成的一局", observations: observations) { VisualResume.isContinueButton($0) }
            if lastAction == "继续未完成的一局" { resumeActionAt=actionAt }
        case .notice:
            act("現在不要", observations: observations) { $0.contains("現在不要") }
        case .lobby:
            if enteredBattle {
                if resultSaved && runOrigin == "fresh" { completedRuns += 1 }
                resetRunState()
                traceFlow("completed runs: \(completedRuns); continuing unlimited loop")
            }
            if all.contains("選擇大廳") && all.contains("單人大廳") {
                lobbyRecoverySince = nil
                lobbyRecoverySteps = 0
                act("單人大廳", observations: observations) { $0.contains("單人大廳") }
            } else {
                let prompt = festivalSelected ? VisualLanternFestival.talk : "與隊長交談"
                let target = festivalSelected
                    ? observations.first { $0.confidence >= 0.25 && $0.y < 0.18 && $0.text.filter { !$0.isWhitespace }.contains(prompt) }
                    : VisualLobby.interactionTarget(observations)
                if let target {
                    lobbyRecoverySince = nil
                    lobbyRecoverySteps = 0
                    act(prompt, observations: observations, preferredTarget: target) { $0.contains(prompt) }
                } else { approachLobbyNPC(observations) }
            }
        case .menu:
            if festivalSelected {
                if VisualLanternFestival.isPanel(observations) {
                    stageConfirmed = true
                    act("開始燈籠節", observations: observations) { $0.filter { !$0.isWhitespace } == "開始遊戲" }
                    return
                }
                if stageConfirmed && VisualLanternFestival.isDeparture(observations) {
                    runOrigin = "fresh"
                    act("前往野外", observations: observations) { $0.filter { !$0.isWhitespace } == "前往野外" }
                    return
                }
                if let cancel = observations.first(where: { ["取消", "關閉"].contains($0.text) }) {
                    act("返回主城尋找節慶主持人", observations: observations, preferredTarget: cancel) { _ in false }
                    return
                }
                if menuUnclearSince == nil { menuUnclearSince = Date() }
                if let since = menuUnclearSince, Date().timeIntervalSince(since) > 12 {
                    stopRun("未识别燈籠節挑战页面")
                }
                return
            }
            if VisualLanternFestival.isPanel(observations) {
                act("關閉燈籠節", observations: observations) { $0 == "關閉" }
                return
            }
            if VisualDifficulty.isPanel(observations) || all.contains("前往野外") || (all.contains("前征野外") && all.contains("敵人數量") && all.contains("敵人傷害")) {
                menuUnclearSince = nil
                guard stageConfirmed else { stopRun("请先返回选关页面，再点击开始"); return }
                guard applyDifficulty(observations) else { return }
                runOrigin = "fresh"
                act("前往野外", observations: observations) { $0.contains("前往野外") || $0.contains("前征野外") }
            } else if VisualStage.isSelectionPanel(observations) || (all.contains(selectedStage) && all.contains("出發")) {
                if !all.contains(selectedStage) {
                    if menuUnclearSince == nil { menuUnclearSince = Date() }
                    if Date().timeIntervalSince(menuUnclearSince!) > 12 { stopRun("滚动选关列表后仍未找到目标地图"); return }
                    if Date().timeIntervalSince(actionAt) > 1.5 {
                        scrollStageList(down: (VisualStage.names.firstIndex(of:selectedStage) ?? 0) >= 5)
                        actionAt = Date()
                    }
                    return
                }
                menuUnclearSince = nil
                if VisualStage.isUnavailable(observations, name: selectedStage) {
                    stopRun("\(selectedStage)尚未解锁或尚未开放")
                } else if VisualStage.isSelected(observations, name: selectedStage),
                          (all.contains("通關劇情") || (lastAction == "出發" && actionAttempts >= 2)),
                          observations.contains(where: {$0.text == "劇情"}) {
                    act("进入解锁剧情", observations:observations) {$0 == "劇情"}
                } else if VisualStage.isSelected(observations, name: selectedStage) {
                    stageConfirmed = true
                    act("出發", observations: observations) { $0 == "出發" }
                } else {
                    act("选择\(selectedStage)", observations: observations) { $0.contains(self.selectedStage) }
                }
            } else {
                // A modal transition may expose only half the next menu to OCR.
                // Wait for a stable complete frame instead of aborting on one sample.
                if menuUnclearSince == nil { menuUnclearSince = Date() }
                if Date().timeIntervalSince(menuUnclearSince!) > 12 { stopRun("选关画面持续不明确，未出发") }
                else { status.stringValue = "等待选关画面完整显示" }
            }
        case .battle:
            if let actual=observations.filter({$0.x>0.8 && $0.y>0.9})
                .compactMap({VisualStage.recognizedName(in:$0.text)}).first, actual != selectedStage {
                stopRun("当前地图\(actual)与所选\(selectedStage)不符，请返回选关；未继续操作")
                return
            }
            let wasReady=farmReadiness.ready
            farmReadiness.observe(health:VisualHealth.fraction(observations),at:Date())
            if wasReady != farmReadiness.ready {traceFlow("farm readiness: \(farmReadiness.ready ? "treasure enabled after 45 seconds stable health" : "offense restored; health below threshold or unreadable")")}
            let bossLabels = observations.filter { $0.x > 0.25 && $0.x < 0.75 && $0.y > 0.76 && $0.y < 0.86 }
            let bossName: String? = ["波利之王", "日蝕", "蛙王", "龍蠅", "蝗蟲之王"].first { name in bossLabels.contains { $0.text.contains(name) } }
                ?? (bossLabels.contains { $0.text.contains("頭目") || $0.text.uppercased().contains("MVP") } ? "头目" : nil)
            if bossName == nil && !victoryLoot && !VisualVictory.isLootPhase(observations),
               !moonBellShelter.isActive(at:Date()), (VisualHealth.fraction(observations) ?? 0)>0.85,
               Date().timeIntervalSince(treasureAuditAt)>180 {
                releaseMovement(); treasureAuditAt=Date()
                statsAuditPendingUntil=Date().addingTimeInterval(6)
                statsScrollAt = .distantPast
                battleSurfaceWatchdog=VisualBattleSurfaceWatchdog()
                lastBattlePixels=nil
                sendKey(8,down:true);sendKey(8,down:false)
                traceFlow("open run stats for visible treasure-rate audit")
                return
            }
            let currentWorld = navigationPosition(observations)?.filter { "0123456789,.".contains($0) }.split(separator:",").compactMap { Double($0) } ?? []
            for event in bossLoot.observe(boss:bossName,chests:perception.chests,world:currentWorld,
                price:VisualWallet.read(observations, knownChestPrice: lastChestCost).last,now:Date(),location:perception.minimapBoss) { traceFlow(event) }
            if !victoryLoot && !VisualVictory.isLootPhase(observations),
               observations.contains(where: { $0.text.uppercased().contains("MVP") || $0.text.contains("波利之王") }) {
                if chestsBeforeMVP == nil { chestsBeforeMVP = perception.chests }
                finalBossRegion.observe(perception.minimapBoss,at:Date())
                lastMVPRegion = finalBossRegion.location
            }
            if !victoryLoot && VisualVictory.isLootPhase(observations) {
                victoryLoot = true
                finalBossRegion.beginLoot(at:Date())
                lastMVPRegion = finalBossRegion.location
                if let p = lastMVPRegion { traceFlow("final boss death-region destination: \(p.0),\(p.1); independent red dot") }
                rememberedChest = nil
                chestApproach = VisualChestApproach()
                chestSearchIndex = 0
                chestSearchStepAt = Date()
                directionUntil = .distantPast
                recoveryUntil = .distantPast
                bossDodgeUntil = .distantPast
                lastPosition = nil
                stationaryFrames = 0
                positionTrail.removeAll()
            }
            if victoryLoot {
                perception.threats = []
                perception.blueThreats = []
                perception.hazards = []
            }
            survivalFoundation.formUnion(pendingFoundation)
            pendingFoundation = []
            actionAt = Date()
            moveFromFrame(observations)
            enteredBattle = true
            lastAction = ""
            pickerSince = nil
        case .picker:
            // A picker pauses movement. Do not combine separate combat
            // intervals into one stall, especially through chained upgrades.
            stationaryFrames = 0
            lastPosition = nil
            positionTrail.removeAll()
            recoveryUntil = .distantPast
            if all.contains("寶箱") && all.contains("選擇一件") {
                groundChestMemory = VisualGroundChestMemory()
                let world = (navigationPosition(observations) ?? lastPosition)?.filter { "0123456789,.".contains($0) }.split(separator:",").compactMap { Double($0) } ?? []
                for event in bossLoot.noteChestPicker(world:world) { traceFlow(event) }
            }
            enteredBattle = true
            if pickerSince == nil { pickerSince = Date() }
            guard let pickerSince, Date().timeIntervalSince(pickerSince) >= 0.8 else { return }
            if VisualPickerReadiness.hasReadyCandidates(observations) {
                guard Date().timeIntervalSince(treasureTools.actionAt)>1.5 else {return}
                if farmReadiness.favorsTreasure(at:Date()),let (name,target)=treasureTools.next(observations,at:Date()) {
                    if let latestFrame,!captureEvidence(latestFrame,scene:.picker,observations:observations) {return}
                    if clickVisual(target) {traceFlow("picker tool: \(name); reread before selecting")}
                    self.pickerSince=Date()
                    return
                }
            }
            if VisualPickerReadiness.hasReadyCandidates(observations), let choice = MageCardPolicy.choose(observations, needsArmor: false, needsVitality: false, favorTreasure:farmReadiness.favorsTreasure(at:Date())) {
                let previous = lastAction
                let isDeity = VisualPickerReadiness.isDeityPicker(observations)
                let treasureTarget = ["尋寶","掉寶率"].contains(choice) ? MageCardPolicy.bestTreasureTarget(observations) : nil
                let deityTitles = isDeity ? VisualPickerReadiness.deityTitles(observations) : []
                let target = isDeity ? (deityTitles.first { $0.text.contains(choice) } ?? deityTitles.first) : treasureTarget
                let chosen = isDeity ? (target?.text ?? choice) : choice
                act("选卡 \(chosen)", observations: observations, preferredTarget:target) { MageCardPolicy.optionMatches($0, keyword: chosen) }
                if previous != lastAction {
                    chosenCards.append(choice)
                    if choice == "護甲" { pendingFoundation.insert("armor") }
                    if ["生命", "VIT", "回復"].contains(choice) { pendingFoundation.insert("vitality") }
                }
            } else if Date().timeIntervalSince(pickerSince) > 8 {
                if !pickerOCRRecovery {
                    pickerOCRRecovery=true
                    self.pickerSince=Date()
                    window?.orderFrontRegardless()
                    window?.makeFirstResponder(webView)
                    webView.needsDisplay=true
                    traceFlow("picker OCR incomplete: refocus once and reread visible cards")
                } else {stopRun("选卡重识别后仍无法确认候选")}
            }
        case .result:
            // A stopped/relaunched helper may resume on the statistics screen.
            // Save it as resumed evidence; never count it as a fresh full run.
            if !enteredBattle { enteredBattle=true; runOrigin="resumed" }
            // Victory's timed loot phase is not the statistics screen.
            let deferredLoot = all.contains("伺服器沒有回應") && all.contains("戰利品")
            guard all.contains("返回角色") || (deferredLoot && all.contains("離開")) else { return }
            if all.contains("正在分配") || all.contains("分配戰利品") { return }
            if !resultSaved {
                guard saveResult(observations) else { return }
                resultSaved = true
            }
            if deferredLoot {
                stopRun("服务器未响应；结算已保存，战利品待服务器下次登录补发")
                return
            }
            act("返回角色", observations: observations) { $0.contains("返回角色") }
        case .paused:
            stopRun("游戏已暂停")
        case .characterPanel:
            act("配置页返回普隆德拉", observations: observations) { $0.filter { !$0.isWhitespace } == "返回普隆德拉" }
        case .title:
            if all.contains("開始遊戲") {
                act(all.contains("角色選擇") ? "角色開始遊戲" : "帳號開始遊戲", observations: observations) { $0.contains("開始遊戲") }
            } else if Date().timeIntervalSince(actionAt) > 20 { stopRun("需要登录或选择角色") }
        case .unknown:
            releaseMovement()
            let loading=VisualUnknownRecovery.showsLoading(observations) || lastAction.isEmpty || lastAction.contains("開始遊戲") || lastAction=="大厅页面刷新" || lastAction=="前往野外"
            let recovery=unknownRecovery.observe(at:Date(),loading:loading)
            if VisualSkillTooltip.isVisible(observations),
               Date().timeIntervalSince(tooltipDismissedAt) > 3 {
                tooltipDismissedAt = Date()
                // Move the WebKit pointer away from the skill bar and tooltip.
                // The follow-up click is on empty playfield, outside the HUD.
                let emptyPlayfield = TextObservation(text: "", confidence: 1, x: 0.20, y: 0.55, width: 0, height: 0)
                if clickVisual(emptyPlayfield, movePointer: true) { traceFlow("dismissed visible skill tooltip; rereading battle") }
            }
            if recovery.redraw {
                lastSurfaceRecovery=Date(); recoverSurface()
                traceFlow("automatic unknown-scene surface redraw; movement released")
            }
            if recovery.stop {
                stopRun("连续无法识别游戏页面，重绘恢复未成功")
            }
        }
    }

    @discardableResult
    private func captureEvidence(_ image: CGImage, scene: VisualScene, observations: [TextObservation]) -> Bool {
        let directory = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("visual-samples", isDirectory: true)
        let name = "frame-\(Int(Date().timeIntervalSince1970 * 1000))-\(scene.rawValue)"
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let disk = try FileManager.default.attributesOfFileSystem(forPath: directory.path)
            guard let freeBytes = (disk[.systemFreeSize] as? NSNumber)?.int64Value else {
                throw NSError(domain: "EvidenceStorage", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法确认可用磁盘空间"])
            }
            // Keep room for the game and OS. Result evidence remains mandatory;
            // ordinary diagnostic PNGs are optional below the reserve threshold.
            guard freeBytes >= 2 * 1024 * 1024 * 1024 else {
                stopRun("磁盘可用空间不足 2 GB；已停止，避免写满磁盘")
                return false
            }
            let writePNG = scene == .result || freeBytes >= 20 * 1024 * 1024 * 1024
            let metadata = SampleRecord(label: "unreviewed", predicted: scene.rawValue,
                timestamp: ISO8601DateFormatter().string(from: Date()), pixels: [image.width, image.height], observations: observations)
            try JSONEncoder().encode(metadata).write(to: directory.appendingPathComponent(name + ".json"), options: .atomic)
            try JSONEncoder().encode(perception).write(to: directory.appendingPathComponent(name + "-vision.json"), options: .atomic)
            let decision = ["pngSaved": writePNG ? "true" : "false", "captureBackend": captureBackend, "pressedKeys": movementKeys.pressed.sorted().map {String($0)}.joined(separator:","), "moonBellDestination": moonBellShelter.destination?.map {String($0)}.joined(separator:",") ?? "", "reason": movementReason, "key": String(lastMovementKey), "secondaryKey": lastMovementSecondaryKey.map { String($0) } ?? "", "version": buildVersion, "frameGap": String(frameGap), "frameLatency": String(frameLatency)]
            try JSONEncoder().encode(decision).write(to: directory.appendingPathComponent(name + "-decision.json"), options: .atomic)
            if scene == .battle {
                try JSONEncoder().encode(lootDiagnostic).write(to: directory.appendingPathComponent(name + "-loot.json"), options: .atomic)
            }
            if writePNG {
                guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    throw NSError(domain: "EvidenceStorage", code: 2, userInfo: [NSLocalizedDescriptionKey: "截图编码失败"])
                }
                try png.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
            }
            return true
        } catch {
            stopRun("证据保存失败：\(error.localizedDescription)")
            return false
        }
    }

    private func saveResult(_ observations: [TextObservation]) -> Bool {
        let directory = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("visual-samples", isDirectory: true)
        let name = "run-\(Int(Date().timeIntervalSince1970 * 1000)).json"
        guard let latestFrame, captureEvidence(latestFrame, scene: .result, observations: observations) else {
            stopRun("结算截图未保存，已停止；保留当前结算供恢复")
            return false
        }
        let record = RunRecord(stage: selectedStage, difficulty: festivalSelected ? [] : difficultyValues, bossLoot: bossLoot.records, bossEncounters: bossLoot.encounters, date: ISO8601DateFormatter().string(from: Date()),
                               resultText: observations.map(\.text), chosenCards: chosenCards,
                               codeVersion: buildVersion, origin: runOrigin, flowEvents: flowEvents)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(record).write(to: directory.appendingPathComponent(name), options: .atomic)
            return true
        } catch {
            stopRun("结算记录保存失败：\(error.localizedDescription)")
            return false
        }
    }

    private func scrollStageList(down: Bool) {
        guard let window else { return }
        // Drag the observed left-list scrollbar, not a wheel event whose
        // windowless coordinates WebKit can route to the right detail pane.
        func point(_ y:Double) -> CGPoint {
            webView.convert(CGPoint(x:webView.bounds.width*0.345,
                y:webView.bounds.height*(webView.isFlipped ? y : 1-y)),to:nil)
        }
        let start = down ? 0.35 : 0.70, end = down ? 0.76 : 0.25
        for (kind,y) in [(NSEvent.EventType.leftMouseDown,start),(.leftMouseDragged,end),(.leftMouseUp,end)] {
            guard let event = NSEvent.mouseEvent(with:kind,location:point(y),modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                context:nil,eventNumber:0,clickCount:1,pressure:kind == .leftMouseUp ? 0 : 1) else { continue }
            switch kind {
            case .leftMouseDown: webView.mouseDown(with:event)
            case .leftMouseDragged: webView.mouseDragged(with:event)
            default: webView.mouseUp(with:event)
            }
        }
        traceFlow("scroll stage list: \(down ? "down" : "up")")
    }

    private func dragStatsScrollbar(_ anchor: (x:Double,y:Double)) {
        guard let window else { return }
        // The classifier bounds the anchor to the observed stats panel.
        let x=anchor.x
        let startY=anchor.y
        let endY=max(0.1,startY-0.40)
        window.makeFirstResponder(webView)
        for (type,y) in [(NSEvent.EventType.leftMouseDown,startY),(.leftMouseDragged,endY),(.leftMouseUp,endY)] {
            let point=CGPoint(x:x*webView.bounds.width,y:(webView.isFlipped ? 1-y:y)*webView.bounds.height)
            guard let event=NSEvent.mouseEvent(with:type,location:webView.convert(point,to:nil),modifierFlags:[],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                eventNumber:0,clickCount:1,pressure:type == .leftMouseDown ? 1:0) else { continue }
            if type == .leftMouseDown {webView.mouseDown(with:event)}
            else if type == .leftMouseDragged {webView.mouseDragged(with:event)}
            else {webView.mouseUp(with:event)}
        }
    }

    private func sendKey(_ key: CGKeyCode, down: Bool) {
        guard let window else { return }
        let chars: [CGKeyCode: String] = [2: "d", 1: "s", 0: "a", 13: "w", 18: "1", 19: "2", 20: "3", 7: "x", 8: "c", 49: " "]
        guard let event = NSEvent.keyEvent(with: down ? .keyDown : .keyUp,
            location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: chars[key] ?? "",
            charactersIgnoringModifiers: chars[key] ?? "", isARepeat: false, keyCode: key) else { return }
        if down { webView.keyDown(with: event) } else { webView.keyUp(with: event) }
    }

    private func clickVisual(_ observation: TextObservation, dragFromX: Double? = nil, movePointer: Bool = false) -> Bool {
        guard let window, window.isVisible, !window.isMiniaturized else { return false }
        let y = observation.y + observation.height / 2
        let point = CGPoint(x: (observation.x + observation.width / 2) * webView.bounds.width,
                            y: (webView.isFlipped ? 1 - y : y) * webView.bounds.height)
        let location = webView.convert(point, to: nil)
        if movePointer, let event = NSEvent.mouseEvent(with: .mouseMoved, location: location,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) {
            webView.mouseMoved(with: event)
        }
        window.makeFirstResponder(webView)
        let startLocation = dragFromX.map { webView.convert(CGPoint(x:$0 * webView.bounds.width,y:point.y),to:nil) } ?? location
        let types: [NSEvent.EventType] = dragFromX == nil ? [.leftMouseDown,.leftMouseUp] : [.leftMouseDown,.leftMouseDragged,.leftMouseUp]
        for type in types {
            guard let event = NSEvent.mouseEvent(with: type, location: type == .leftMouseDown ? startLocation : location,
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { return false }
            if type == .leftMouseDown { webView.mouseDown(with: event) }
            else if type == .leftMouseDragged { webView.mouseDragged(with: event) }
            else { webView.mouseUp(with: event) }
        }
        return true
    }

    // Capture this application's own composed window instead of asking WebKit
    // to snapshot its canvas. No other applications or desktop content are read.
    private func captureGameFrame(_ completion: @escaping (NSImage?, Error?) -> Void) {
        // A paused HTML stats overlay can leave the composed game surface stale.
        // Read that visible modal through WebKit's snapshot API while auditing.
        // No game state or DOM values are accessed.
        if statsAuditPendingUntil != nil || Date().timeIntervalSince(statsClosedAt)<2 {
            captureBackend="WebKit-stats-snapshot"
            let configuration=WKSnapshotConfiguration()
            configuration.rect=webView.bounds
            configuration.afterScreenUpdates=true
            webView.takeSnapshot(with:configuration,completionHandler:completion)
            return
        }
        guard #available(macOS 14.4, *), let window else {
            completion(nil,NSError(domain:"ROCapture",code:1,userInfo:[NSLocalizedDescriptionKey:"窗口采集需要 macOS 14.4 或更新版本"]));return
        }
        let windowID=CGWindowID(window.windowNumber)
        let scale=window.backingScaleFactor
        let frameSize=window.frame.size
        let viewRect=webView.convert(webView.bounds,to:nil)
        let crop=CGRect(x:viewRect.minX*scale,y:(frameSize.height-viewRect.maxY)*scale,
                        width:viewRect.width*scale,height:viewRect.height*scale)
        SCShareableContent.getCurrentProcessShareableContent { content,error in
            guard let target=content?.windows.first(where: {$0.windowID==windowID}) else {
                DispatchQueue.main.async {completion(nil,error ?? NSError(domain:"ROCapture",code:2,userInfo:[NSLocalizedDescriptionKey:"未取得本应用的窗口画面"]))};return
            }
            let config=SCStreamConfiguration()
            config.width=Int(frameSize.width*scale);config.height=Int(frameSize.height*scale)
            config.minimumFrameInterval=CMTime(value:1,timescale:12)
            config.queueDepth=3
            config.capturesAudio=false
            // Independent-window capture can otherwise leave a smaller backing
            // surface in the upper-left of a large output buffer after resizing.
            config.scalesToFit=true
            config.ignoreGlobalClipSingleWindow=true
            config.ignoreShadowsSingleWindow=true;config.showsCursor=false
            DispatchQueue.main.async {
            self.frameStream.image(window:target,configuration:config) { image,error in
                let game=image?.cropping(to:crop)
                DispatchQueue.main.async {
                    guard window.frame.size == frameSize,
                          self.webView.convert(self.webView.bounds,to:nil) == viewRect else {
                        completion(nil,NSError(domain:"ROCapture",code:3,userInfo:[NSLocalizedDescriptionKey:"窗口尺寸变化，丢弃旧尺寸截图并重试"]))
                        return
                    }
                    // HTML overlays may be absent from the composed capture
                    // even though WebKit has already presented them. Resolve
                    // visible modal/UI states before using a canvas battle frame.
                    let snapshot=WKSnapshotConfiguration()
                    snapshot.rect=self.webView.bounds
                    snapshot.afterScreenUpdates=true
                    self.webView.takeSnapshot(with:snapshot) { uiImage,_ in
                        guard let uiImage,let ui=uiImage.cgImage(forProposedRect:nil,context:nil,hints:nil) else {
                            completion(game.map {NSImage(cgImage:$0,size:viewRect.size)},error);return
                        }
                        DispatchQueue.global(qos:.utility).async {
                            let uiScene=VisualScene.classify(VisualOCR.inspect(ui))
                            let useUI=uiScene != .unknown && uiScene != .battle && uiScene != .quest
                            DispatchQueue.main.async {
                                self.captureBackend=useUI ? "WebKit-visible-overlay" : "ScreenCaptureKit-own-window-stream"
                                completion(useUI ? uiImage : game.map {NSImage(cgImage:$0,size:viewRect.size)},error)
                            }
                        }
                    }
                }
            }
            }
        }
    }

    @objc private func testVisualClick() {
        captureGameFrame { [weak self] image, _ in
            guard let self, let image,
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let observations = VisualOCR.inspect(cgImage)
            guard VisualScene.classify(observations) == .menu,
                  observations.contains(where: { $0.text.contains("前往野外") }),
                  let cancel = observations.first(where: { $0.text == "取消" }) else {
                self.status.stringValue = "测试仅在难度确认页可用"
                return
            }
            if self.clickVisual(cancel) { self.status.stringValue = "已发送取消点击，等待页面变化" }
        }
    }

    @objc private func saveSample() {
        let groundTruth = ["title", "lobby", "battle", "picker", "result", "menu"][sampleLabel.indexOfSelectedItem]
        captureGameFrame { [weak self] image, error in
            guard let self, let image,
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else {
                self?.status.stringValue = "样本保存失败：\(error?.localizedDescription ?? "没有截图")"
                return
            }
            let observations = VisualOCR.inspect(cgImage)
            let prediction = VisualScene.classify(observations)
            let directory = URL(fileURLWithPath: Bundle.main.bundleURL.deletingLastPathComponent().path)
                .appendingPathComponent("visual-samples", isDirectory: true)
            let filename = "\(groundTruth)-\(Int(Date().timeIntervalSince1970 * 1000))"
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try png.write(to: directory.appendingPathComponent(filename + ".png"))
                let metadata = SampleRecord(label: groundTruth, predicted: prediction.rawValue,
                                            timestamp: ISO8601DateFormatter().string(from: Date()),
                                            pixels: [cgImage.width, cgImage.height], observations: observations)
                try JSONEncoder().encode(metadata).write(to: directory.appendingPathComponent(filename + ".json"))
                self.status.stringValue = "已存 \(groundTruth) 样本 · 识别 \(prediction.rawValue) · \(observations.count) 处文字"
            } catch { self.status.stringValue = "样本保存失败：\(error.localizedDescription)" }
        }
    }

    @objc private func toggleObservation() {
        observing.toggle()
        visionButton.title = observing ? "视觉观察：开" : "视觉观察：关"
        timer?.invalidate()
        timer = nil
        if observing {
            timer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in self?.inspectFrame() }
            inspectFrame()
        } else {
            frameStream.stop()
            if runActive { stopRun("视觉观察已暂停") }
            else { status.stringValue = "视觉观察已暂停" }
        }
    }

    private func inspectFrame() {
        guard observing, !pending, Date()>surfaceRecoveryUntil, webView.url?.host == gameURL.host else { return }
        pending = true
        let frameStartedAt = Date()
        let generation = sessionGeneration
        captureGameFrame { [weak self] image, error in
            guard let self else { return }
            guard self.observing, self.sessionGeneration == generation else { self.pending = false; return }
            guard let image,
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                self.pending = false
                self.releaseMovement()
                self.status.stringValue = "截图失败：\(error?.localizedDescription ?? "无画面")"
                return
            }
            let wasLooting = self.victoryLoot
            let bellActive = self.moonBellShelter.isActive(at:Date())
            let bellKnown = self.moonBellShelter.hasKnownShelter
            let dungeon = ["普隆德拉地下水道","失事輪","柏伊亞嵐島"].contains(self.selectedStage)
            DispatchQueue.global(qos: .utility).async {
                let observations = VisualOCR.inspect(cgImage)
                let scene = VisualScene.classify(observations)
                let questMarkers = scene == .quest ? VisualQuestRoute.markers(cgImage) : []
                let textRects = VisualOcclusion.battleRects(observations)
                var perception = scene == .battle ? VisualBattle.inspect(cgImage, excluding: textRects, bossHUD: VisualBoss.isPresent(observations), lootPhase: wasLooting || VisualVictory.isLootPhase(observations),dungeon:dungeon,shipDeck:self.selectedStage == "失事輪",temple:self.selectedStage == "柏伊亞嵐島") : BattlePerception()
                if scene == .battle, self.selectedStage == "斐揚洞穴",
                   (bellActive || bellKnown || VisualBoss.isPresent(observations) || observations.contains(where: { VisualMoonBell.shelterPrompt($0.text) })) {
                    perception.moonBell = VisualMoonBell.detect(cgImage)
                    perception.moonBellWarningVisible = VisualMoonBell.warningVisible(cgImage)
                    if perception.moonBell == nil { perception.moonPulseCenter = VisualMoonBell.pulseCenter(cgImage) }
                }
                let surfacePixels = scene == .battle && !bellActive ? VisualBattleSurfaceWatchdog.sample(cgImage) : []
                DispatchQueue.main.async {
                    self.pending = false
                    guard self.observing, self.sessionGeneration == generation, Date()>self.surfaceRecoveryUntil else { return }
                    self.frameLatency = Date().timeIntervalSince(frameStartedAt)
                    self.frameGap = Date().timeIntervalSince(self.previousFrameAt)
                    self.previousFrameAt = Date()
                    guard self.frameLatency < 1.2 else { self.releaseMovement(); return }
                    guard self.observing else { return }
                    // A chest/upgrade can pause combat between the observed
                    // battle frame and the C shortcut. Its complete picker is
                    // authoritative: defer the audit and finish that modal.
                    if self.statsAuditPendingUntil != nil,
                       VisualStatsAudit.interruptedByPicker(observations) {
                        self.statsAuditPendingUntil=nil
                        self.statsScrollAt = .distantPast
                        self.treasureAuditAt=Date().addingTimeInterval(-150)
                        self.traceFlow("run stats audit deferred: complete picker interrupted shortcut")
                    }
                    if let deadline=self.statsAuditPendingUntil, scene != .runStats {
                        self.releaseMovement()
                        self.battleSurfaceWatchdog=VisualBattleSurfaceWatchdog()
                        self.lastBattlePixels=nil
                        if Date()>deadline {
                            _ = self.captureEvidence(cgImage,scene:scene,observations:observations)
                            self.statsAuditPendingUntil=nil
                            self.stopRun("属性面板未确认，已停止；请检查面板状态，未执行自动刷新")
                        }
                        return
                    }
                    if scene != .battle || bellActive { self.battleSurfaceWatchdog = VisualBattleSurfaceWatchdog() }
                    else if self.runActive, self.battleSurfaceWatchdog.observe(surfacePixels,at:Date()) {
                        self.releaseMovement()
                        self.movementReason="战场图层停更：停止使用旧画面"
                        guard self.captureEvidence(cgImage,scene:scene,observations:observations) else { return }
                        guard self.battleSurfaceReloads<2 else {
                            self.stopRun("战场图层重复冻结，已停止；计时器更新不代表战场正常"); return
                        }
                        self.battleSurfaceReloads+=1
                        self.traceFlow("battlefield layer frozen despite HUD updates: reload and resume; attempt \(self.battleSurfaceReloads)")
                        self.battleSurfaceWatchdog = VisualBattleSurfaceWatchdog()
                        self.enteredBattle=false
                        self.runOrigin="resumed"
                        self.lastAction="大厅页面刷新";self.actionAt=Date();self.actionAttempts=0
                        self.sessionGeneration+=1
                        self.webView.reload()
                        self.status.stringValue="战场图层停更 · 已释放按键，重载并恢复续局"
                        return
                    }
                    // Static menus use act()'s bounded retry/recovery instead. A
                    // pixel watchdog there blocks its own two-second retry timer.
                    if self.runActive, scene.requiresChangingFrames, let pixels = cgImage.dataProvider?.data as Data? {
                        let now = Date()
                        if self.lastBattlePixels != pixels {
                            self.lastBattlePixels = pixels
                            self.battlePixelsChangedAt = now
                        } else if now.timeIntervalSince(self.battlePixelsChangedAt) >= 1.5 {
                            self.releaseMovement()
                            self.stationaryFrames = 0
                            self.positionTrail.removeAll()
                            if now.timeIntervalSince(self.lastSurfaceRecovery) > 10 {
                                // AppKit orderFront normally stays behind another app.
                                // This public API restores normal-level visibility even
                                // while inactive, without pinning or changing key focus.
                                self.recoverSurface()
                                self.lastSurfaceRecovery = now
                                self.traceFlow("\(ISO8601DateFormatter().string(from: now)) automatic stale-frame window recovery: \(scene.rawValue); active=\(NSApp.isActive); visible=\(self.window?.occlusionState.contains(.visible) ?? false)")
                            }
                            self.status.stringValue = "画面停更 · 自动恢复普通窗口显示，等待新帧"
                            if now.timeIntervalSince(self.battlePixelsChangedAt) > 25 {
                                self.stopRun("自动恢复窗口后画面仍未更新")
                            }
                            return
                        }
                    } else {
                        self.lastBattlePixels = nil
                        self.battlePixelsChangedAt = Date()
                    }
                    if self.runActive || !self.status.stringValue.hasPrefix("已停止") {
                        self.status.stringValue = "视觉：\(scene.rawValue) · 文字 \(observations.count) 处 · 自动操作\(self.runActive ? "中" : "关闭")"
                    }
                    self.latestFrame = cgImage
                    self.perception = perception
                    if self.festivalSelected && scene == .battle {
                        // The expedition minimap transform is uncalibrated for 洛陽.
                        self.perception.chests = []
                        self.perception.magnets = []
                        self.perception.minimapBoss = nil
                        self.perception.terrain = nil
                    }
                    if self.selectedStage == "斐揚森林", scene == .battle {
                        let world = (VisualPosition.read(observations) ?? "")
                            .trimmingCharacters(in:CharacterSet(charactersIn:"()"))
                            .split(separator:",").compactMap {Double($0)}
                        self.perception.anchorScrollingMap(world:world,scale:1.35)
                    }
                    if self.selectedStage == "斐揚洞穴", scene == .battle {
                        let world = (VisualPosition.read(observations) ?? "")
                            .trimmingCharacters(in:CharacterSet(charactersIn:"()"))
                            .split(separator:",").compactMap {Double($0)}
                        let raw = self.perception.minimapPlayer
                        self.perception.minimapPlayer = self.caveLocalizer.resolve(marker:raw,world:world,at:Date(),alternatives:self.perception.minimapPlayerCandidates)
                        self.perception.minimapPlayerFromHUD = self.perception.minimapPlayer != nil && (raw?.x != self.perception.minimapPlayer?.x || raw?.y != self.perception.minimapPlayer?.y)
                    }
                    self.questMarkers = questMarkers
                    if let player = perception.player { self.lastPlayer = player; self.playerSeenAt = Date() }
                    else if scene == .battle && Date().timeIntervalSince(self.playerSeenAt) < 8 {
                        self.perception.player = self.lastPlayer
                        if let player = self.lastPlayer {
                            self.perception.threats.removeAll { abs($0.x-player.x) < 0.04 && $0.y > player.y-0.16 && $0.y < player.y+0.025 }
                        }
                    }
                    // Ordinary five-second samples missed the entire 12:03–12:07
                    // encirclement. Keep a short burst through crowd/damage events
                    // so the observed approach and each resulting turn are reviewable.
                    if scene == .battle {
                        let nearby=self.perception.player.map { p in
                            self.perception.threats.filter {hypot($0.x-p.x,($0.y-p.y)*0.67)<0.23}.count
                        } ?? 0
                        if nearby>=8 || (VisualHealth.fraction(observations).map {$0<0.85} ?? false) {
                            self.dangerEvidenceUntil=Date().addingTimeInterval(3)
                        }
                    }
                    // Preserve the short final-boss drop/pickup window at near-frame
                    // resolution; quiet combat keeps the five-second cadence.
                    let finalBoss = observations.contains { $0.text.uppercased().contains("MVP") || $0.text.contains("波利之王") }
                    let lootEvidence = self.victoryLoot || VisualVictory.isLootPhase(observations)
                    let captureInterval: Double = scene != .battle ? 30 : (lootEvidence || self.bossLoot.trackingTransition ? 0.4 : (Date()<self.dangerEvidenceUntil ? 0.5 : (finalBoss || VisualBoss.isPresent(observations) ? 1 : 5)))
                    let shouldCapture = self.runActive && (Date().timeIntervalSince(self.lastCapture) >= captureInterval || (scene != .battle && scene != self.lastEvidenceScene))
                    self.lastEvidenceScene = scene
                    self.advanceRun(scene: scene, observations: observations)
                    // Pair the observed frame with the decision it produced,
                    // rather than the movement decision from the prior frame.
                    if shouldCapture {
                        self.lastCapture = Date()
                        self.captureEvidence(cgImage, scene: scene, observations: observations)
                    }
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if !runActive { status.stringValue = "选择关卡和出征设置后点击开始 · 默认无限循环" }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        status.stringValue = "载入失败：\(error.localizedDescription)"
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        // Browser-internal URLs must never reach Launch Services: about:blank
        // has no OS handler and otherwise produces a repeating Finder dialog.
        switch BrowserNavigation.route(url, userLink: navigationAction.navigationType == .linkActivated) {
        case .embedded:
            decisionHandler(.allow)
        case .external:
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
        case .cancel:
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url, BrowserNavigation.replaceGameWithPopup(url) {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

private struct SampleRecord: Encodable {
    let label: String
    let predicted: String
    let timestamp: String
    let pixels: [Int]
    let observations: [TextObservation]
}

private struct RunRecord: Encodable {
    let stage: String
    let difficulty: [Int]
    let bossLoot: [BossLootRecord]
    let bossEncounters: [BossEncounterRecord]
    let date: String
    let resultText: [String]
    let chosenCards: [String]
    let codeVersion: String
    let origin: String
    let flowEvents: [String]
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var gameWindow: GameWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        gameWindow = GameWindow()
        gameWindow?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct ROSurvivorsMain {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
