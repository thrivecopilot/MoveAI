import fs from 'fs';
import path from 'path';
const {analyzeFrameData}=await import(path.resolve(process.env.WEB_DIR,'prototype/move-analyzer/orchestrator.js'));
const cs=JSON.parse(fs.readFileSync(process.argv[2]));const out=[];
for(const c of cs){const fr=c.frames.map(f=>({frameIndex:f.i,timestamp:Math.round(f.t*1000),keypointMap:Object.fromEntries(Object.entries(f.k).map(([n,v])=>[n,{name:n,x:v[0],y:v[1],displayY:1-v[1],z:0,confidence:v[2]}]))}));
 const r={name:c.name};try{const s=analyzeFrameData(fr,()=>{},c.aspect==null?{}:{aspect:c.aspect});
 r.score=s.overallScore;r.view=s.camera.angle;r.conf=s.camera.confidence;
 r.reps=s.reps.map(p=>{const d=s.depthMetrics.filter(m=>m.repNumber===p.repNumber);const k=s.kneeMetrics.filter(m=>m.repNumber===p.repNumber);return{n:p.repNumber,start:p.startFrame,bottom:p.bottomFrame,end:p.endFrame,full:p.isFullRep,atDepth:d.some(m=>m.isAtDepth),maxDepth:Math.max(-1,...d.map(m=>m.depthPercentage)),minKnee:Math.min(...k.map(m=>m.minAngle)),bias:p.deviations.find(d=>d.type==='torsoBias')?.magnitude??null}});
 r.fb=s.feedback.filter(f=>f.severity!=='good').map(f=>({kind:f.issueKind,sev:f.severity,rep:f.repNumber??0}));
 r.passed=s.checks?.passed??[];r.notJudged=s.checks?.notJudged??[];
 }catch(e){r.error=`${e.kind??e.code??''} ${e.message}`}out.push(r)}
fs.writeFileSync(process.argv[3],JSON.stringify(out));
