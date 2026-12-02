import Foundation
import CoreGraphics

// Screen-space candidates, never game entities. Colors are calibrated against
// captured Prontera frames; unknown sprites remain a documented limitation.
struct VisualTarget: Codable {
    let x: Double
    let y: Double
    let pixels: Int
}
struct VisualHazard: Codable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}
struct BattlePerception: Codable {
    // Non-nil means minimap targets are normalized navigation coordinates,
    // translated from raw screen coordinates by this per-frame offset.
    var minimapNavigationOffset: [Double]?
    var minimapPlayerFromHUD: Bool?
    var moonBell: VisualTarget?
    var moonPulseCenter: VisualTarget?
    var moonBellWarningVisible: Bool?
    mutating func anchorScrollingMap(world: [Double], scale: Double) {
        let anchor = world.count == 2 ? world.map { 200 + ($0 - 200) * scale } : []
        guard let player = minimapPlayer, anchor.count == 2 else {
            // HUD coordinates locate the player even when the minimap marker
            // is occluded. Unanchored map features have no reliable positions.
            minimapPlayer = anchor.count == 2 ? VisualMap.target(x: anchor[0], y: anchor[1]) : nil
            minimapPlayerFromHUD = minimapPlayer != nil
            minimapNavigationOffset = nil
            minimapBoss = nil
            chests = []
            magnets = []
            minimapClearance = []
            terrain = nil
            return
        }
        let measured = VisualMap.world(player)
        let dx = anchor[0]-measured.x
        let dy = anchor[1]-measured.y
        let sx = dx/2275.4708, sy = -dy/1561.5654
        minimapNavigationOffset = [sx,sy]
        func shifted(_ p: VisualTarget) -> VisualTarget {
            VisualTarget(x:p.x+sx,y:p.y+sy,pixels:p.pixels)
        }
        minimapPlayer = shifted(player)
        minimapBoss = minimapBoss.map(shifted)
        chests = chests.map(shifted)
        magnets = magnets.map(shifted)
        if let t = terrain {
            terrain = VisualTerrain(width:t.width,height:t.height,costs:t.costs,
                minX:t.minX+dx,maxY:t.maxY+dy,stepX:t.stepX,stepY:t.stepY)
        }
    }
    var terrain: VisualTerrain?
    var groundClearance: [Double] = [] // eight local directions, mean luminance
    var hazards: [VisualHazard] = []
    var bossHealthFraction: Double?
    var minimapClearance: [Double] = [] // left, right, up, down; rendered brightness
    var player: VisualTarget?
    var threats: [VisualTarget] = []
    var blueThreats: [VisualTarget] = []
    var drops: [VisualTarget] = []
    var equipmentDrops: [VisualTarget] = []
    var groundChests: [VisualTarget] = []
    var minimapBoss: VisualTarget?
    var minimapPlayer: VisualTarget?
    var minimapPlayerCandidates: [VisualTarget] = []
    var chests: [VisualTarget] = []
    var magnets: [VisualTarget] = []
}
// The boss dot has a solid #ff2a2a core; the player arrow uses a
// darker outline and white interior. Keep native UI resolution to split
// touching symbols that merge in the 460px combat segmentation.
enum VisualBossMap {
    static func detect(_ image: CGImage) -> VisualTarget? {
        let w = 920, h = Int(Double(image.height)*920/Double(image.width))
        var bytes = [UInt8](repeating:0,count:w*h*4)
        let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,
                bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
        }
        guard rendered else { return nil }
        var mask = [Bool](repeating:false,count:w*h)
        for y in Int(Double(h)*0.08)..<Int(Double(h)*0.29) { for x in 760..<900 {
            let i = (y*w+x)*4
            mask[y*w+x] = abs(Int(bytes[i])-255)+abs(Int(bytes[i+1])-42)+abs(Int(bytes[i+2])-42) < 25
        }}
        var found: [VisualTarget] = []
        for start in mask.indices where mask[start] {
            var queue = [start], next = 0; mask[start] = false
            while next < queue.count {
                let i = queue[next]; next += 1
                for (dx,dy) in [(0,1),(0,-1),(1,0),(-1,0)] {
                    let x = i%w+dx, y = i/w+dy
                    if x>=0 && x<w && y>=0 && y<h && mask[y*w+x] { mask[y*w+x]=false; queue.append(y*w+x) }
                }
            }
            let xs=queue.map{$0%w}, ys=queue.map{$0/w}
            let width=xs.max()!-xs.min()!+1, height=ys.max()!-ys.min()!+1
            guard queue.count>=8 && width>=3 && height>=3 && width<=12 && height<=12 else { continue }
            found.append(VisualTarget(x:Double(xs.reduce(0,+))/Double(queue.count*w),
                y:Double(ys.reduce(0,+))/Double(queue.count*h),pixels:queue.count))
        }
        // Multiple red dots are ambiguous; do not guess a death destination.
        return found.count == 1 ? found[0] : nil
    }
}
// Fixed cave minimap only: learn translation from independent HUD/arrow pairs.
// A magnet can cover the arrow; recent calibration then preserves motion using
// the visible HUD rather than releasing movement in the middle of a boss attack.
struct VisualFixedMapLocalizer {
    private var samples: [(Date,Double,Double)] = []
    private var fixedOffset: [Double]?
    mutating func resolve(marker: VisualTarget?, world: [Double], at now: Date,
                          alternatives: [VisualTarget] = []) -> VisualTarget? {
        guard world.count == 2 else { return marker }
        samples.removeAll { now.timeIntervalSince($0.0) > 15 }
        let xs=samples.map {$0.1}.sorted(), ys=samples.map {$0.2}.sorted()
        let calibrated=samples.count>=3 && xs.last!-xs.first!<8 && ys.last!-ys.first!<8
        // This map stays fixed for the run. Expiring a good transform while
        // the arrow is occluded lets a stationary magnet become the new origin.
        // Keep the verified transform; fresh visible HUD coordinates drive it.
        if fixedOffset == nil && calibrated { fixedOffset=[xs[xs.count/2],ys[ys.count/2]] }
        let offset=fixedOffset
        var selected=marker
        if let offset {
            let expected=[world[0]*1.25+offset[0],world[1]*1.25+offset[1]]
            let candidates=alternatives + (marker.map {[$0]} ?? [])
            selected=candidates.filter {
                let p=VisualMap.world($0)
                return hypot(p.x-expected[0],p.y-expected[1])<8
            }.min {
                let a=VisualMap.world($0),b=VisualMap.world($1)
                return hypot(a.x-expected[0],a.y-expected[1])<hypot(b.x-expected[0],b.y-expected[1])
            }
        }
        if let selected {
            let p=VisualMap.world(selected)
            samples.append((now,p.x-world[0]*1.25,p.y-world[1]*1.25))
            if samples.count>12 { samples.removeFirst() }
            return selected
        }
        guard let offset else { return nil }
        let px=world[0]*1.25+offset[0],py=world[1]*1.25+offset[1]
        return VisualTarget(x:(px+1846.4293)/2275.4708,y:(493.4274-py)/1561.5654,pixels:0)
    }

}

struct VisualBossRegion {
    private(set) var location: (Double,Double)?
    private var seenAt: Date?
    private var reached = false
    mutating func observe(_ marker: VisualTarget?, at now: Date) {
        guard let marker else { return }
        let p = VisualMap.world(marker); location = (p.x,p.y); seenAt = now
    }
    mutating func beginLoot(at now: Date) {
        if seenAt == nil || now.timeIntervalSince(seenAt!) > 5 { location = nil }
        reached = false
    }
    mutating func destination(world: [Double]) -> (Double,Double)? {
        guard !reached, let location, world.count == 2 else { return nil }
        if hypot(location.0-world[0],location.1-world[1]) <= 4 { reached=true; return nil }
        return location
    }
}
enum VisualMap {
    // A two-world-unit square spiral covers the observed minimap calibration
    // error; local safety still decides whether each step is traversable.
    static let chestSearchOffsets: [(Double,Double)] = [(0,0),(2,0),(2,2),(-2,2),(-2,-2),(4,-2),(4,4),(-4,4),(-4,-4),(6,-4),(6,6),(-6,6),(-6,-6),(8,-6),(8,8),(-8,8),(-8,-8)]
    // Calibrated only from visible HUD coordinates and minimap arrow pixels
    // in the fixed 920x617 content viewport; retained samples have ~3.3-unit RMS.
    static func target(x: Double, y: Double) -> VisualTarget {
        VisualTarget(x: (x + 1846.4293) / 2275.4708, y: (493.4274 - y) / 1561.5654, pixels: 0)
    }
    static func world(_ target: VisualTarget) -> (x: Double, y: Double) {
        (2275.4708*target.x-1846.4293, -1561.5654*target.y+493.4274)
    }
}
// Near-chest search time belongs to uninterrupted local pursuit, not time
// spent retreating elsewhere. Keep a small hysteresis for the spiral radius.
enum VisualLootPriority {
    static func chestRank(_ chest: VisualTarget, pending: [VisualTarget], finalBossPending: [VisualTarget],
                          victory: Bool, baseline: [VisualTarget]?) -> Int {
        if victory && finalBossPending.contains(where: { VisualBossLootTracker.same($0,chest) }) { return 0 }
        if pending.contains(where: { VisualBossLootTracker.same($0,chest) }) { return 1 }
        if victory, let baseline, !baseline.contains(where: { VisualBossLootTracker.same($0,chest) }) { return 2 }
        return 3
    }
    static func canApproachChest(victory: Bool, hasLooseDrops: Bool, affordable: Bool) -> Bool {
        // When no local loot is visible, use the short victory window to close
        // distance to a known chest even before delayed gold reaches the wallet.
        affordable || (victory && !hasLooseDrops)
    }
    static func pursueChest(victory: Bool, hasLooseDrops: Bool, affordable: Bool) -> Bool {
        // Coins/experience must not consume the entire 15-second window while
        // a known affordable chest is waiting, even if its boss attribution is unknown.
        !victory || !hasLooseDrops || affordable
    }
}

struct VisualChestApproach {
    private var nearSince: Date?
    mutating func update(distance: Double, pursuing: Bool, at now: Date) -> Bool {
        guard pursuing, distance <= 12 else { nearSince = nil; return false }
        if distance < 9 && nearSince == nil { nearSince = now }
        return nearSince.map { now.timeIntervalSince($0) > 4 } ?? false
    }
}

// Bridge brief canopy occlusion without reverting to a less accurate map
// centroid. The stored location is in HUD world coordinates, not screen space.
struct VisualGroundChestMemory {
    private var location: (Double,Double)?
    private var selected: VisualTarget?
    private var seenAt = Date.distantPast
    mutating func target(observed: VisualTarget?, player: VisualTarget?, world: [Double],
                         selected next: VisualTarget?, at now: Date) -> VisualTarget? {
        let sameDestination: Bool
        if let selected, let next { sameDestination = VisualBossLootTracker.same(selected,next) }
        else { sameDestination = selected == nil && next == nil }
        if !sameDestination { location = nil }
        selected = next
        guard let player, world.count == 2 else { location = nil; return observed }
        if let observed {
            location = (world[0]+(observed.x-player.x)/(11.0/460.0),
                        world[1]-(observed.y-player.y)/(9.0/308.0))
            seenAt = now
            return observed
        }
        guard let location, now.timeIntervalSince(seenAt) <= 2 else { return nil }
        return VisualTarget(x:player.x+(location.0-world[0])*(11.0/460.0),
            y:player.y+(world[1]-location.1)*(9.0/308.0),pixels:0)
    }
}

