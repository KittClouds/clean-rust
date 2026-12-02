"""Execute historical wrappers without allowing writes into historical packages."""
import subprocess
import sys
sys.dont_write_bytecode=True
from common import *

def call(command,receipt):
    p=subprocess.run(command,capture_output=True,text=True)
    write(receipt,dict(command=[str(x) for x in command],returncode=p.returncode,stdout=p.stdout,stderr=p.stderr))
    assert p.returncode==0,p.stderr

def run():
    root=PACKAGE/'baseline-v02';root.mkdir(parents=True,exist_ok=False)
    before=verify_seals();write(root/'PRESERVATION-BEFORE.json',before)
    views=0;items=[]
    for split in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            dest=root/'typed'/split/lane;dest.mkdir(parents=True)
            inp=BANK/'corpus'/split/lane/'inputs.jsonl';out=dest/'outputs.jsonl'
            call([sys.executable,str(V02_SOURCE/'wrapper.py'),'typed-batch',str(inp),str(out)],dest/'RUN.json')
            expected=V01/'evaluation-v01'/split/lane/'outputs.jsonl'
            assert sha(out)==sha(expected),(split,lane)
            n=sum(1 for _ in lines(out));views+=n;items.append(dict(split=split,lane=lane,views=n,sha256=sha(out)))
            print(f'Baseline typed PASS {split}/{lane}',flush=True)
    corpus=list(lines(V02/'corpus-v02/inputs.jsonl'))
    input_path=root/'v02-envelopes.jsonl';jsonl(input_path,(r['envelope'] for r in corpus))
    output=root/'v02-results.jsonl'
    call([sys.executable,str(V02_SOURCE/'wrapper.py'),'nl-batch',str(input_path),str(output)],root/'V02-RUN.json')
    got=list(lines(output));expected=list(lines(V02/'nl-final-v04/RESULTS.jsonl'))
    assert len(got)==len(expected)==3200
    for g,e in zip(got,expected):
        e.pop('case_id');assert g==e
    manual=list(lines(V02/'challenges-final-v01/CASES.jsonl'))
    inp=root/'challenge-inputs.jsonl';out=root/'challenge-results.jsonl';jsonl(inp,(r['envelope'] for r in manual))
    call([sys.executable,str(V02_SOURCE/'wrapper.py'),'nl-batch',str(inp),str(out)],root/'CHALLENGE-RUN.json')
    assert list(lines(out))==list(lines(V02/'challenges-final-v01/RESULTS.jsonl'))
    invalid=root/'invalid-worlds.jsonl'
    call([str(VALIDATOR),str(V02/'challenges-final-v01/invalid-typed/validation-inputs.jsonl'),str(invalid)],root/'INVALID-RUN.json')
    assert list(lines(invalid))==list(lines(V02/'challenges-final-v01/invalid-typed/validation-outputs.jsonl'))
    call([sys.executable,str(V02_SOURCE/'test_semantics.py')],root/'UNIT-TESTS.json')
    after=verify_seals();assert before==after
    write(root/'BASELINE.json',dict(status='PASS',views=views,roots=views//2,v02_cases=3200,manual_challenges=26,
        malformed_worlds=5,python_tests=24,typed=items,preservation=after,engine_sha256=sha(ENGINE),validator_sha256=sha(VALIDATOR)))
    print('Baseline COMPLETE: historical packages unchanged',flush=True)

if __name__=='__main__':run()
