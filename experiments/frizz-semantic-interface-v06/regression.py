"""Complete typed replay and byte/IR preservation for historical admissions."""
from common import *
from ancestor import MODULES,call,preserve
from wrapper import integrate
def typed(dest):
    root=PACKAGE/dest;root.mkdir(parents=True);old=MODULES['common'];items=[]
    for split in ('TRAIN','DEV','TRANSFER'):
        for lane in ('planning','policy_tools','household','graph','api_binding','sokoban','sudoku'):
            d=root/split/lane;d.mkdir(parents=True);out=d/'outputs.jsonl'
            r=call('engine_io','run',[sys.executable,SOURCE/'wrapper.py','typed-batch',old.BANK/'corpus'/split/lane/'inputs.jsonl',out],d/'RUN.json')
            assert sha(out)==sha(old.V01/'evaluation-v01'/split/lane/'outputs.jsonl')
            items.append(dict(split=split,lane=lane,views=sum(1 for _ in lines(out)),sha256=sha(out),seconds=r['seconds']))
            print('Typed',split,lane,flush=True)
    write(root/'REGRESSION.json',dict(status='PASS',views=sum(i['views'] for i in items),roots=sum(i['views'] for i in items)//2,items=items,TRANSFER='construction-exposed engineering only',GPU_used=False))
def language(dest):
    root=PACKAGE/dest;root.mkdir(parents=True);sets=list(MODULES['regression'].SETS)
    # Use v05's actual preserved historical result dictionaries, not older IR.
    sets=[(label,inp,V05/'language-development-v02'/label/'RESULTS.jsonl') for label,inp,_ in sets]
    sets.extend([('v05-equivalence',V05/'equivalence-corpus-v01/inputs.jsonl',V05/'equivalence-selected-v01/RESULTS.jsonl'),
                 ('v05-opened',MODULES['common'].V04/'independent-corpus/inputs.jsonl',V05/'opened-development-selected-v01/RESULTS.jsonl')])
    counts=[]
    for label,inp,oldpath in sets:
        ins=list(lines(inp));old=list(lines(oldpath));d=root/label;d.mkdir();work=d/'integration';work.mkdir()
        got=integrate([i['envelope'] for i in ins],work);assert len(old)==len(got)==len(ins)
        accepted=negative=clarified=0
        for i,o,g in zip(ins,old,got):
            if o['compiler']['interpretation_status']=='INTERPRETATION_VALID':
                assert g=={k:v for k,v in o.items() if k!='case_id'},(label,i['case_id'],'HISTORICAL_ADMISSION_DRIFT')
                accepted+=1;clarified+=o['compiler']['execution_status']=='NEEDS_WORLD_CLARIFICATION'
            elif label not in ('prose','v04-opened'):
                assert g['compiler']['typed_frame'] is None,(label,i['case_id'],'NEGATIVE_FALSE_ADMISSION')
                negative+=1
        jsonl(d/'RESULTS.jsonl',(dict(case_id=i['case_id'],**g) for i,g in zip(ins,got)))
        counts.append(dict(population=label,cases=len(ins),historical_admissions_exact=accepted,world_clarifications_exact=clarified,negative_nonexecuting=negative))
        print('Language',label,len(ins),flush=True)
    old=MODULES['common'];d=root/'resource';d.mkdir();raw=list(lines(old.V03/'closeout-checks-v02/INPUTS.jsonl'));g=integrate(raw,d)
    assert g==list(lines(old.V03/'closeout-checks-v02/RESULTS.jsonl'))
    d=root/'malformed';d.mkdir();g=call('engine_io','validate',list(lines(old.V02/'challenges-final-v01/invalid-typed/validation-inputs.jsonl')),d)
    assert g==list(lines(old.V02/'challenges-final-v01/invalid-typed/validation-outputs.jsonl'))
    write(root/'REGRESSION.json',dict(status='PASS',populations=counts,resources=4,malformed=5,ancestors=preserve()))
if __name__=='__main__':(typed if sys.argv[1]=='typed' else language)(sys.argv[2])
