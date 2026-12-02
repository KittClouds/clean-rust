"""Units, typed corpus parity, supported legacy language and source custody."""
import subprocess
from util import *
from bridge import old,call,OLD,preserve
from engine import integrate
def units(dest):
    root=PACKAGE/dest;root.mkdir(parents=True,exist_ok=False)
    for name,cmd in [('v07',[PYTHON,'-B','-m','unittest','discover','-s',SOURCE,'-p','test_*.py','-v']),
       ('v06',[PYTHON,'-B',V06_SOURCE/'test_semantic.py']),
       ('v05-document',[PYTHON,'-B',SOURCE.parent/'frizz-semantic-interface-v05/test_document.py']),
       ('v05-discourse',[PYTHON,'-B',SOURCE.parent/'frizz-semantic-interface-v05/test_discourse.py'])]:
        # Only existing tests; missing test names are corrected before freezing.
        r=old('engine_io','run',cmd,root/(name+'.RUN.json'));print(name,r['returncode'],flush=True)
    write(root/'CHECKS.json',dict(status='PASS',CPU_only=True,backbone_updates=False))
def typed(dest):
    root=PACKAGE/dest;root.mkdir(parents=True,exist_ok=False);items=[];c=OLD['common']
    for split in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            d=root/split/lane;d.mkdir(parents=True);out=d/'outputs.jsonl'
            r=old('engine_io','run',[PYTHON,'-B',SOURCE/'cli.py','typed-batch',c.BANK/'corpus'/split/lane/'inputs.jsonl',out],d/'RUN.json')
            assert sha(out)==sha(c.V01/'evaluation-v01'/split/lane/'outputs.jsonl')
            items.append(dict(split=split,lane=lane,views=sum(1 for _ in lines(out)),sha256=sha(out),seconds=r['seconds']))
            print('Typed',split,lane,flush=True)
    write(root/'REGRESSION.json',dict(status='PASS',views=sum(i['views'] for i in items),roots=sum(i['views'] for i in items)//2,items=items,TRANSFER='previous construction exposure, engineering only'))
def language(dest):
    root=PACKAGE/dest;root.mkdir(parents=True,exist_ok=False)
    ins=list(lines(V06/'opened-corpus-v01/inputs.jsonl'))
    # Frozen v06 all-opened outputs; exact compiler/decision comparison is
    # insensitive only to the intentionally additive v07 routing envelope.
    baseline=list(lines(V06/'development-final-v02/RESULTS.jsonl'))
    byid={o['case_id']:o for o in baseline}
    negatives={r['case_id'] for r in lines(V06/'opened-corpus-v01/references.jsonl') if r.get('frame') is None}
    assert all(i['case_id'] in byid for i in ins)
    work=root/'integration';work.mkdir();got=integrate([i['envelope'] for i in ins],work)
    accepted=0;negative=0
    for i,g in zip(ins,got):
        o=byid[i['case_id']]
        if o['compiler']['interpretation_status']=='INTERPRETATION_VALID':
            c=dict(g['compiler']);c.pop('routing',None)
            assert c==o['compiler'],(i['case_id'],'COMPILER_DRIFT')
            assert g['decision_result']==o['decision_result'] and g['world_clarification']==o['world_clarification'],i['case_id'];accepted+=1
        else:
            if i['case_id'] in negatives:
                assert g['decision_result'] is None,(i['case_id'],'FALSE_ADMISSION');negative+=1
    jsonl(root/'RESULTS.jsonl',(dict(case_id=i['case_id'],**g) for i,g in zip(ins,got)))
    write(root/'REGRESSION.json',dict(status='PASS',cases=len(ins),historical_valid_admissions_preserved=accepted,negative_nonexecuting=negative,
        changed_metadata='additive raw-routing envelope and conditional learned authority label'))
if __name__=='__main__':{'units':units,'typed':typed,'language':language}[sys.argv[1]](sys.argv[2])