// Post-victory close-range chest cue: a compact gold foot glow beneath a
// substantial reddish-brown box. Separate sampling keeps combat perception unchanged.
enum VisualGroundChest {
    // Saved frames 1795253182293/4531/6786 show the same chest moving
    // 11 sampled x pixels per HUD world unit and 9 y pixels per unit.
    // Use this only to associate close-range sprites with the selected map
    // destination; movement still aims at the observed ground contact point.
    static func destination(_ candidates: [VisualTarget], player: VisualTarget,
                            world: [Double], selected: VisualTarget?) -> VisualTarget? {
        guard let selected else {
            return candidates.min { hypot($0.x-player.x,($0.y-player.y)*0.67) < hypot($1.x-player.x,($1.y-player.y)*0.67) }
        }
        guard world.count == 2 else { return nil }
        let target = VisualMap.world(selected)
        func error(_ chest: VisualTarget) -> Double {
            let x = world[0] + (chest.x-player.x)/(11.0/460.0)
            let y = world[1] - (chest.y-player.y)/(9.0/308.0)
            return hypot(x-target.x,y-target.y)
        }
        // Minimap centroids are imprecise; outside the existing local-search
        // radius keep following the map instead of buying an unrelated box.
        return candidates.filter { error($0) <= 12 }.min { error($0) < error($1) }
    }

    static func detect(bytes: [UInt8], width w: Int, height h: Int, excluding rects: [CGRect]) -> [VisualTarget] {
        var targets = detectVariant(bytes:bytes,width:w,height:h,excluding:rects,night:false)
        for target in detectVariant(bytes:bytes,width:w,height:h,excluding:rects,night:true) {
            if !targets.contains(where: { hypot($0.x-target.x,($0.y-target.y)*0.67) < 0.018 }) { targets.append(target) }
        }
        return targets
    }
    private static func detectVariant(bytes: [UInt8], width w: Int, height h: Int, excluding rects: [CGRect], night: Bool) -> [VisualTarget] {
        var mask = [Bool](repeating: false, count: w*h)
        for y in Int(Double(h)*0.18)..<Int(Double(h)*0.78) { for x in 0..<w {
            let point = CGPoint(x: Double(x)/Double(w), y: Double(y)/Double(h))
            if (point.x > 0.80 && point.y < 0.34) || rects.contains(where: { $0.contains(point) }) { continue }
            let i = (y*w+x)*4, r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            mask[y*w+x] = r > (night ? 110 : 180) && g > (night ? 95 : 140) && b < 150 && r > g && g > b+(night ? 35 : 50)
        }}
        var targets: [VisualTarget] = []
        for start in mask.indices where mask[start] {
            var queue = [start], next = 0
            mask[start] = false
            while next < queue.count {
                let p = queue[next]; next += 1
                let x = p % w, y = p / w
                for (dx,dy) in [(-1,0),(1,0),(0,-1),(0,1)] {
                    let xx = x+dx, yy = y+dy
                    if xx >= 0 && xx < w && yy >= 0 && yy < h && mask[yy*w+xx] {
                        mask[yy*w+xx] = false; queue.append(yy*w+xx)
                    }
                }
            }
            guard queue.count >= 8 && queue.count <= 100 else { continue }
            let xs = queue.map { $0 % w }, ys = queue.map { $0 / w }
            let width = xs.max()!-xs.min()!+1, height = ys.max()!-ys.min()!+1
            guard width >= (night ? 6 : 8) && width <= 22 && height >= 2 && height <= 8 && Double(width) >= Double(height)*1.6 else { continue }
            let cx = (xs.min()!+xs.max()!)/2, top = ys.min()!
            var boxPixels = 0
            for yy in max(0,top-16)..<top { for xx in max(0,cx-10)...min(w-1,cx+10) {
                let i = (yy*w+xx)*4, r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
                let daylight = r > 90 && r > g*16/10 && g > 35 && g < 140 && b < g*95/100
                let purple = r > 40 && r > g*11/10 && b > g*105/100 && b < r*15/10
                if night ? purple : daylight { boxPixels += 1 }
            }}
            guard boxPixels >= 60 else { continue }
            let target = VisualTarget(x: Double(cx)/Double(w), y: Double(ys.max()!)/Double(h), pixels: boxPixels)
            if !targets.contains(where: { hypot($0.x-target.x,($0.y-target.y)*0.67) < 0.018 }) { targets.append(target) }
        }
        return targets
    }
}

// A chest lid stays partly visible when a magnet covers the lower icon.
// Match its three fixed UI rows at 920px, independently of map terrain colors.
enum VisualMapChestLid {
    // Broad gold segmentation also finds ochre map texture. Confirm the
    // icon's dark outline and gold/brown body at native UI scale before it
    // can contaminate a boss's pre-fight chest baseline.
    static func validate(_ candidates: [VisualTarget], in image: CGImage) -> [VisualTarget] {
        guard !candidates.isEmpty else { return [] }
        let w = 920, h = Int(Double(image.height)*920/Double(image.width))
        var bytes = [UInt8](repeating:0,count:w*h*4)
        let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,
                bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
        }
        guard rendered else { return [] }
        return candidates.filter { target in
            let cx = Int(target.x*Double(w)), cy = Int(target.y*Double(h))
            var outline = 0, body = 0
            for y in max(0,cy-5)...min(h-1,cy+5) { for x in max(0,cx-6)...min(w-1,cx+6) {
                let i = (y*w+x)*4, r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
                if abs(r-93)+abs(g-61)+abs(b-19) < 30 { outline += 1 }
                if abs(r-210)+abs(g-161)+abs(b-48) < 30 || abs(r-150)+abs(g-109)+abs(b-33) < 30 { body += 1 }
            }}
            return outline >= 4 && body >= 4
        }
    }
    static func detect(_ image: CGImage) -> [VisualTarget] {
        let w = 920, h = Int(Double(image.height)*920/Double(image.width))
        var bytes = [UInt8](repeating:0,count:w*h*4)
        let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,
                bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
        }
        guard rendered else { return [] }
        var matches: [(VisualTarget,Int)] = []
        for y in Int(Double(h)*0.075)..<Int(Double(h)*0.29) { for x in 755..<892 {
            var error = 0
            for dy in 0..<3 { for dx in 0..<10 {
                let color = dy == 0 || dx == 0 || dx == 9 ? (93,61,19) : (dy == 1 ? (210,161,48) : (150,109,33))
                let i = ((y+dy)*w+x+dx)*4
                error += abs(Int(bytes[i])-color.0)+abs(Int(bytes[i+1])-color.1)+abs(Int(bytes[i+2])-color.2)
            }}
            if error < 22*90 {
                matches.append((VisualTarget(x:(Double(x)+4.5)/Double(w),y:(Double(y)+3.5)/Double(h),pixels:30),error))
            }
        }}
        var found: [VisualTarget] = []
        for (target,_) in matches.sorted(by: { $0.1 < $1.1 }) {
            if !found.contains(where: { hypot(($0.x-target.x)*Double(w),($0.y-target.y)*Double(h)) < 5 }) { found.append(target) }
        }
        return found
    }
}

