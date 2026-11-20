import Foundation
@main struct Checks {
 static func main() {
  func obs(_ s: String) -> TextObservation { TextObservation(text:s, confidence:1, x:0, y:0, width:1, height:1) }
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
  func card(_ text: String, _ x: Double) -> TextObservation {
   TextObservation(text:text,confidence:1,x:x,y:0.5,width:0.15,height:0.1)
  }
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
  precondition(!VisualLobby.isPlaza(plaza+[obs("返回普隆德拉")]), "Do not walk behind character panels")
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
  print("80 visual classification/card policy checks passed")
 }
}
