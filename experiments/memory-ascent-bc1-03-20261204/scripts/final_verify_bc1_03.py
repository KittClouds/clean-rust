from __future__ import annotations
import hashlib, json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
PARENT=ROOT.parent/'memory-ascent-bc1-02-20261204'
manifest=PARENT/'BC1-02-SHA256SUMS.txt'
def sha(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for block in iter(lambda:f.read(1024*1024),b''): h.update(block)
    return h.hexdigest()
lines=manifest.read_text(encoding='utf-8').splitlines()
entries=[]
for line in lines:
    if not line or line.startswith('#') or line.startswith('Generated:') or line.startswith('Digest:') or 'excluded' in line: continue
    cols=line.split(None,2)
    if len(cols)!=3: continue
    digest,size,rel=cols
    p=PARENT/rel
    observed=sha(p) if p.is_file() else None
    actual_size=p.stat().st_size if p.is_file() else None
    entries.append({'path':rel,'expected_sha256':digest,'observed_sha256':observed,'expected_bytes':int(size),'observed_bytes':actual_size,'verified':observed==digest and actual_size==int(size)})
parent_hash=sha(manifest)
pin=json.loads((ROOT/'BC1-03-PARENT-PIN-RECEIPT.json').read_text(encoding='utf-8'))
parent_receipt={'artifact':'BC1-03-PARENT-FINAL-REVERIFICATION','parent_manifest_sha256':parent_hash,'expected_manifest_sha256':pin['expected_manifest_sha256'],'files_expected':len(entries),'files_verified':sum(e['verified'] for e in entries),'all_verified':parent_hash==pin['expected_manifest_sha256'] and all(e['verified'] for e in entries),'entries':entries}
(ROOT/'BC1-03-PARENT-FINAL-REVERIFICATION.json').write_text(json.dumps(parent_receipt,indent=2)+'\n',encoding='utf-8')
freeze=json.loads((ROOT/'BC1-03-QUALIFICATION-FREEZE-v04.json').read_text(encoding='utf-8'))
source_results=[]
for rel,expected in freeze['source_hashes'].items():
    p=ROOT/rel
    observed=sha(p) if p.is_file() else None
    source_results.append({'path':rel,'expected_sha256':expected,'observed_sha256':observed,'verified':observed==expected})
binary_results=[]
for name,data in freeze['binaries'].items():
    p=Path(data['path'])
    observed=sha(p) if p.is_file() else None
    binary_results.append({'path':str(p),'expected_sha256':data['sha256'],'observed_sha256':observed,'expected_bytes':data['bytes'],'observed_bytes':p.stat().st_size if p.is_file() else None,'verified':observed==data['sha256'] and p.stat().st_size==data['bytes']})
final={'artifact':'BC1-03-FINAL-INTEGRITY-RECHECK','freeze_id':freeze['freeze_id'],'parent':parent_receipt,'frozen_sources':{'expected':len(source_results),'verified':sum(x['verified'] for x in source_results),'all_verified':all(x['verified'] for x in source_results),'files':source_results},'frozen_binaries':{'expected':len(binary_results),'verified':sum(x['verified'] for x in binary_results),'all_verified':all(x['verified'] for x in binary_results),'files':binary_results}}
(ROOT/'BC1-03-FINAL-INTEGRITY-RECHECK.json').write_text(json.dumps(final,indent=2)+'\n',encoding='utf-8')
ver_path=ROOT/'BC1-03-VERIFICATION-RECEIPT.json'
ver=json.loads(ver_path.read_text(encoding='utf-8'))
ver['parent_final_verification']={'manifest_sha256':parent_hash,'expected_manifest_sha256':pin['expected_manifest_sha256'],'expected_files':len(entries),'verified_files':sum(e['verified'] for e in entries),'all_verified':parent_receipt['all_verified'],'receipt':'BC1-03-PARENT-FINAL-REVERIFICATION.json'}
ver['freeze_integrity_at_close']={'source_files_expected':len(source_results),'source_files_verified':sum(x['verified'] for x in source_results),'binaries_expected':len(binary_results),'binaries_verified':sum(x['verified'] for x in binary_results),'all_verified':all(x['verified'] for x in source_results+binary_results)}
if not (parent_receipt['all_verified'] and all(x['verified'] for x in source_results+binary_results)):
    ver['overall']='HOLD'; ver['disposition']='BC1_03_NATIVE_GATEWAY_HOLD__RESIDUALS_PRESERVED'
ver_path.write_text(json.dumps(ver,indent=2)+'\n',encoding='utf-8')
print(json.dumps({'parent_files':len(entries),'parent_verified':sum(e['verified'] for e in entries),'parent_manifest_sha256':parent_hash,'freeze_sources':len(source_results),'freeze_sources_verified':sum(x['verified'] for x in source_results),'binaries':len(binary_results),'binaries_verified':sum(x['verified'] for x in binary_results),'all_verified':final['parent']['all_verified'] and final['frozen_sources']['all_verified'] and final['frozen_binaries']['all_verified']},indent=2))