enum VisualBattle {
    static func inspect(_ image: CGImage, excluding textRects: [CGRect] = [], bossHUD: Bool = false, lootPhase: Bool = false, dungeon: Bool = false, shipDeck: Bool = false, temple: Bool = false) -> BattlePerception {
        let w = 460, h = Int(Double(image.height) / Double(image.width) * 460)
        var bytes = [UInt8](repeating: 0, count: w*h*4)
        let rendered = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard rendered else { return BattlePerception() }
        // WebKit snapshots can disable interpolation while PNG replay enables
        // it. Nearest-neighbour shrink splits tiny chest glyphs below the
        // component threshold. Normalize only minimap sampling, preserving
        // the battlefield's existing threat/terrain pixels and strategy.
        var minimapBytes = [UInt8](repeating: 0, count: w*h*4)
        let mapRendered = minimapBytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        if !mapRendered { minimapBytes = bytes }
        var mask = [UInt8](repeating: 0, count: w*h)
        for y in 0..<h { for x in 0..<w {
            let nx = Double(x)/Double(w), ny = Double(y)/Double(h)
            let i = (y*w+x)*4
            let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
            if nx > 0.82 && nx < 0.98 && ny > 0.075 && ny < 0.31 {
                let r = Int(minimapBytes[i]), g = Int(minimapBytes[i+1]), b = Int(minimapBytes[i+2])
                if r > 155 && r > g*112/100 && g > b*16/10 && g > 90 { mask[y*w+x] = 4 }
                else if r > 170 && ((g < 100 && b < 140) || (r > g*11/10 && b > g*85/100 && b > 50)) { mask[y*w+x] = 5 }
                continue
            }
            // Bitmap rows are top-down; exclude HUD, minimap and skill tray.
            if ny < 0.17 || ny > 0.85 || (nx > 0.80 && ny < 0.34)
                || (nx > 0.34 && nx < 0.66 && ny > 0.78) { continue }
            if bossHUD && nx > 0.25 && nx < 0.75 && ny < 0.26 { continue }
            if textRects.contains(where: { $0.contains(CGPoint(x: nx, y: ny)) }) { continue }
            if lootPhase && min(r,min(g,b)) > 170 && max(r,max(g,b))-min(r,min(g,b)) < 30 { mask[y*w+x] = 12 }
            else if lootPhase && r > 210 && g > 135 && g < 225 && b < 140 && r > g*11/10 && g > b*14/10 { mask[y*w+x] = 9 }
            else if g > 150 && g > r*14/10 && g > b*12/10 { mask[y*w+x] = 1 }
            else if dungeon && bossHUD && g>65 && g>r*12/10 && g>b*112/100 { mask[y*w+x] = 13 }
            else if r > 170 && g > 145 && b < 100 && g > b*2 { mask[y*w+x] = 10 }
            else if temple && g>95 && b>140 && b>g*135/100 && g>r*103/100 {mask[y*w+x]=17}
            else if !temple && b > 130 && b > r*16/10 && b > g*13/10 { mask[y*w+x] = 8 }
            else if shipDeck && r>110 && r>g*17/10 && r>b*15/10 {mask[y*w+x]=15}
            else if r > 190 && r > g*17/10 && g > 75 && g < 180 && b < g*75/100 { mask[y*w+x] = 2 }
            else if r > 145 && r > g*125/100 && (b > g*90/100 || (r > 210 && g > 90 && b > g*80/100)) && b < r { mask[y*w+x] = 2 }
            else if r > 125 && g > 150 && b > 130 && g > r && b > r*9/10 { mask[y*w+x] = 2 }
            else if r > 175 && g > 175 && b > 175 && max(r,max(g,b))-min(r,min(g,b)) < 24 { mask[y*w+x] = 2 }
            // Warm daylight turns white Lunatics cream; their blue stays
            // close to green, unlike the surrounding ochre road.
            else if r > 175 && g > 140 && b > 125 && r > g && g > b && b > g*83/100 && r < g*135/100 { mask[y*w+x] = 11 }
            else if bossHUD && r > 75 && r > g*15/10 && r > b*14/10 && g > 35 && b > g*65/100 { mask[y*w+x] = 6 }
            // Dusk/storm Poring pixels lose brightness and some blue. Their
            // red/green contrast stays stronger than the surrounding tan road.
            else if r > 130 && r > g*16/10 && b > g*75/100 && b < r { mask[y*w+x] = 2 }
            // Sewer rats are lavender (red above green); masonry is blue-gray
            // (red below green), even under the same night lighting.
            // Dim translucent ship ghosts remain nearly neutral green-gray;
            // the wooden deck is warmer and has materially less blue.
            // Compact blue experience stones remain visible below dungeon daylight thresholds.
            else if shipDeck && r>70 && r>g*120/100 && b>=g*90/100 && b<r*95/100 {mask[y*w+x]=18}
            else if shipDeck && b>=55 && b>g*107/100 && b>r*115/100 {mask[y*w+x]=17}
            else if shipDeck && r>=60 && g>=65 && b>=55 && g>=r*101/100 && g<=r*125/100 && b>=g*83/100 && b<=g*110/100 {mask[y*w+x]=14}
            // Dark ship pirates retain blue-gray cloth below the ghost luminance
            // threshold. Require blue at least as strong as green to reject wood.
            else if shipDeck && r>=35 && g>=40 && b>=40 && g>=r && b>=g*98/100 && b<=g*125/100 {mask[y*w+x]=16}
            else if temple && r>=70 && g>=65 && b>=55 && abs(r-g)<18 && b<g*105/100 && b>g*75/100 {mask[y*w+x]=14}
            else if dungeon && r>80 && b>95 && r>g*103/100 && b>g*112/100 && b<r*145/100 { mask[y*w+x] = 7 }
            else if r > 70 && r > g*12/10 && b > g*12/10 && r > b*65/100 { mask[y*w+x] = 7 }
            // Neutral blue-gray sewer masonry matches outdoor dusk sprites.
            // Keep that outdoor fallback out of dungeon threat segmentation.
            else if !dungeon && r > 40 && b > 70 && g > r*11/10 && b > g*9/10 { mask[y*w+x] = 7 }
            else if (!temple || (g>145 && r>115)) && b > (dungeon ? 130 : 90) && b > r*(dungeon ? 135 : 105)/100 && b > g*(dungeon ? 125 : 115)/100 { mask[y*w+x] = 3 }
        }}
        var result = BattlePerception()
        result.terrain = VisualTerrain.sample(bytes: dungeon ? minimapBytes : bytes, width: w, height: h, dungeon:dungeon && !shipDeck,shipDeck:shipDeck,temple:temple)
        if lootPhase { result.groundChests = VisualGroundChest.detect(bytes: minimapBytes, width: w, height: h, excluding: textRects) }
        if bossHUD { result.minimapBoss = VisualBossMap.detect(image) }
        if bossHUD {
            let y = Int(Double(h)*0.233), left = Int(Double(w)*0.262), right = Int(Double(w)*0.738)
            var filled = 0
            for x in left..<right {
                let i=(y*w+x)*4
                let r=Int(bytes[i]), g=Int(bytes[i+1]), b=Int(bytes[i+2])
                if r > 150 && g > 60 && r > b*13/10 && g > b { filled += 1 }
            }
            result.bossHealthFraction = Double(filled)/Double(right-left)
        }
        for start in mask.indices where mask[start] != 0 {
            let kind = mask[start]
            var queue = [start], next = 0, sx = 0, sy = 0
            mask[start] = 0
            while next < queue.count {
                let i = queue[next]; next += 1
                let x = i%w, y = i/w; sx += x; sy += y
                for (dx,dy) in [(-1,0),(1,0),(0,-1),(0,1)] {
                    let xx=x+dx, yy=y+dy
                    if xx >= 0 && xx < w && yy >= 0 && yy < h {
                        let j=yy*w+xx
                        if mask[j] == kind { mask[j]=0; queue.append(j) }
                    }
                }
            }
            let n=queue.count
            let target=VisualTarget(x: Double(sx)/Double(n*w), y: Double(sy)/Double(n*h), pixels:n)
            let playerBar: Bool = {
                guard kind == 1, n >= 4, abs(target.x-0.5) < 0.035, abs(target.y-0.56) < 0.025 else { return false }
                let xs = queue.map { $0 % w }, ys = queue.map { $0 / w }
                let width = xs.max()!-xs.min()!+1, height = ys.max()!-ys.min()!+1
                return height <= 3 && width >= 2 && width >= height*2
            }()
            if kind == 15 && n>=10 && n<1300 {result.threats.append(target)}
            if kind == 15 && n>=60 && n<8000 {
                let xs=queue.map {$0%w},ys=queue.map {$0/w}
                let width=xs.max()!-xs.min()!+1,height=ys.max()!-ys.min()!+1
                if width>=22 && height>=14 && width<=height*3 && height<=width*2 {
                    result.hazards.append(VisualHazard(x:Double(xs.min()!)/Double(w),y:Double(ys.min()!)/Double(h),width:Double(width)/Double(w),height:Double(height)/Double(h)))
                }
            }
            if kind == 14 && n>=40 && n<1500 && target.y<0.80 {
                let xs=queue.map {$0%w},ys=queue.map {$0/w}
                let width=xs.max()!-xs.min()!+1,height=ys.max()!-ys.min()!+1
                // Thin white spell rings share ghost colors, but not the
                // filled silhouette of the translucent sprite.
                if width>=5 && height>=5 && n*4>=width*height {result.threats.append(target)}
            }
            if kind == 18 && n>=12 && n<2500 && target.y<0.80 {
                let xs=queue.map {$0%w},ys=queue.map {$0/w}
                let width=xs.max()!-xs.min()!+1,height=ys.max()!-ys.min()!+1
                if width>=4 && height>=5 && n*8>=width*height {result.threats.append(target)}
            }
            if kind == 17 && n >= (temple ? 3 : 6) && n<=40 {
                let xs=queue.map {$0%w},ys=queue.map {$0/w}
                let width=xs.max()!-xs.min()!+1,height=ys.max()!-ys.min()!+1
                if width>=2 && height>=2 && width<=8 && height<=9 && (!temple || hypot(target.x-0.5,target.y-0.56)>0.05) {result.drops.append(target)}
            }
            if kind == 16 && n>=20 && n<700 && target.y<0.80 {
                let xs=queue.map {$0%w},ys=queue.map {$0/w}
                let width=xs.max()!-xs.min()!+1,height=ys.max()!-ys.min()!+1
                if width>=4 && height>=5 && n*3>=width*height {result.threats.append(target)}
            }
            if kind == 13 && n>=40 {
                let xs=queue.map {$0%w}, ys=queue.map {$0/w}
                let width=xs.max()!-xs.min()!+1, height=ys.max()!-ys.min()!+1
                if width>=12 && height>=10 {
                    result.hazards.append(VisualHazard(x:Double(xs.min()!)/Double(w),y:Double(ys.min()!)/Double(h),width:Double(width)/Double(w),height:Double(height)/Double(h)))
                }
            }
            if playerBar {
                // The green fill shrinks leftward, but the full bar remains centered.
                if result.player == nil || n > result.player!.pixels { result.player=VisualTarget(x:0.5,y:target.y,pixels:n) }
            } else if (kind == 1 || kind == 10), n >= 4 {
                let xs = queue.map { $0 % w }, ys = queue.map { $0 / w }
                let width = xs.max()!-xs.min()!+1, height = ys.max()!-ys.min()!+1
                // Health bars stay visible through trees even when sprite colors
                // are hidden. Exclude the camera-centered player's own bar.
                // The camera-centered caster has a second horizontal bar
                // above their head. It is casting progress, not an enemy.
                let ownBar = abs(target.x-0.5) < 0.04 &&
                    (abs(target.y-0.56) < 0.025 || abs(target.y-0.395) < 0.012)
                if !ownBar && height <= 3 && width >= 3 && width >= height*3 && width <= 20 {
                    result.threats.append(VisualTarget(x:target.x,y:target.y-0.04,pixels:n))
                }
            } else if kind == 11 && n >= 10 && n < 600 && target.y < 0.80 { result.threats.append(target) }
            else if kind == 2 && n >= 10 && n < 1300 && target.y < 0.80 { result.threats.append(target) }
            else if kind == 2 && n >= 1300 && n < 12000 {
                // Overlapping Poring sprites merge into one component. Its
                // centroid can sit inside the player's exclusion footprint;
                // retain occupied patches around the swarm instead of dropping it.
                var patches: [Int: (x: Int, y: Int, count: Int)] = [:]
                for pixel in queue {
                    let x = pixel % w, y = pixel / w
                    let cell = (y / 12) * ((w + 11) / 12) + x / 12
                    let prior = patches[cell] ?? (0, 0, 0)
                    patches[cell] = (prior.x + x, prior.y + y, prior.count + 1)
                }
                for cell in patches.keys.sorted() {
                    let patch = patches[cell]!
                    guard patch.count >= 10 else { continue }
                    let target = VisualTarget(x: Double(patch.x)/Double(patch.count*w),
                        y: Double(patch.y)/Double(patch.count*h), pixels: patch.count)
                    if target.y < 0.80 { result.threats.append(target) }
                }
            }
            else if kind == 8 && n >= 70 && n < 1500 { result.threats.append(target); result.blueThreats.append(target) }
            else if kind == 7 && n >= 40 && n < 1500 && target.y < 0.80 { result.threats.append(target) }
            else if kind == 3 && n >= 6 && n < 70 { result.drops.append(target) }
            else if kind == 9 && n >= 3 && n <= 45 {
                let xs = queue.map { $0 % w }, ys = queue.map { $0 / w }
                let width = xs.max()!-xs.min()!+1, height = ys.max()!-ys.min()!+1
                if width <= 10 && height <= 10 && width >= 2 && height >= 2 { result.drops.append(target) }
            }
            else if kind == 12 && n >= 8 && n <= 100 {
                // Compact horizontal white/cyan ground glow beneath equipment.
                // This target exists only after victory, never during combat.
                let xs = queue.map { $0 % w }, ys = queue.map { $0 / w }
                let width = xs.max()!-xs.min()!+1, height = ys.max()!-ys.min()!+1
                if width >= 3 && width <= 18 && height >= 2 && height <= 8 && Double(width) >= Double(height)*1.3 {
                    // Lingering spell rings break into small horizontal pieces
                    // after downsampling. Their surrounding white arc is much
                    // brighter than an isolated ground-item shadow/glow.
                    var nearbyBrightPixels = 0
                    for yy in max(0,ys.min()!-6)...min(h-1,ys.max()!+6) {
                        for xx in max(0,xs.min()!-6)...min(w-1,xs.max()!+6) {
                            let i = (yy*w+xx)*4
                            if min(bytes[i],min(bytes[i+1],bytes[i+2])) > 220 { nearbyBrightPixels += 1 }
                        }
                    }
                    if nearbyBrightPixels < 12 {
                        result.drops.append(target)
                        result.equipmentDrops.append(target)
                    }
                }
            }
            else if kind == 3 && n >= 70 && n < 1500 { result.threats.append(target) }
            else if kind == 6 && n >= 60 && n < 2000 {
                let xs = queue.map { $0 % w }, ys = queue.map { $0 / w }
                let width = Double(xs.max()!-xs.min()!+1)/Double(w)
                let height = Double(ys.max()!-ys.min()!+1)/Double(h)
                if width > 0.025 && height > 0.02 {
                    result.hazards.append(VisualHazard(x:Double(xs.min()!)/Double(w), y:Double(ys.min()!)/Double(h), width:width, height:height))
                }
            }
            else if kind == 4 && n >= 5 && n < 60 { result.chests.append(target) }
            else if kind == 5 && n >= 5 && n < 60 {
                result.minimapPlayerCandidates.append(target)
                // Arrow rotation can put dark ground at its centroid. A magnet
                // has blue poles around the red body; the player arrow does not.
                let xs = queue.map { $0 % w }, ys = queue.map { $0 / w }
                var bluePoles = 0
                for yy in max(0,ys.min()!-2)...min(h-1,ys.max()!+2) {
                    for xx in max(0,xs.min()!-2)...min(w-1,xs.max()!+2) {
                        let i=(yy*w+xx)*4
                        let r=Int(minimapBytes[i]),g=Int(minimapBytes[i+1]),b=Int(minimapBytes[i+2])
                        if b > 160 && b > g*104/100 && b > r*95/100 && r > g*102/100 { bluePoles += 1 }
                    }
                }
                if bluePoles >= 2 {
                    result.magnets.append(target)
                } else if result.minimapPlayer == nil || n > result.minimapPlayer!.pixels { result.minimapPlayer = target }
            }
        }
        result.chests = VisualMapChestLid.validate(result.chests, in: image)
        for lid in VisualMapChestLid.detect(image) {
            if !result.chests.contains(where: { hypot(($0.x-lid.x)*920,($0.y-lid.y)*Double(image.height)*920/Double(image.width)) < 6 }) {
                result.chests.append(lid)
            }
        }
        // Tiny gold fragments attached to the player arrow are not new chests.
        if let marker = result.minimapPlayer {
            result.chests.removeAll { $0.pixels <= 6 && hypot($0.x-marker.x, ($0.y-marker.y)*0.67) < 0.0045 }
        }
        if let marker = result.minimapPlayer {
            let mx = Int(marker.x*Double(w)), my = Int(marker.y*Double(h))
            for (dx,dy) in [(-1,0),(1,0),(0,-1),(0,1)] {
                var samples: [Double] = []
                for step in 4...8 { for side in -1...1 {
                    let x = mx+dx*step-dy*side, y = my+dy*step+dx*side
                    if x >= 0 && x < w && y >= 0 && y < h {
                        let i=(y*w+x)*4
                        samples.append((Double(bytes[i])+Double(bytes[i+1]))/2)
                    }
                }}
                result.minimapClearance.append(samples.isEmpty ? 0 : samples.reduce(0,+)/Double(samples.count))
            }
        }
        // Low health changes the center health bar from green to red.
        // Confirm its adjacent dark horizontal backing, so the player does
        // not disappear from perception precisely when escape is critical.
        if result.player == nil {
            for y in Int(Double(h)*0.54)...Int(Double(h)*0.58) {
                var red = 0, dark = 0
                for x in Int(Double(w)*0.476)...Int(Double(w)*0.525) {
                    let i=(y*w+x)*4
                    let r=Int(bytes[i]), g=Int(bytes[i+1]), b=Int(bytes[i+2])
                    if r > 150 && g < 130 && r > g*15/10 && b < 100 { red += 1 }
                    if max(r,max(g,b)) < 95 { dark += 1 }
                }
                if red >= 1 && dark >= 10 {
                    result.player = VisualTarget(x:0.5,y:Double(y)/Double(h),pixels:red+dark)
                    break
                }
            }
        }
        if let player=result.player {
            // Purple boots and casting glow move with the character and are
            // not collectible ground gems. Loot inside this footprint is
            // already within contact range and needs no navigation target.
            result.drops.removeAll { abs($0.x-player.x) < 0.035 && $0.y > player.y-0.16 && $0.y < player.y+0.025 }
            result.equipmentDrops.removeAll { abs($0.x-player.x) < 0.035 && $0.y > player.y-0.16 && $0.y < player.y+0.025 }
            result.threats.removeAll { abs($0.x-player.x) < 0.035 && $0.y > player.y-0.16 && $0.y < player.y+0.025 }
            // Compare ground immediately ahead. Minimap rays span many world
            // units and cannot resolve a tree trunk beside the character.
            for (dx,dy) in [(-1.0,0.0),(1.0,0.0),(0.0,-1.0),(0.0,1.0),(-0.707,-0.707),(0.707,-0.707),(-0.707,0.707),(0.707,0.707)] {
                let cx = Int((player.x+dx*0.065)*Double(w))
                let cy = Int((player.y-0.02+dy*0.097)*Double(h))
                var light = 0.0, count = 0.0
                for yy in (cy-4)...(cy+4) { for xx in (cx-4)...(cx+4) {
                    guard xx>=0 && xx<w && yy>=0 && yy<h else { continue }
                    if textRects.contains(where: { $0.contains(CGPoint(x:Double(xx)/Double(w),y:Double(yy)/Double(h))) }) { continue }
                    let i=(yy*w+xx)*4
                    light += Double(bytes[i])*0.3 + Double(bytes[i+1])*0.59 + Double(bytes[i+2])*0.11
                    count += 1
                }}
                result.groundClearance.append(count > 0 ? light/count : -1)
            }
            // An occluded direction is unknown, not a dark obstacle or white road.
            let visible = result.groundClearance.filter { $0 >= 0 }.sorted()
            let neutral = visible.isEmpty ? 0 : visible[visible.count/2]
            result.groundClearance = result.groundClearance.map { $0 < 0 ? neutral : $0 }
        }
        return result
    }
}

