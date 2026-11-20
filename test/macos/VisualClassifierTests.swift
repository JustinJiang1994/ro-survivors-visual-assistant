import Foundation
@main struct Checks {
 static func main() {
  func obs(_ s: String) -> TextObservation { TextObservation(text:s, confidence:1, x:0, y:0, width:1, height:1) }
  let cases: [(String, VisualScene)] = [("EXP 寶箱 暫停 繼續", .paused), ("EXP 寶箱 你死了 返回角色", .result), ("EXP 寶箱 選一張卡", .picker), ("EXP 寶箱 01:24", .battle), ("遠征 出發", .menu)]
  for (s, scene) in cases { precondition(VisualScene.classify([obs(s)]) == scene, s) }
  precondition(MageCardPolicy.choose([obs("10 / 100"), obs("火箭術 護甲")]) == "護甲")
  precondition(MageCardPolicy.choose([obs("80 / 100"), obs("火箭術 護甲")]) == "火箭術")
  let split = TextObservation(text: "（212,200）", confidence: 0.5, x: 0.9, y: 0.94, width: 0.06, height: 0.02)
  precondition(VisualPosition.read([obs("普隆德拉原野"), split]) == "(212,200)")
  precondition(VisualPosition.read([obs("(212,200)")]) == nil)
  let missingBracket = TextObservation(text: "227,200）", confidence: 0.5, x: 0.9, y: 0.94, width: 0.06, height: 0.02)
  precondition(VisualPosition.read([missingBracket]) == "(227,200)")
  print("10 visual classification/card policy checks passed")
 }
}
