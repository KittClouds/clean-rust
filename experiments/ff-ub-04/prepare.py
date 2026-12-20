import shutil
from common import *
from language import render,decode

def check(observation,case,rendered):
    facts,closed,q,negative=decode(rendered,case['entity_names'])
    wanted={k for k in frozen('english').keys(observation) if k[0] in ('AT','HOLDS','CONTAINS','STATE')}
    want_closed={tuple(s) for s in observation['complete_slots'] if s[0] in ('location','state')}
    assert facts==wanted and closed==want_closed
    assert q==tuple(case['query']) and negative==case['negative']
    key=q;slot=('state',key[1],key[2]) if key[0]=='STATE' else ('location',key[1] if key[0]=='AT' else key[2])
    y=0 if q in facts else 1 if slot in closed else 2
    if negative and y!=2:y=1-y
    assert y==case['label']
    assert 'Is the claim that ' not in rendered['question']
    assert 'The complete location/holder inventories cover:' not in rendered['observation_text']

def main():
    OUT.mkdir(exist_ok=True,parents=True);verify_parent(BASE);verify_parent(PARENT)
    for name in ['TRAIN.jsonl','DEV.jsonl']:shutil.copyfile(PARENT/name,OUT/name)
    cases=list(rows(OUT/'TRAIN.jsonl'));selected={c['root_id']:c for c in cases};aug={};sources={}
    for relative,h in sorted(read(BANK/'TRAIN-MANIFEST.json')['bindings']['targets'].items()):
        if len(aug)==len(cases):break
        assert sha(BANK/relative)==h;sources[relative]=h
        for root in rows(BANK/relative):
            if root['root_id'] not in selected:continue
            c=selected[root['root_id']];o=root['observation'];generated=[]
            for style in range(3):
                rendered=render(o,c,style);check(o,c,rendered)
                generated.append({**c,**rendered})
            aug[c['root_id']]=generated
    assert len(aug)==len(cases)
    jsonl(OUT/'TRAIN-AUGMENTED.jsonl',(e for c in cases for e in [dict(c,rendering_index=0),*aug[c['root_id']]]))
    spec=read(PARENT/'SPEC.json')
    spec.update({'identity':'FF-UB-04','only_changed_factor':'TRAIN language diversity, original plus three renderings per case',
        'schedule':'uniform independent rendering 0..3 per case per epoch; 1008 cases, 8 updates/epoch, 300 epochs',
        'normalization':'TRAIN-only mean/std over four equally weighted renderings per case',
        'normalization_change':'same standardization procedure; reference distribution includes augmented TRAIN',
        'DEV':'byte-identical six existing views; held-out paraphrase constructor never used for TRAIN',
        'head_parameters':49411,'augmentation_cases':3024,'total_TRAIN_texts':4032,
        'new_worlds':0,'new_names':0,'source_shards':sources,'semantic_roundtrips':3024})
    write(OUT/'SPEC.json',spec)
    print('PREPARED',len(cases),'cases with three extra renderings each',flush=True)

if __name__=='__main__':main()