// Local input contract: every direction transition releases obsolete keys.
struct MovementKeyState {
    private(set) var pressed = Set<UInt16>()
    mutating func update(to desired: Set<UInt16>) -> (up: Set<UInt16>, down: Set<UInt16>) {
        let changes = (pressed.subtracting(desired), desired.subtracting(pressed))
        pressed = desired
        return changes
    }
}

// Score a short swept path, not just an endpoint or summed repulsion.
// This keeps a loot goal from directing movement through a nearby monster,
// and biases open-space escape away from map borders.
enum VisualSteering {
    // Candidates arrive in boss-priority/distance order. Keep a safe target,
    // but do not let one blocked remembered marker starve every other chest.
    static func safeChestRoute(_ perception:BattlePerception,preferred:VisualTarget?,candidates:[VisualTarget],health:Double?,retreating:Bool)->VisualTarget? {
        if let preferred,safeChestEscape(perception,target:preferred,health:health,retreating:retreating) {return preferred}
        return candidates.first {safeChestEscape(perception,target:$0,health:health,retreating:retreating)}
    }
    static func safeChestEscape(_ perception:BattlePerception,target:VisualTarget,health:Double?,retreating:Bool)->Bool {
        guard !retreating,let health,health>=0.85,let player=perception.player,let marker=perception.minimapPlayer else {return false}
        let vx=(target.x-marker.x)*2275.4708,vy=(target.y-marker.y)*1561.5654
        let length=hypot(vx,vy)
        guard length>0.01 else {return false}
        let dx=vx/length,dy=vy/length
        for threat in perception.threats {
            let x=threat.x-player.x,y=(threat.y+0.02-player.y)*0.67
            let initial=hypot(x,y),along=max(0,min(0.10,x*dx+y*dy))
            let swept=hypot(x-dx*along,y-dy*along)
            if initial<0.055 || (swept<0.085 && swept<initial-0.005) {return false}
        }
        for step in [0.0,0.05,0.10] {
            let x=player.x+dx*step,y=player.y+dy*step/0.67
            if perception.hazards.contains(where:{x>$0.x-0.02 && x<$0.x+$0.width+0.02 && y>$0.y-0.02 && y<$0.y+$0.height+0.02}) {return false}
        }
        return true
    }

    static func requiresRetreat(_ perception: BattlePerception, critical: Bool) -> Bool {
        guard let player = perception.player else { return true }
        return perception.threats.contains {
            hypot($0.x-player.x,($0.y-player.y)*0.67) < (critical ? 0.23 : 0.10)
        }
    }

