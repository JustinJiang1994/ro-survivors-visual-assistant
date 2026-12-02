import Foundation
import Vision

struct TextObservation: Codable {
    let text: String
    let confidence: Float
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

enum VisualScene: String, Codable {
    case dialogue, quest, storyReward, title, characterPanel, lobby, battle, picker, result, menu, paused, notice, resume, expiredRun, rewardReceipt, away, queue, maintenance, offline, runStats, unknown

    // Menus legitimately remain pixel-identical until an input succeeds.
    // Their bounded action retries own recovery; only live combat needs animation.
    var requiresChangingFrames: Bool { self == .battle || self == .quest }

    static func classify(_ observations: [TextObservation]) -> VisualScene {
        let text = observations.map(\.text).joined(separator: " ").lowercased()
        let compact = text.filter { !$0.isWhitespace }
        // A scheduled banner during play is not an outage. Require the actual
        // maintenance-page state and its visible retry control together.
        if text.contains("維護中") && text.contains("再檢查一次") { return .maintenance }
        if compact.contains("本局素質") && ((compact.contains("總計") && compact.contains("基礎")) || compact.contains("遊戲已暫停")) { return .runStats }
        if compact.contains("離線") && compact.contains("沒有連線到伺服器就無法開始關卡") { return .offline }
        if compact.contains("伺服器已滿") && compact.contains("正在排隊") { return .queue }
        if compact.contains("你的上一局") && compact.contains("這局結束時無法領取") && compact.contains("已經放進你的帳號") && observations.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == "接受" }) { return .rewardReceipt }
        if text.contains("暫離") && text.contains("沒有動作") && text.contains("已離開遊戲") && text.contains("接受") { return .away }
        if VisualResume.hasHeading(observations) && compact.contains("這局已經結束") && observations.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "OK" }) { return .expiredRun }
        if VisualResume.hasHeading(observations) && (text.contains("繼續") || observations.contains(where: {VisualResume.isContinueButton($0.text)})) { return .resume }
        if text.contains("中文頻道") && text.contains("現在不要") { return .notice }
        if text.contains("選擇大廳") && text.contains("單人大廳") { return .lobby }
        if (text.contains("暫停") || text.contains("暂停")) && (text.contains("繼續") || text.contains("继续")) { return .paused }
        // Wuying full-frame OCR can omit the Continue button. The two
        // independently positioned pause-menu labels still require stopping.
        if observations.contains(where: {
            $0.text == "暫停" && $0.x > 0.30 && $0.x < 0.55 && $0.y > 0.55 && $0.y < 0.70 && $0.height < 0.05
        }), observations.contains(where: {
            $0.text == "離開到選單" && $0.x > 0.35 && $0.x < 0.60 && $0.y > 0.30 && $0.y < 0.50 && $0.height < 0.05
        }) { return .paused }
        if text.contains("你死了") || text.contains("返回角色") || text.contains("通關成功") || text.contains("你存活下來了") { return .result }
        if VisualPickerReadiness.isDeityPicker(observations) { return .picker }
        // Wuying OCR reads the upgrade heading with spaces and ASCII punctuation.
        // Require its actual top-center location and all three ready card columns.
        if observations.contains(where: {
            ["升級!", "升级!"].contains($0.text.filter { !$0.isWhitespace }) &&
            $0.x > 0.35 && $0.x < 0.60 && $0.y > 0.85 && $0.height < 0.08
        }) && VisualPickerReadiness.hasReadyCandidates(observations) { return .picker }
        if text.contains("選擇技能") || text.contains("选择技能") || text.contains("選一張卡") || text.contains("選擇一件裝備") || text.contains("升級！") { return .picker }
        if compact.contains("獎勵") && compact.contains("劇情通關") && compact.contains("完成後") {return .storyReward}
        // Cinematic and fixed story equipment confirmations are not card picks.
        if compact.contains("劇情道具") && compact.contains("冒險的裝備") && compact.contains("空白鍵") {return .dialogue}
        let dialoguePrompt=observations.contains {$0.x>0.70 && $0.y>0.10 && $0.y<0.18 && $0.text.contains("空白鍵")}
        let dialogueBody=observations.contains {$0.x>0.22 && $0.x<0.35 && $0.y>0.18 && $0.y<0.27 && $0.text.count>8}
        if (compact.contains("空白鍵") && (compact.contains("點擊") || compact.contains("繼續"))) || (dialoguePrompt && dialogueBody) { return .dialogue }
        if observations.contains(where: {$0.x<0.25 && $0.y>0.60 && $0.y<0.85 && $0.text.contains("任務")}),
           observations.contains(where: {$0.x>0.8 && $0.y>0.9 && $0.text.contains("失")}) { return .quest }
        if VisualLanternFestival.isPanel(observations) || VisualStage.isSelectionPanel(observations) || text.contains("難度") || text.contains("前往野外") || text.contains("遠征") && text.contains("出發") || (text.contains("敵人數量") && text.contains("敵人傷害") && text.contains("戰利品")) || (text.contains("出發") && text.contains("普隆德拉原野") && text.contains("頭目") && text.contains("可挑戰")) { return .menu }
        if compact.contains("返回普隆德拉") && compact.contains("裝備分數") && (compact.contains("職業") || compact.contains("天賦點數")) { return .characterPanel }
        // The modal can lose its title and one glyph per label to OCR.
        // Its verified five-row structure still masks the plaza behind it.
        if VisualDifficulty.isPanel(observations) { return .menu }
        if VisualLobby.isPlaza(observations) { return .lobby }
        // Windows zh-Hant OCR inserts spaces around the timer colon and can
        // lose 寶 in the chest label. Require three independently positioned
        // live HUD landmarks; do not repair arbitrary menu text into combat.
        let spacedTimer = observations.contains {
            $0.x > 0.30 && $0.x < 0.60 && $0.y > 0.90 && $0.height < 0.06 &&
            $0.text.range(of: #"\b\d{2}\s*:\s*\d{2}\b"#, options: .regularExpression) != nil
        }
        let experienceHUD = observations.contains {
            $0.x < 0.25 && $0.y > 0.85 && $0.y < 0.91 && $0.height < 0.04 &&
            $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "exp"
        }
        if spacedTimer && experienceHUD && VisualPosition.read(observations) != nil { return .battle }
        // Night/fog OCR repeatedly reads the HUD's 寶 as 買 or 實.
        // Restrict this repair to the fixed chest-price label, then still
        // require an independent timer and world coordinate below.
        let chestHUD = text.contains("寶箱") || observations.contains {
            $0.x > 0.49 && $0.x < 0.65 && $0.y > 0.8 && $0.height < 0.06 &&
            $0.text.range(of: #"[買實]箱\s*[0-9]+"#, options: .regularExpression) != nil
        }
        if text.contains("exp") && (text.contains("寶箱") || text.contains("00:") || text.contains("本局傷害")) { return .battle }
        // Small-window OCR can read EXP as £0. Require independent live HUD
        // landmarks rather than a single fragile Latin label.
        if chestHUD,
           text.range(of: #"\b\d{2}:\d{2}\b"#, options: .regularExpression) != nil,
           VisualPosition.read(observations) != nil { return .battle }
        // Long titles truncate coordinates; HP's slash can also become 7.
        // Use independent HUD landmarks without fabricating missing digits.
        let sewerHealth = observations.contains { $0.x>0.1 && $0.x<0.35 && $0.y>0.89 && $0.y<0.94 && $0.text.range(of:#"\d+\s*[/ ]+\s*\d+"#,options:.regularExpression) != nil }
        let sewerProgress = observations.contains { $0.x<0.4 && $0.y>0.85 && $0.text.range(of:#"\d+(?:\.\d+)?%"#,options:.regularExpression) != nil }
        // Ship navigation uses a rendered minimap marker, so garbled world
        // coordinate punctuation must not suspend movement during live combat.
        if sewerHealth || sewerProgress,
           observations.contains(where: {$0.x>0.8 && $0.y>0.9 && $0.text.contains("甲板") || ($0.x>0.8 && $0.y>0.9 && $0.text.contains("神"))}),
           observations.contains(where: {$0.x>0.4 && $0.x<0.6 && $0.y>0.9 && $0.text.range(of:#"\d{2}:\d{2}"#,options:.regularExpression) != nil}) {return .battle}
        if chestHUD, sewerHealth || sewerProgress,
           observations.contains(where: {$0.x>0.8 && $0.y>0.9 && $0.text.contains("地下水道")}),
           observations.contains(where: {$0.x>0.4 && $0.x<0.6 && $0.y>0.9 && $0.text.range(of:#"\d{2}:\d{2}"#,options:.regularExpression) != nil}) {return .battle}
        if text.contains("角色選擇") || text.contains("遊玩次數") || text.contains("普隆德拉在等著你") || text.contains("開始遊戲") || text.contains("建立帳號") { return .title }
        return .unknown
    }
}

enum BrowserNavigation {
    enum Route { case embedded, external, cancel }
    static func route(_ url: URL, userLink: Bool) -> Route {
        switch url.scheme?.lowercased() {
        case "http", "https", "blob", "data": return .embedded
        case "about":
            return ["blank", "srcdoc"].contains(url.path.lowercased()) ? .embedded : .cancel
        case "mailto", "tel": return userLink ? .external : .cancel
        default: return .cancel
        }
    }
    static func replaceGameWithPopup(_ url: URL) -> Bool {
        ["https", "http"].contains(url.scheme?.lowercased() ?? "")
    }
}

enum VisualResume {
    static func hasHeading(_ observations: [TextObservation]) -> Bool {
        if observations.contains(where: { $0.text.filter { !$0.isWhitespace }.contains("未完成的一局") }) { return true }
        // Wuying 1fc8bd6 frame-1796031665876-29: 一 becomes an ASCII
        // dash with whitespace. Only accept the exact modal heading in its
        // observed location, with independent explanatory body text.
        return observations.contains {
            $0.text.filter { !$0.isWhitespace } == "未完成的-局" &&
            $0.confidence >= 0.4 && $0.x > 0.25 && $0.x < 0.4 &&
            $0.y > 0.55 && $0.y < 0.65 && $0.width < 0.15 && $0.height < 0.05
        } && observations.contains {
            let body = $0.text.filter { !$0.isWhitespace }
            return $0.x > 0.25 && $0.x < 0.4 && $0.y > 0.45 && $0.y < 0.57 &&
                (body.contains("離開了一局") || body.contains("這局已經結束"))
        }
    }
    static func waitsForTransition(scene: VisualScene, elapsed: TimeInterval) -> Bool {
        elapsed>=0 && elapsed<10 && [.resume,.lobby,.menu,.title,.unknown].contains(scene)
    }

    static func originAfterPrompt(current: String, resultSaved: Bool) -> String {
        // A stale resume prompt after saving a fresh result cannot rewrite
        // that run's identity before the lobby counts its completion.
        if current == "fresh" || resultSaved { return current }
        return "resumed"
    }
    static func isContinueButton(_ text: String) -> Bool {
        // Observed title-sized OCR substitution on the actual resume modal.
        // Keep exact button labels; never match the explanatory question.
        ["繼續", "繼紙"].contains(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

struct VisualHealthState {
    private(set) var critical = false
    mutating func observe(_ fraction: Double?) {
        // Missing OCR is not evidence of healing. Only a reliable reading can
        // clear the low-health state; a fresh run resets this value explicitly.
        guard let fraction, fraction >= 0, fraction <= 1 else { return }
        critical = fraction < 0.4
    }
}

enum VisualHealth {
    static func fraction(_ observations: [TextObservation]) -> Double? {
        for item in observations where item.x < 0.4 && item.y > 0.85 {
            var text = item.text
            // Real HUD frames read 21/84 and 84/84 as "21 84" and "84 84".
            // Only repair a complete two-number reading in the fixed HP label;
            // XP, levels, coordinates and merged digits remain ineligible.
            if item.x >= 0.18 && item.x <= 0.25 && item.y >= 0.89 && item.y <= 0.93 &&
                item.width < 0.12 && item.height < 0.04 &&
                text.range(of:#"^\s*[0-9]+\s+(?:V\s+)?[0-9]+\s*$"#,options:.regularExpression) != nil {
                text = text.split(whereSeparator: { $0.isWhitespace }).filter { $0 != "V" }.joined(separator:"/")
            }
            guard let range = text.range(of:#"\d+\s*/\s*\d+"#,options:.regularExpression) else { continue }
            let values = text[range].split(separator:"/").compactMap { Double($0.trimmingCharacters(in:.whitespaces)) }
            if values.count == 2 && values[1] > 0 && values[0] <= values[1] { return values[0]/values[1] }
        }
        return nil
    }
}

enum VisualLobby {
    static func interactionTarget(_ observations: [TextObservation]) -> TextObservation? {
        guard isPlaza(observations) else { return nil }
        if let label = observations.first(where: { $0.confidence >= 0.4 && $0.text.contains("與隊長交談") }) { return label }
        // Wuying f503922 frame 359: the blue button's caption is absent,
        // but its visible 空格 keycap survives at x=.534, y=.089.
        // Require the independently observed plaza header and the small keycap
        // inside this button; unrelated space prompts must not authorize a click.
        guard observations.contains(where: { $0.confidence >= 0.4 && $0.text.contains("噴泉廣場") && $0.x > 0.40 && $0.x < 0.60 && $0.y > 0.85 }) else { return nil }
        return observations.first { $0.confidence >= 0.4 && $0.text.trimmingCharacters(in: .whitespacesAndNewlines) == "空格" &&
            $0.x > 0.50 && $0.x < 0.58 && $0.y > 0.06 && $0.y < 0.12 && $0.width < 0.05 && $0.height < 0.04 }
    }
    static func isCaptainLabel(_ text: String) -> Bool {
        // Wuying Windows OCR, 20261127-150247-333, frame 40:
        // 遠征隊長 was read as 還征隊長. Keep this exact, scoped alias.
        text == "遠征隊長" || text == "還征隊長"
    }
    static func isPlaza(_ observations: [TextObservation]) -> Bool {
        let text = observations.map(\.text).joined(separator: "").filter { !$0.isWhitespace }
        if text.contains("返回普隆德拉") { return false } // character panel is not a walkable plaza
        if text.contains("噴泉廣場") || text.contains("與隊長交談") || text.contains("選擇大廳") { return true }
        let labels = ["遠征隊長", "寵物管理員", "事蹟記錄者", "礦石商人", "武器商人", "塔之守護者"]
        return text.contains("切換角色") && labels.filter { text.contains($0) }.count >= 2
    }
    static func heading(_ observations: [TextObservation], matches: (String) -> Bool = isCaptainLabel) -> Set<UInt16>? {
        guard isPlaza(observations),
              let target = observations.first(where: { $0.confidence >= 0.4 && matches($0.text) }) else { return nil }
        // Caption sits above the NPC sprite. Both coordinates come from the
        // rendered plaza; the player stays at viewport center as the camera follows.
        let dx = target.x + target.width/2 - 0.5
        let dy = 1 - target.y - target.height/2 + 0.13 - 0.55
        var keys = Set<UInt16>()
        if abs(dx) > 0.035 { keys.insert(dx > 0 ? 2 : 0) }
        if abs(dy) > 0.045 { keys.insert(dy > 0 ? 1 : 13) }
        return keys
    }
}

enum VisualBoss {
    static func isPresent(_ observations: [TextObservation]) -> Bool {
        // The final boss replaces the ordinary 頭目 label with MVP.
        observations.contains { $0.text.contains("頭目") || $0.text.uppercased().contains("MVP") || $0.text.contains("波利之王") }
    }
}

enum VisualVictory {
    static func isLootPhase(_ observations: [TextObservation]) -> Bool {
        let text = observations.map(\.text).joined(separator: " ")
        return text.contains("勝利") && text.contains("拾取戰利品")
    }
}

enum VisualPickerReadiness {
    static func isDeityPicker(_ observations: [TextObservation]) -> Bool {
        observations.map(\.text).joined().filter { !$0.isWhitespace }.contains("選擇你的神祇") ||
            deityTitles(observations).count >= 2 && observations.contains {
                $0.y > 0.70 && $0.y < 0.91 && $0.text.filter { !$0.isWhitespace } == "神祇"
            }
    }

    static func deityTitles(_ observations: [TextObservation]) -> [TextObservation] {
        observations.filter {
            $0.confidence >= 0.25 && $0.y < 0.74 &&
            $0.text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("deity") &&
            $0.text.range(of: #"[\u4E00-\u9FFF]"#, options: .regularExpression) != nil
        }
    }

    static func hasReadyCandidates(_ observations: [TextObservation]) -> Bool {
        if isDeityPicker(observations) {
            return Set(deityTitles(observations).map { $0.text.filter { !$0.isWhitespace } }).count >= 2
        }
        var columns=Set<Int>()
        for item in observations where item.y>0.33 && item.y<0.58 {
            let center=item.x+item.width/2
            guard center>0.08 && center<0.94,
                  item.text.range(of:"[\\u4E00-\\u9FFF]",options:.regularExpression) != nil,
                  !["普通","優良","稀有","史詩","傳說","技能","新！"].contains(item.text) else {continue}
            columns.insert(min(2,Int(center*3)))
        }
        return columns.count==3
    }
}

enum VisualStatsAudit {
    static func scrollAnchor(_ observations:[TextObservation])->(x:Double,y:Double)? {
        guard VisualScene.classify(observations) == .runStats else { return nil }
        if let total=observations.first(where: { $0.confidence >= 0.4 && $0.text.trimmingCharacters(in:.whitespacesAndNewlines) == "總計" && $0.x > 0.20 && $0.x < 0.30 && $0.y > 0.65 && $0.y < 0.80 && $0.width < 0.08 }) {
            return (total.x+total.width+0.02,total.y-0.02)
        }
        // Wuying f503922 frame 188 retains 本局素質 and 遊戲已暫停,
        // but drops the table headings. The narrow panel title anchors its
        // scrollbar without inventing OCR labels or borrowing the damage total.
        guard observations.contains(where: {$0.text.contains("遊戲已暫停")}),
              let title=observations.first(where: {$0.confidence >= 0.4 && $0.text == "本局素質" && $0.x > 0.08 && $0.x < 0.20 && $0.y > 0.70 && $0.y < 0.83 && $0.width < 0.10 && $0.height < 0.05}) else { return nil }
        return (title.x+title.width/2+0.138,title.y+title.height/2-0.044)
    }
    static func interruptedByPicker(_ observations:[TextObservation])->Bool {
        VisualScene.classify(observations) == .picker && VisualPickerReadiness.hasReadyCandidates(observations)
    }
}

enum VisualTreasureRate {
    static func read(_ observations: [TextObservation]) -> Double? {
        guard let label=observations.first(where: {$0.text.contains("尋寶率")}) else { return nil }
        let row=observations.filter {
            abs(($0.y+$0.height/2)-(label.y+label.height/2))<max(0.008,label.height*0.8) && $0.x>=label.x
        }.sorted {$0.x<$1.x}
        var rate:Double?
        let regex=try! NSRegularExpression(pattern:#"[+−-]?([0-9]+(?:\.[0-9]+)?)\s*%"#)
        for item in row {
            let text=item.text as NSString
            for match in regex.matches(in:item.text,range:NSRange(location:0,length:text.length)) {
                rate=Double(text.substring(with:match.range(at:1)))
            }
        }
        return rate
    }
}

// These are chest controls, not skill-upgrade rerolls. All targets come from
// visible OCR columns; bounded attempts also cover disabled/unreadable counts.
enum VisualSkillTooltip {
    static func isVisible(_ observations: [TextObservation]) -> Bool {
        let hud = observations.contains {
            $0.x < 0.25 && $0.y > 0.85 && $0.text == "EXP"
        } && VisualHealth.fraction(observations) != nil
        guard hud, observations.contains(where: {
            $0.x > 0.48 && $0.x < 0.72 && $0.y > 0.92 &&
            $0.text.range(of: #"[(（][A-Za-z][A-Za-z ]+[)）]"#, options: .regularExpression) != nil
        }) else { return false }
        let labels = Set(observations.filter { $0.x > 0.47 && $0.x < 0.56 && $0.y > 0.55 && $0.y < 0.83 }.map(\.text))
        return ["每擊", "冷卻", "數量", "爆擊"].filter(labels.contains).count >= 3
    }
}

// Measure consecutive unknown observations, never time since an unrelated click.
struct VisualUnknownRecovery {
    static func showsLoading(_ observations: [TextObservation]) -> Bool {
        observations.contains {
            $0.x > 0.30 && $0.x < 0.60 && $0.y > 0.35 && $0.y < 0.55 &&
            $0.text.filter { !$0.isWhitespace }.hasPrefix("正在進入")
        }
    }

    private var since:Date?
    private var redrawn=false
    mutating func reset() { since=nil; redrawn=false }
    mutating func observe(at now:Date,loading:Bool)->(redraw:Bool,stop:Bool) {
        if since == nil { since=now }
        let elapsed=now.timeIntervalSince(since!)
        let redraw=elapsed>=3 && !redrawn
        if redraw {redrawn=true}
        return (redraw,elapsed>=(loading ? 45:25))
    }
}

// User policy: stable health alone enables treasure. Count observed combat
// time; paused card menus and long capture gaps cannot establish stability.
struct VisualFarmReadiness {
    private var stableSeconds=0.0
    private var observedAt=Date.distantPast
    private(set) var ready=false
    mutating func observe(health:Double?,at now:Date) {
        let gap=now.timeIntervalSince(observedAt)
        guard let health else {
            ready=false
            if gap>3 {stableSeconds=0}
            return
        }
        observedAt=now
        guard health>=0.85 else {stableSeconds=0;ready=false;return}
        if gap>=0 && gap<=2 {stableSeconds+=gap}
        ready=stableSeconds>=45
    }
    // Card menus pause the game. Allow enough time for focus/banish/rerolls
    // without treating that pause as lost health evidence or farming time.
    func favorsTreasure(at now:Date)->Bool {ready && now.timeIntervalSince(observedAt)<60}
}

struct VisualTreasureTools {
    private var focused=false
    private var banished=Set<String>()
    private var rerolls=0
    private var allRerolls=0
    private var previousFingerprint=""
    private(set) var actionAt=Date.distantPast
    mutating func next(_ observations:[TextObservation],at now:Date)->(String,TextObservation)? {
        let text=observations.map(\.text).joined()
        guard text.contains("寶箱"),text.contains("選擇一件"),now.timeIntervalSince(actionAt)>1.5 else {return nil}
        let cards=observations.filter {$0.y>0.15 && $0.y<0.65}
        let fingerprint=observations.filter {$0.y<0.75}.map(\.text).sorted().joined(separator:"|")
        guard fingerprint != previousFingerprint else {return nil}
        func control(_ name:String,near card:TextObservation)->TextObservation? {
            observations.filter {$0.text.hasPrefix(name) && !$0.text.hasPrefix("重抽全部") && $0.y<card.y && abs(($0.x+$0.width/2)-(card.x+card.width/2))<0.115}
                .min {abs(($0.x+$0.width/2)-(card.x+card.width/2))<abs(($1.x+$1.width/2)-(card.x+card.width/2))}
        }
        var action:(String,TextObservation)?
        if let treasure=MageCardPolicy.bestTreasureTarget(cards) {
            if !focused,let button=control("專注",near:treasure) {focused=true;action=("专注寻宝",button)}
        } else {
            let junk=cards.first { item in
                let s=item.text.replacingOccurrences(of:" ",with:"")
                return ["STR料理","AGI料理","LUK料理","金幣","拾取"].contains(where:s.contains) && !banished.contains(s)
            }
            if let junk,banished.count<4,let button=control("放逐",near:junk) {
                banished.insert(junk.text.replacingOccurrences(of:" ",with:""));action=("放逐非寻宝道具 \(junk.text)",button)
            } else if rerolls<8,let button=observations.first(where:{$0.y<0.3 && $0.text.hasPrefix("重抽") && !$0.text.hasPrefix("重抽全部")}) {
                rerolls+=1;action=("宝箱单张重抽寻找寻宝 \(rerolls)/8",button)
            } else if allRerolls<5,let button=observations.first(where:{$0.text.hasPrefix("重抽全部")}) {
                allRerolls+=1;action=("宝箱全部重抽寻找寻宝 \(allRerolls)/5",button)
            }
        }
        if action != nil {previousFingerprint=fingerprint;actionAt=now}
        return action
    }
}

enum MageCardPolicy {
    static func bestTreasureTarget(_ observations: [TextObservation]) -> TextObservation? {
        let candidates=observations.filter {$0.y<0.74 && $0.confidence>=0.25 && ($0.text.contains("尋寶") || $0.text.contains("掉寶率"))}
        let pattern=#"\+\s*([0-9]+(?:\.[0-9]+)?)\s*%\s*(?:→\s*[0-9]+(?:\.[0-9]+)?\s*%\s*)?(?:尋寶率|掉寶率)"#
        let regex=try! NSRegularExpression(pattern:pattern)
        func gain(_ item:TextObservation)->Double {
            let s=item.text as NSString
            guard let match=regex.firstMatch(in:item.text,range:NSRange(location:0,length:s.length)) else {return -1}
            return Double(s.substring(with:match.range(at:1))) ?? -1
        }
        // Keep OCR order as a deterministic fallback if numeric text is missing.
        return candidates.enumerated().max { a,b in
            let x=gain(a.element),y=gain(b.element)
            return x==y ? a.offset>b.offset : x<y
        }?.element
    }
    static func optionMatches(_ text: String, keyword: String) -> Bool {
        guard text.contains(keyword) else { return false }
        if keyword == "詠唱", text.range(of: #"詠唱\s*[0-9]+(?:\.[0-9]+)?"#, options: .regularExpression) != nil { return false }
        if keyword == "傷害" && text.contains("不造成傷害") { return false }
        return true
    }
    static func choose(_ observations: [TextObservation], needsArmor: Bool = false, needsVitality: Bool = false, favorTreasure: Bool = false) -> String? {
        let text = observations.filter { $0.y < 0.74 }.map(\.text).joined(separator: " ")
        let health = observations.filter { $0.x < 0.4 && $0.y > 0.85 }.compactMap { item -> Double? in
            let pattern = #"(\d+)\s*/\s*(\d+)"#
            guard let range = item.text.range(of: pattern, options: .regularExpression) else { return nil }
            let numbers = item.text[range].split(separator: "/").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            return numbers.count == 2 && numbers[1] > 0 ? numbers[0] / numbers[1] : nil
        }.first
        if let health, health < 0.4 {
            for item in ["護甲", "生命", "VIT", "回復"] where text.contains(item) { return item }
        }
        if favorTreasure {
            for item in ["尋寶", "掉寶率"] where observations.contains(where: {$0.y<0.74 && optionMatches($0.text,keyword:item)}) { return item }
        }
        func column(_ item: TextObservation) -> Int {
            let center = item.x + item.width/2
            return center < 0.37 ? 0 : (center < 0.63 ? 1 : 2)
        }
        func isNewSkill(_ name: String) -> Bool {
            guard let title = observations.first(where: { $0.y < 0.74 && $0.text.contains(name) }) else { return false }
            let body = observations.filter { $0.y < 0.74 && column($0) == column(title) }.map(\.text).joined(separator:" ")
            return body.range(of:#"Lv\s*\d"#,options:[.regularExpression,.caseInsensitive]) == nil
        }
        // Keep ice as the core, but establish early area damage before filling
        // every slot with single-target bolts. The visible slot counter scopes
        // this preference to the first two skills, not all later upgrades.
        if isNewSkill("冰箭術") { return "冰箭術" }
        let compact = observations.map(\.text).joined().filter { !$0.isWhitespace }
        if compact.contains("技能0/4") || compact.contains("技能1/4") {
            for area in ["雷爆術", "火焰之壁", "心靈爆破"] where isNewSkill(area) { return area }
        }
        for arrow in ["火箭術", "雷擊術"] where isNewSkill(arrow) { return arrow }
        // Establish a bounded survival foundation, then let offense take over.
        if needsArmor && text.contains("護甲") { return "護甲" }
        if needsVitality {
            for item in ["生命", "VIT", "回復"] where text.contains(item) { return item }
        }
        for item in ["冰箭術", "火箭術", "雷擊術", "INT", "詠唱", "DEX", "冷卻", "傷害", "火焰之壁", "雷爆術", "心靈爆破", "冰凍術", "火狩", "護甲", "生命", "VIT", "回復", "速度", "拾取", "尋寶"] where observations.contains(where: { $0.y < 0.74 && optionMatches($0.text, keyword: item) }) { return item }
        // Unknown equipment still has three visible card columns. Prefer a
        // rarity label, then a concrete card text inside the picker body.
        let candidates = observations.filter {
            $0.y > 0.18 && $0.y < 0.70 && $0.x > 0.10 && $0.x < 0.90 && $0.text.count > 2 &&
            VisualPickerText.isCardText($0.text) &&
            !$0.text.contains("選擇") && !$0.text.contains("選一張") &&
            !["GMT", "維護", "伺服器", "Beta", "update", "Maint", "minutes", "take about"].contains(where: $0.text.contains)
        }
        for rarity in ["傳說", "史詩", "稀有"] {
            if let item = candidates.first(where: { $0.text.contains(rarity) }) { return item.text }
        }
        return candidates.filter { $0.y < 0.55 }.sorted { $0.y > $1.y }.first?.text
    }
}

enum VisualOcclusion {
    static func damageNumberRects(_ observations: [TextObservation]) -> [CGRect] {
        observations.filter { item in
            guard item.y > 0.2 && item.y < 0.82 else { return false }
            let text = item.text.filter { !$0.isWhitespace }
            if text.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil { return true }
            // Overlapping damage digits were read as "19T" in a real frame.
            // Limit ambiguous glyphs to low-confidence, digit-dominated text.
            let digits = text.filter { $0.isASCII && $0.isNumber }.count
            return item.confidence < 0.5 && digits >= 2 && digits * 2 > text.count &&
                text.range(of: #"^[0-9OIlT]+$"#, options: .regularExpression) != nil
        }.map { CGRect(x:$0.x-0.008,y:1-$0.y-$0.height-0.008,width:$0.width+0.016,height:$0.height+0.016) }
    }

    static func battleRects(_ observations: [TextObservation]) -> [CGRect] {
        announcementRects(observations) + damageNumberRects(observations) + victoryRects(observations) + waveBannerRects(observations)
    }

    static func waveBannerRects(_ observations: [TextObservation]) -> [CGRect] {
        observations.filter {
            $0.y > 0.2 && $0.y < 0.8 &&
            $0.text.contains("怪物") && ($0.text.contains("包圍") || $0.text.contains("包围"))
        }.map { CGRect(x:$0.x-0.008,y:1-$0.y-$0.height-0.008,width:$0.width+0.016,height:$0.height+0.016) }
    }

    static func victoryRects(_ observations: [TextObservation]) -> [CGRect] {
        observations.filter {
            $0.y > 0.2 && $0.y < 0.8 && $0.text.contains("勝利") && $0.text.contains("拾取")
        }.map { CGRect(x:$0.x-0.012,y:1-$0.y-$0.height-0.012,width:$0.width+0.024,height:$0.height+0.024) }
    }

    static func announcementRects(_ observations: [TextObservation]) -> [CGRect] {
        let lines = observations.filter { item in
            item.y > 0.2 && item.y < 0.8 &&
            ["GMT", "維護", "伺服器", "Maintenance", "update.", "take about"].contains(where: item.text.contains)
        }
        guard let first = lines.first else { return [] }
        var bounds = CGRect(x:first.x,y:1-first.y-first.height,width:first.width,height:first.height)
        for line in lines.dropFirst() {
            bounds = bounds.union(CGRect(x:line.x,y:1-line.y-line.height,width:line.width,height:line.height))
        }
        // Include the visible toast's padding and rounded background, not just ink.
        return [bounds.insetBy(dx:-0.035,dy:-0.02).intersection(CGRect(x:0,y:0,width:1,height:1))]
    }
}

enum VisualOCR {
    static func inspect(_ image: CGImage) -> [TextObservation] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hant", "en-US"]
        request.usesLanguageCorrection = true
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { item in
            guard let candidate = item.topCandidates(1).first else { return nil }
            let bounds = item.boundingBox
            return TextObservation(text: candidate.string, confidence: candidate.confidence,
                                   x: bounds.minX, y: bounds.minY,
                                   width: bounds.width, height: bounds.height)
        }
    }
}

 enum VisualPosition {
    static func read(_ observations: [TextObservation]) -> String? {
        for item in observations where item.x > 0.7 && item.y > 0.8 {
            if let range = item.text.range(of: #"\d+\s*[,，]\s*\d+"#, options: .regularExpression) {
                return "(" + String(item.text[range]).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "（", with: "(").replacingOccurrences(of: "）", with: ")").replacingOccurrences(of: "，", with: ",") + ")"
            }
        }
        return nil
    }
 }

// OCR may combine both currency labels into one line. A lone chest price
// is not a wallet balance and must not reset the remembered destination.
enum VisualWallet {
    static func read(_ observations: [TextObservation], knownChestPrice: Int? = nil) -> [Int] {
        let regex = try! NSRegularExpression(pattern: #"\d+\s*z"#, options: .caseInsensitive)
        let amounts = observations.filter { $0.y > 0.85 && $0.x > 0.45 && $0.x < 0.65 }
            .sorted { $0.x < $1.x }.flatMap { item -> [Int] in
                var normalized = item.text
                if let price = knownChestPrice, price > 0,
                   item.text.filter({ !$0.isWhitespace }) == "寶箱\(price)2" {
                    // Only recover z→2 when the entire labelled price agrees
                    // with an already confirmed price. Never infer a new price.
                    normalized = "寶箱 \(price)z"
                }
                let text = normalized as NSString
                return regex.matches(in:normalized, range:NSRange(location:0,length:text.length))
                    .compactMap { Int(text.substring(with:$0.range).filter { $0.isNumber }) }
            }
        return amounts.count == 2 ? amounts : []
    }
}

enum VisualLanternFestival {
    static let option = "燈籠節（節慶主持人）"
    static let map = "洛陽"
    static let host = "節慶主持人"
    static let talk = "與主持人交談"

    static func approach(_ observations: [TextObservation], crossedSouthSide: inout Bool) -> Set<UInt16>? {
        guard VisualLobby.isPlaza(observations) else { return nil }
        let label = observations.first { $0.confidence >= 0.4 && $0.text.filter { !$0.isWhitespace } == host }
        let captain = observations.first { $0.confidence >= 0.4 && VisualLobby.isCaptainLabel($0.text) }
        let position: (x: Double, y: Double)
        if let label {
            position = (label.x + label.width/2, label.y)
        } else if let captain, captain.y > 0.63 {
            // When the host's label goes behind the top toolbar, the captain
            // below and to its west still anchors the south-side approach.
            position = (captain.x + captain.width/2 + 0.21, captain.y + 0.26)
        } else { return nil }

        if position.x > 0.55 {
            if position.y > 0.89 { crossedSouthSide = true }
            return crossedSouthSide ? [2] : [1]
        }
        if label == nil { return [13] }
        return VisualLobby.heading(observations, matches: { $0.filter { !$0.isWhitespace } == host })
    }

    static func isPanel(_ observations: [TextObservation]) -> Bool {
        let text = observations.map(\.text).joined()
        return text.contains("燈籠節") && text.contains("開始遊戲") &&
            (text.contains("扭蛋") || text.contains("季節活動"))
    }

    static func isDeparture(_ observations: [TextObservation]) -> Bool {
        let text = observations.map(\.text).joined().filter { !$0.isWhitespace }
        return ["正常", "簡單", "速度", "立即", "累積", "前往野外"].allSatisfy(text.contains)
    }
}

// A stage name in the left list does not prove it is the active detail panel.
enum VisualStage {
    static let names = ["普隆德拉原野", "普隆德拉地下水道", "失事輪", "柏伊亞嵐島", "斐揚森林", "斐揚洞穴", "普隆德拉城"]
    static func recognizedName(in text: String) -> String? {
        let normalized = text.replacingOccurrences(of: "斐揚洞究", with: "斐揚洞穴").replacingOccurrences(of: "婓揚森林", with: "斐揚森林").replacingOccurrences(of: "失事精", with: "失事輪").replacingOccurrences(of: "柏伊亞嵐神殿", with: "柏伊亞嵐島")
        if normalized.contains(VisualLanternFestival.map) || normalized.contains("燈籠節") {
            return VisualLanternFestival.map
        }
        return names.sorted { $0.count > $1.count }.first { normalized.contains($0) }
    }
    static func isSelectionPanel(_ observations: [TextObservation]) -> Bool {
        let text = observations.map(\.text).joined(separator:" ")
        return text.contains("遠征") && (text.contains("裝備分數") || text.contains("装備分數")) && text.contains("頭目") &&
            observations.contains { recognizedName(in:$0.text) != nil }
    }
    static func isUnavailable(_ observations: [TextObservation], name: String) -> Bool {
        observations.contains { $0.text.contains(name) && ($0.text.contains("未解鎖") || $0.text.contains("即將推出")) }
    }
    static func isSelected(_ observations: [TextObservation], name: String) -> Bool {
        let text = observations.map(\.text).joined(separator: " ")
        // Both the left stage list and the selected detail pane show its name.
        return observations.contains { $0.x > 0.34 && $0.y > 0.55 && recognizedName(in: $0.text) == name } ||
            text.components(separatedBy: name).count >= 3 ||
            (name == names[0] && pronteraSelected(observations))
    }

    static func pronteraSelected(_ observations: [TextObservation]) -> Bool {
        let text = observations.map(\.text).joined(separator: " ")
        return text.contains("普隆德拉南方") || (text.contains("Eclipse") && text.contains("Toad") && text.contains("Mastering"))
    }
}

// Ranges observed in the game's departure dialog. All changes are verified by OCR.
enum VisualDifficulty {
    static let names = ["敵人數量", "敵人傷害", "敵人血量", "敵人速度", "事件數量"]
    static let maxima = [350,175,250,175,250]
    static func isPanel(_ observations: [TextObservation]) -> Bool {
        names.indices.allSatisfy { row(observations,index:$0) != nil }
    }
    static func values(_ index: Int) -> [Int] {
        Array(stride(from:100,through:maxima[index],by:5))
    }
    static func valid(_ values: [Int]) -> Bool {
        values.count == names.count && values.indices.allSatisfy { self.values($0).contains(values[$0]) }
    }
    static func row(_ observations: [TextObservation], index: Int) -> (label:TextObservation,valueLabel:TextObservation,value:Int)? {
        guard names.indices.contains(index) else { return nil }
        let exact = observations.first(where: { $0.text == names[index] && $0.confidence >= 0.4 })
        // Low-resolution Chinese OCR can substitute one glyph or report 0.3
        // confidence. Accept it only inside a complete, aligned five-row panel.
        var panel: [TextObservation] = []
        if exact == nil {
            for name in names {
                let candidates = observations.filter {
                    let text = $0.text.filter { !$0.isWhitespace }
                    guard $0.confidence >= 0.25, text.count == name.count else { return false }
                    let distances = names.map { zip(text, $0).filter { $0 != $1 }.count }
                    let distance = zip(text, name).filter { $0 != $1 }.count
                    return distance <= 1 && distance == distances.min()
                        && distances.filter { $0 == distance }.count == 1
                }
                guard candidates.count == 1 else { return nil }
                panel.append(candidates[0])
            }
            for i in 1..<panel.count {
                let gap = panel[i-1].y - panel[i].y
                guard abs(panel[i].x-panel[0].x) < 0.015,
                      gap > 0.025, gap < 0.065 else { return nil }
            }
            for i in panel.indices {
                let label = panel[i]
                let values = observations.filter {
                    abs(($0.y+$0.height/2)-(label.y+label.height/2)) < 0.012
                        && $0.x > label.x+label.width && $0.text.contains("%") && $0.confidence >= 0.4
                }
                guard values.count == 1,
                      let value = Int(values[0].text.replacingOccurrences(of:"%",with:"").trimmingCharacters(in:.whitespaces)),
                      self.values(i).contains(value) else { return nil }
            }
        }
        let label = exact ?? panel[index]
        let matches = observations.filter { abs(($0.y+$0.height/2)-(label.y+label.height/2)) < 0.012 && $0.x > label.x+label.width && $0.text.contains("%") && $0.confidence >= 0.4 }
        guard matches.count == 1, let valueLabel = matches.first,
              let value = Int(valueLabel.text.replacingOccurrences(of:"%",with:"").trimmingCharacters(in:.whitespaces)),
              (100...maxima[index]).contains(value) else { return nil }
        return (label,valueLabel,value)
    }
}
struct VisualDifficultySearch {
    private var low = 0.64
    private var high = 0.96
    private var last: Double?
    private var attempts = 0
    mutating func next(current:Int,target:Int) -> Double? {
        guard attempts < 12 else { return nil }
        if let last { if current < target { low = last } else { high = last } }
        let next = target == 100 ? low : (low+high)/2
        last = next; attempts += 1
        return next
    }
}

// During chained upgrades, floating damage digits remain visible before the
// next cards animate in. They must never become a fallback column selection.
enum VisualPickerText {
    static func isCardText(_ text: String) -> Bool {
        let hasHan = text.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
        let letters = text.unicodeScalars.filter { (65...90).contains($0.value) || (97...122).contains($0.value) }.count
        return hasHan || letters >= 3
    }
}

// Only routes actually traversed during story validation. Coordinates come
// from the visible map header; missing OCR never advances a waypoint.
struct VisualStoryRoute {
    private var routeID = ""
    private var index = 0
    mutating func direction(_ observations: [TextObservation]) -> (Double,Double)? {
        let text=observations.map(\.text).joined().filter {!$0.isWhitespace}
        let header=observations.first {$0.x>0.8 && $0.y>0.9 && $0.text.contains("失")}?.text.filter {!$0.isWhitespace} ?? ""
        let repaired=observations.map { item -> TextObservation in
            guard item.x>0.8 && item.y>0.9 && item.text.contains("失") else {return item}
            let text=item.text.replacingOccurrences(of:#"([（(]\s*\d+)\.(\d+\s*[）)])"#,with:"$1,$2",options:.regularExpression)
            return TextObservation(text:text,confidence:item.confidence,x:item.x,y:item.y,width:item.width,height:item.height)
        }
        guard let position=VisualPosition.read(repaired) else {return nil}
        let numbers=position.filter {"0123456789,".contains($0)}.split(separator:",").compactMap {Double($0)}
        guard numbers.count==2 else {return nil}
        let x=numbers[0],y=numbers[1]
        var id="",points:[(Double,Double)]=[]
        if header.contains("1樓") || header.contains("1楼") {
            if text.contains("尖叫") || text.contains("尋找萊") {
                id="rescue"
                points=[(69,152),(89,152),(89,166),(116,164),(121,164),(121,161),(146,161),(156,161),(164,161),(164,119),(164,84),(164,69)]
            } else if text.contains("走下") {
                id="lower-deck"
                points=[(164,84),(164,130),(164,161),(146,161),(121,161),(116,161),(116,164),(89,164),(89,152),(69,152),(69,175)]
            }
        } else if header.contains("2樓") || header.contains("2楼") {
            if text.contains("找到哈") {id="find-haru";points=[(102,92)]}
            else if text.contains("機關") && (text.contains("0/3") || text.contains("0 / 3")) {
                id="first-seal"
                points=[(102,72),(60,72),(48,72),(48,45),(43,45),(43,52)]
            } else if text.contains("機關") && text.contains("2/3") && x>=105 && x<155 && y>=65 && y<=80 {
                id="third-seal-door";points=[(111,74),(141,72),(154,72),(154,83)]
            }
        }
        guard !points.isEmpty else {return nil}
        if id != routeID {
            routeID=id
            index=points.indices.min {hypot(points[$0].0-x,points[$0].1-y)<hypot(points[$1].0-x,points[$1].1-y)} ?? 0
        }
        while index<points.count-1 && hypot(points[index].0-x,points[index].1-y)<1.4 {index+=1}
        let dx=points[index].0-x,dy=points[index].1-y
        // Reject an OCR jump outside the validated corridor. Arrows can take
        // over, but this route must not pull across an unobserved whole map.
        guard hypot(dx,dy)<50 else {return nil}
        return (abs(dx)<0.8 ? 0:dx,abs(dy)<0.8 ? 0:dy)
    }
}
