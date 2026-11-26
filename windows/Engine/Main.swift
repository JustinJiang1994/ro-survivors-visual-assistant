import Foundation
#if os(Windows)
import ucrt
#endif
struct HostAction:Codable {
    var kind:String;var key:Int?=nil;var x:Double?=nil;var y:Double?=nil;var fromX:Double?=nil;var fromY:Double?=nil
}
struct EngineRequest:Decodable {
    var command:String;var stage:String?;var difficulty:[Int]?;var directory:String?;var version:String?
    var rgbaPath:String?;var pngPath:String?;var width:Int?;var height:Int?;var observations:[TextObservation]?;var capturedAt:Double?
}
struct EngineResponse:Encodable {
    var active:Bool;var status:String;var scene:String;var actions:[HostAction];var keys:[UInt16];var leaseSeconds:Double;var reason:String
}
enum EngineError:Error {case invalidRequest}
struct RunRecord:Encodable {
    let stage:String;let difficulty:[Int];let bossLoot:[BossLootRecord];let bossEncounters:[BossEncounterRecord]
    let date:String;let resultText:[String];let chosenCards:[String];let codeVersion:String;let origin:String;let flowEvents:[String]
}
@main struct EngineMain {
    static func main() {
        let controller=PortableController()
        while let line=readLine() {
            do {
                let request=try JSONDecoder().decode(EngineRequest.self,from:Data(line.utf8))
                let response=try controller.process(request)
                print(String(decoding:try JSONEncoder().encode(response),as:UTF8.self))
            } catch {
                let response=EngineResponse(active:false,status:"引擎请求失败：\(error)",scene:"",actions:[HostAction(kind:"release")],keys:[],leaseSeconds:0,reason:"protocol failure")
                print(String(decoding:try! JSONEncoder().encode(response),as:UTF8.self))
                break
            }
            fflush(stdout)
        }
    }
}