    static func hazardExit(_ perception: BattlePerception, _ hazard: VisualHazard) -> UInt16? {
        guard let player = perception.player else { return nil }
        let left=hazard.x-0.045, right=hazard.x+hazard.width+0.045
        let top=hazard.y-0.045, bottom=hazard.y+hazard.height+0.065
        guard player.x>=left && player.x<=right && player.y>=top && player.y<=bottom else { return nil }
        let exits: [(UInt16,Double)] = [(0,player.x-left),(2,right-player.x),(13,(player.y-top)*0.67),(1,(bottom-player.y)*0.67)]
        let brightest = perception.groundClearance.max() ?? 0
        func cost(_ index: Int) -> Double {
            var cost = exits[index].1
            if perception.groundClearance.count == 8 {
                cost += max(0,brightest-perception.groundClearance[index])/500
            }
            // The shortest boundary crossing can lead straight through a
            // pursuing pack. Check the entire exit segment in screen space.
            let vectors = [(-1.0,0.0),(1.0,0.0),(0.0,-1.0),(0.0,1.0)]
            let (dx,dy) = vectors[index]
            let length = exits[index].1
            var collisionRisk = 0.0
            for threat in perception.threats {
                let tx = threat.x-player.x, ty = (threat.y+0.02-player.y)*0.67
                let initial = hypot(tx,ty)
                let along = max(0,min(length,tx*dx+ty*dy))
                let swept = hypot(tx-dx*along,ty-dy*along)
                let end = hypot(tx-dx*length,ty-dy*length)
                // Permit escaping an existing overlap; penalize getting closer
                // along the path, including a contact before the endpoint.
                let approach = min(1,max(0,initial-swept)/0.04)
                let routeRisk = max(0,0.075-swept)*5*approach
                let endpointRisk = max(0,0.055-end)*3*min(1,max(0,initial-end)/0.04)
                collisionRisk = max(collisionRisk,routeRisk+endpointRisk)
            }
            return cost + collisionRisk
        }
        return exits.indices.min { cost($0)<cost($1) }.map { exits[$0].0 }
    }
    static func choose(_ perception: BattlePerception, preferred: Set<UInt16>, world: [Double], keepNearCenter: Bool = true, avoidVisualOcclusion: Bool = true, excludingDirection: Set<UInt16> = [], failedDirections: [Set<UInt16>] = [], restrictToTerrain: Bool = false, returnPoint: [Double]? = nil, worldUnitScale: Double = 1, patrolBoundary: Double? = nil) -> Set<UInt16> {
        let directions: [(Double,Double,Set<UInt16>)] = [
            (-1,0,[0]),(1,0,[2]),(0,-1,[13]),(0,1,[1]),
            (-0.707,-0.707,[0,13]),(0.707,-0.707,[2,13]),
            (-0.707,0.707,[0,1]),(0.707,0.707,[2,1])]
        let gx = (preferred.contains(2) ? 1.0 : 0) - (preferred.contains(0) ? 1.0 : 0)
        let gy = (preferred.contains(1) ? 1.0 : 0) - (preferred.contains(13) ? 1.0 : 0)
        let goalLength = max(1,hypot(gx,gy))
        guard let player=perception.player else {
            // Occlusion must not bypass failed-heading recovery. With no
            // reliable ground anchor, use only measured map traversability.
            let available=directions.filter {$0.2 != excludingDirection}
            let unfailed=available.filter {!failedDirections.contains($0.2)}
            var candidates=unfailed.isEmpty ? available : unfailed
            if let terrain=perception.terrain,world.count==2 {
                let clear=candidates.filter {terrain.clearSegment(from:world,dx:$0.0,dy: -$0.1,distance:12*worldUnitScale)}
                if !clear.isEmpty {candidates=clear}
            }
            func mapScore(_ d:(Double,Double,Set<UInt16>))->Double {
                var value=(d.0*gx+d.1*gy)/goalLength
                if perception.minimapClearance.count==4 {
                    let keys:[UInt16]=[0,2,13,1]
                    let floor=keys.indices.filter {d.2.contains(keys[$0])}.map {perception.minimapClearance[$0]}.min() ?? 0
                    value += floor/100
                }
                return value
            }
            return candidates.max {mapScore($0)<mapScore($1)}?.2 ?? []
        }
        let threats = perception.threats.filter { hypot($0.x-player.x,($0.y+0.02-player.y)*0.67) < 0.26 }
        let contactDanger = requiresRetreat(perception,critical:false)
        func score(_ direction: (Double,Double,Set<UInt16>)) -> Double {
            let (dx,dy,keys) = direction
            var value = (dx*gx+dy*gy)/goalLength * 0.6
            // Discourage cycling through previously blocked headings, but let
            // current contact danger outweigh this historical penalty.
            if failedDirections.contains(keys) { value -= contactDanger ? 0.15 : 1.5 }
            var nearest = 0.2
            for threat in threats {
                let tx = threat.x-player.x, ty = (threat.y+0.02-player.y)*0.67
                let initial = hypot(tx,ty)
                let along = max(0,min(0.065,tx*dx+ty*dy))
                let swept = hypot(tx-dx*along,ty-dy*along)
                let end = hypot(tx-dx*0.065,ty-dy*0.065)
                nearest = min(nearest,end)
                // Penalize moving toward a contact, not an unavoidable initial overlap.
                if swept < 0.06 && end < initial { value -= (0.06-swept)*100 }
                value -= 0.012/max(0.025,end)
            }
            // The final steering pass must not undo a ground-hazard exit in
            // favor of an attractive loot target or bright patch of terrain.
            for hazard in perception.hazards {
                let left=hazard.x-0.015, right=hazard.x+hazard.width+0.015
                let top=(hazard.y-0.015)*0.67, bottom=(hazard.y+hazard.height+0.015)*0.67
                func clearance(_ x:Double,_ y:Double)->Double {
                    if x>=left && x<=right && y>=top && y<=bottom {
                        return -min(x-left,right-x,y-top,bottom-y)
                    }
                    return hypot(max(left-x,0,x-right),max(top-y,0,y-bottom))
                }
                let start=clearance(player.x,player.y*0.67)
                let end=clearance(player.x+dx*0.065,player.y*0.67+dy*0.065)
                if start<0 {
                    value += max(-0.1,min(0.1,end-start))*40
                } else {
                    let crosses=[0.02,0.04,0.065].contains {
                        clearance(player.x+dx*$0,player.y*0.67+dy*$0)<0
                    }
                    if crosses { value -= 5 }
                }
            }
            // Once outside contact range, more distance is not inherently
            // better: rewarding it indefinitely starves ranged kills of XP
            // pickup and overwhelms the intended route with perpetual fleeing.
            value += min(nearest,0.10)*12
            if avoidVisualOcclusion && perception.groundClearance.count == 8, let index = directions.firstIndex(where: { $0.2 == keys }) {
                let brightest = perception.groundClearance.max() ?? 0
                // Ordinary grass is about 40 luminance below the dirt road.
                // Penalize stronger contrast, not every step off the bright road.
                value -= min(2.5,max(0,brightest-perception.groundClearance[index]-45)/60)
            } else if avoidVisualOcclusion && perception.minimapClearance.count == 4 {
                let mapKeys: [UInt16] = [0,2,13,1]
                let clearance = mapKeys.indices.filter { keys.contains(mapKeys[$0]) }
                    .map { perception.minimapClearance[$0] }.min() ?? 180
                value -= max(0,155-clearance)/45
            }
            if avoidVisualOcclusion, world.count == 2, let terrain = perception.terrain {
                let ahead = terrain.cost(world: [world[0]+dx*12*worldUnitScale,world[1]-dy*12*worldUnitScale])
                if ahead >= 99 { value -= 4 }
                else if ahead>7 { value -= min(2.4,Double(ahead-7)/5) }
            }
            if world.count == 2 {
                // A small ship map needs a sideways turn before retreat reaches
                // its end wall; do not force a direct return through pursuers.
                if let boundary=patrolBoundary {
                    let offsets=[world[0]-200,world[1]-200]
                    let steps=[dx,-dy]
                    for axis in 0..<2 {
                        let outward=steps[axis] * (offsets[axis]>=0 ? 1.0 : -1.0)
                        value -= max(0,outward)*min(4,max(0,abs(offsets[axis])-boundary)/(10*worldUnitScale)*4)
                    }
                }
                let cx = 200-world[0], cy = world[1]-200
                let distance = hypot(cx,cy)
                if keepNearCenter && distance > 45*worldUnitScale {
                    // Earlier weak pull lost to terrain brightness and orbiting,
                    // carrying fresh characters into the outer tree corridors.
                    // Contact escape still outranks returning toward the center.
                    let contact = threats.contains { hypot($0.x-player.x,($0.y+0.02-player.y)*0.67) < 0.10 }
                    let strength = min(2.4,(distance/worldUnitScale-45)/18) * (contact ? 0.25 : 1)
                    let rx = returnPoint.map {$0[0]-world[0]} ?? cx
                    let ry = returnPoint.map {world[1]-$0[1]} ?? cy
                    value += (dx*rx+dy*ry)/max(1,hypot(rx,ry)) * strength
                }
            }
            return value
        }
        let available = directions.filter { $0.2 != excludingDirection }
        let unblocked = available.filter { !failedDirections.contains($0.2) }
        let candidates = contactDanger || unblocked.isEmpty ? available : unblocked
        if restrictToTerrain, let terrain=perception.terrain, world.count == 2 {
            let clear = candidates.filter { terrain.clearSegment(from:world,dx:$0.0,dy: -$0.1,distance:12*worldUnitScale) }
            if patrolBoundary == nil && clear.contains(where: {$0.2 == preferred}) { return preferred }
            let unfailed=contactDanger ? clear : clear.filter { !failedDirections.contains($0.2) }
            if !unfailed.isEmpty { return unfailed.max { score($0)<score($1) }!.2 }
            // An icon can obscure all nearby floor. Do not re-score and undo
            // the recovery decision when the minimap supplies no safe evidence.
            return preferred
        }
        return candidates.max { score($0) < score($1) }?.2 ?? preferred
    }
}

// A normal spell cast can pause motion for around 1.8 seconds. Recovery must
// require a longer observed stall, otherwise it overrides safe movement on open ground.
enum VisualMotion {
    static func isTrapped(_ trail: [(Date,Double,Double)]) -> Bool {
        guard let first=trail.first, let last=trail.last,
              last.0.timeIntervalSince(first.0)>=6 else {return false}
        let xs=trail.map {$0.1}, ys=trail.map {$0.2}
        return hypot(xs.max()!-xs.min()!,ys.max()!-ys.min()!)<18
    }
    static func isStalled(_ trail: [(Date,Double,Double)], tolerance: Double = 2) -> Bool {
        guard let first = trail.first, let last = trail.last,
              last.0.timeIntervalSince(first.0) >= 2.4 else { return false }
        // Returning near an earlier position is not immobility. Kiting can
        // reverse direction while making substantial progress between endpoints.
        let xs=trail.map {$0.1},ys=trail.map {$0.2}
        return hypot(xs.max()!-xs.min()!,ys.max()!-ys.min()!) < tolerance
    }
}

// Keep strategic loot pursuit from immediately undoing a damage retreat.
// Victory loot remains handled separately by the caller.
struct VisualLootRecovery {
    private var blockedUntil = Date.distantPast
    mutating func allowsPursuit(retreating: Bool, critical: Bool, at now: Date) -> Bool {
        if retreating { blockedUntil = now.addingTimeInterval(12) }
        return !critical && !retreating && now >= blockedUntil
    }
}

// HUD damage is independent evidence when canopies hide nearby enemies.
// Retreat only toward recently traversed, higher-health positions, never a
// hard-coded map coordinate. A short lease bridges one missing OCR frame.
struct VisualRetreat {
    private var history: [(time: Date, health: Double, x: Double, y: Double)] = []
    private var target: [Double]?
    private var until = Date.distantPast

    mutating func observe(health: Double?, world: [Double], at now: Date) -> [Double]? {
        guard world.count == 2 else { return nil }
        history.removeAll { now.timeIntervalSince($0.time) > 6 }
        if now >= until || target.map({ hypot($0[0]-world[0],$0[1]-world[1]) < 4 }) == true {
            target = nil
        }
        if let health, health >= 0, health <= 1 {
            if target == nil {
                let safe = history.filter {
                    now.timeIntervalSince($0.time) >= 1.5 && $0.health-health >= 0.18 &&
                    hypot($0.x-world[0],$0.y-world[1]) >= 6 && hypot($0.x-world[0],$0.y-world[1]) <= 40
                }
                if let point = safe.max(by: { $0.health < $1.health }) {
                    target = [point.x, point.y]
                    until = now.addingTimeInterval(2)
                }
            }
            history.append((now,health,world[0],world[1]))
        }
        return target
    }
}

// A coarse traversal-cost map from rendered minimap pixels. It is deliberately
// independent of game internals and is valid only for the calibrated viewport.
struct VisualTerrain: Codable {
    let width: Int
    let height: Int
    let costs: [Int] // 99 = dark cliff/water; 1...6 = visible terrain cost
    let minX: Double
    let maxY: Double
    let stepX: Double
    let stepY: Double

