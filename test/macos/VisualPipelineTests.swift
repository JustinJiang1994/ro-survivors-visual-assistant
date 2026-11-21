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
        print("Runtime OCR/vision victory-mask integration passed")
    }
}
