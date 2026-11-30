    private var actions=[HostAction]()
    private var holdSeconds=0.0
    private var directory=URL(fileURLWithPath:FileManager.default.currentDirectoryPath)
    private var currentPNG:URL?
    private var buildVersion=""
    private var frameNumber=0
    private func emit(_ kind:String) { actions.append(HostAction(kind:kind)) }
    private func releaseMovement() { _=movementKeys.update(to:[]); holdSeconds=0;emit("release") }
    private func sendKey(_ key:CGKeyCode,down:Bool) { actions.append(HostAction(kind:down ? "keyDown":"keyUp",key:Int(key))) }
    private func stopRun(_ reason:String) {runActive=false;releaseMovement();status.stringValue="已停止："+reason;traceFlow(status.stringValue)}
    private func traceFlow(_ event:String) {
        flowEvents.append(event)
        do {try JSONEncoder().encode(flowEvents).write(to:directory.appendingPathComponent("flow.json"),options:.atomic)}
        catch {runActive=false;status.stringValue="日志保存失败：\(error.localizedDescription)"}
    }
    private func recoverSurface() {releaseMovement();emit("redraw")}
    private func clickVisual(_ observation:TextObservation,dragFromX:Double?=nil)->Bool {
        let x=observation.x+observation.width/2,y=1-observation.y-observation.height/2
        guard (0...1).contains(x),(0...1).contains(y) else {return false}
        actions.append(HostAction(kind:dragFromX == nil ? "click":"drag",x:x,y:y,fromX:dragFromX,fromY:y));return true
    }
    private func scrollStageList(down:Bool) {
        actions.append(HostAction(kind:"drag",x:0.345,y:down ? 0.76:0.25,fromX:0.345,fromY:down ? 0.35:0.70))
        traceFlow("scroll stage list: \(down ? "down":"up")")
    }
    private func dragStatsScrollbar(_ total:TextObservation) {
        let x=min(0.98,total.x+total.width+0.02),start=total.y-0.02
        actions.append(HostAction(kind:"drag",x:x,y:1-max(0.1,start-0.4),fromX:x,fromY:1-start))
    }
    private func captureEvidence(_ image:CGImage,scene:VisualScene,observations:[TextObservation])->Bool {
        guard let currentPNG else {return false}
        let prefix="frame-\(Int(Date().timeIntervalSince1970*1000))-\(frameNumber)-\(scene.rawValue)"
        do {
            let png=try Data(contentsOf:currentPNG)
            try png.write(to:directory.appendingPathComponent(prefix+".png"),options:.atomic)
            try JSONEncoder().encode(observations).write(to:directory.appendingPathComponent(prefix+".json"),options:.atomic)
            try JSONEncoder().encode(perception).write(to:directory.appendingPathComponent(prefix+"-vision.json"),options:.atomic)
            return true
        } catch {stopRun("截图记录保存失败：\(error.localizedDescription)");return false}
    }
    private func saveResult(_ observations:[TextObservation])->Bool {
        guard let latestFrame,captureEvidence(latestFrame,scene:.result,observations:observations) else {return false}
        let record=RunRecord(stage:selectedStage,difficulty:difficultyValues,bossLoot:bossLoot.records,bossEncounters:bossLoot.encounters,date:ISO8601DateFormatter().string(from:Date()),resultText:observations.map(\.text),chosenCards:chosenCards,codeVersion:buildVersion,origin:runOrigin,flowEvents:flowEvents)
        do {try JSONEncoder().encode(record).write(to:directory.appendingPathComponent("run-\(Int(Date().timeIntervalSince1970*1000)).json"),options:.atomic);return true}
        catch {stopRun("结算保存失败：\(error.localizedDescription)");return false}
    }
    func process(_ request:EngineRequest)throws->EngineResponse {
        actions=[];holdSeconds=0
        if request.command == "start" {
            guard let stage=request.stage,VisualStage.names.contains(stage),let difficulty=request.difficulty,VisualDifficulty.valid(difficulty),let path=request.directory else {throw EngineError.invalidRequest}
            directory=URL(fileURLWithPath:path);try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            selectedStage=stage;difficultyValues=difficulty;buildVersion=request.version ?? "unversioned"
            flowEvents=[];resetRunState();runActive=true;previousFrameAt=Date()
            traceFlow("Windows automatic flow; version \(buildVersion); stage \(stage)")
            status.stringValue="自动运行中"
        } else if request.command == "stop" {stopRun("用户停止")}
        else if request.command == "frame",runActive {
            guard let path=request.rgbaPath,let png=request.pngPath,let width=request.width,let height=request.height,
                  width>=460,width<=4096,height>=300,height<=4096,let observations=request.observations else {throw EngineError.invalidRequest}
            let data=try Data(contentsOf:URL(fileURLWithPath:path))
            guard data.count==width*height*4 else {throw EngineError.invalidRequest}
            let image=CGImage(width:width,height:height,bytes:Array(data))
            currentPNG=URL(fileURLWithPath:png);latestFrame=image;frameNumber+=1
            frameGap=Date().timeIntervalSince(previousFrameAt);previousFrameAt=Date()
            let scene=VisualScene.classify(observations)
            // Host timestamps include capture+OCR; never act on a delayed frame.
            guard Date().timeIntervalSince1970-(request.capturedAt ?? 0)<1.2 else {
                releaseMovement();status.stringValue="画面识别延迟过高，等待新帧";return response(scene:scene.rawValue)
            }
            if statsAuditPendingUntil != nil,VisualStatsAudit.interruptedByPicker(observations) {
                statsAuditPendingUntil=nil;statsScrollAt = .distantPast;treasureAuditAt=Date().addingTimeInterval(-150)
                traceFlow("run stats audit deferred: complete picker interrupted shortcut")
            }
            if let deadline=statsAuditPendingUntil,scene != .runStats {
                releaseMovement()
                if Date()>deadline {
                    _=captureEvidence(image,scene:scene,observations:observations)
                    stopRun("属性面板未确认")
                }
                return response(scene:scene.rawValue)
            }
            let dungeon=["普隆德拉地下水道","失事輪","柏伊亞嵐島"].contains(selectedStage)
            perception=scene == .battle ? VisualBattle.inspect(image,excluding:VisualOcclusion.battleRects(observations),bossHUD:VisualBoss.isPresent(observations),lootPhase:victoryLoot || VisualVictory.isLootPhase(observations),dungeon:dungeon,shipDeck:selectedStage == "失事輪",temple:selectedStage == "柏伊亞嵐島"):BattlePerception()
            questMarkers=scene == .quest ? VisualQuestRoute.markers(image):[]
            if scene == .battle,selectedStage == "斐揚洞穴",moonBellShelter.isActive(at:Date()) || moonBellShelter.hasKnownShelter || VisualBoss.isPresent(observations) || observations.contains(where:{VisualMoonBell.shelterPrompt($0.text)}) {
                perception.moonBell=VisualMoonBell.detect(image);perception.moonBellWarningVisible=VisualMoonBell.warningVisible(image)
                if perception.moonBell == nil {perception.moonPulseCenter=VisualMoonBell.pulseCenter(image)}
            }
            if scene == .battle {
                let world=(VisualPosition.read(observations) ?? "").trimmingCharacters(in:CharacterSet(charactersIn:"()")).split(separator:",").compactMap{Double($0)}
                if selectedStage == "斐揚森林" {perception.anchorScrollingMap(world:world,scale:1.35)}
                if selectedStage == "斐揚洞穴" {
                    let raw=perception.minimapPlayer
                    perception.minimapPlayer=caveLocalizer.resolve(marker:raw,world:world,at:Date(),alternatives:perception.minimapPlayerCandidates)
                    perception.minimapPlayerFromHUD=perception.minimapPlayer != nil && (raw?.x != perception.minimapPlayer?.x || raw?.y != perception.minimapPlayer?.y)
                }
                if let player=perception.player {lastPlayer=player;playerSeenAt=Date()}
                else if Date().timeIntervalSince(playerSeenAt)<8 {
                    perception.player=lastPlayer
                    if let p=lastPlayer {perception.threats.removeAll{abs($0.x-p.x)<0.04 && $0.y>p.y-0.16 && $0.y<p.y+0.025}}
                }
                if !moonBellShelter.isActive(at:Date()),battleSurfaceWatchdog.observe(VisualBattleSurfaceWatchdog.sample(image),at:Date()) {
                    releaseMovement()
                    if battleSurfaceReloads>=2 {stopRun("战场图层重复冻结")}
                    else {battleSurfaceReloads+=1;battleSurfaceWatchdog=VisualBattleSurfaceWatchdog();emit("reload");traceFlow("battlefield frozen: reload and resume")}
                    return response(scene:scene.rawValue)
                }
            } else {battleSurfaceWatchdog=VisualBattleSurfaceWatchdog()}
            // Persist periodic evidence before the final freshness check. Disk
            // latency must not age an already-generated movement/UI transition.
            if Date().timeIntervalSince(lastCapture)>5 || scene != lastEvidenceScene {
                guard captureEvidence(image,scene:scene,observations:observations) else {return response(scene:scene.rawValue)}
                lastCapture=Date();lastEvidenceScene=scene
            }
            // Perception can consume hundreds of milliseconds. Do not advance
            // UI state (e.g. arm a stats-open timeout) for an already stale frame.
            guard Date().timeIntervalSince1970-(request.capturedAt ?? 0)<1.2 else {
                releaseMovement();status.stringValue="视觉决策超时，等待新帧";return response(scene:scene.rawValue)
            }
            status.stringValue="视觉：\(scene.rawValue) · 自动操作中"
            advanceRun(scene:scene,observations:observations)
            return response(scene:scene.rawValue)
        }
        return response(scene:"")
    }
    private func response(scene:String)->EngineResponse {
        EngineResponse(active:runActive,status:status.stringValue,scene:scene,actions:actions,keys:runActive ? movementKeys.pressed.sorted():[],leaseSeconds:min(1.2,max(0,holdSeconds)),reason:movementReason)
    }
