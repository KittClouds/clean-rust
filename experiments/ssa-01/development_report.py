"""Grouped matched effect estimates and resource costs, development evidence only."""
import argparse,random
from collections import defaultdict
from common import *

def run(destination):
    root=PACKAGE/destination;root.mkdir(parents=True,exist_ok=False)
    corpus=PACKAGE/'development-v02';rows=list(lines(corpus/'INPUTS.jsonl'));split=read(corpus/'SPLIT.json')
    val={r['id']:r['family'] for r in rows if split[r['id']]=='TRAIN_VAL'}
    evaluated=read(PACKAGE/'development-evaluation-v01/SUMMARY.json');fit=read(PACKAGE/'matched-cpu-v01/RECEIPT.json')
    costs={f"{r['arm']}-seed-{r['seed']}":r for r in fit['arms']};results=[]
    for r in evaluated['arms']:
        c=costs.get(r['arm']);v=r['validation'];out=dict(arm=r['arm'],validation=v)
        if c:
            out['fit_cost']=dict(seconds=c['seconds'],steps=c['steps'],tokens=c['tokens'],
                head_parameters=c['head_parameters'],adapter_parameters=c['adapter_parameters'],
                seconds_per_correct_validation_claim=c['seconds']/v['joint']['correct'] if v['joint']['correct'] else None,
                seconds_per_complete_validation_acquisition=c['seconds']/v['complete_acquisition_cases'] if v['complete_acquisition_cases'] else None)
        results.append(out)
    deltas=defaultdict(list)
    for seed in (101,211):
        data=[]
        for arm in ('A1','A2'):
            data.append({s['id']:s for s in lines(PACKAGE/'development-evaluation-v01'/f'{arm}-seed-{seed}'/'CASE-SCORES.jsonl')})
        for rid,family in val.items():
            a,b=(d[rid] for d in data)
            deltas[family].append(dict(claim_gain=b['joint']['correct']-a['joint']['correct'],
                graph_gain=int(b['graph_exact'])-int(a['graph_exact'])))
    families=sorted(deltas);rng=random.Random(7301);samples=[]
    for _ in range(2000):
        selected=[rng.choice(families) for _ in families]
        values=[v for f in selected for v in deltas[f]]
        samples.append(sum(v['graph_gain'] for v in values)/len(values))
    samples.sort()
    write(root/'REPORT.json',dict(status='PASS',arms=results,
        matched_grouped_bootstrap=dict(unit='public catalogue family',families=len(families),seeds_paired_not_independent=True,
            samples=2000,seed=7301,graph_exact_rate_gain_interval_95=[samples[49],samples[1949]],
            exploratory_development_interval_not_fresh_significance=True),
        sampled_resources=read(PACKAGE/'matched-cpu-resource-v01/RECEIPT.json'),
        conclusion='A2 development candidate only; false admissions prevent operational promotion; no scaling before fresh qualification',
        independent_qualification=False,execution_authorized=False))
    print('DEVELOPMENT_REPORT_PASS',len(families),samples[49],samples[1949],flush=True)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('destination');run(p.parse_args().destination)