    static func sample(bytes: [UInt8], width w: Int, height h: Int, dungeon: Bool = false, shipDeck: Bool = false, temple: Bool = false) -> VisualTerrain {
        let n = 64, left = 0.825, top = 0.078, spanX = 0.15, spanY = 0.204
        var costs: [Int] = []
        for y in 0..<n { for x in 0..<n {
            let px = Int((left+(Double(x)+0.5)/Double(n)*spanX)*Double(w))
            let py = Int((top+(Double(y)+0.5)/Double(n)*spanY)*Double(h))
            var samples: [Int] = []
            var markerSeen=false
            for yy in max(0,py-1)...min(h-1,py+1) { for xx in max(0,px-1)...min(w-1,px+1) {
                let i=(yy*w+xx)*4
                samples.append((Int(bytes[i])+Int(bytes[i+1]))/2)
                let r=Int(bytes[i]),g=Int(bytes[i+1]),b=Int(bytes[i+2])
                if (r>170 && ((g<100 && b<140) || (r>g*11/10 && b>g*85/100 && b>50))) ||
                    (r>155 && r>g*112/100 && g>b*16/10 && g>90) {markerSeen=true}
            }}
            samples.sort()
            let light = samples[samples.count/2]
            if shipDeck {
                let i=(py*w+px)*4,r=Int(bytes[i]),g=Int(bytes[i+1]),b=Int(bytes[i+2])
                let deck=light>75 && r>g*112/100 && g>b*125/100
                costs.append(markerSeen ? 7 : (deck ? 1 : 99))
            } else if temple {
                // Temple corridors are flat grey; bright linework denotes walls.
                let neutral = samples.filter { $0 >= 130 }.count < 2
                costs.append(markerSeen ? 7 : (light>=45 && light<120 && neutral ? 1 : 99))
            } else if dungeon {
                let i=(py*w+px)*4, r=Int(bytes[i]), g=Int(bytes[i+1]), b=Int(bytes[i+2])
                // Sewer floor is dim grey; the black void and green exterior
                // are not corridors. Outdoor brightness costs reject this floor.
                let marker = markerSeen
                // Player/boss arrows and chest glyphs cover the floor. Keep
                // them traversable at a penalty; do not turn their outline into
                // an artificial wall enclosing the route's starting point.
                costs.append(marker ? 7 : (light >= 35 && max(r,max(g,b))-min(r,min(g,b)) <= 28 ? 1 : 99))
            } else { costs.append(light < 70 ? 99 : 1+max(0,(190-light)/25)) }
        }}
        if dungeon || shipDeck {
            let raw=costs
            for y in 0..<n { for x in 0..<n where raw[y*n+x]<99 {
                var clearance=3
                for dy in -2...2 {for dx in -2...2 {
                    let xx=x+dx,yy=y+dy
                    if xx<0 || xx>=n || yy<0 || yy>=n || raw[yy*n+xx]>=99 {
                        clearance=min(clearance,max(abs(dx),abs(dy)))
                    }
                }}
                costs[y*n+x]=max(raw[y*n+x],1+(3-clearance)*8)
            }}
        }
        return VisualTerrain(width:n,height:n,costs:costs,
            minX:2275.4708*left-1846.4293,maxY:493.4274-1561.5654*top,
            stepX:2275.4708*spanX/Double(n),stepY:1561.5654*spanY/Double(n))
    }
    func index(world: [Double]) -> Int? {
        guard world.count == 2 else { return nil }
        let x=Int(floor((world[0]-minX)/stepX)), y=Int(floor((maxY-world[1])/stepY))
        return x>=0 && x<width && y>=0 && y<height ? y*width+x : nil
    }
    func point(_ index: Int) -> [Double] {
        [minX+(Double(index%width)+0.5)*stepX,maxY-(Double(index/width)+0.5)*stepY]
    }
    func cost(world: [Double]) -> Int { index(world:world).map { costs[$0] } ?? 99 }

    // Check intermediate cells too: an open endpoint can lie beyond a wall.
    // Ignore only the arrow's current cell; keep the fallback steering when
    // every direction is obscured, so a map marker cannot freeze movement.
    func clearSegment(from start:[Double], dx:Double, dy:Double, distance:Double) -> Bool {
        guard let origin=index(world:start) else { return false }
        let steps=max(1,Int(ceil(distance/(min(stepX,stepY)*0.4))))
        for step in 1...steps {
            let d=distance*Double(step)/Double(steps)
            guard let cell=index(world:[start[0]+dx*d,start[1]+dy*d]) else {return false}
            if cell != origin && costs[cell]>=99 {return false}
        }
        return true
    }

    func reachableGoal(from start: [Double], near goal: [Double]) -> [Double]? {
        guard let raw=index(world:start) else { return nil }
        let sx=raw%width, sy=raw/width
        let starts = (max(0,sy-2)...min(height-1,sy+2)).flatMap { y in
            (max(0,sx-2)...min(width-1,sx+2)).map { y*width+$0 }
        }.filter { costs[$0]<99 }
        guard let source=starts.min(by: { abs($0%width-sx)+abs($0/width-sy)<abs($1%width-sx)+abs($1/width-sy) }) else { return nil }
        var queue=[source],seen:Set<Int>=[source],cursor=0,best=source
        func distance(_ i:Int)->Double {let p=point(i);return hypot(p[0]-goal[0],p[1]-goal[1])}
        while cursor<queue.count {
            let i=queue[cursor];cursor+=1
            if distance(i)<distance(best){best=i}
            for (dx,dy) in [(0,1),(0,-1),(1,0),(-1,0)] {
                let x=i%width+dx,y=i/width+dy,j=y*width+x
                if x>=0 && x<width && y>=0 && y<height && costs[j]<99 && seen.insert(j).inserted {queue.append(j)}
            }
        }
        return point(best)
    }
    func route(from start: [Double], to goal: [Double]) -> [[Double]]? {
        guard let rawStart=index(world:start), let rawGoal=index(world:goal) else { return nil }
        // The player/chest marker can cover a cell; snap only to a nearby
        // visible cell, never silently route to a distant disconnected region.
        func snapped(_ index: Int) -> Int? {
            if costs[index]<99 { return index }
            let x=index%width,y=index/width
            for radius in 1...2 {
                var options:[Int]=[]
                for yy in max(0,y-radius)...min(height-1,y+radius) {
                    for xx in max(0,x-radius)...min(width-1,x+radius) where costs[yy*width+xx]<99 {
                        options.append(yy*width+xx)
                    }
                }
                if let best=options.min(by:{ costs[$0]<costs[$1] }) { return best }
            }
            return nil
        }
        guard let source=snapped(rawStart), let destination=snapped(rawGoal) else { return nil }
        var distance=[Double](repeating:.infinity,count:costs.count)
        var previous=[Int](repeating:-1,count:costs.count)
        var heap:[(Double,Int)]=[]
        func push(_ value:(Double,Int)) {
            heap.append(value);var i=heap.count-1
            while i>0 { let parent=(i-1)/2; if heap[parent].0<=heap[i].0 { break };heap.swapAt(i,parent);i=parent }
        }
        func pop() -> (Double,Int) {
            let first=heap[0],last=heap.removeLast()
            if !heap.isEmpty {
                heap[0]=last;var i=0
                while i*2+1<heap.count {
                    var child=i*2+1
                    if child+1<heap.count && heap[child+1].0<heap[child].0 { child+=1 }
                    if heap[i].0<=heap[child].0 { break };heap.swapAt(i,child);i=child
                }
            }
            return first
        }
        distance[source]=0;push((0,source))
        while !heap.isEmpty {
            let (score,current)=pop()
            if score>distance[current] { continue }
            if current==destination { break }
            let x=current%width,y=current/width
            for dy in -1...1 { for dx in -1...1 where dx != 0 || dy != 0 {
                let xx=x+dx,yy=y+dy
                guard xx>=0 && xx<width && yy>=0 && yy<height else { continue }
                let next=yy*width+xx
                guard costs[next]<99 else { continue }
                if dx != 0 && dy != 0 && (costs[y*width+xx]>=99 || costs[yy*width+x]>=99) { continue }
                let move=(dx != 0 && dy != 0 ? 1.414 : 1.0)*Double(costs[next])
                let candidate=score+move
                if candidate<distance[next] { distance[next]=candidate;previous[next]=current;push((candidate,next)) }
            }}
        }
        guard distance[destination].isFinite else { return nil }
        var path:[Int]=[],current=destination
        while current != source { path.append(current);current=previous[current];if current<0 { return nil } }
        path.append(source)
        return path.reversed().map(point)
    }
    func waypoint(from start:[Double],to goal:[Double]) -> [Double]? {
        guard let path=route(from:start,to:goal) else { return nil }
        return path.dropFirst().first { hypot($0[0]-start[0],$0[1]-start[1])>=8 } ?? path.last
    }
}

// An encounter is retained even when no chest is detected. HUD disappearance
// and reaching a location are observations, never proof of a kill or pickup.
struct BossEncounterRecord: Codable {
    let id: Int
    var boss: String
    let firstSeen: Date
    var lastSeen: Date
    var lastMarker: VisualTarget?
    var markerSeenAt: Date?
    var hudAbsentSince: Date?
    var regionVisitedAt: Date?
}

struct BossLootRecord: Codable {
    var encounterID: Int? = nil
    let boss: String
    let marker: VisualTarget
    let detectedAt: Date
    var status = "pending"
    var pickerSeen = false
    var priceBefore: Int?
    var proof: String?
    var sourceVerified = false
}

