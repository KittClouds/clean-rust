import hashlib
from pathlib import Path
root=Path(__file__).resolve().parents[1]
manifest=root/'BC1-03-SHA256SUMS.txt'
fail=[];count=0;total=0
for line in manifest.read_text(encoding='utf-8').splitlines():
 if not line or line.startswith('#') or line.startswith('Generated:') or line.startswith('Digest:') or 'excluded.' in line or line.startswith('Measured v04'): continue
 parts=line.split(None,2)
 if len(parts)!=3: continue
 expected,size,rel=parts;p=root/rel;count+=1
 if not p.is_file(): fail.append((rel,'missing'));continue
 got=hashlib.sha256(p.read_bytes()).hexdigest();actual=p.stat().st_size;total+=actual
 if got!=expected or actual!=int(size):fail.append((rel,'hash/size mismatch'))
print(f'verified={count-len(fail)}/{count} total_bytes={total} failures={fail}')
raise SystemExit(1 if fail else 0)