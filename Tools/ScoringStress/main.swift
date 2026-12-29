import Foundation
// usage: MoveAI in.json out.json   (analyzer prints go to stdout)
struct Case: Codable { let name:String; let aspect:Double?; let frames:[F] }
struct F: Codable { let i:Int; let t:Double; let k:[String:[Double]] }
let a=CommandLine.arguments
let cases=try JSONDecoder().decode([Case].self, from: Data(contentsOf: URL(fileURLWithPath:a[1])))
var out:[[String:Any]]=[]
for c in cases {
  let poses=c.frames.map{f in PoseDetectionResult(keypoints:f.k.map{PoseKeypoint(name:$0.key,position:CGPoint(x:$0.value[0],y:$0.value[1]),confidence:Float($0.value[2]))}, frameIndex:f.i, timestamp:Date(timeIntervalSince1970:f.t))}
  var r:[String:Any]=["name":c.name]
  switch SquatAnalyzer.analyzeFullSequence(poses, videoAspect:c.aspect) {
  case .failure(let e): r["error"]="\(e)"
  case .success(let s):
    r["score"]=s.overallScore; r["view"]=s.cameraAngle?.rawValue ?? "nil"; r["depthJudged"]=s.depthJudged
    r["reps"]=s.reps.map{rep -> [String:Any] in
      let d=s.depthMetrics.filter{$0.repNumber==rep.repNumber}
      let k=s.kneeMetrics.filter{$0.repNumber==rep.repNumber}
      return ["n":rep.repNumber,"start":rep.startFrame,"bottom":rep.bottomFrame,"end":rep.endFrame,"startT":rep.startTime,"bottomT":rep.bottomTime,"endT":rep.endTime,"full":rep.isFullRep,"atDepth":d.contains{$0.isAtDepth},"maxDepth":d.map{$0.depthPercentage}.max() ?? -1,"minKnee":k.map{$0.minAngle}.min() ?? -1]}
    r["fb"]=s.feedback.map{["kind":$0.issueKind?.rawValue ?? "-","sev":$0.severity.rawValue,"rep":$0.repNumber ?? 0,"t":$0.timestamp,"bias":$0.metrics?.first?.value ?? -1]}
    r["passed"]=s.checks?.passed.map(\.rawValue) ?? []; r["notJudged"]=s.checks?.notJudged.map(\.rawValue) ?? []
  }
  out.append(r)
}
try JSONSerialization.data(withJSONObject:out).write(to:URL(fileURLWithPath:a[2]))
