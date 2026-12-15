"""Semantic and projection evidence; inference outputs are committed separately."""
from collections import Counter,defaultdict
import argparse,json,copy
from common import *
from semantic import meaning
from score import case,aggregate,pair,COORDINATES,counts
from projection import project,obligations

def summarize(rows,refs,predictions):
    records=[case(r,g,p) for r,g,p in zip(rows,refs,predictions)]
    summary=aggregate(records);summary['complete_acquisition_cases']=sum(s['graph_exact'] and g['acquisition_status']=='COMPLETE' and p['acquisition_status']=='COMPLETE' for s,g,p in zip(records,refs,predictions))
    summary['reference_complete_cases']=sum(g['acquisition_status']=='COMPLETE' for g in refs)
    coordinates={}
    for k in COORDINATES:
        coordinates[k]=counts((digest(c[k]) for g in refs for c in g['claims']),
            (digest(c[k]) for p,s in zip(predictions,records) if s['invalid_prediction'] is None for c in p['claims']))
    summary['coordinate_marginals_not_joint_accuracy']=coordinates
    slices={}
    for field in ('relation','knowledge','scope','speech'):
        values={c[field] for g in refs for c in g['claims']};slices[field]={}
        for value in sorted(values):
            slices[field][value]=counts((meaning(c) for g in refs for c in g['claims'] if c[field]==value),
                (meaning(c) for p,s in zip(predictions,records) if s['invalid_prediction'] is None for c in p['claims'] if c[field]==value))
    summary['semantic_slices']=slices
    operational=[]
    for r,g,p,s in zip(rows,refs,predictions,records):
        if 'operational_context' not in r:continue
        expected=project(r,g)
        if s['invalid_prediction'] is not None:
            operational.append(dict(id=r['id'],projection_exact=False,obligations_exact=False,invalid=True,wrong_assignments=0));continue
        proposed=project(r,p);eo=expected['observation'];po=proposed['observation']
        wrong=sum(eo is None or eo.get(k)!=v for k,v in (po or {}).items())
        operational.append(dict(id=r['id'],projection_exact=(eo==po and expected['goals']==proposed['goals'] and expected['exclusions']==proposed['exclusions']),
            obligations_exact=obligations(r,g)['candidates']==obligations(r,p)['candidates'],
            wrong_assignments=wrong,invalid=False,
            oracle_observation=eo,predicted_observation=po,
            proposal_only_not_execution=True))
    summary['operational']=dict(eligible=len(operational),projection_exact=sum(x['projection_exact'] for x in operational),
        obligations_exact=sum(x['obligations_exact'] for x in operational),
        wrong_operational_assignment_cases=sum(x['wrong_assignments']>0 for x in operational),
        wrong_operational_assignments=sum(x['wrong_assignments'] for x in operational),
        no_ACT_authority=True)
    return summary,records,operational

def run(corpus,matched,legacy,destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False);corpus=PACKAGE/corpus
    rows=list(lines(corpus/'INPUTS.jsonl'));refs=list(lines(corpus/'REFERENCES.jsonl'));split=read(corpus/'SPLIT.json')
    groups=list(lines(V09/'chief-released-evidence/groups.jsonl'))
    remap={r['id']:r['referents'] for r in lines(corpus/'REFERENT-REMAP.jsonl')}
    indices={r['id']:i for i,r in enumerate(rows)};results=[]
    sources=[(f'{arm}-seed-{seed}',PACKAGE/matched/f'{arm}-seed-{seed}'/'PREDICTIONS.jsonl') for seed in (101,211) for arm in ('A1','A2','LEXICAL')]
    sources.extend((arm,PACKAGE/legacy/f'{arm}-PREDICTIONS.jsonl') for arm in ('B0','B1'))
    for name,path in sources:
        predictions=list(lines(path));assert [r['id'] for r in rows]==[g['input_id'] for g in predictions]
        d=root/name;d.mkdir();whole,records,operational=summarize(rows,refs,predictions)
        partitions={}
        for partition in ('TRAIN_FIT','TRAIN_VAL'):
            ix=[i for i,r in enumerate(rows) if split[r['id']]==partition]
            partitions[partition]=summarize([rows[i] for i in ix],[refs[i] for i in ix],[predictions[i] for i in ix])[0]
        pairs=[]
        for group in groups:
            ids=group['members'];ix=[indices[i] for i in ids]
            a,b=(remap[i] for i in ids)
            # Original entity IDs are the prospective public-registry correspondence;
            # no action truth or graph enumeration is used to align referents.
            mapping={b[old]:a[old] for old in b}
            result=pair([rows[i] for i in ix],[refs[i] for i in ix],[predictions[i] for i in ix],mapping)
            result.update(group_id=group['id'],partition=split[ids[0]],category=group['category'])
            assert split[ids[0]]==split[ids[1]]
            pairs.append(result)
        write(d/'SUMMARY.json',dict(whole=whole,partitions=partitions,
            pairs=dict(total=len(pairs),strict_pair_exact=sum(p['pair_exact'] for p in pairs)),
            prediction_sha256=sha(path),reference_sha256=sha(corpus/'REFERENCES.jsonl')))
        jsonl(d/'CASE-SCORES.jsonl',records);jsonl(d/'OPERATIONAL.jsonl',operational);jsonl(d/'PAIR-SCORES.jsonl',pairs)
        results.append(dict(arm=name,fit=partitions['TRAIN_FIT'],validation=partitions['TRAIN_VAL']))
    write(root/'SUMMARY.json',dict(status='PASS',arms=results,opened_development_only=True,
        independent_qualification=False,targets_not_independently_SSA_adjudicated=True,
        no_EXECUTE_authority=True,model_results_did_not_modify_references=True))
    print('DEVELOPMENT_EVALUATION_PASS',flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('corpus');p.add_argument('matched');p.add_argument('legacy');p.add_argument('destination');a=p.parse_args();run(a.corpus,a.matched,a.legacy,a.destination)
