"""The original engine is a hash-pinned subprocess, never an editable import."""
import subprocess
import time
from common import EXE,V01,read,sha,jsonl,write

def verify_engine():
    expected=read(V01/'SEALED.json')['engine_sha256']
    actual=sha(EXE)
    if actual!=expected:raise RuntimeError('SEALED_ENGINE_DRIFT')
    return actual

def typed_batch(inp,out,log=None):
    identity=verify_engine();started=time.perf_counter()
    p=subprocess.run([str(EXE),'batch',str(inp),str(out)],capture_output=True,text=True)
    receipt=dict(command=p.args,engine_sha256=identity,returncode=p.returncode,
                 seconds=time.perf_counter()-started,stdout=p.stdout,stderr=p.stderr)
    if log:write(log,receipt)
    if p.returncode:raise RuntimeError('ENGINE_REJECTED:'+p.stderr)
    return receipt

def compute(frames,directory):
    inp=directory/'engine-inputs.jsonl';out=directory/'engine-outputs.jsonl'
    jsonl(inp,[dict(root_id=str(i),view=0,input_text=__import__('json').dumps(f,separators=(',',':'))) for i,f in enumerate(frames)])
    typed_batch(inp,out,directory/'ENGINE-RUN.json')
    return [read_line['result'] for read_line in (__import__('json').loads(line) for line in out.read_text().splitlines())]

