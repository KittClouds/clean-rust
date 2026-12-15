"""Reuse exact v05 execution after replacing only its compiler binding."""
import argparse
from common import *
from ancestor import MODULES,call,LOCK
from compiler import compile_input
def integrate(envelopes,root,compact=False,baseline=False,roles_only=False):
    with LOCK:
        previous=MODULES['wrapper'].compile_input
        MODULES['wrapper'].compile_input=MODULES['compiler'].compile_input if baseline else (lambda e:compile_input(e,False)) if roles_only else compile_input
        try:
            results=call('wrapper','integrate',envelopes,root,False)
            for r in results:
                c=r['compiler']
                if c.get('semantic_ir',{}).get('route')=='LEARNED_SOURCE_STATE_V06' and r['decision_result'] is not None:
                    r['authority']='MODEL_ASSESSED_MEANING_VALIDATED_SCHEMA_EXACT_ENGINE'
                    r['language_admission']=dict(deterministic_guarantee=False,independent_semantic_oracle=False,
                        decision_authority='Exact only conditional on the admitted interpretation; no tool execution performed')
            if compact:
                return [dict(interpretation_status=r['compiler']['interpretation_status'],execution_status=r['compiler']['execution_status'],
                    decision=r['decision_result']['decision'] if r['decision_result'] else None,
                    unresolved_slots=r['world_clarification']['unresolved_slots'] if r['world_clarification'] else [],authority=r['authority']) for r in results]
            return results
        finally:MODULES['wrapper'].compile_input=previous
if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['compile','nl','nl-batch','typed-batch','stream']);p.add_argument('input');p.add_argument('output');p.add_argument('--compact',action='store_true');a=p.parse_args()
    inp=Path(a.input);out=Path(a.output)
    if a.mode=='typed-batch':call('engine_io','verify_binary',MODULES['common'].ENGINE);call('engine_io','run',[MODULES['common'].ENGINE,'batch',inp,out],out.with_suffix('.RUN.json'))
    elif a.mode=='stream':
        out.mkdir(parents=True,exist_ok=False)
        for i,line in enumerate(sys.stdin):
            root=out/str(i);root.mkdir()
            try:result=integrate([loads(line)],root,a.compact)[0]
            except (ValueError,TypeError) as e:result=dict(interpretation_status='UNSUPPORTED_INPUT',authority='NO_EXECUTION_AUTHORITY',issues=[str(e)])
            print(json.dumps(result,sort_keys=True,separators=(',',':')),flush=True)
    else:
        root=out.with_name(out.name+'.work');root.mkdir(parents=True,exist_ok=False)
        if a.mode=='compile':write(out,compile_input(read(inp)))
        else:
            envs=list(lines(inp)) if a.mode=='nl-batch' else [read(inp)];r=integrate(envs,root,a.compact)
            (jsonl if a.mode=='nl-batch' else write)(out,r if a.mode=='nl-batch' else r[0])
