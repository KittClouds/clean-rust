import hashlib,json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
manifest_path=root/'data/gf03/POPULATION-MANIFEST-GF03-V01.json'
manifest=json.loads(manifest_path.read_text(encoding='utf-8'))
for item in manifest['fixtures']:
    src=root/item['file']; f=json.loads(src.read_text(encoding='utf-8')); out=[]
    out.append('|'.join(['META',f['role'],f['fixture_id'],f['kind'],str(f['n']),f['metric'] or 'none']))
    if f['coordinates'] is not None:
        for i,row in enumerate(f['coordinates']): out.append('C|'+str(i)+'|' + ','.join(format(x,'.17g') for x in row))
    if f['distances'] is not None:
        for i,row in enumerate(f['distances']): out.append('D|'+str(i)+'|' + ','.join(format(x,'.17g') for x in row))
    if f['edges'] is not None:
        for a,b,w in f['edges']: out.append('E|'+str(a)+'|'+str(b)+'|'+format(w,'.17g'))
    if f['external_query'] is not None: out.append('X|' + ','.join(format(x,'.17g') for x in f['external_query']))
    data=('\n'.join(out)+'\n').encode(); dst=src.with_suffix('.geo'); dst.write_bytes(data)
    item['control_file']=str(dst.relative_to(root)).replace('\\','/'); item['control_bytes']=len(data); item['control_sha256']=hashlib.sha256(data).hexdigest()
manifest_path.write_text(json.dumps(manifest,indent=2)+'\n',encoding='utf-8')
print('text fixtures',len(manifest['fixtures']),'manifest_sha256',hashlib.sha256(manifest_path.read_bytes()).hexdigest())
