from __future__ import annotations
import hashlib,json
from datetime import datetime,timezone
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def digest(path):return hashlib.sha256(path.read_bytes()).hexdigest()
paths=[]
def add(rel,kind,label):
 p=root/rel
 if not p.is_file():raise FileNotFoundError(rel)
 ext=p.suffix.lower();mime={'.md':'text/markdown','.json':'application/json','.jsonl':'application/x-ndjson','.txt':'text/plain','.toml':'application/toml','.rs':'text/x-rust','.py':'text/x-python','.log':'text/plain'}.get(ext,'application/octet-stream')
 paths.append({'path':str(p.resolve()),'artifact_class':kind,'media_type':mime,'label':label})
for rel,kind,label in [
('BC1-03-NATIVE-GATEWAY-CONTRACT.md','design','Native gateway contract'),
('BC1-03-PARENT-PIN-RECEIPT.json','receipt','BC1-02 parent pin'),
('BC1-03-PARENT-FINAL-REVERIFICATION.json','receipt','Parent final reverification'),
('BC1-03-OPERATION-SCHEMAS.json','artifact','Eight operation schemas'),
('BC1-03-MCP-COMPATIBILITY-RECEIPT.json','receipt','Scoped MCP compatibility'),
('BC1-03-DEPENDENCY-AND-MODULE-CENSUS.json','receipt','Dependency and loaded-module census'),
('BC1-03-ALLOCATION-LIFECYCLE-ATLAS.md','summary','Allocation and lifecycle atlas'),
('BC1-03-MEMORY-TIMESERIES.jsonl','log','Three-run memory time series'),
('BC1-03-NATIVE-VS-MCP-ECONOMICS.json','summary','Native versus MCP economics'),
('BC1-03-ADMISSION-AND-AUTHORIZATION-RECEIPT.json','receipt','Admission and authorization controls'),
('BC1-03-VERIFICATION-RECEIPT.json','receipt','Final verification receipt'),
('BC1-03-FAILURE-LEDGER.md','summary','Failures and superseded attempts'),
('BC1-03-SCIENTIFIC-CLOSEOUT.md','summary','Scientific closeout'),
('BC1-03-FINAL-INTEGRITY-RECHECK.json','receipt','Final source and artifact integrity check'),
('BC1-03-SHA256SUMS.txt','receipt','Source and artifact digest manifest'),
('BC1-03-MEASUREMENT-CONTRACT.md','design','Frozen measurement contract'),
('BC1-03-QUALIFICATION-FREEZE-v04.json','receipt','Frozen v04 measured candidate identity'),
('BC1-03-QUALIFICATION-FREEZE-v03.json','receipt','Superseded v03 freeze'),
('BC1-03-QUALIFICATION-FREEZE-v02.json','receipt','Superseded v02 freeze'),
('BC1-03-QUALIFICATION-FREEZE.json','receipt','Initial freeze history'),
('BC1-03-ATTEMPT-v01-FAILURE.json','receipt','Preserved v01 harness failure'),
('BC1-03-ATTEMPT-v02-FAILURE.json','receipt','Preserved v02 sampler failure'),
('BC1-03-ATTEMPT-v03-COMPATIBILITY-REPAIR.json','receipt','Preserved v03 compatibility supersession'),
('scripts/qualify_gateway.py','artifact','Independent subprocess qualification harness'),
('results/bc1-03-release-v04-resource-summary.json','summary','Three fresh v04 runs'),
('results/bc1-03-release-v04-boundary-receipts.json','receipt','Interruption and backup recovery'),
('results/protocol-optional-metadata-probe.json','receipt','Optional MCP metadata probe'),
('results/independent-wire-census.json','receipt','Independent wire census'),
('results/allocation-probe.json','receipt','Separate allocation-instrumentation probe'),
('results/missing-payload-refusal.json','receipt','Missing-payload refusal diagnostic'),
('results/final-cargo-test-v04.log','log','Final release regression test output'),
('results/final-cargo-fmt-v04.log','log','Formatting check output'),
('results/final-cargo-clippy-v04.log','log','Clippy output'),
('results/final-cargo-build-release-v04.log','log','Post-run unmeasured release rebuild log'),
('results/post-test-feature-binary-check.json','receipt','Post-run binary-retention diagnostic')]:add(rel,kind,label)
for folder in ('src','tests'):
 for p in sorted((root/folder).rglob('*.rs')):add(p.relative_to(root).as_posix(),'artifact',f'Rust source: {p.name}')
for p in sorted((root/'scripts').glob('*.py')):add(p.relative_to(root).as_posix(),'artifact',f'Experiment script: {p.name}')
for rel,kind,label in [('Cargo.toml','design','Pinned package and build configuration'),('Cargo.lock','artifact','Locked Rust dependency graph')]:add(rel,kind,label)
freeze=json.loads((root/'BC1-03-QUALIFICATION-FREEZE-v04.json').read_text(encoding='utf-8'))
now=datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')
manifest={'campaign':'memory-ascent-base-camp-i','run_slug':f'bc1-03-native-gateway-{now.lower()}','title':'BC1-03 Native Gateway: The Economics of Computational Access','summary':'Bounded local Rust/MCP stdio gateway qualification completed on synthetic BC1 fixtures. Three fresh v04 runs passed the registered memory budgets, protocol, authorization, recovery and regression controls. Exact measured executable hashes are retained in the freeze and run package; post-run build outputs differ and are not treated as measured. No Camp II work or production deployment was started.','status':'succeeded','config_sha256':{'v04_freeze':digest(root/'BC1-03-QUALIFICATION-FREEZE-v04.json'),'measurement_contract':digest(root/'BC1-03-MEASUREMENT-CONTRACT.md'),'fixture':freeze['fixture']['sha256'],'parent_manifest':freeze['parent_manifest_sha256']},'source_sha256':{rel:sha for rel,sha in freeze['source_hashes'].items()},'provenance':{'produced_by':{'label':'codex','basis':'manifest_declared'},'retention':'metadata_only'},'review':{'kind':'ai_only','reviewers':[]},'tags':['memory-ascent','bc1-03','native-gateway','sqlite','mcp-stdio','synthetic-qualification','bounded-development'],'artifacts':paths}
out=root/'BC1-03-LIBRARY-RUN-MANIFEST.json'
out.write_text(json.dumps(manifest,indent=2)+'\n',encoding='utf-8')
print(json.dumps({'manifest':str(out),'run_slug':manifest['run_slug'],'artifact_count':len(paths),'excluded_payloads':'SQLite fixtures and payload DBs are not listed; metadata only.'},indent=2))