// Associate new minimap markers with a disappearing boss HUD, not the player's
// location. A HUD dropout alone is not a kill or a successful pickup.
struct VisualBossLootTracker {
    private(set) var records: [BossLootRecord] = []
    private(set) var encounters: [BossEncounterRecord] = []
    private var encounterID: Int?
    private var activeBoss: String?
    private var bossLocation: (Double,Double)?
    private var bossLocationSeenAt: Date?
    private var baseline: [VisualTarget] = []
    private var recentMarkers: [[VisualTarget]] = []
    private var bossFrames = 0
    private var absentFrames = 0
    private var absentSince: Date?
    private var candidates: [(VisualTarget,Int,Date)] = []
    private var missing: [Int:Int] = [:]
    static func same(_ a: VisualTarget, _ b: VisualTarget) -> Bool {
        hypot(a.x-b.x,(a.y-b.y)*0.67) < 0.004
    }
    var pending: [VisualTarget] { records.filter { $0.status == "pending" }.map(\.marker) }
    var trackingTransition: Bool { absentSince != nil }
    mutating func observe(boss: String?, chests: [VisualTarget], world: [Double], price: Int?, now: Date, location: VisualTarget? = nil) -> [String] {
        var events: [String] = []
        defer {
            recentMarkers.append(chests)
            if recentMarkers.count > 3 { recentMarkers.removeFirst() }
        }
        for i in records.indices where records[i].status == "pending" {
            let seen = chests.contains { Self.same($0,records[i].marker) }
            missing[i] = seen ? 0 : (missing[i] ?? 0)+1
            let location = VisualMap.world(records[i].marker)
            let near = world.count == 2 && hypot(world[0]-location.x,world[1]-location.y) < 12
            if records[i].pickerSeen && near && (missing[i] ?? 0) >= 3,
               let old = records[i].priceBefore, let price, price > old {
                records[i].status = "collected"
                records[i].proof = "nearby chest picker, higher chest price, marker absent in three battle frames; " + (records[i].sourceVerified ? "near independently observed boss dot" : "boss source unverified")
                events.append("boss loot candidate collected: \(records[i].boss) at \(Int(location.x)),\(Int(location.y))")
            } else if now.timeIntervalSince(records[i].detectedAt) > 120 && (missing[i] ?? 0) >= 5 {
                records[i].status = "unverified_missing"
                events.append("boss loot unverified: \(records[i].boss); marker missing without complete pickup evidence")
            }
        }
        if let boss {
            if activeBoss == nil || (boss != "头目" && activeBoss != "头目" && activeBoss != boss) {
                activeBoss = boss; baseline = []; bossFrames = 0
                encounterID = encounters.count
                encounters.append(BossEncounterRecord(id: encounters.count, boss: boss, firstSeen: now, lastSeen: now))
                bossLocation = nil; bossLocationSeenAt = nil
                for chest in recentMarkers.flatMap({ $0 }) + chests where !baseline.contains(where: { Self.same($0,chest) }) {
                    baseline.append(chest)
                }
                events.append("boss loot baseline: \(boss); \(chests.count) existing markers")
            }
            if activeBoss == "头目", boss != "头目" { activeBoss = boss }
            if let id = encounterID {
                encounters[id].boss = activeBoss ?? boss
                encounters[id].lastSeen = now
                encounters[id].hudAbsentSince = nil
                encounters[id].regionVisitedAt = nil
                if let location {
                    encounters[id].lastMarker = location
                    encounters[id].markerSeenAt = now
                }
            }
            if let location {
                let p = VisualMap.world(location); bossLocation = (p.x,p.y); bossLocationSeenAt = now
            }
            bossFrames += 1; absentFrames = 0; absentSince = nil; candidates = []
            // Freeze the pre-fight baseline: drops can appear before the HUD
            // finishes disappearing. Adding those frames would erase the target.
            return events
        }
        guard let activeBoss, bossFrames >= 2 else { return events }
        absentFrames += 1
        if absentSince == nil { absentSince = now }
        if absentFrames >= 3, let id = encounterID {
            encounters[id].hudAbsentSince = absentSince
            if let seen = encounters[id].markerSeenAt,
               absentSince!.timeIntervalSince(seen) <= 5,
               let marker = encounters[id].lastMarker, world.count == 2 {
                let p = VisualMap.world(marker)
                if hypot(p.x-world[0],p.y-world[1]) <= 4, encounters[id].regionVisitedAt == nil {
                    encounters[id].regionVisitedAt = now
                    events.append("boss last visible region visited: encounter \(id); pickup not yet verified")
                }
            }
        }
        if absentFrames == 3 { events.append("boss HUD absent: \(activeBoss); watching for new chest markers") }
        guard now.timeIntervalSince(absentSince!) <= 20 else {
            if !records.contains(where: { $0.encounterID == encounterID }) {
                events.append("boss loot unverified: \(activeBoss); no confirmed new marker after HUD disappeared")
            }
            self.activeBoss = nil; candidates = []; absentSince = nil
            return events
        }
        let reliableLocation = bossLocationSeenAt.map { absentSince!.timeIntervalSince($0) <= 5 } == true ? bossLocation : nil
        let newMarkers = chests.filter { chest in
            if let reliableLocation {
                let p = VisualMap.world(chest)
                if hypot(p.x-reliableLocation.0,p.y-reliableLocation.1) > 12 { return false }
            }
            return !baseline.contains { Self.same($0,chest) } && !records.contains {
                // A confirmed collected box cannot permanently reserve its
                // location across different bosses. Keep pending/uncertain
                // targets and this encounter's records deduplicated.
                Self.same($0.marker,chest) && ($0.status != "collected" || $0.encounterID == encounterID)
            }
        }
        // A picker transition or the player arrow can briefly obscure a box.
        // Require repeated sightings, but do not require adjacent battle frames.
        // Retained candidates alone never create a record: it must be visible now.
        candidates.removeAll { now.timeIntervalSince($0.2) > 5 }
        for chest in newMarkers {
            if let i = candidates.firstIndex(where: { Self.same($0.0,chest) }) {
                candidates[i] = (chest,candidates[i].1+1,now)
            } else { candidates.append((chest,1,now)) }
        }
        for (marker,count,_) in candidates where count >= 2 && absentFrames >= 3
            && newMarkers.contains(where: { Self.same($0,marker) }) {
            records.append(BossLootRecord(encounterID:encounterID,boss:activeBoss,marker:marker,detectedAt:now,priceBefore:price,sourceVerified:reliableLocation != nil))
            let location = VisualMap.world(marker)
            events.append("boss loot target: \(activeBoss) new marker at \(Int(location.x)),\(Int(location.y)); pickup pending")
        }
        return events
    }
    mutating func noteChestPicker(world: [Double]) -> [String] {
        guard world.count == 2 else { return [] }
        let near = records.indices.filter { i in
            let p = VisualMap.world(records[i].marker)
            return records[i].status == "pending" && hypot(p.x-world[0],p.y-world[1]) < 12
        }
        guard near.count == 1, let i = near.first, !records[i].pickerSeen else { return [] }
        records[i].pickerSeen = true
        return ["boss loot chest interaction: \(records[i].boss); awaiting price and marker confirmation"]
    }
}

// Blue route chevrons in story maps; never used in ordinary survival combat.
enum VisualQuestRoute {
    static func markers(_ image: CGImage) -> [VisualTarget] {
        let w=460,h=Int(Double(image.height)/Double(image.width)*460)
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let rendered=bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return false}
            ctx.interpolationQuality = .high
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h));return true
        }
        guard rendered else {return []}
        var mask=[Bool](repeating:false,count:w*h)
        for y in 0..<h { for x in 0..<w {
            let nx=Double(x)/Double(w),ny=Double(y)/Double(h)
            guard ny>0.17 && ny<0.80 && nx>0.25 && nx<0.80 else {continue}
            let i=(y*w+x)*4,r=Int(bytes[i]),g=Int(bytes[i+1]),b=Int(bytes[i+2])
            mask[y*w+x]=b>65 && b>r*125/100 && b>g*107/100 && g>r*105/100
        }}
        var result:[VisualTarget]=[]
        for start in mask.indices where mask[start] {
            var queue=[start],cursor=0;mask[start]=false
            while cursor<queue.count {
                let p=queue[cursor];cursor+=1
                for dy in -1...1 {for dx in -1...1 {
                    let x=p%w+dx,y=p/w+dy
                    guard x>=0 && x<w && y>=0 && y<h else {continue}
                    let q=y*w+x
                    if mask[q] {mask[q]=false;queue.append(q)}
                }}
            }
            let xs=queue.map{$0%w},ys=queue.map{$0/w}
            let width=xs.max()!-xs.min()!+1,height=ys.max()!-ys.min()!+1
            guard queue.count>=10 && queue.count<=180 && width>=5 && width<=18 && height>=4 && height<=16 else {continue}
            result.append(VisualTarget(x:Double(xs.reduce(0,+))/Double(queue.count*w),y:Double(ys.reduce(0,+))/Double(queue.count*h),pixels:queue.count))
        }
        return result
    }
    static func target(_ markers:[VisualTarget],previous:VisualTarget?,occlusionAge:Double = .infinity) -> VisualTarget? {
        let candidates=markers.filter {
            let dx=$0.x-0.5,dy=$0.y-0.56
            return hypot(dx,dy)>0.055 && hypot(dx,dy)<0.30
        }
        if candidates.isEmpty {return occlusionAge>=0 && occlusionAge<1.6 ? previous : nil}
        return candidates.min { a,b in
            func score(_ p:VisualTarget)->Double {
                let dx=p.x-0.5,dy=p.y-0.56
                var score=hypot(dx,dy)
                if let previous,dx*(previous.x-0.5)+dy*(previous.y-0.56)<0 {score+=0.12}
                return score
            }
            return score(a)<score(b)
        }
    }
}

