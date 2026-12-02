import Foundation
@main struct Checks {
 static func main() {
  func obs(_ s: String) -> TextObservation { TextObservation(text:s, confidence:1, x:0, y:0, width:1, height:1) }
  // Transcribed relevant observations from Wuying 20c52e7,
  // frame-1795834008940-1-unknown.json; not a synthetic full-frame fixture.
  let spacedUpgrade=[
      TextObservation(text:"升級 !",confidence:1,x:0.45054,y:0.91896,width:0.08641,height:0.04457),
      TextObservation(text:"冰箭術",confidence:1,x:0.21576,y:0.41977,width:0.05707,height:0.02836),
      TextObservation(text:"聖靈召喚",confidence:1,x:0.46141,y:0.40665,width:0.07663,height:0.02674),
      TextObservation(text:"冰箭術",confidence:1,x:0.72772,y:0.43436,width:0.05598,height:0.02674)
  ]
  precondition(VisualScene.classify(spacedUpgrade) == .picker)
  precondition(VisualStatsAudit.interruptedByPicker(spacedUpgrade))
  for i in 0..<spacedUpgrade.count {
      precondition(VisualScene.classify(spacedUpgrade.enumerated().filter {$0.offset != i}.map(\.element)) != .picker,"Missing heading or card column must not authorize this OCR fallback")
  }
  precondition(VisualScene.classify([obs("升級 !")]+Array(spacedUpgrade.dropFirst())) != .picker,"Upgrade wording outside header is not a picker")
  let auditPicker=[obs("寶箱 選擇一件裝備 選一張卡片")]+[0.15,0.45,0.75].map {x in
      TextObservation(text:"INT 料理",confidence:1,x:x,y:0.4,width:0.1,height:0.03)
  }
  precondition(VisualStatsAudit.interruptedByPicker(auditPicker),"A complete chest picker interrupts a pending stats shortcut")
  precondition(!VisualStatsAudit.interruptedByPicker(Array(auditPicker.prefix(2))),"Partial picker animation must not release the audit guard")
  precondition(!VisualStatsAudit.interruptedByPicker([obs("本局素質 總計 暫停")]),"Stats panel is not an interrupting picker")
  struct AuditFrame:Decodable { let observations:[TextObservation] }
  let missingStatsColumns=try! JSONDecoder().decode(AuditFrame.self,from:Data(contentsOf:URL(fileURLWithPath:"test/fixtures/windows-stats-missing-columns.json"))).observations
  let statsAnchor=VisualStatsAudit.scrollAnchor(missingStatsColumns)!
  precondition(statsAnchor.x > 0.29 && statsAnchor.x < 0.30 && statsAnchor.y > 0.73 && statsAnchor.y < 0.75)
  precondition(VisualStatsAudit.scrollAnchor(missingStatsColumns.filter {!$0.text.contains("遊戲已暫停")}) == nil)
  precondition(VisualStatsAudit.scrollAnchor(missingStatsColumns.filter {$0.text != "本局素質"}) == nil)
  precondition(VisualStatsAudit.scrollAnchor([obs("總計 1.4M DPS")]) == nil,"Damage total cannot anchor the stats scrollbar")
  let windowsHUD=try! JSONDecoder().decode(AuditFrame.self,from:Data(contentsOf:URL(fileURLWithPath:"test/fixtures/windows-forest-spaced-hud.json"))).observations
  precondition(VisualScene.classify(windowsHUD) == .battle,"Real Windows forest HUD with spaced timer must remain combat")
  precondition(VisualHealth.fraction(windowsHUD) == 1,"Observed HP slash read as V remains a scoped fraction")
  for missing in ["EXP", "~ : : 00 : 08", "斐揚森林 ( 144 , 155"] {
      precondition(VisualScene.classify(windowsHUD.filter {$0.text != missing}) != .battle,"Windows fallback requires all independent landmarks")
  }
  precondition(VisualScene.classify(windowsHUD+[obs("暫停 繼續")]) == .paused)
  precondition(VisualScene.classify(windowsHUD+[obs("選一張卡")]) == .picker)
  // Live bc260c6 frame-1795791579823-6-unknown: Continue was absent.
  let missingContinue=[
      TextObservation(text:"暫停",confidence:1,x:0.3782608695652174,y:0.6166936790923825,width:0.029891304347826088,height:0.02106969205834684),
      TextObservation(text:"離開到選單",confidence:1,x:0.46793478260869564,y:0.3889789303079416,width:0.0641304347826087,height:0.017017828200972446)
  ]
  precondition(VisualScene.classify(windowsHUD+missingContinue) == .paused,"Actual pause menu must mask HUD even without Continue OCR")
  precondition(VisualScene.classify([missingContinue[0]]) == .unknown)
  precondition(VisualScene.classify([missingContinue[1]]) == .unknown)
  precondition(VisualScene.classify(missingContinue.map {TextObservation(text:$0.text,confidence:1,x:0.05,y:0.05,width:$0.width,height:$0.height)}) == .unknown,"Unrelated text outside the pause modal cannot authorize the fallback")
  precondition(VisualHealth.fraction([TextObservation(text:"396 V 396",confidence:1,x:0.5,y:0.91,width:0.05,height:0.02)]) == nil)
  precondition(VisualHealth.fraction([TextObservation(text:"397 V 396",confidence:1,x:0.2,y:0.91,width:0.05,height:0.02)]) == nil)
  let auditFrame=try! JSONDecoder().decode(AuditFrame.self,from:Data(contentsOf:URL(fileURLWithPath:"test/fixtures/cave-stats-interrupted-chest.json")))
  precondition(VisualStatsAudit.interruptedByPicker(auditFrame.observations),"Real 8:16 chest must defer stats audit instead of stopping")
  var unknownRecovery=VisualUnknownRecovery()
  let unknownTime=Date(timeIntervalSince1970:10000)
  precondition(!unknownRecovery.observe(at:unknownTime,loading:false).stop,"First unknown frame cannot inherit an old action timeout")
  precondition(unknownRecovery.observe(at:unknownTime.addingTimeInterval(3),loading:false).redraw,"Unknown battle attempts bounded redraw")
  precondition(!unknownRecovery.observe(at:unknownTime.addingTimeInterval(4),loading:false).redraw,"Do not repeatedly resize while waiting")
  precondition(!unknownRecovery.observe(at:unknownTime.addingTimeInterval(24),loading:false).stop)
  precondition(unknownRecovery.observe(at:unknownTime.addingTimeInterval(25),loading:false).stop,"Persistent failure still stops safely")
  unknownRecovery.reset()
  precondition(!unknownRecovery.observe(at:unknownTime.addingTimeInterval(100),loading:true).stop,"Recognized frame resets consecutive-failure timeout")
  precondition(!unknownRecovery.observe(at:unknownTime.addingTimeInterval(125),loading:true).stop,"Login retains longer grace")
  precondition(unknownRecovery.observe(at:unknownTime.addingTimeInterval(145),loading:true).stop)
  var readiness=VisualFarmReadiness()
  let readinessTime=Date(timeIntervalSince1970:100)
  for i in 0...44 {readiness.observe(health:0.9,at:readinessTime.addingTimeInterval(Double(i)))}
  precondition(!readiness.ready,"Require the full health stability window")
  readiness.observe(health:0.86,at:readinessTime.addingTimeInterval(45))
  precondition(readiness.favorsTreasure(at:readinessTime.addingTimeInterval(45)),"Stable health alone enables treasure, even at the start of a run")
  precondition(readiness.favorsTreasure(at:readinessTime.addingTimeInterval(65)),"Paused picker tool use retains health evidence")
  precondition(!readiness.favorsTreasure(at:readinessTime.addingTimeInterval(106)),"Expired evidence cannot permit unlimited tool use")
  readiness.observe(health:0.72,at:readinessTime.addingTimeInterval(46))
  precondition(!readiness.ready,"Low health immediately restores offense")
  readiness.observe(health:1,at:readinessTime.addingTimeInterval(100))
  precondition(!readiness.ready,"A long pause cannot manufacture 45 seconds of health stability")
  for i in 1...45 {readiness.observe(health:0.95,at:readinessTime.addingTimeInterval(Double(100+i)))}
  precondition(readiness.ready,"Recovered sustained health re-enables treasure")
  readiness.observe(health:nil,at:readinessTime.addingTimeInterval(146))
  precondition(!readiness.ready,"Unreadable current health disables treasure until reobserved")
  readiness.observe(health:0.95,at:readinessTime.addingTimeInterval(147))
  precondition(readiness.ready,"A brief OCR miss need not erase healthy history")
  readiness.observe(health:nil,at:readinessTime.addingTimeInterval(151))
  readiness.observe(health:1,at:readinessTime.addingTimeInterval(152))
  precondition(!readiness.ready,"A prolonged missing health observation resets evidence")
  let lowerGain=TextObservation(text:"+7% → 138% 尋寶率",confidence:1,x:0.2,y:0.3,width:0.15,height:0.02)
  let higherGain=TextObservation(text:"+17% → 105% 尋寶率",confidence:1,x:0.7,y:0.3,width:0.15,height:0.02)
  precondition(MageCardPolicy.bestTreasureTarget([lowerGain,higherGain])?.x==0.7,"Compare added treasure rate, not resulting total or OCR order")
  precondition(MageCardPolicy.bestTreasureTarget([obs("+99% 金幣"),obs("+8% 尋寶率")])?.text=="+8% 尋寶率","Gold rate is not treasure rate")
  precondition(MageCardPolicy.bestTreasureTarget([obs("+36% 經驗值 +10% 尋寶率"),higherGain])?.x==0.7,"Do not compare experience increase as treasure")

  precondition(VisualScene.classify([obs("離線"),obs("沒有連線到伺服器就無法開始關卡。請檢查你的網路連線後再試一次。"),obs("遠征"),obs("出發"),obs("OK")]) == .offline,"Offline departure modal must outrank the underlying stage selector")
  precondition(VisualScene.classify([obs("你死了"),obs("伺服器沒有回應：你的戰利品會在你重新進入時放進你的帳號。"),obs("離開")]) == .result,"Deferred loot result still needs saving before stopping")
  precondition(VisualScene.classify([obs("Lain 空白鍵 / 點擊")]) == .dialogue)
  precondition(VisualScene.classify([obs("劇情道具！ 這次冒險的裝備 點擊或按空白鍵繼續")]) == .dialogue)
  precondition(VisualScene.classify([TextObservation(text:"失事輪 1樓 (69,31)",confidence:1,x:0.83,y:0.94,width:0.15,height:0.02),TextObservation(text:"任務 尋找哈魯",confidence:1,x:0.02,y:0.74,width:0.2,height:0.02)]) == .quest)
  precondition(VisualScene.classify([obs("失事輪 1樓 任務 尋找哈魯 升級！ 選一張卡片")]) == .picker)
  precondition(VisualScene.classify([obs("空白鍵")]) == .unknown)
  func story(_ task:String,_ floor:Int,_ x:Int,_ y:Int)->[TextObservation] {
    [TextObservation(text:"失事輪 \(floor)樓 (\(x),\(y))",confidence:1,x:0.83,y:0.94,width:0.15,height:0.02),TextObservation(text:"任務 "+task,confidence:1,x:0.02,y:0.74,width:0.2,height:0.02)]
  }
  var route=VisualStoryRoute()
  let eastDoor=route.direction(story("尋找萊恩：她的尖叫聲來自船的東邊",1,121,164))!
  precondition(eastDoor.0==0 && eastDoor.1<0,"East room needs south alignment before exiting")
  let exitDoor=route.direction(story("尋找萊恩：她的尖叫聲來自船的東邊",1,121,161))!
  precondition(exitDoor.0>0 && exitDoor.1==0,"Aligned room exit must move east")
  precondition(route.direction([obs("任務 尋找萊恩")])==nil,"No coordinate means no waypoint movement")
  let dotted=story("尋找萊恩：她的尖叫聲來自船的東邊",1,123,161).map { item in
    TextObservation(text:item.text.replacingOccurrences(of:"123,161",with:"123.161"),confidence:item.confidence,x:item.x,y:item.y,width:item.width,height:item.height)
  }
  precondition(route.direction(dotted)?.0 ?? 0 > 0,"Bracketed ship coordinates tolerate OCR comma as dot")
  let returnDoor=route.direction(story("走下樓梯前往船艙",1,164,69))!
  precondition(returnDoor.1>0,"Rescued companion returns north toward stairs")
  let north=route.direction(story("在船艙找到哈魯",2,102,80))!
  precondition(north.1>0,"Second-floor search follows the observed north passage")
  struct SewerFrame: Decodable { let observations: [TextObservation] }
  let sewerURL=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures/sewer-truncated-hud.json")
  func hostLabel(_ x: Double, _ y: Double) -> TextObservation {
    TextObservation(text: VisualLanternFestival.host, confidence: 1, x: x, y: y, width: 0.08, height: 0.03)
  }
  var crossedFountain = false
  let festivalPlaza = obs("噴泉廣場")
  precondition(VisualLanternFestival.approach([festivalPlaza,hostLabel(0.79,0.62)], crossedSouthSide:&crossedFountain) == [1])
  precondition(VisualLanternFestival.approach([festivalPlaza,hostLabel(0.79,0.91)], crossedSouthSide:&crossedFountain) == [2])
  precondition(VisualLanternFestival.approach([festivalPlaza,hostLabel(0.60,0.88)], crossedSouthSide:&crossedFountain) == [2])
  precondition(VisualLanternFestival.approach([festivalPlaza,hostLabel(0.47,0.85)], crossedSouthSide:&crossedFountain) == [13])
  let captainBelowToolbar = TextObservation(text: "遠征隊長", confidence: 1, x: 0.61, y: 0.70, width: 0.08, height: 0.03)
  var hiddenHostDetour = false
  precondition(VisualLanternFestival.approach([festivalPlaza,captainBelowToolbar], crossedSouthSide:&hiddenHostDetour) == [2])
  precondition(VisualScene.classify([festivalPlaza,obs("燈籠節"),obs("節慶扭蛋"),obs("開始遊戲")]) == .menu)
  precondition(VisualLanternFestival.isDeparture(["正常","簡單","速度","立即","累積","前往野外"].map(obs)))
  precondition(!VisualLanternFestival.isDeparture(["敵人數量","敵人傷害","前往野外"].map(obs)))
  precondition(VisualStage.recognizedName(in: "你在洛陽第1:05分鐘") == VisualLanternFestival.map)
  let forestStops = try! JSONDecoder().decode([String:[TextObservation]].self, from: Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("macos-forest-stops.json")))
  precondition(VisualSkillTooltip.isVisible(forestStops["skillTooltip"]!))
  precondition(!VisualSkillTooltip.isVisible(forestStops["deityReady"]!))
  precondition(VisualStage.isSelectionPanel(forestStops["expeditionMenu"]!))
  precondition(!VisualStage.isSelected(forestStops["expeditionMenu"]!, name: "斐揚森林"))
  let forestDeity = forestStops["deityReady"]!
  precondition(VisualScene.classify(forestDeity) == .picker)
  precondition(VisualPickerReadiness.hasReadyCandidates(forestDeity))
  precondition(VisualPickerReadiness.deityTitles(forestDeity).first?.text == "冰箭術 Deity")
  precondition(MageCardPolicy.choose(forestDeity) == "冰箭術")
  precondition(VisualScene.classify(forestDeity.filter { $0.y < 0.85 }) == .picker)
  precondition(VisualScene.classify(forestStops["deityEntering"]!) == .picker)
  precondition(!VisualPickerReadiness.hasReadyCandidates(forestStops["deityEntering"]!))
  for name in ["plazaLoading","forestLoading"] {
    let loading = forestStops[name]!
    precondition(VisualScene.classify(loading) == .unknown)
    precondition(VisualUnknownRecovery.showsLoading(loading))
  }
  let deityFrame=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("cave-deity-picker.json"))).observations
  precondition(VisualScene.classify(deityFrame) == .picker,"Maintenance update deity selector must not become an unknown loading surface")
  precondition(VisualPickerReadiness.hasReadyCandidates(deityFrame),"Observed wrapped four-card deity picker must be ready without its clipped bottom prompt")
  precondition(MageCardPolicy.choose(deityFrame)=="冰箭術","Deity selection preserves the existing ice build")
  let deityPair=[obs("選擇你的神祇"),TextObservation(text:"冰箭術 Deity",confidence:1,x:0.3,y:0.5,width:0.15,height:0.03),TextObservation(text:"雷爆術 Deity",confidence:1,x:0.55,y:0.5,width:0.15,height:0.03)]
  precondition(VisualPickerReadiness.hasReadyCandidates(deityPair),"Two eligible deity cards must not require a nonexistent third card")
  precondition(!VisualPickerReadiness.hasReadyCandidates(Array(deityPair.prefix(2))),"One animated deity title is not a ready choice")
  precondition(MageCardPolicy.choose(deityPair)=="冰箭術")
  for name in ["temple-truncated-title.json","temple-double-slash-hp.json"] {
    let frame=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent(name))).observations
    precondition(VisualScene.classify(frame) == .battle,"Temple live HUD survives observed title/HP OCR substitutions")
    precondition(VisualScene.classify(frame.filter {$0.text.range(of:#"\d{2}:\d{2}"#,options:.regularExpression)==nil}) != .battle,"Temple fallback still requires timer")
  }
  let completedStory=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("completed-story-stage-menu.json"))).observations
  precondition(VisualScene.classify(completedStory) == .menu,"A completed story panel without departure button remains a stage-selection menu")
  precondition(!VisualStage.isSelected(completedStory,name:"斐揚洞穴"),"Offscreen target stage must not inherit the visible story selection")
  let templeResume=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("temple-resume.json"))).observations
  precondition(VisualScene.classify(templeResume) == .resume,"Real temple resume modal cannot expose the lobby behind it")
  let partialPicker=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("ship-partial-picker.json"))).observations
  let completePicker=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("ship-complete-picker.json"))).observations
  precondition(!VisualPickerReadiness.hasReadyCandidates(partialPicker),"One visible card during animation must not trigger a premature choice")
  precondition(VisualPickerReadiness.hasReadyCandidates(completePicker),"Three real visible candidate titles must permit normal policy selection")
  let garbledDeck=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("ship-garbled-coordinates.json"))).observations
  precondition(VisualPosition.read(garbledDeck)==nil,"Real ship fixture has unreadable coordinate punctuation")
  precondition(VisualScene.classify(garbledDeck) == .battle,"Ship HUD must remain live without world OCR")
  precondition(VisualScene.classify(garbledDeck.filter {!$0.text.contains(":")}) != .battle,"Ship HUD fallback requires a live timer")
  let shipDialogueURL=sewerURL.deletingLastPathComponent().appendingPathComponent("ship-dialogue-ocr.json")
  let shipDialogue=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:shipDialogueURL)).observations
  precondition(VisualScene.classify(shipDialogue) == .dialogue,"Spatial space-key prompt with dialogue must tolerate 點擊 misread as 點聲")
  let shipQuestURL=sewerURL.deletingLastPathComponent().appendingPathComponent("ship-quest-ocr.json")
  let shipQuest=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:shipQuestURL)).observations
  precondition(VisualScene.classify(shipQuest) == .quest,"Quest HUD must tolerate 輪 read as 精")
  for name in ["ship-mechanism-ocr", "ship-stairs-task-ocr"] {
    let frame=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent(name+".json")))
    precondition(VisualScene.classify(frame.observations) == .quest,"Story task changes must retain quest navigation")
  }
  let storyReward=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("ship-story-reward-ocr.json")))
  precondition(VisualScene.classify(storyReward.observations) == .storyReward,"Story completion reward needs its own claim action before result")
  let shipEquipmentURL=sewerURL.deletingLastPathComponent().appendingPathComponent("ship-equipment-ocr.json")
  let shipEquipment=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:shipEquipmentURL)).observations
  precondition(VisualScene.classify(shipEquipment) == .dialogue,"Story equipment is a confirmation even when click/continue OCR is corrupted")
  let sewerHUD=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL)).observations
  precondition(VisualPosition.read(sewerHUD)==nil,"Fixture must reproduce clipped coordinate failure")
  precondition(VisualScene.classify(sewerHUD) == .battle,"Sewer HUD remains battle when coordinates are clipped")
  precondition(VisualScene.classify(sewerHUD.filter{ !$0.text.contains(":") }) != .battle,"Truncated-heading fallback needs independent timer")
  let mergedURL=sewerURL.deletingLastPathComponent().appendingPathComponent("sewer-merged-health.json")
  let mergedHUD=try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:mergedURL)).observations
  precondition(VisualHealth.fraction(mergedHUD)==nil,"Merged health must not be fabricated")
  precondition(VisualScene.classify(mergedHUD) == .battle,"Timer, chest, sewer heading and XP percentage suffice when HP slash is lost")
  precondition(VisualScene.classify(mergedHUD.filter{!$0.text.contains("%")}) == .unknown,"Missing HP and XP must not manufacture battle evidence")
  precondition(VisualScene.classify([obs("返回普隆德拉 裝備分數 職業 天賦點數")]) == .characterPanel)
  precondition(VisualScene.classify([obs("返回普隆德拉")]) == .unknown)
  precondition(VisualScene.classify([obs("暫離 沒有動作 已離開遊戲 接受 返回普隆德拉 裝備分數 職業")]) == .away)
  let payonSelection = try! JSONDecoder().decode(SewerFrame.self,from:Data(contentsOf:sewerURL.deletingLastPathComponent().appendingPathComponent("payon-stage-selected.json"))).observations
  precondition(VisualStage.isSelected(payonSelection,name:"斐揚森林"), "Observed 婓 OCR variant in right detail pane must confirm forest selection")
  precondition(!VisualStage.isSelected(payonSelection,name:"柏伊亞嵐島"), "Visible left list must not confirm a different stage")
  precondition(!VisualStage.isSelected([obs("普隆德拉原野 普隆德拉地下水道 斐揚洞穴")],name:"斐揚洞穴"), "List presence must not authorize departing to another stage")
  precondition(VisualStage.isSelected([obs("普隆德拉地下水道 MVP Golden Thief Bug"),obs("Lv 9–12 可挑戰 普隆德拉地下水道")],name:"普隆德拉地下水道"))
  precondition(VisualStage.isUnavailable([obs("斐揚洞穴 MVP Moonlight Flower 未解鎖")],name:"斐揚洞穴"))
  precondition(!VisualStage.isUnavailable([obs("普隆德拉地下水道 可挑戰"),obs("斐揚洞穴 未解鎖")],name:"普隆德拉地下水道"))
  precondition(VisualDifficulty.valid([125,105,115,105,115]))
  precondition(!VisualDifficulty.valid([400,100,100,100,100]))
  precondition(!VisualDifficulty.valid([100]))
  let difficultyLabel = TextObservation(text:"敵人數量",confidence:1,x:0.28,y:0.7,width:0.1,height:0.02)
  let difficultyValue = TextObservation(text:"125%",confidence:1,x:0.68,y:0.7,width:0.04,height:0.02)
  precondition(VisualDifficulty.row([difficultyLabel,difficultyValue],index:0)?.value == 125)
  precondition(VisualDifficulty.row([difficultyLabel],index:0) == nil)
  var sliderSearch = VisualDifficultySearch()
  let firstClick = sliderSearch.next(current:100,target:125)!
  precondition(sliderSearch.next(current:250,target:125)! < firstClick)
  for _ in 0..<12 { _ = sliderSearch.next(current:100,target:125) }
  precondition(sliderSearch.next(current:100,target:125) == nil)
  struct PickerTransition: Decodable { let observations: [TextObservation] }
  let transitionURL = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures/picker-transition-numbers.json")
  let transition = try! JSONDecoder().decode(PickerTransition.self,from:Data(contentsOf:transitionURL))
  let receiptURL = transitionURL.deletingLastPathComponent().appendingPathComponent("reward-receipt-ocr.json")
  let receipt = try! JSONDecoder().decode(PickerTransition.self,from:Data(contentsOf:receiptURL)).observations
  precondition(VisualScene.classify(receipt) == .rewardReceipt, "Reward receipt must mask the live battle HUD")
  precondition(!VisualScene.rewardReceipt.requiresChangingFrames)
  precondition(VisualScene.classify(receipt.filter { $0.text != "接受" }) != .rewardReceipt, "Do not act without a visible receipt button")
  precondition(VisualScene.classify([obs("你的上一局 接受")]) != .rewardReceipt, "Generic accept buttons are not reward receipt authorization")
  let nightHUDURL = transitionURL.deletingLastPathComponent().appendingPathComponent("night-chest-hud-ocr.json")
  let nightHUD = try! JSONDecoder().decode(PickerTransition.self,from:Data(contentsOf:nightHUDURL)).observations
  precondition(VisualScene.classify(nightHUD) == .battle, "Night chest-label OCR must not stop an active battle")
  precondition(VisualScene.classify(nightHUD.filter { $0.text != "10:16" }) == .unknown, "Chest fallback needs an independent timer")
  let wrongRegion = nightHUD.map { item in
      item.text.contains("買箱") ? TextObservation(text:item.text,confidence:item.confidence,x:0.2,y:0.4,width:item.width,height:item.height) : item
  }
  precondition(VisualScene.classify(wrongRegion) == .unknown, "Chest fallback cannot interpret modal text as the HUD")
  let difficultyURL = transitionURL.deletingLastPathComponent().appendingPathComponent("difficulty-low-confidence.json")
  let noisyDifficulty = try! JSONDecoder().decode(PickerTransition.self,from:Data(contentsOf:difficultyURL)).observations
  for i in 0..<5 { precondition(VisualDifficulty.row(noisyDifficulty,index:i)?.value == 100) }
  let missingRow = noisyDifficulty.filter { $0.text != "事件致量" }
  precondition(VisualDifficulty.row(missingRow,index:1) == nil, "A partial panel must not authorize low-confidence labels")
  let missingValue = noisyDifficulty.filter { !($0.text == "100%" && $0.y < 0.52) }
  precondition(VisualDifficulty.row(missingValue,index:1) == nil, "Every fallback row needs its own percentage")
  precondition(VisualDifficulty.row(noisyDifficulty,index:5) == nil)
  let victoryOCRURL = transitionURL.deletingLastPathComponent().appendingPathComponent("victory-banner-ocr.json")
  let victoryOCR = try! JSONDecoder().decode(PickerTransition.self,from:Data(contentsOf:victoryOCRURL)).observations
  let victoryMasks = VisualOcclusion.victoryRects(victoryOCR)
  precondition(victoryMasks.count == 1 && victoryMasks[0].contains(CGPoint(x:0.60,y:0.314)), "Runtime victory OCR mask must cover white banner glyphs")
  precondition(!victoryMasks[0].contains(CGPoint(x:0.58,y:0.486)), "Victory mask must preserve the equipment glow below it")
  let modalURL = transitionURL.deletingLastPathComponent().appendingPathComponent("difficulty-misclassified-lobby.json")
  let noisyModal = try! JSONDecoder().decode(PickerTransition.self,from:Data(contentsOf:modalURL)).observations
  precondition(VisualDifficulty.isPanel(noisyModal), "Departure execution must accept the same modal predicate as scene classification")
  precondition(VisualScene.classify(noisyModal) == .menu, "Complete difficulty modal must take precedence over its visible plaza background")

  precondition(MageCardPolicy.choose(transition.observations) == nil, "Damage numbers between chained upgrade cards must not trigger a selection")
  precondition(!VisualPickerText.isCardText("173"))
  precondition(!VisualPickerText.isCardText("T78"))
  precondition(VisualPickerText.isCardText("未知裝備 +3"))
  func stat(_ text:String,_ x:Double,_ y:Double)->TextObservation {TextObservation(text:text,confidence:1,x:x,y:y,width:0.1,height:0.02)}
  let treasureRow=[stat("尋寶率",0.2,0.3),stat("18%",0.4,0.3),stat("+300%",0.6,0.3),stat("318%",0.8,0.3),stat("170%",0.8,0.4)]
  precondition(VisualTreasureRate.read(treasureRow)==318,"Audit reads total column rather than base, increment or neighboring crit damage")
  precondition(VisualTreasureRate.read([stat("尋寶率",0.2,0.3)])==nil)
  precondition(VisualScene.classify([obs("本局素質 基礎 本局 總計 尋寶率 18%")]) == .runStats)
  let toolTime=Date(timeIntervalSince1970:100)
  func chestToken(_ text:String,_ x:Double,_ y:Double)->TextObservation { TextObservation(text:text,confidence:1,x:x,y:y,width:0.04,height:0.02) }
  let chestHeader=[obs("寶箱 選擇一件裝備")]
  let treasureToolsFrame=chestHeader+[chestToken("尋寶藥水",0.2,0.4),chestToken("專注2",0.22,0.1),chestToken("專注2",0.5,0.1),chestToken("重抽8",0.15,0.1)]
  var tools=VisualTreasureTools()
  precondition(tools.next(treasureToolsFrame,at:toolTime)?.1.x==0.22,"Focus must target the treasure column")
  precondition(tools.next(treasureToolsFrame,at:toolTime.addingTimeInterval(3))==nil,"Do not repeatedly focus an unchanged picker")
  precondition(tools.next([obs("升級！")]+Array(treasureToolsFrame.dropFirst()),at:toolTime.addingTimeInterval(4))==nil,"Chest reroll strategy must not consume skill controls")
  let junkFrame=chestHeader+[chestToken("STR 料理",0.2,0.4),chestToken("放逐4",0.27,0.1),chestToken("重抽8",0.15,0.1)]
  precondition(tools.next(junkFrame,at:toolTime.addingTimeInterval(5))?.0.hasPrefix("放逐")==true)
  let damageFrame=chestHeader+[chestToken("傷害秘藥",0.2,0.4),chestToken("放逐3",0.27,0.1),chestToken("重抽8",0.15,0.1)]
  precondition(tools.next(damageFrame,at:toolTime.addingTimeInterval(8))?.0.contains("单张重抽")==true,"Keep damage in the pool; reroll its chest slot instead of banishing it")
  precondition(tools.next(damageFrame,at:toolTime.addingTimeInterval(11))==nil,"An unchanged/disabled reroll must fall through to normal selection")
  precondition(VisualScene.classify([obs("本局素質 基礎 本局 總計 HP MATK 遊戲已暫停 斐揚洞穴")]) == .runStats,"Stats panel must be recognized before the treasure row is scrolled into view")
  func hp(_ s: String) -> TextObservation { TextObservation(text:s,confidence:1,x:0.2,y:0.91,width:0.04,height:0.02) }
  let cases: [(String, VisualScene)] = [("EXP 寶箱 暫停 繼續", .paused), ("EXP 寶箱 你死了 返回角色", .result), ("EXP 寶箱 選一張卡", .picker), ("EXP 寶箱 01:24", .battle), ("遠征 出發", .menu)]
  for (s, scene) in cases { precondition(VisualScene.classify([obs(s)]) == scene, s) }
  precondition(MageCardPolicy.choose([hp("10 / 100"), obs("火箭術 護甲")]) == "護甲")
  precondition(MageCardPolicy.choose([hp("80 / 100"), obs("火箭術 護甲")]) == "火箭術")
  let split = TextObservation(text: "（212,200）", confidence: 0.5, x: 0.9, y: 0.94, width: 0.06, height: 0.02)
  precondition(VisualPosition.read([obs("普隆德拉原野"), split]) == "(212,200)")
  precondition(VisualPosition.read([obs("(212,200)")]) == nil)
  let missingBracket = TextObservation(text: "227,200）", confidence: 0.5, x: 0.9, y: 0.94, width: 0.06, height: 0.02)
  precondition(VisualPosition.read([missingBracket]) == "(227,200)")
  precondition(VisualScene.classify([obs("遠征 出發 中文頻道 現在不要")]) == .notice)
  precondition(VisualScene.classify([obs("遠征 出發 選擇大廳 單人大廳")]) == .lobby)
  precondition(VisualScene.classify([obs("寶箱 選擇一件裝備")]) == .picker)
  precondition(VisualScene.classify([obs("通關成功 返回角色")]) == .result)
  precondition(MageCardPolicy.choose([hp("82 / 82"), obs("火焰之壁 火箭術")]) == "火箭術")
  precondition(MageCardPolicy.choose([hp("82 / 82"), obs("尋寶 護甲")]) == "護甲")
  precondition(MageCardPolicy.choose([hp("82 / 82"),obs("尋寶 INT")],favorTreasure:true)=="尋寶")
  precondition(MageCardPolicy.choose([hp("82 / 82"),obs("尋寶率 +20%"),obs("金幣 +15%"),obs("拾取範圍 +10%")],favorTreasure:true)=="尋寶")
  precondition(MageCardPolicy.choose([hp("82 / 82"),obs("掉寶率 +25%"),obs("護甲"),obs("生命")],needsArmor:true,needsVitality:true,favorTreasure:true)=="掉寶率")
  precondition(MageCardPolicy.choose([hp("10 / 100"),obs("尋寶 護甲")],favorTreasure:true)=="護甲")
  precondition(MageCardPolicy.choose([hp("82 / 82"),obs("尋寶 護甲")],needsArmor:true,favorTreasure:true)=="尋寶")
  precondition(MageCardPolicy.choose([hp("82 / 82"), obs("火箭術 冰箭術")]) == "冰箭術")
  precondition(VisualScene.classify([obs("噴泉廣場 未完成的一局 捨棄 繼續")]) == .resume)
  let header = TextObservation(text: "Lv 3 +3% 傷害 詠唱", confidence:1, x:0.4, y:0.86, width:0.2, height:0.02)
  precondition(MageCardPolicy.choose([header, obs("火焰之壁")]) == "火焰之壁")
  precondition(MageCardPolicy.choose([header]) == nil)
  precondition(MageCardPolicy.choose([hp("27/83"),obs("貪婪藥水 +10% 金幣"),obs("爆擊秘藥 +1% 爆擊"),obs("VIT 料理 +3 VIT")]) == "VIT")
  let unknown = TextObservation(text:"稀有 新裝備",confidence:1,x:0.7,y:0.6,width:0.1,height:0.02)
  precondition(MageCardPolicy.choose([header,unknown]) == "稀有 新裝備")
  func money(_ text: String, _ x: Double) -> TextObservation {
   TextObservation(text:text,confidence:1,x:x,y:0.91,width:0.12,height:0.02)
  }
  precondition(VisualWallet.read([money("120 z 寶箱 30 z",0.49)]) == [120,30])
  precondition(VisualWallet.read([money("寶箱 30z",0.55)]) == [])
  precondition(VisualWallet.read([money("84z",0.49),money("寶箱 57z",0.55)]) == [84,57])
  let confusedCurrency = [money("4&870z",0.476),money("寶箱 1542",0.543)]
  precondition(VisualWallet.read(confusedCurrency) == [])
  precondition(VisualWallet.read(confusedCurrency,knownChestPrice:154) == [870,154])
  precondition(VisualWallet.read(confusedCurrency,knownChestPrice:119) == [])
  precondition(VisualWallet.read([money("寶箱 1542",0.543)],knownChestPrice:154) == [])
  precondition(VisualWallet.read([money("870z",0.476),money("寶箱 1932",0.543)],knownChestPrice:154) == [])

  func card(_ text: String, _ x: Double) -> TextObservation {
   TextObservation(text:text,confidence:1,x:x,y:0.5,width:0.15,height:0.1)
  }
  let earlySlots = card("技能 1/4",0.45)
  precondition(MageCardPolicy.choose([earlySlots,card("火箭術",0.2),card("雷爆術",0.7)]) == "雷爆術", "Early area clearing outranks a new secondary bolt")
  precondition(MageCardPolicy.choose([earlySlots,card("冰箭術",0.2),card("雷爆術",0.7)]) == "冰箭術", "Ice remains the core skill")
  precondition(MageCardPolicy.choose([earlySlots,card("火箭術",0.2),card("雷爆術 Lv 2",0.7)]) == "火箭術", "Area upgrades must not masquerade as a new area skill")
  precondition(MageCardPolicy.choose([card("技能 3/4",0.45),card("火箭術",0.2),card("雷爆術",0.7)]) == "火箭術", "Early clearing preference must not override later slot completion")
  precondition(MageCardPolicy.choose([hp("10/83"),earlySlots,card("護甲 +2",0.2),card("雷爆術",0.7)]) == "護甲", "Emergency survival still takes priority")
  precondition(MageCardPolicy.choose([card("雷擊術",0.2),card("冰箭術 Lv 2 冰凍機率8%",0.7)]) == "雷擊術")
  precondition(MageCardPolicy.choose([card("雷擊術 Lv 2",0.2),card("冰箭術 Lv 2",0.7)]) == "冰箭術")
  precondition(MageCardPolicy.choose([card("傷害祝福 +18% 傷害",0.2),card("冷卻藥水 +10.5 冷卻縮減",0.7)]) == "冷卻")
  precondition(MageCardPolicy.choose([hp("93/101"),card("VIT 料理 +7 VIT",0.2),card("冷卻藥水 +12 冷卻縮減",0.45),card("記憶之神 +5 DEX +5 詠唱速度",0.7)]) == "詠唱")
  precondition(MageCardPolicy.choose([hp("90/100"),card("護甲 +2",0.2),card("傷害 +18%",0.7)]) == "傷害")
  precondition(MageCardPolicy.choose([hp("20/100"),card("護甲 +2",0.2),card("傷害 +18%",0.7)]) == "護甲")
  precondition(MageCardPolicy.choose([card("技能 1/4",0.4),card("護甲 +2",0.2),card("傷害 +18%",0.7)]) == "傷害", "Skill-slot fraction must not masquerade as low HP")
  precondition(VisualScene.classify([obs("EXP 寶箱 勝利！你有15秒拾取戰利品")]) == .battle)
  precondition(VisualScene.classify([obs("你存活下來了！本局傷害 返回角色")]) == .result)
  precondition(!VisualStage.pronteraSelected([obs("普隆德拉原野 已通關 普隆德拉地下水道 可挑戰 Golden Thief Bug 出發")]), "A cleared stage in the list is not the active stage")
  precondition(VisualStage.pronteraSelected([obs("普隆德拉原野 已通關 普隆德拉南方 MVP Mastering 出發")]))
  precondition(VisualStage.pronteraSelected([obs("Eclipse Toad Mastering 出發")]))
  precondition(MageCardPolicy.choose([hp("90/100"),card("護甲 +2",0.2),card("傷害 +18%",0.7)],needsArmor:true) == "護甲", "Establish armor once before offense")
  precondition(MageCardPolicy.choose([hp("90/100"),card("VIT +3",0.2),card("冷卻 +12",0.7)],needsVitality:true) == "VIT", "Establish a health/recovery foundation once")
  precondition(MageCardPolicy.choose([hp("90/100"),card("護甲 +2",0.2),card("冷卻 +12",0.7)],needsArmor:false,needsVitality:false) == "冷卻", "Do not keep stacking defense after the foundation")
  precondition(VisualBoss.isPresent([obs("頭目 蛙王")]))
  precondition(VisualBoss.isPresent([obs("MVP"),obs("波利之王")]), "Final boss must enable hazard perception")
  precondition(!VisualBoss.isPresent([obs("EXP 寶箱 一大群怪物包圍了你！")]))
  struct Frame: Decodable { let observations: [TextObservation] }
  let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures/mvp-spawn.json")
  let finalBoss = try! JSONDecoder().decode(Frame.self, from: Data(contentsOf: fixture))
  precondition(VisualScene.classify(finalBoss.observations) == .battle && VisualBoss.isPresent(finalBoss.observations), "Real MVP frame must reach boss-aware perception")
  precondition(VisualVictory.isLootPhase([obs("勝利！你有15 秒拾取戰利品")]))
  precondition(!VisualVictory.isLootPhase([obs("MVP 波利之王 出現了")]))
  precondition(!VisualVictory.isLootPhase([obs("你存活下來了！獲得的戰利品 返回角色")]))
  precondition(MageCardPolicy.choose([card("冰凍術 詠唱 1.8 s 不造成傷害：純控場",0.2),card("火狩 環繞",0.45),card("攻擊 +20% 傷害",0.7)]) == "傷害")
  precondition(!MageCardPolicy.optionMatches("(Frost Diver) 單體 詠唱 1.8 s",keyword:"詠唱"))
  precondition(!MageCardPolicy.optionMatches("不造成傷害：純控場",keyword:"傷害"))
  precondition(MageCardPolicy.optionMatches("詠唱秘藥 +6 詠唱速度",keyword:"詠唱"))
  let plaza = [obs("切換角色"),obs("寵物管理員"),obs("事蹟記錄者")]
  let captain = TextObservation(text:"遠征隊長",confidence:1,x:0.85,y:0.7,width:0.08,height:0.03)
  precondition(VisualScene.classify(plaza) == .lobby, "Off-center plaza does not require captain interaction prompt")
  precondition(VisualLobby.heading(plaza+[captain]) == [2,13], "Walk toward captain at the upper right")
  let west = TextObservation(text:"遠征隊長",confidence:1,x:0.1,y:0.45,width:0.08,height:0.03)
  precondition(VisualLobby.heading(plaza+[west]) == [0,1])
  precondition(VisualLobby.heading(plaza) == nil, "Missing captain must never invent a heading")
  let wuyingCaptain = TextObservation(text:"還征隊長",confidence:1,x:0.6206869565217392,y:0.5356564019448946,width:0.050543478260869565,height:0.02025931928687196)
  precondition(VisualLobby.heading(plaza+[wuyingCaptain]) == [2], "Observed Windows captain typo must still navigate right")
  precondition(VisualLobby.heading([wuyingCaptain]) == nil, "Captain alias alone cannot authorize plaza navigation")
  precondition(VisualLobby.heading(plaza+[wuyingCaptain,obs("返回普隆德拉")]) == nil, "Alias cannot navigate behind a character panel")
  precondition(!VisualLobby.isCaptainLabel("還征隊長任務"), "Do not fuzzy-match unrelated text")
  precondition(!VisualLobby.isPlaza(plaza+[obs("返回普隆德拉")]), "Do not walk behind character panels")
  let keycapPlaza=try! JSONDecoder().decode(AuditFrame.self,from:Data(contentsOf:URL(fileURLWithPath:"test/fixtures/windows-plaza-space-keycap.json"))).observations
  precondition(VisualScene.classify(keycapPlaza) == .lobby)
  precondition(VisualLobby.interactionTarget(keycapPlaza)?.text == "空格", "Actual surviving keycap must open the captain interaction")
  precondition(VisualLobby.interactionTarget(keycapPlaza.filter {!$0.text.contains("噴泉廣場")}) == nil)
  precondition(VisualLobby.interactionTarget(keycapPlaza.filter {$0.text != "空格"}) == nil)
  precondition(VisualLobby.interactionTarget(keycapPlaza+[obs("返回普隆德拉")]) == nil)
  let misplacedKeycap=keycapPlaza.map { $0.text == "空格" ? TextObservation(text:$0.text,confidence:1,x:0.1,y:0.5,width:$0.width,height:$0.height) : $0 }
  precondition(VisualLobby.interactionTarget(misplacedKeycap) == nil,"Space text elsewhere must not trigger a plaza click")
  precondition(VisualScene.classify([obs("角色選擇 巧巧冒險家")]) == .title)
  precondition(VisualScene.classify(plaza+[obs("遠征 出發")]) == .menu, "Menu takes priority over plaza behind it")
  precondition(VisualScene.battle.requiresChangingFrames)
  for scene: VisualScene in [.title, .lobby, .picker, .result, .menu, .paused, .notice, .resume, .unknown] {
    precondition(!scene.requiresChangingFrames, "Static screens must permit bounded action retries: \(scene)")
  }
  let smallHUD = [obs("£0"), obs("00:11"), obs("寶箱 30z"), TextObservation(text:"普隆德拉原野（198,198）",confidence:1,x:0.8,y:0.9,width:0.15,height:0.03)]
  precondition(VisualScene.classify(smallHUD) == .battle, "Corrupt EXP must not hide live battle")
  precondition(VisualScene.classify(smallHUD + [obs("選一張卡")]) == .picker)
  precondition(VisualScene.classify(smallHUD + [obs("你死了 返回角色")]) == .result)
  precondition(VisualScene.classify([obs("寶箱 30z"), obs("00:11")]) != .battle)
  precondition(VisualScene.classify(plaza + [obs("雞度 敵人數量 敵人傷害 戰利品×1 前征野外")]) == .menu, "Difficulty dialog must mask plaza even with corrupt title/button OCR")
  let banner = [TextObservation(text:"GMT+8 下午07:45",confidence:1,x:0.3,y:0.63,width:0.2,height:0.03), TextObservation(text:"0.7.7 update. Maintenance will take about 50 minutes.",confidence:1,x:0.33,y:0.60,width:0.4,height:0.03)]
  precondition(MageCardPolicy.choose(banner) == nil, "Closing picker with only maintenance banner must not select another card")
  let occlusion = VisualOcclusion.announcementRects(banner)
  precondition(occlusion.count == 1 && occlusion[0].contains(CGPoint(x:0.5,y:0.38)))
  precondition(VisualOcclusion.announcementRects([obs("冰箭術")]).isEmpty)
  precondition(VisualScene.classify([obs("遾征 普隆德拉原野 頭目 可挑戰 出發")]) == .menu, "Stage detail survives corrupted expedition heading")
  precondition(VisualScene.classify([obs("普隆德拉在等著你 維護中 再檢查一次")]) == .maintenance)
  precondition(VisualScene.classify([obs("EXP 寶箱 01:23 GMT+8 進行維護 Maintenance will take about 50 minutes.")]) == .battle)
  precondition(!VisualScene.maintenance.requiresChangingFrames)
  precondition(VisualStage.recognizedName(in:"你在 失事輪 第 0:24 分鐘離開了一局") == "失事輪")
  precondition(VisualStage.recognizedName(in:"失事精甲板（97,114）") == "失事輪")
  precondition(VisualStage.recognizedName(in:"普隆德拉地下水道 (100,100)") == "普隆德拉地下水道")
  precondition(VisualStage.recognizedName(in:"未完成的一局 要繼續嗎") == nil)
  precondition(VisualStage.recognizedName(in:"你在斐揚洞究第2:10分鐘（Lv14）離開了一局。雙促那裡繼續") == "斐揚洞穴")
  precondition(VisualStage.recognizedName(in:"你在斐揚森林第2:10分鐘離開了一局") == "斐揚森林")
  precondition(VisualStage.recognizedName(in:"柏伊亞嵐神殿 (155,161)") == "柏伊亞嵐島")
  precondition(VisualScene.classify([obs("未完成的一局"),obs("你在柏伊亞嵐島第0:10分鐘"),obs("繼紙"),obs("與隊長交談")]) == .resume,"Resume modal masks lobby even with observed OCR button typo")
  precondition(VisualResume.isContinueButton("繼紙"))
  precondition(VisualResume.isContinueButton("繼續"))
  precondition(!VisualResume.isContinueButton("離開了一局。要從那裡繼續嗎？"))
  precondition(!VisualResume.isContinueButton("捨棄"))
  let dashResume=try! JSONDecoder().decode(AuditFrame.self,from:Data(contentsOf:URL(fileURLWithPath:"test/fixtures/windows-resume-dash-heading.json"))).observations
  precondition(VisualScene.classify(dashResume) == .resume,"Actual Wuying dash heading must mask the plaza")
  precondition(VisualScene.classify(dashResume.filter { !$0.text.contains("離開了一局") }) != .resume,"Damaged heading alone must not authorize resume")
  precondition(VisualScene.classify(dashResume.filter { !$0.text.contains("未完成的") }) != .resume,"Body and continue without heading cannot authorize resume")
  precondition(VisualScene.classify(dashResume.map { $0.text.contains("未完成的") ? TextObservation(text:$0.text,confidence:1,x:0.8,y:0.9,width:$0.width,height:$0.height) : $0 }) != .resume,"Chat text outside modal cannot become a resume heading")
  precondition(VisualScene.classify(plaza + [obs("未完成的一局 這局已經結束 戰利品會放進你的帳號"),obs("OK")]) == .expiredRun)
  precondition(!VisualScene.expiredRun.requiresChangingFrames)
  precondition(VisualHealth.fraction([hp("20 / 82")]) == 20.0/82.0)
  precondition(VisualHealth.fraction([hp("82 / 82")]) == 1)
  precondition(VisualHealth.fraction([hp("0 / 0")]) == nil)
  precondition(VisualHealth.fraction([obs("技能 1/4")]) == nil)
  precondition(VisualScene.classify([obs("暫離 你已5分鐘沒有動作，已離開遊戲 接受 開始遊戲")]) == .away)
  precondition(VisualScene.classify([obs("接受 開始遊戲")]) == .title, "Generic acceptance text must not authorize dismissing an unknown dialog")
  precondition(VisualScene.classify([obs("伺服器已滿 目前有20,000名玩家 你正在排隊 一有空位就會自動進入")]) == .queue)
  precondition(!VisualScene.queue.requiresChangingFrames)
  precondition(BrowserNavigation.route(URL(string:"about:blank")!,userLink:false) == .embedded)
  precondition(BrowserNavigation.route(URL(string:"about:srcdoc")!,userLink:false) == .embedded)
  precondition(BrowserNavigation.route(URL(string:"blob:https://ro-survivors.com/example")!,userLink:false) == .embedded)
  precondition(BrowserNavigation.route(URL(string:"mailto:hello@example.com")!,userLink:false) == .cancel)
  precondition(BrowserNavigation.route(URL(string:"mailto:hello@example.com")!,userLink:true) == .external)
  precondition(BrowserNavigation.route(URL(string:"unhandled:example")!,userLink:false) == .cancel)
  precondition(!BrowserNavigation.replaceGameWithPopup(URL(string:"about:blank")!))
  precondition(BrowserNavigation.replaceGameWithPopup(URL(string:"https://ro-survivors.com/")!))
  precondition(VisualScene.classify([obs("伺服器已滿"),obs("目前有20,000名玩家，你正在"),obs("排隊：一有空位就會自動進入。")]) == .queue)
  func damage(_ text: String, _ confidence: Float = 0.3, _ y: Double = 0.55) -> TextObservation {
   TextObservation(text:text,confidence:confidence,x:0.548,y:y,width:0.0945,height:0.0827)
  }
  let damageMask = VisualOcclusion.damageNumberRects([damage("19T")])
  precondition(damageMask.count == 1 && damageMask[0].contains(CGPoint(x:0.59,y:0.4)))
  precondition(VisualOcclusion.damageNumberRects([damage("115 21",1)]).count == 1)
  precondition(VisualOcclusion.damageNumberRects([damage("19T",1)]).isEmpty)
  precondition(VisualOcclusion.damageNumberRects([damage("Lv19"),damage("冰箭術"),damage("al"),damage("T1")]).isEmpty)
  precondition(VisualOcclusion.damageNumberRects([damage("123",1,0.91)]).isEmpty)
  var healthState = VisualHealthState()
  healthState.observe(VisualHealth.fraction([hp("16/84")]))
  precondition(healthState.critical)
  healthState.observe(VisualHealth.fraction([hp("0184")]))
  precondition(healthState.critical, "Missing slash must not imply healing or resume loot priority")
  healthState.observe(0.8)
  precondition(!healthState.critical)
  healthState = VisualHealthState()
  precondition(!healthState.critical, "A new run must not inherit previous low health")
  precondition(VisualHealth.fraction([hp("21 84")]) == 0.25)
  precondition(VisualHealth.fraction([hp("84 84")]) == 1)
  precondition(VisualHealth.fraction([hp("0184")]) == nil)
  precondition(VisualHealth.fraction([hp("85 84")]) == nil)
  precondition(VisualHealth.fraction([TextObservation(text:"21 84",confidence:1,x:0.2,y:0.87,width:0.04,height:0.02)]) == nil)
  healthState.observe(VisualHealth.fraction([hp("21 84")]))
  precondition(healthState.critical, "The observed missing-slash reading must initiate low-health caution")
  precondition(VisualResume.waitsForTransition(scene:.lobby,elapsed:1),"Transient captain UI immediately after resume must not open expedition over battle")
  precondition(VisualResume.waitsForTransition(scene:.menu,elapsed:2))
  precondition(!VisualResume.waitsForTransition(scene:.battle,elapsed:1))
  precondition(!VisualResume.waitsForTransition(scene:.picker,elapsed:1))
  precondition(!VisualResume.waitsForTransition(scene:.offline,elapsed:1))
  precondition(VisualResume.waitsForTransition(scene:.lobby,elapsed:6),"Observed resume can retain a stale lobby for six seconds")
  precondition(!VisualResume.waitsForTransition(scene:.lobby,elapsed:10),"A failed transition must eventually permit normal recovery")
  precondition(VisualResume.originAfterPrompt(current:"fresh",resultSaved:true) == "fresh", "Post-result stale resume prompt must not lose a completed fresh run")
  precondition(VisualResume.originAfterPrompt(current:"fresh",resultSaved:false) == "fresh", "Reconnecting this flow's own fresh run preserves its origin")
  precondition(VisualResume.originAfterPrompt(current:"unknown",resultSaved:false) == "resumed", "A genuinely pre-existing run is still not counted as fresh")
  print("139 visual classification/card/navigation policy checks passed")
 }
}
