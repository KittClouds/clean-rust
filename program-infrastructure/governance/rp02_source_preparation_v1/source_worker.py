"""Materialize only the SHA-bound, tracked RP02 code baseline."""
from __future__ import annotations
import hashlib,json,stat,subprocess,sys
from pathlib import Path,PurePosixPath

def digest(data):return 'sha256:'+hashlib.sha256(data).hexdigest()

def no_reparse(path):
    for part in (path,*path.parents):
        if part.exists() and part.lstat().st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT:
            raise RuntimeError('source destination contains a reparse point')

def main():
    if len(sys.argv)!=3:raise RuntimeError('exact source plan and identity required')
    plan_path=Path(sys.argv[1]); data=plan_path.read_bytes()
    if digest(data)!=sys.argv[2]:raise RuntimeError('source plan changed')
    plan=json.loads(data); root=Path(plan['output_root'])
    no_reparse(root)
    if root.exists():raise RuntimeError('source destination exists')
    root.mkdir(parents=True,exist_ok=False)
    written=[]
    for row in plan['files']:
        relative=PurePosixPath(row['relative'])
        if (relative.is_absolute() or '..' in relative.parts or ':' in row['relative']
            or '\\' in row['relative'] or not row['relative'].startswith('library/')):
            raise RuntimeError('unsafe relative path')
        result=subprocess.run([plan['git'],'-C',plan['repository'],'cat-file','blob',
            plan['commit']+':'+row['git_path']],capture_output=True,check=True,timeout=10)
        raw=result.stdout
        if len(raw)!=row['bytes'] or digest(raw)!=row['sha256']:raise RuntimeError('source blob mismatch')
        target=root.joinpath(*relative.parts)
        target.parent.mkdir(parents=True,exist_ok=True)
        no_reparse(target.parent)
        with target.open('xb') as stream:stream.write(raw)
        written.append({'relative':row['relative'],'bytes':len(raw),'sha256':digest(raw)})
    actual={p.relative_to(root).as_posix() for p in root.rglob('*') if p.is_file()}
    if actual!={row['relative'] for row in written}:raise RuntimeError('source membership mismatch')
    receipt={'schema':'RP02_TRACKED_SOURCE_PREPARATION_V1','commit':plan['commit'],
        'plan_sha256':digest(data),'files':written,'status':'SOURCE_PREPARED',
        'dependency_staging':False,'compilation':False,'test_execution':False}
    with (root/'SOURCE-RECEIPT.json').open('x',encoding='utf-8') as stream:
        json.dump(receipt,stream,sort_keys=True,separators=(',',':'))
    print(json.dumps({'status':'SOURCE_PREPARED','files':len(written)}))

if __name__=='__main__':main()
