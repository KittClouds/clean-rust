"""Pinned native execution. A per-row failure never becomes a world decision."""
import json
import subprocess
import time
from common import *

def verify_binary(path):
    if path==ENGINE:expected=read(V01/'SEALED.json')['engine_sha256']
    elif path==VALIDATOR:expected=read(V02/'VALIDATOR-v02.json')['sha256']
    else:expected=read(PACKAGE/'EXTENSION.json')['sha256']
    if sha(path)!=expected:raise RuntimeError('EXECUTABLE_DRIFT:'+str(path))

def run(command,log):
    start=time.perf_counter();p=subprocess.run([str(x) for x in command],capture_output=True,text=True)
    receipt=dict(command=[str(x) for x in command],returncode=p.returncode,stdout=p.stdout,stderr=p.stderr,seconds=time.perf_counter()-start)
    write(log,receipt)
    if p.returncode:raise RuntimeError('NATIVE_PROCESS_FAILURE:'+p.stderr)
    return receipt

def compute(frames,root):
    verify_binary(ENGINE);inp=root/'inputs.jsonl';out=root/'outputs.jsonl'
    jsonl(inp,(dict(root_id=str(i),view=0,input_text=json.dumps(f,separators=(',',':'))) for i,f in enumerate(frames)))
    run([ENGINE,'batch',inp,out],root/'RUN.json')
    rows=list(lines(out));assert len(rows)==len(frames),'ENGINE_ROW_COUNT'
    for i,r in enumerate(rows):assert r['root_id']==str(i) and r['view']==0,'ENGINE_ROW_IDENTITY'
    return [r['result'] for r in rows]

def extend(frames,root):
    verify_binary(EXTENSION);inp=root/'inputs.jsonl';out=root/'outputs.jsonl';jsonl(inp,frames)
    run([EXTENSION,inp,out],root/'RUN.json');return list(lines(out))

def validate(frames,root):
    verify_binary(VALIDATOR);inp=root/'inputs.jsonl';out=root/'outputs.jsonl';jsonl(inp,frames)
    run([VALIDATOR,inp,out],root/'RUN.json');return list(lines(out))