// Moonlight Flower's gold rim encloses a neutral/green patch during the red
// full-screen warning. Fit HUD-occluded and edge-clipped ellipses, including
// centers outside the viewport. Night lighting leaves shelter ground mildly
// warm; distinguish it from the much stronger red wash outside the circle.
enum VisualMoonBell {
    // Fit the broad red pulse arc in perspective-corrected screen space.
    // Its contraction center can be outside the viewport; this is a search
    // direction only, never evidence that the player is inside a gold shelter.
    static func pulseCenter(_ image:CGImage)->VisualTarget? {
     let w=460,h=Int(Double(image.height)*460/Double(image.width))
     guard h>80 else { return nil }
     var b=[UInt8](repeating:0,count:w*h*4)
     let rendered=b.withUnsafeMutableBytes {raw -> Bool in
         guard let c=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,
             bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),
             bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
         c.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
     }
     guard rendered else { return nil }
     var mask=[Bool](repeating:false,count:w*h)
     for y in 45..<h-35 {for x in 1..<w-1 {if x>370 && y<105 {continue};if y>55 && y<80 && x>115 && x<345 {continue};let i=(y*w+x)*4;let r=Double(b[i]),g=Double(b[i+1]),v=Double(b[i+2]);mask[y*w+x]=r>80 && r>g*2 && r>v*1.6}}
     var best:[Double]?;var bestCount=0
     for start in mask.indices where mask[start] {var q=[start],j=0;mask[start]=false
     while j<q.count {let p=q[j];j+=1;for (dx,dy) in [(1,0),(-1,0),(0,1),(0,-1)] {let x=p%w+dx,y=p/w+dy;if x>=0 && x<w && y>=0 && y<h && mask[y*w+x] {mask[y*w+x]=false;q.append(y*w+x)}}}
     guard q.count>80 else {continue}
     let xs=q.map{Double($0%w)},ys=q.map{Double($0/w)}
     guard (ys.max()!-ys.min()!>Double(h)*0.35 || xs.max()!-xs.min()!>Double(w)*0.45) else {continue}
     let points=q.map{(Double($0%w)/Double(w),Double($0/w)/Double(w)/0.67)}
     // Least-squares circle: x²+y²+A*x+B*y+C=0. Reject singular or
     // poorly fitted arcs rather than guessing a direction from red blobs.
     var a=Array(repeating:Array(repeating:0.0,count:4),count:3)
     for (x,y) in points {let row=[x,y,1.0],z = -(x*x+y*y);for i in 0..<3 {for j in 0..<3 {a[i][j]+=row[i]*row[j]};a[i][3]+=row[i]*z}}
     var valid=true
     for i in 0..<3 {let pivot=(i..<3).max{abs(a[$0][i])<abs(a[$1][i])}!;a.swapAt(i,pivot);if abs(a[i][i])<0.000001 {valid=false;break};let d=a[i][i];for k in i..<4 {a[i][k]/=d};for j in 0..<3 where j != i {let d=a[j][i];for k in i..<4 {a[j][k]-=d*a[i][k]}}}
     guard valid else {continue};let cx = -a[0][3]/2,cy = -a[1][3]/2;let r2=cx*cx+cy*cy-a[2][3];guard r2>0 else {continue};let radius=sqrt(r2);let error=points.map{abs(hypot($0.0-cx,$0.1-cy)-radius)}.reduce(0,+)/Double(points.count)
     if radius>0.3 && radius<4 && error<0.025 && q.count>bestCount {best=[cx,cy*Double(w)*0.67/Double(h)];bestCount=q.count}
     }
     return best.map {VisualTarget(x:$0[0],y:$0[1],pixels:bestCount)}
    }

    static func shelterPrompt(_ text:String)->Bool {
        let text=text.filter {!$0.isWhitespace}
        return text.contains("躲到鐘下") || text.contains("月之鐘") || text.contains("鐘開啟了") || text.contains("躲到下面")
    }
    static func sealedPrompt(_ text:String)->Bool { text.contains("鐘被封印") }

    static func warningVisible(_ image: CGImage) -> Bool {
        let w=92, h=62
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let rendered=bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,
                bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
        }
        guard rendered else { return true }
        // Sample both outer ground strips, away from the central safe circle,
        // HUD and local attack effects. A missing rim alone can be occlusion.
        var fractions=[Double]()
        for strip in [7..<22,73..<86] {
            var red=0, total=0
            for y in 20..<48 { for x in strip {
                let i=(y*w+x)*4
                let r=Double(bytes[i]), g=Double(bytes[i+1]), b=Double(bytes[i+2])
                total+=1
                if r>35 && r>g*1.4 && r>b*1.2 { red+=1 }
            }}
            fractions.append(Double(red)/Double(total))
        }
        // A moving pulse boundary may leave one whole side dark while the
        // opposite side remains red. Local circles do not cover a tall strip.
        return (fractions.max() ?? 0)>0.5
    }

    static func detect(_ image: CGImage) -> VisualTarget? {
        let w=460, h=Int(Double(image.height)*460/Double(image.width))
        var bytes=[UInt8](repeating:0,count:w*h*4)
        let rendered=bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,
                bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h)); return true
        }
        guard rendered else { return nil }
        func eligible(_ x:Int,_ y:Int)->Bool {
            guard x>0 && x<w-1 && y>0 && y<h-1 else { return false }
            // Exclude player HUD, timer, minimap, skills and boss health bar.
            if y<44 && (x<162 || (x>178 && x<282)) { return false }
            if x>372 && y<100 { return false }
            if y>250 && x>155 && x<310 { return false }
            if y>55 && y<78 && x>118 && x<342 { return false }
            return true
        }
        func gold(_ x:Int,_ y:Int)->Double {
            guard eligible(x,y) else { return 0 }
            let i=(y*w+x)*4, r=Double(bytes[i]),g=Double(bytes[i+1]),b=Double(bytes[i+2])
            return r>50 && g>42 && r>g*1.04 && r<g*1.4 && g>b*1.25 ? 1:0
        }
        let angles=(0..<72).map { a -> (Double,Double) in
            let angle=Double(a)*Double.pi/36; return (cos(angle),sin(angle))
        }
        var best=(0.0,0,0,0,0)
        for aspect in [0.60,0.72] {
        for radius in stride(from:48,through:110,by:4) {
            for cy in stride(from:-80,to:h+80,by:4) {
                for cx in stride(from:-100,to:w+100,by:4) {
                    var hits=0.0, visible=0
                    for (cosine,sine) in angles {
                        let x=Double(cx)+Double(radius)*cosine
                        let y=Double(cy)+Double(radius)*aspect*sine
                        guard eligible(Int(x),Int(y)) else { continue }
                        visible+=1
                        var match=0.0
                        for dr in [-2.0,0,2] {
                            match=max(match,gold(Int(x+dr*cosine),Int(y+dr*aspect*sine)))
                        }
                        hits+=match
                    }
                    guard visible>=12 && hits/Double(visible)>=0.8 && hits/Double(visible)*(0.7+0.3*Double(visible)/72)>best.0*(0.7+0.3*Double(best.4)/72) else { continue }
                    var inside=0, neutral=0
                    for dy in stride(from:-radius/2,through:radius/2,by:6) {
                        for dx in stride(from:-radius/2,through:radius/2,by:6) {
                            let x=cx+dx,y=cy+dy
                            guard eligible(x,y) else { continue }
                            let i=(y*w+x)*4; inside+=1
                            if Double(bytes[i+1])>=Double(bytes[i])*0.80 { neutral+=1 }
                        }
                    }
                    if inside>=3 && Double(neutral)/Double(inside)>0.65 {
                        best=(hits/Double(visible),cx,cy,radius,visible)
                    }
                }
            }
        }
        }
        guard best.0 >= 0.8 else { return nil }
        return VisualTarget(x:Double(best.1)/Double(w),y:Double(best.2)/Double(h),pixels:best.4)
    }
}

struct VisualMoonBellShelter {
    private var until = Date.distantPast
    private var hardDeadline = Date.distantPast
    var visuallyConfirmed: Bool { settled }
    private(set) var followsPulse=false
    private(set) var destination: [Double]?
    private var settled=false
    private var lastShelter: [Double]?
    private var sealedPhase=false
    var hasKnownShelter:Bool {lastShelter != nil}
    private var previousWorld: ([Double], Date)?
    static func movementDuration(distance: Double, frameGap:Double = 0) -> Double {
        // A 0.4-second correction with one-second observation gaps repeatedly
        // releases movement while a caster is still waiting to walk. Bridge
        // one observed frame, but retain the 1.2-second stale-input limit.
        // A newly confirmed safe circle releases keys immediately in update().
        let short=distance < 6 ? max(0.12,distance/7*0.65) : 1.2
        return min(1.2,max(short,min(1.2,max(0,frameGap)+0.15)))
    }
    func isActive(at now: Date) -> Bool { now <= until }
    mutating func update(prompt: Bool, marker: VisualTarget?, player: VisualTarget?, world: [Double], at now: Date, sealed: Bool = false, warningVisible: Bool? = nil, pulseCenter: VisualTarget? = nil) -> Set<UInt16>? {
        if settled && marker == nil && !prompt && warningVisible == false {
            until = .distantPast; destination=nil; settled=false
        }
        if sealed { until = .distantPast; destination=nil; settled=false; sealedPhase=true }
        if prompt && !sealed {sealedPhase=false}
        if prompt && !sealed && now > until {
            until=now.addingTimeInterval(10.5); hardDeadline=now.addingTimeInterval(30)
            destination=lastShelter; settled=false; followsPulse=false
        }
        // The visible rim remains authoritative after a delayed frame crosses
        // the timer boundary. Do not permanently disable detection/holding.
        // A sealed phase still needs the explicit reopening prompt.
        if !sealedPhase, marker != nil, lastShelter != nil, now>until {
            until=now.addingTimeInterval(2);hardDeadline=now.addingTimeInterval(30)
            destination=destination ?? lastShelter;followsPulse=false
        }
        guard world.count == 2 else { return now <= until ? [] : nil }
        // Reject one-frame dropped digits such as y=246 becoming y=26.
        if let (previous, time)=previousWorld, now.timeIntervalSince(time)<3,
           hypot(world[0]-previous[0],world[1]-previous[1])>30 { return [] }
        previousWorld=(world,now)
        // The reopened pulse can outlast the initial timer even when the gold
        // rim is not detected. Visible warning evidence must preserve the hold.
        if now<=until && warningVisible == true {
            until=min(hardDeadline,max(until,now.addingTimeInterval(2)))
        }
        guard now <= until else {
            destination=nil
            // The next pulse reuses the same bell. Keep its vicinity while
            // fighting the seal adds, so reopening is reachable in a few seconds.
            if let lastShelter, hypot(lastShelter[0]-world[0],lastShelter[1]-world[1])>10 {
                var keys=Set<UInt16>()
                let dx=lastShelter[0]-world[0],dy=lastShelter[1]-world[1]
                if abs(dx)>3 { keys.insert(dx>0 ? 2:0) }
                if abs(dy)>3 { keys.insert(dy>0 ? 13:1) }
                return keys
            }
            return nil
        }
        // A visible circle extends the hold; do not leave merely because the
        // initial warning timer elapsed. Allow two seconds of visual occlusion.
        if marker != nil { until=min(hardDeadline,max(until,now.addingTimeInterval(2))) }
        guard world.count == 2 else { return [] }
        // A previously safe position can be displaced by knockback. Require
        // both HUD displacement and a visible rim outside the safe core before
        // unlocking; a lone fit jumping to the bell body must not break a hold.
        if settled, let destination, let marker, let player,
           hypot(world[0]-destination[0],world[1]-destination[1])>1.5,
           hypot((marker.x-player.x)/0.075,(marker.y-player.y)/0.065)>=1 {
            settled=false
        }
        if !settled, marker == nil, let pulseCenter, let player {
            destination=[world[0]+(pulseCenter.x-player.x)/(48.0/1840.0),
                         world[1]-(pulseCenter.y-player.y)/(32.0/1234.0)]
            followsPulse=true
        }
        if !settled, let marker, let player {
            followsPulse=false
            // Close the loop on the current image, not the first projected
            // coordinate: perspective and partial rim fits can shift it.
            let screenDX=marker.x-player.x, screenDY=marker.y-player.y
            if hypot(screenDX/0.075,screenDY/0.065)<1 {
                destination=world;lastShelter=world;settled=true
                return [] // Safely inside the inner ellipse: release immediately.
            }
            // Keep a short occlusion fallback in HUD space; every sighting
            // refreshes it so the player cannot walk through the visible bell.
            destination=[world[0]+(marker.x-player.x)/(48.0/1840.0),
                         world[1]-(marker.y-player.y)/(32.0/1234.0)]
            lastShelter=destination
        }
        // The warning precedes the visible gold rim. Yielding to ordinary
        // hazard retreat here carries the player away before the circle forms.
        guard let destination else { return [] }
        let dx=destination[0]-world[0],dy=destination[1]-world[1]
        var keys=Set<UInt16>()
        if abs(dx)>1.5 { keys.insert(dx>0 ? 2:0) }
        if abs(dy)>1.5 { keys.insert(dy>0 ? 13:1) }
        return keys // Empty explicitly holds inside the bell, never resumes patrol.
    }
}

// HUD timers and minimap markers can keep updating over a frozen world layer.
// Compare only the battlefield, tolerating small lighting/compositing noise.
struct VisualBattleSurfaceWatchdog {
    private var reference: [UInt8] = []
    private var unchangedSince: Date?
    static func sample(_ image: CGImage) -> [UInt8] {
        let rect=CGRect(x:Double(image.width)*0.2,y:Double(image.height)*0.32,
                        width:Double(image.width)*0.6,height:Double(image.height)*0.45)
        guard let crop=image.cropping(to:rect) else {return []}
        var bytes=[UInt8](repeating:0,count:128*96*4)
        let ok=bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx=CGContext(data:raw.baseAddress,width:128,height:96,bitsPerComponent:8,
                bytesPerRow:128*4,space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return false}
            ctx.draw(crop,in:CGRect(x:0,y:0,width:128,height:96));return true
        }
        return ok ? bytes : []
    }
    mutating func observe(_ pixels: [UInt8], at now: Date) -> Bool {
        guard pixels.count==128*96*4 else {self=Self();return false}
        var stable=[Bool](repeating:false,count:16)
        if reference.count==pixels.count {
            for tile in 0..<16 {
                var difference=0
                for y in (tile/4*24)..<(tile/4*24+24) {
                    for x in (tile%4*32)..<(tile%4*32+32) {
                        for channel in 0..<3 {
                            let i=(y*128+x)*4+channel
                            difference += abs(Int(reference[i])-Int(pixels[i]))
                        }
                    }
                }
                stable[tile]=Double(difference)/2304 < 6
            }
        }
        guard stable.filter({$0}).count>=14 && [5,6,9,10].allSatisfy({stable[$0]}) else {
            reference=pixels; unchangedSince=now; return false
        }
        return unchangedSince.map {now.timeIntervalSince($0)>=8} ?? false
    }
}
