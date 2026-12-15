"""Raw typed path is unchanged. NL outcomes never masquerade as engine ASK."""
import argparse
import json
from pathlib import Path
import sys
sys.dont_write_bytecode=True
from common import loads,jsonl,write,VALIDATOR,PACKAGE,read,sha
from compiler import compile_input
from engine_io import compute,typed_batch
import subprocess

def validate_proposals(compiled,directory):
    indices=[i for i,c in enumerate(compiled) if c['typed_frame'] is not None]
    if not indices:return compiled
    if sha(VALIDATOR)!=read(PACKAGE/'VALIDATOR-v02.json')['sha256']:raise RuntimeError('VALIDATOR_BINARY_DRIFT')
    inp=directory/'validation-inputs.jsonl';out=directory/'validation-outputs.jsonl'
    jsonl(inp,[compiled[i]['typed_frame'] for i in indices])
    p=subprocess.run([str(VALIDATOR),str(inp),str(out)],capture_output=True,text=True)
    write(directory/'VALIDATION-RUN.json',dict(command=p.args,returncode=p.returncode,stderr=p.stderr))
    if p.returncode:raise RuntimeError('VALIDATION_PROCESS_FAILURE:'+p.stderr)
    receipts=[loads(line) for line in out.read_text().splitlines()]
    assert len(receipts)==len(indices)
    for j,(i,receipt) in enumerate(zip(indices,receipts)):
        assert receipt['index']==j
        c=compiled[i];c['metadata']['typed_validation']=receipt
        if not receipt['valid']:
            c['execution_status']='INVALID_TYPED_WORLD';c['issues'].append(receipt['reason'])
    return compiled

def integrate(envelopes,directory):
    compiled=validate_proposals([compile_input(e) for e in envelopes],directory)
    ready=[i for i,c in enumerate(compiled) if c['interpretation_status']=='INTERPRETATION_VALID' and c['execution_status']=='READY']
    results=compute([compiled[i]['typed_frame'] for i in ready],directory) if ready else []
    by_id=dict(zip(ready,results))
    return [dict(compiler=c,decision_result=by_id.get(i),authority='VALIDATED_PUBLIC_STATE_AND_SEALED_EXACT_ENGINE' if i in by_id else 'NO_EXECUTION_AUTHORITY') for i,c in enumerate(compiled)]

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['typed-batch','nl-batch','nl','compile']);p.add_argument('input');p.add_argument('output');args=p.parse_args()
    inp=Path(args.input);out=Path(args.output)
    if args.mode=='typed-batch':typed_batch(inp,out)
    elif args.mode=='compile':
        directory=out.with_name(out.name+'.work');directory.mkdir(parents=True,exist_ok=False)
        write(out,validate_proposals([compile_input(loads(inp.read_text(encoding='utf-8-sig')))],directory)[0])
    else:
        directory=out.with_name(out.name+'.work');directory.mkdir(parents=True,exist_ok=False)
        if args.mode=='nl':write(out,integrate([loads(inp.read_text(encoding='utf-8-sig'))],directory)[0])
        else:
            envelopes=[loads(line) for line in inp.read_text(encoding='utf-8-sig').splitlines() if line]
            jsonl(out,integrate(envelopes,directory))
