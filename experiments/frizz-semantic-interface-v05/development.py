"""Opened v04 challenge: development only, never fresh qualification."""
import sys
from collections import Counter
from common import *
from qualification import infer,score

if __name__=='__main__':
    root=PACKAGE/sys.argv[1];inp=V04/'independent-corpus/inputs.jsonl';refs=V04/'independent-corpus/references.jsonl'
    infer(inp,root);score(inp,refs,root)
    results=list(lines(root/'RESULTS.jsonl'));scores=list(lines(root/'SCORES.jsonl'))
    jsonl(root/'FAILURES.jsonl',(dict(score=s,compiler=r['compiler']) for s,r in zip(scores,results) if not (s['operational_correct'] or s['boundary_correct'])))
    write(root/'EXPOSURE.json',dict(population='OPENED_V04_AUDIT_DEVELOPMENT_ONLY',inputs_sha256=sha(inp),references_sha256=sha(refs),fresh_qualification=False))
