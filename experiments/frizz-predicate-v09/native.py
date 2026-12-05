"""Native scanner spool and source-span fidelity checks."""
import subprocess,time
from util import *
def batch(rows,root):
    jsonl(root/'SCAN-INPUTS.jsonl',(dict(id=r['id'],text=r['text'],schema=r['schema']) for r in rows))
    tick=time.perf_counter();p=subprocess.run([str(SCANNER),str(root/'SCAN-INPUTS.jsonl'),str(root/'SCAN-OUTPUTS.jsonl')],capture_output=True,text=True)
    write(root/'SCANNER.json',dict(seconds=time.perf_counter()-tick,returncode=p.returncode,stderr=p.stderr,binary_sha256=sha(SCANNER)))
    assert p.returncode==0,p.stderr
    got=list(lines(root/'SCAN-OUTPUTS.jsonl'));assert [r['id'] for r in got]==[r['id'] for r in rows]
    return {r['id']:r for r in got}
def span(row,start,end):
    parent=row['source_span'];assert parent['quote']==row['text']
    return dict(start=parent['start']+start,end=parent['start']+end,quote=row['text'][start:end],offset_unit='unicode-codepoint')

