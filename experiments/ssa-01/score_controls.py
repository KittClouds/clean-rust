"""Development shortcut checks; destroyed information is not recoverable truth."""
import argparse
from collections import defaultdict,Counter
from common import *
from semantic import meaning
from score import case,aggregate

def run(corpus,controls,matched,inference,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    cr=PACKAGE/controls
    rows=list(lines(cr/'INPUTS.jsonl'));refs=list(lines(cr/'REFERENCES.jsonl'))
    ledger=list(lines(cr/'LEDGER.jsonl'));results=[]
    for seed in (101,211):
        for arm in ('A1','A2','LEXICAL'):
            name=f'{arm}-seed-{seed}'
            parents={p['input_id']:p for p in lines(PACKAGE/matched/name/'PREDICTIONS.jsonl')}
            path=PACKAGE/inference/name/'PREDICTIONS.jsonl';preds=list(lines(path))
            assert len(rows)==len(refs)==len(ledger)==len(preds)
            groups=defaultdict(list);details=[]
            for r,g,l,p in zip(rows,refs,ledger,preds):
                assert r['id']==l['id']==p['input_id']
                s=case(r,g,p);parent=parents[l['parent']]
                invariant=Counter(map(meaning,parent['claims']))==Counter(map(meaning,p['claims']))
                record=dict(id=r['id'],kind=l['kind'],score=s,
                    predicted_meaning_equal_parent=invariant,
                    accepted_claims=len(p['claims']),
                    retained_parent_relation_count=sum(c['relation'] in l.get('parent_relations',[]) for c in p['claims']))
                groups[l['kind']].append(record);details.append(record)
            summary={}
            for kind,items in groups.items():
                summary[kind]=dict(acquisition=aggregate(i['score'] for i in items),
                    predicted_meaning_equal_parent=sum(i['predicted_meaning_equal_parent'] for i in items),
                    cases_with_accepted_claims=sum(i['accepted_claims']>0 for i in items),
                    accepted_claims=sum(i['accepted_claims'] for i in items),
                    retained_parent_relations=sum(i['retained_parent_relation_count'] for i in items))
            d=root/name;d.mkdir();jsonl(d/'CASE-SCORES.jsonl',details)
            write(d/'SUMMARY.json',summary);results.append(dict(arm=name,controls=summary,prediction_sha256=sha(path)))
    write(root/'SUMMARY.json',dict(status='PASS',arms=results,
        opened_development_only=True,removed_words_do_not_license_parent_labels=True,
        qualification=False,execution_authorized=False))
    print('CONTROL_SCORING_PASS',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser()
    for name in ('corpus','controls','matched','inference','destination'):p.add_argument(name)
    run(**vars(p.parse_args()))
