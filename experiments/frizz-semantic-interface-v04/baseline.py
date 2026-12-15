"""Before extension, rerun the complete pinned predecessor path in new outputs."""
from common import *
from engine_io import run

def main():
    root=PACKAGE/'baseline-v01';root.mkdir(parents=True);before=verify_seals();write(root/'PRESERVATION.json',before);items=[]
    for split in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            d=root/split/lane;d.mkdir(parents=True);out=d/'outputs.jsonl'
            run([sys.executable,V03_SOURCE/'wrapper.py','typed-batch',BANK/'corpus'/split/lane/'inputs.jsonl',out],d/'RUN.json')
            assert sha(out)==sha(V03/'typed-final-v01'/split/lane/'outputs.jsonl')
            items.append(dict(split=split,lane=lane,views=sum(1 for _ in lines(out)),sha256=sha(out)));print('Baseline typed',split,lane,flush=True)
    sets=[('historical',V02/'corpus-v02/inputs.jsonl',V03/'historical-final-v01/RESULTS.jsonl'),
        ('challenges',V02/'challenges-final-v01/CASES.jsonl',None)]
    for part in ('development','selection','audit'):
        sets.append((part,V03/'language-corpus-v02'/part/'inputs.jsonl',V03/({'development':'development-final-v02','selection':'selection-final-v02','audit':'audit-frozen-v01'}[part])/'RESULTS.jsonl'))
    sets.append(('prose',V03/'prose-holdout-v02/inputs.jsonl',V03/'prose-audit-frozen-v01/RESULTS.jsonl'))
    language=[]
    for label,inp,reference in sets:
        d=root/label;d.mkdir();raw=d/'inputs.jsonl';jsonl(raw,(r['envelope'] for r in lines(inp)));out=d/'outputs.jsonl'
        run([sys.executable,V03_SOURCE/'wrapper.py','nl-batch',raw,out],d/'RUN.json')
        got=list(lines(out))
        if reference:
            expected=[{k:v for k,v in r.items() if k!='case_id'} for r in lines(reference)];assert got==expected,label
        else:
            expected=list(lines(V02/'challenges-final-v01/RESULTS.jsonl'))
            assert all(g['decision_result']==e['decision_result'] and g['compiler']['interpretation_status']==e['compiler']['interpretation_status'] for g,e in zip(got,expected))
        language.append(dict(population=label,cases=len(got),sha256=sha(out)));print('Baseline language',label,len(got),flush=True)
    run([sys.executable,V03_SOURCE/'test_semantics.py'],root/'PYTHON-TESTS.json')
    run(['cargo','test','--release','--locked','--manifest-path',V03_SOURCE/'Cargo.toml','--target-dir','D:/cargo-targets/frizz-semantic-interface-v03'],root/'RUST-TESTS.json')
    invalid=root/'invalid.jsonl';run([VALIDATOR,V02/'challenges-final-v01/invalid-typed/validation-inputs.jsonl',invalid],root/'INVALID.json')
    assert sha(invalid)==sha(V02/'challenges-final-v01/invalid-typed/validation-outputs.jsonl')
    assert before==verify_seals();write(root/'BASELINE.json',dict(status='PASS',typed_views=sum(r['views'] for r in items),typed=items,language=language,python_tests=35,rust_tests=8,ancestors=before))
if __name__=='__main__':main()
