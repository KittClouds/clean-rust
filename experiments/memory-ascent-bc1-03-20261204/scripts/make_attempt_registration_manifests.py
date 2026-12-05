from __future__ import annotations
import hashlib,json
from datetime import datetime,timezone
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def artifact(rel,kind,label):
 p=root/rel
 if not p.is_file():raise FileNotFoundError(rel)
 mime={'.md':'text/markdown','.json':'application/json','.jsonl':'application/x-ndjson','.txt':'text/plain','.toml':'application/toml','.rs':'text/x-rust','.py':'text/x-python','.log':'text/plain'}.get(p.suffix.lower(),'application/octet-stream')
 return {'path':str(p.resolve()),'artifact_class':kind,'media_type':mime,'label':label}
def write_manifest(file,slug,title,summary,status,freeze_file,items):
 freeze=json.loads((root/freeze_file).read_text(encoding='utf-8'))
 now=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ').lower()
 doc={'campaign':'memory-ascent-base-camp-i','run_slug':f'{slug}-{now}','title':title,'summary':summary,'status':status,'config_sha256':{'qualification_freeze':sha(root/freeze_file),'measurement_contract':sha(root/'BC1-03-MEASUREMENT-CONTRACT.md')},'source_sha256':freeze.get('source_hashes',{}),'provenance':{'produced_by':{'label':'codex','basis':'manifest_declared'},'retention':'metadata_only'},'review':{'kind':'ai_only','reviewers':[]},'tags':['memory-ascent','bc1-03','native-gateway','superseded-attempt' if status!='succeeded' else 'completed-attempt'],'artifacts':[artifact(*item) for item in items]}
 p=root/file;p.write_text(json.dumps(doc,indent=2)+'\n',encoding='utf-8')
 return {'manifest':str(p),'run_slug':doc['run_slug'],'status':status,'artifacts':len(doc['artifacts'])}
out=[]
out.append(write_manifest('BC1-03-LIBRARY-RUN-MANIFEST-v01.json','bc1-03-v01-harness-incomplete','BC1-03 v01 — Incomplete harness census attempt','Preserved incomplete qualification attempt. Workload/admission ran, but a Windows console host was misclassified as an application child; final recovery/EOF measurements did not run. No result is counted as a qualifying measured run.','failed','BC1-03-QUALIFICATION-FREEZE.json',[
('BC1-03-ATTEMPT-v01-FAILURE.json','receipt','v01 failure receipt'),('BC1-03-QUALIFICATION-FREEZE.json','receipt','v01 frozen inputs'),('results/bc1-03-release-v01-run-1-memory.jsonl','log','v01 process timeseries')]))
out.append(write_manifest('BC1-03-LIBRARY-RUN-MANIFEST-v02.json','bc1-03-v02-sampler-incomplete','BC1-03 v02 — Incomplete sampler-gate attempt','Preserved incomplete qualification attempt. Functional workload and recovery completed, but sample density fell below the frozen cadence gate. Run was not counted and no automatic retry was used.','failed','BC1-03-QUALIFICATION-FREEZE-v02.json',[
('BC1-03-ATTEMPT-v02-FAILURE.json','receipt','v02 failure receipt'),('BC1-03-QUALIFICATION-FREEZE-v02.json','receipt','v02 frozen inputs'),('results/bc1-03-release-v02-failure-run-1.json','receipt','v02 failed-run summary'),('results/bc1-03-release-v02-run-1-memory.jsonl','log','v02 process timeseries')]))
out.append(write_manifest('BC1-03-LIBRARY-RUN-MANIFEST-v03.json','bc1-03-v03-complete-superseded','BC1-03 v03 — Complete measurements, compatibility superseded','Three v03 measurements completed and met the registered memory targets. A later protocol audit found an optional MCP metadata compatibility omission. The candidate was superseded, and its results are retained as historical evidence rather than attributed to v04.','succeeded','BC1-03-QUALIFICATION-FREEZE-v03.json',[
('BC1-03-ATTEMPT-v03-COMPATIBILITY-REPAIR.json','receipt','v03 supersession receipt'),('BC1-03-QUALIFICATION-FREEZE-v03.json','receipt','v03 frozen inputs'),('results/bc1-03-release-v03-resource-summary.json','summary','v03 three-run measurements'),('results/bc1-03-release-v03-run-1-memory.jsonl','log','v03 run 1 timeseries'),('results/bc1-03-release-v03-run-2-memory.jsonl','log','v03 run 2 timeseries'),('results/bc1-03-release-v03-run-3-memory.jsonl','log','v03 run 3 timeseries'),('results/protocol-optional-metadata-probe.json','receipt','v04 compatibility probe')]))
print(json.dumps(out,indent=2))