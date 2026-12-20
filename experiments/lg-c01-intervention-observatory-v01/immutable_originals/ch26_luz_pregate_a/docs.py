from pathlib import Path
import ast,re,sysconfig,hashlib,tokenize,warnings,json
from alphabet import *
warnings.simplefilter('ignore')
root=Path(sysconfig.get_path('stdlib'))
def read():
    ds=[]; files={}
    for p in sorted(root.rglob("*.py")):
        path=p.relative_to(root)
        if {'test','tests','site-packages','dist-packages','ensurepip','idle_test'}&set(path.parts):continue
        with tokenize.open(p) as f:code=f.read()
        tree=ast.parse(code)
        texts=[ast.get_docstring(n) for n in ast.walk(tree) if isinstance(n,(ast.Module,ast.FunctionDef,ast.AsyncFunctionDef,ast.ClassDef))]
        texts=[s for s in texts if s]
        if texts:files[str(path)]=hashlib.sha256(p.read_bytes()).hexdigest()
        ds+=texts
    print('files docs words distinct split tokens',len(files),len(ds),sum(len(re.findall('[a-z]+',d.lower())) for d in ds),len(set(' '.join(ds).split())))
    Path('files.json').write_text(json.dumps(files,indent=1))
    return ds
if __name__=='__main__':
    ds=read()
    for seq in (set(' '.join(ds).split()),set(' '.join(ds))):
        rows={}
        for s in sorted(seq,key=lambda s:(len(s),s)):rows.setdefault(bits(s),s)
        print('examples', [ascii(s) for s in rows.values()])
        search(list(rows.values()))
