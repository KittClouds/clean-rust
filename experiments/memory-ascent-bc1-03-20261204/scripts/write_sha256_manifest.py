import hashlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
manifest=root/'BC1-03-SHA256SUMS.txt'
excluded={'BC1-03-SHA256SUMS.txt'}
files=[]
for p in root.rglob('*'):
 if not p.is_file(): continue
 rel=p.relative_to(root).as_posix()
 if rel in excluded or rel.startswith("BC1-03-LIBRARY-RUN-MANIFEST") or rel.startswith("results/BC1-03-LIBRARY-") or "__pycache__" in p.parts: continue
 h=hashlib.sha256()
 with p.open('rb') as stream:
  for block in iter(lambda:stream.read(1024*1024),b''):h.update(block)
 files.append((rel,p.stat().st_size,h.hexdigest()))
files.sort()
lines=['# BC1-03 source and artifact SHA-256 manifest','Generated: 2026-12-04','Digest: SHA-256; paths are relative to this workspace. Synthetic SQLite fixtures remain local.','Administrative Library request/readback records and this manifest itself are excluded.','Measured v04 executable digests are recorded in the frozen qualification receipt; exact measured files were not retained at closeout.']
lines.extend(f'{digest}  {size}  {rel}' for rel,size,digest in files)
manifest.write_text('\n'.join(lines)+'\n',encoding='utf-8')
print(f'files={len(files)} total_bytes={sum(x[1] for x in files)} manifest={manifest} sha256='+hashlib.sha256(manifest.read_bytes()).hexdigest())