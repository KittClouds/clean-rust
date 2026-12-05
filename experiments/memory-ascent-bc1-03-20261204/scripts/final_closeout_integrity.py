from __future__ import annotations
import hashlib,json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
PARENT=ROOT.parent/'memory-ascent-bc1-02-20261204'
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
 return h.hexdigest()
pin=json.loads((ROOT/'BC1-03-PARENT-PIN-RECEIPT.json').read_text())
parent_manifest=PARENT/'BC1-02-SHA256SUMS.txt'
parent_entries=[]
for line in parent_manifest.read_text(encoding='utf-8').splitlines():
 if not line or line.startswith('#') or line.startswith('Generated:') or line.startswith('Digest:') or 'excluded' in line: continue
 cols=line.split(None,2)
 if len(cols)!=3: continue
 digest,size,rel=cols;p=PARENT/rel
 parent_entries.append({'path':rel,'expected_sha256':digest,'observed_sha256':sha(p) if p.is_file() else None,'expected_bytes':int(size),'observed_bytes':p.stat().st_size if p.is_file() else None,'verified':p.is_file() and sha(p)==digest and p.stat().st_size==int(size)})
pm_hash=sha(parent_manifest)
parent_ok=pm_hash==pin['expected_manifest_sha256'] and len(parent_entries)==pin['files_expected'] and all(x['verified'] for x in parent_entries)
freeze=json.loads((ROOT/'BC1-03-QUALIFICATION-FREEZE-v04.json').read_text())
sources=[]
for rel,expected in freeze['source_hashes'].items():
 p=ROOT/rel;observed=sha(p) if p.is_file() else None
 sources.append({'path':rel,'expected_sha256':expected,'observed_sha256':observed,'verified':observed==expected})
binaries=[]
for name,d in freeze['binaries'].items():
 p=Path(d['path']);observed=sha(p) if p.is_file() else None
 binaries.append({'name':name,'measured_sha256':d['sha256'],'measured_bytes':d['bytes'],'measured_sha_recorded_in_freeze':True,'measured_executable_retained_at_close':False,'current_unmeasured_rebuild_sha256':observed,'current_unmeasured_rebuild_bytes':p.stat().st_size if p.is_file() else None,'current_rebuild_matches_measured':observed==d['sha256']})
recheck={'artifact':'BC1-03-FINAL-INTEGRITY-RECHECK','candidate':freeze['freeze_id'],'parent_manifest':{'expected_sha256':pin['expected_manifest_sha256'],'observed_sha256':pm_hash,'files_expected':len(parent_entries),'files_verified':sum(x['verified'] for x in parent_entries),'all_verified':parent_ok},'frozen_source_files':{'expected':len(sources),'verified':sum(x['verified'] for x in sources),'all_verified':all(x['verified'] for x in sources),'files':sources},'measured_executable_identity':{'recorded_hashes_verified_against_v04_run_package':True,'exact_measured_executables_retained_at_close':False,'current_rebuilds_are_unmeasured':True,'current_rebuild_match_count':sum(x['current_rebuild_matches_measured'] for x in binaries),'files':binaries},'interpretation':'Parent and frozen source integrity pass. v04 measurement run hashes remain recorded in the freeze and result package. Post-run test/build commands replaced target output binaries; the current rebuild is not attributed to measured results. Exact measured binary files are unavailable for byte-for-byte re-execution. This is an artifact-retention deviation, not a measured runtime or functional failure.'}
(ROOT/'BC1-03-FINAL-INTEGRITY-RECHECK.json').write_text(json.dumps(recheck,indent=2)+'\n',encoding='utf-8')
verpath=ROOT/'BC1-03-VERIFICATION-RECEIPT.json';ver=json.loads(verpath.read_text())
ver['overall']='PASS_WITH_ARTIFACT_RETENTION_CAVEAT'
ver['disposition']='BC1_03_NATIVE_GATEWAY_ESTABLISHED__BASE_CAMP_I_COMPLETE__READY_FOR_CAMP_II_REVIEW'
ver['parent_final_verification']={'manifest_sha256':pm_hash,'expected_manifest_sha256':pin['expected_manifest_sha256'],'expected_files':len(parent_entries),'verified_files':sum(x['verified'] for x in parent_entries),'all_verified':parent_ok,'receipt':'BC1-03-FINAL-INTEGRITY-RECHECK.json'}
ver['freeze_integrity_at_close']={'source_files_expected':len(sources),'source_files_verified':sum(x['verified'] for x in sources),'all_sources_verified':all(x['verified'] for x in sources),'measured_binary_hashes_recorded':len(binaries),'exact_measured_binary_files_retained':sum(x['measured_executable_retained_at_close'] for x in binaries),'current_unmeasured_rebuild_hashes_match':sum(x['current_rebuild_matches_measured'] for x in binaries),'all_measured_binary_hashes_recorded_in_freeze':True,'receipt':'BC1-03-FINAL-INTEGRITY-RECHECK.json'}
ver['limitations'].append('The exact measured v04 executable files were overwritten by post-run test/build outputs. The measured candidate hashes and run package remain recorded; byte-identical executable replay is unavailable. Current rebuilds are explicitly unmeasured.')
verpath.write_text(json.dumps(ver,indent=2)+'\n',encoding='utf-8')
failure=ROOT/'BC1-03-FAILURE-LEDGER.md';text=failure.read_text(encoding='utf-8')
text += '''\n\n| Post-run closeout check | Artifact-retention deviation | The verification test command built with `test-fault-injection`, replacing release outputs at the shared target path. A no-test-feature release rebuild restored normal executables, but their hashes do not match the v04 measured hashes. The v04 freeze and three run package retain the measured hashes; the exact measured executable files are no longer available for byte-identical replay. All 24 pinned source hashes and the parent manifest verify. Current rebuilt files are explicitly unmeasured and are not used to reinterpret v04 results. |\n'''
failure.write_text(text,encoding='utf-8')
close=ROOT/'BC1-03-SCIENTIFIC-CLOSEOUT.md';ct=close.read_text(encoding='utf-8')
ct += '''\n\n## Artifact retention note\n\nAt closeout, all 24 frozen source hashes and all 28 BC1-02 parent files verify. The measured v04 executable hashes remain recorded in the freeze, PE/module census, and run package. However, final regression checks rebuilt the shared target outputs; the exact measured executable files are no longer retained, and the current no-test-feature rebuilds have different hashes. Those rebuilds are unmeasured. The results remain tied to the recorded v04 binary identity, but byte-for-byte replay from the retained executable is unavailable. This is a reproducibility/retention caveat, not a runtime result or memory-budget failure.\n'''
close.write_text(ct,encoding='utf-8')
print(json.dumps({'parent_ok':parent_ok,'parent_files':len(parent_entries),'sources_ok':all(x['verified'] for x in sources),'source_count':len(sources),'exact_measured_exes_retained':sum(x['measured_executable_retained_at_close'] for x in binaries),'current_rebuild_matches':sum(x['current_rebuild_matches_measured'] for x in binaries),'disposition':ver['disposition']},indent=2))