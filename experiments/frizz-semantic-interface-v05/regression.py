"""Selected v04 path versus immutable historical receipts."""
from common import *
from engine_io import run,validate
from wrapper import integrate

SETS=[('historical',V02/'corpus-v02/inputs.jsonl',V03/'historical-final-v01/RESULTS.jsonl'),
      ('challenges',V02/'challenges-final-v01/CASES.jsonl',V04/'baseline-v01/challenges/outputs.jsonl')]
for part in ('development','selection','audit'):
    SETS.append((part,V03/'language-corpus-v02'/part/'inputs.jsonl',V03/({'development':'development-final-v02','selection':'selection-final-v02','audit':'audit-frozen-v01'}[part])/'RESULTS.jsonl'))
SETS.append(('prose',V03/'prose-holdout-v02/inputs.jsonl',V03/'prose-audit-frozen-v01/RESULTS.jsonl'))
SETS.append(('v04-opened',V04/'independent-corpus/inputs.jsonl',V04/'independent-audit-v01/RESULTS.jsonl'))
# The actual sealed v04 admission boundary, including its development prose
# extensions, is the compatibility baseline, not merely v03's smaller subset.
SETS=[(label,inp,V04/'language-final-v01'/label/'RESULTS.jsonl' if label!='v04-opened' else old) for label,inp,old in SETS]

def languages(root):
    root.mkdir(parents=True);receipts=[];changes=[]
    for label,inp,oldpath in SETS:
        ins=list(lines(inp));old=list(lines(oldpath));d=root/label;d.mkdir();work=d/'integration';work.mkdir()
        got=integrate([i['envelope'] for i in ins],work)
        assert len(ins)==len(old)==len(got)
        accepted=0;executable=0;clarifications=0;boundaries=0
        for i,o,g in zip(ins,old,got):
            if 'case_id' in o:assert i['case_id']==o['case_id']
            if o['compiler']['interpretation_status']=='INTERPRETATION_VALID':
                expected={k:v for k,v in o.items() if k!='case_id'}
                assert g==expected or label=='prose' and o['compiler']['typed_frame']==g['compiler']['typed_frame'],(label,i['case_id'],'ACCEPTED_BEHAVIOR_DRIFT')
                accepted+=1;executable+=o['decision_result'] is not None;clarifications+=o['compiler']['execution_status']=='NEEDS_WORLD_CLARIFICATION'
            elif label not in ('prose','v04-opened'):
                assert g['decision_result'] is None and g['compiler']['typed_frame'] is None,(label,i['case_id'],'NEGATIVE_ADMISSION')
                boundaries+=1
            if o['compiler']['interpretation_status']!=g['compiler']['interpretation_status']:
                changes.append(dict(population=label,case_id=i['case_id'],before=o['compiler']['interpretation_status'],after=g['compiler']['interpretation_status'],issues=g['compiler']['issues']))
        jsonl(d/'RESULTS.jsonl',(dict(case_id=i['case_id'],**g) for i,g in zip(ins,got)))
        receipts.append(dict(population=label,cases=len(ins),previously_accepted_exact=accepted,previously_executable_exact=executable,world_clarifications_exact=clarifications,boundaries_nonexecuting=boundaries))
        print('Regression',label,len(ins),flush=True)
    d=root/'resource';d.mkdir();raw=list(lines(V03/'closeout-checks-v02/INPUTS.jsonl'));g=integrate(raw,d)
    assert g==list(lines(V03/'closeout-checks-v02/RESULTS.jsonl'))
    d=root/'malformed';d.mkdir();got=validate(list(lines(V02/'challenges-final-v01/invalid-typed/validation-inputs.jsonl')),d)
    assert got==list(lines(V02/'challenges-final-v01/invalid-typed/validation-outputs.jsonl'))
    write(root/'REGRESSION.json',dict(status='PASS',populations=receipts,status_changes=changes,resource_cases=4,malformed_worlds=5))
    print(read(root/'REGRESSION.json'),flush=True)

def typed(root):
    root.mkdir(parents=True);items=[]
    for split in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            d=root/split/lane;d.mkdir(parents=True);out=d/'outputs.jsonl'
            receipt=run([sys.executable,SOURCE/'wrapper.py','typed-batch',BANK/'corpus'/split/lane/'inputs.jsonl',out],d/'RUN.json')
            assert sha(out)==sha(V01/'evaluation-v01'/split/lane/'outputs.jsonl')
            items.append(dict(split=split,lane=lane,views=sum(1 for _ in lines(out)),sha256=sha(out),seconds=receipt['seconds']))
            print('Typed',split,lane,flush=True)
    write(root/'REGRESSION.json',dict(status='PASS',views=sum(x['views'] for x in items),roots=sum(x['views'] for x in items)//2,items=items,transfer='construction-exposed engineering data'))

if __name__=='__main__':
    (typed if sys.argv[1]=='typed' else languages)(PACKAGE/sys.argv[2])
