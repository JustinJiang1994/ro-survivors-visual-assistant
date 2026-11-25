import AppKit
@main struct PipelineChecks {
    struct Frame: Decodable { let observations: [TextObservation] }
    static func main() throws {
        let fixtures = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("fixtures")
        let frame = try JSONDecoder().decode(Frame.self,from:Data(contentsOf:fixtures.appendingPathComponent("victory-banner-ocr.json")))
        let masks = VisualOcclusion.battleRects(frame.observations)
        func inspect(_ name: String) -> BattlePerception {
            let image = NSImage(contentsOf:fixtures.appendingPathComponent(name))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
            return VisualBattle.inspect(image,excluding:masks,lootPhase:true)
        }
        let runtime = inspect("victory-banner-runtime.png")
        precondition(!runtime.equipmentDrops.contains { $0.y > 0.29 && $0.y < 0.37 && $0.x > 0.25 && $0.x < 0.75 }, "Runtime OCR-to-vision pipeline must exclude victory text")
        let gear = inspect("victory-equipment-glow.png")
        precondition(gear.equipmentDrops.contains { abs($0.x-0.582)<0.012 && abs($0.y-0.486)<0.012 }, "Runtime text masking must retain the ground item glow")
        // Verify both native WebKit and PNG replay interpolation flags: spell
        // fragments differed between them in the actual failed pickup frame.
        for interpolate in [false,true] {
            func inspectRaw(_ name: String, excludeBanner: Bool = true) -> BattlePerception {
                let image = NSImage(contentsOf:fixtures.appendingPathComponent(name))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
                let raw = CGImage(width:image.width,height:image.height,bitsPerComponent:image.bitsPerComponent,
                    bitsPerPixel:image.bitsPerPixel,bytesPerRow:image.bytesPerRow,space:image.colorSpace!,
                    bitmapInfo:image.bitmapInfo,provider:image.dataProvider!,decode:nil,
                    shouldInterpolate:interpolate,intent:image.renderingIntent)!
                return VisualBattle.inspect(raw,excluding:excludeBanner ? masks : [],lootPhase:true)
            }
            let overlapping = inspectRaw("minimap-chest-magnet-overlap.png",excludeBanner:false)
            precondition(overlapping.chests.contains { abs($0.x-832.5/920)<0.003 && abs($0.y-114.5/617)<0.003 },
                "Magnet-overlapped middle chest must survive gold-component fragmentation")
            let directChest = inspectRaw("victory-ground-chest.png",excludeBanner:false)
            precondition(directChest.groundChests.count == 1 && abs(directChest.groundChests[0].x-0.365)<0.02,
                "Native snapshots and PNG replay must agree on ground chest position")
            let nightChests = inspectRaw("victory-night-ground-chests.png",excludeBanner:false)
            precondition(nightChests.groundChests.count == 2 &&
                nightChests.groundChests.contains { abs($0.x-0.789)<0.012 } &&
                nightChests.groundChests.contains { abs($0.x-0.824)<0.012 },
                "Dim purple night chests must retain both ground targets without detecting scattered coins")
            let spells = inspectRaw("victory-spell-fragments.png")
            precondition(spells.equipmentDrops.isEmpty, "Lingering spell arcs must not hijack post-victory equipment pursuit")
            let isolated = inspectRaw("victory-equipment-glow.png")
            precondition(isolated.equipmentDrops.contains { abs($0.x-0.582)<0.012 && abs($0.y-0.486)<0.012 },
                "Spell rejection must preserve the isolated ground candidate")
        }
        let chestImage = NSImage(contentsOf:fixtures.appendingPathComponent("victory-ground-chest.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
        let chestFrame = VisualBattle.inspect(chestImage,lootPhase:true)
        precondition(chestFrame.groundChests.count == 1 && abs(chestFrame.groundChests[0].x-0.365)<0.02 && abs(chestFrame.groundChests[0].y-0.37)<0.02,
            "Real missed chest must yield its ground contact point, not the miscalibrated minimap point")
        precondition(VisualBattle.inspect(chestImage).groundChests.isEmpty, "Ground chest steering must not alter combat perception")
        precondition(VisualBattle.inspect(chestImage,excluding:[CGRect(x:0.32,y:0.30,width:0.10,height:0.10)],lootPhase:true).groundChests.isEmpty,
            "Occluded chest cues must not become targets")
        for name in ["victory-gold-coins.png","tan-road-no-enemies.png","victory-banner-runtime.png"] {
            precondition(inspect(name).groundChests.isEmpty, "Coins, road and banner cannot become ground chests: \(name)")
        }
        for name in ["minimap-no-chest.png","tan-road-no-enemies.png"] {
            let image = NSImage(contentsOf:fixtures.appendingPathComponent(name))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
            precondition(VisualMapChestLid.detect(image).isEmpty,"Map terrain and player arrow must not match chest lids")
        }
        let canopyImage = NSImage(contentsOf:fixtures.appendingPathComponent("victory-chest-canopy.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
        var canopy = VisualBattle.inspect(canopyImage,lootPhase:true)
        canopy.threats = []; canopy.hazards = []; canopy.blueThreats = []
        precondition(VisualSteering.choose(canopy,preferred:[0],world:[174,233],keepNearCenter:false) != [0],
            "Saved missed chest frame reproduces the canopy steering override")
        precondition(VisualSteering.choose(canopy,preferred:[0],world:[174,233],keepNearCenter:false,avoidVisualOcclusion:false) == [0],
            "Close victory pickup must try moving through the canopy toward its known target")
        let waveImage=NSImage(contentsOf:fixtures.appendingPathComponent("cave-wave-banner.png"))!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
        let waveOCR=try JSONDecoder().decode(Frame.self,from:Data(contentsOf:fixtures.appendingPathComponent("cave-wave-banner.json")))
        let waveRaw=VisualBattle.inspect(waveImage)
        let waveMasked=VisualBattle.inspect(waveImage,excluding:VisualOcclusion.battleRects(waveOCR.observations))
        func inBanner(_ t:VisualTarget)->Bool {t.y>0.30 && t.y<0.36 && t.x>0.32 && t.x<0.67}
        precondition(waveRaw.threats.filter(inBanner).count>10,"Real wave text must reproduce phantom monsters")
        precondition(!waveMasked.threats.contains(where:inBanner),"Wave announcement glyphs must not block the open escape route")
        precondition(waveMasked.threats.contains {$0.x>0.58 && $0.y>0.48},"Masking wave text must retain the actual right-side enemies")
        print("Runtime OCR/vision victory-mask integration passed")
    }
}
