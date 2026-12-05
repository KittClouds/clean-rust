"""Integrated v03: interpretation != world uncertainty != action authority."""
import argparse
from common import *
from compiler import compile_input
from engine_io import compute,extend,validate,run,verify_binary

def integrate(envelopes,root,compact=False):
    compiled=[compile_input(e) for e in envelopes];indices=[i for i,c in enumerate(compiled) if c['typed_frame'] is not None]
    outputs=[dict(compiler=c,decision_result=None,world_clarification=None,authority='NO_EXECUTION_AUTHORITY') for c in compiled]
    if indices:
        vroot=root/'validation';vroot.mkdir();validation=validate([compiled[i]['typed_frame'] for i in indices],vroot)
        assert len(validation)==len(indices)
        single=[];multi=[]
        for j,(i,receipt) in enumerate(zip(indices,validation)):
            assert receipt['index']==j,'VALIDATION_ROW_IDENTITY'
            compiled[i]['typed_validation']=receipt
            if not receipt['valid']:
                reason=receipt['reason'];compiled[i]['execution_status']='RESOURCE_LIMITED' if 'CAP' in reason or 'EXCEEDED' in reason else 'INVALID_TYPED_WORLD';compiled[i]['issues'].append(reason)
            else:
                compiled[i]['execution_status']='READY'
                if len(receipt['missing_slots'])>1:multi.append(i)
                else:single.append(i)
        if single:
            eroot=root/'exact-engine';eroot.mkdir()
            try:results=compute([compiled[i]['typed_frame'] for i in single],eroot)
            except RuntimeError as e:
                if not str(e).startswith('NATIVE_PROCESS_FAILURE:'):raise
                # Keep failed spools/logs. Isolate resource-limited requests using
                # the extension's per-row calls to the identical v01 solver.
                fallback=root/'single-isolated-fallback';fallback.mkdir()
                isolated=extend([compiled[i]['typed_frame'] for i in single],fallback)
                assert len(isolated)==len(single)
                results=[]
                for j,(i,r) in enumerate(zip(single,isolated)):
                    assert r['index']==j
                    results.append(r['result']);compiled[i]['execution_status']='READY' if r['status']=='EXECUTED' else r['status']
                    compiled[i]['isolated_native_receipt']={k:v for k,v in r.items() if k!='result'}
            assert len(results)==len(single),'ENGINE_ROW_COUNT'
            for i,r in zip(single,results):
                outputs[i]['decision_result']=r
                if r is not None:outputs[i]['authority']='VALIDATED_PUBLIC_STATE_AND_SEALED_EXACT_ENGINE'
        if multi:
            eroot=root/'multi-unknown';eroot.mkdir();results=extend([compiled[i]['typed_frame'] for i in multi],eroot)
            assert len(results)==len(multi),'EXTENSION_ROW_COUNT'
            for j,(i,r) in enumerate(zip(multi,results)):
                assert r['index']==j,'EXTENSION_ROW_IDENTITY'
                compiled[i]['execution_status']='READY' if r['status']=='EXECUTED' else r['status']
                compiled[i]['multi_unknown_receipt']={k:v for k,v in r.items() if k not in ('result','world_clarification')}
                outputs[i]['decision_result']=r['result'];outputs[i]['world_clarification']=r.get('world_clarification')
                if r['result'] is not None:outputs[i]['authority']='VALIDATED_PUBLIC_COMPLETIONS_AND_VERSIONED_EXACT_EXTENSION'
    if compact:
        return [dict(interpretation_status=r['compiler']['interpretation_status'],execution_status=r['compiler']['execution_status'],
            decision=r['decision_result']['decision'] if r['decision_result'] is not None else None,
            unresolved_slots=r['world_clarification']['unresolved_slots'] if r['world_clarification'] else [],authority=r['authority']) for r in outputs]
    return outputs

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['typed-batch','nl','nl-batch','compile']);p.add_argument('input');p.add_argument('output');p.add_argument('--compact',action='store_true');a=p.parse_args()
    inp=Path(a.input);out=Path(a.output)
    if a.mode=='typed-batch':verify_binary(ENGINE);run([ENGINE,'batch',inp,out],out.with_suffix('.RUN.json'))
    elif a.mode=='compile':
        root=out.with_name(out.name+'.work');root.mkdir(parents=True,exist_ok=False)
        c=compile_input(read(inp))
        if c['typed_frame'] is not None:
            receipt=validate([c['typed_frame']],root)[0];c['typed_validation']=receipt
            c['execution_status']='READY' if receipt['valid'] else 'RESOURCE_LIMITED' if 'CAP' in receipt['reason'] or 'EXCEEDED' in receipt['reason'] else 'INVALID_TYPED_WORLD'
            if not receipt['valid']:c['issues'].append(receipt['reason'])
        write(out,c)
    else:
        root=out.with_name(out.name+'.work');root.mkdir(parents=True,exist_ok=False)
        envs=list(lines(inp)) if a.mode=='nl-batch' else [read(inp)];results=integrate(envs,root,a.compact)
        if a.mode=='nl-batch':jsonl(out,results)
        else:write(out,results[0])
