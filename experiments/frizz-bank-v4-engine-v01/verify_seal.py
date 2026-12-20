"""Fresh-process, read-only package verification; writes no files."""
import hashlib
import json
from pathlib import Path
import sys
sys.dont_write_bytecode=True

root=Path('C:/phoenix-target-overgraph/frizz-bank-v4-engine-20261009-v01')
seal=json.loads((root/'SEALED.json').read_text())
failures=[]
for path,record in seal['members'].items():
    file=Path(path)
    if not file.is_file():failures.append((path,'MISSING'));continue
    with file.open('rb') as stream:actual=hashlib.file_digest(stream,'sha256').hexdigest()
    if actual!=record['sha256'] or file.stat().st_size!=record['bytes']:failures.append((path,'DRIFT'))
computed=hashlib.sha256(json.dumps(seal['members'],sort_keys=True,separators=(',',':')).encode()).hexdigest()
assert computed==seal['root'],'SEAL_ROOT'
replay=json.loads((root/'SEAL-REPLAY.json').read_text())
assert replay['status']=='PASS' and replay['root']==computed
assert replay['seal_sha256']==hashlib.sha256((root/'SEALED.json').read_bytes()).hexdigest()
assert not failures,failures
print(json.dumps(dict(status='PASS',fresh_process=True,members=len(seal['members']),root=computed)))
