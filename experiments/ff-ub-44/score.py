"""Oracle exposure only after all audit and timing prediction commitments."""
from collections import defaultdict
import numpy as np
from common import *
from panels import public_panels
from verify import label,certificate

def committed():
    for name in ('PREDICTION-COMMIT.json','TIMING-PREDICTION-COMMIT.json'):
        for n,h in read(OUT/name)['files'].items(): assert sha(OUT/n)==h,(name,n)

def key(r): return r['domain'],r['condition'],r['case_id'],r.get('current')

def equivalence():
    public=public_panels(); bycase={k:{r['case_id']:r for r in v} for k,v in public.items()}
    refproof={key(r):r for r in rows(OUT/'R-PROOFS.jsonl')}
    parent={key(r):r for r in rows(UB43/'R-REQUESTS.jsonl') if not r['domain'].startswith('FRESH')}
    result={}; errors=[]
    for lane in ('R','S','G'):
        records=list(rows(OUT/(lane+'-REQUESTS.jsonl'))); proofs=list(rows(OUT/(lane+'-PROOFS.jsonl')))
        numerical={}; semantic={}; pairs={}; parent_count=0
        for group in ('FRESH','UB42','HISTORY'):
            rs=[r for r in records if r['domain'].startswith(group)]
            dif=np.concatenate([np.abs(np.array(r['scores'])-r['reference_scores']) for r in rs])
            v=dict(requests=len(rs),initial_decisions=sum(r['initial'] for r in rs),
                changed_initial_actions=sum(r['initial'] and r['choice']!=r['reference_choice'] for r in rs),
                changed_all_actions=sum(r['choice']!=r['reference_choice'] for r in rs),
                score_max_abs=float(dif.max()),score_mean_abs=float(dif.mean()),score_p99_abs=float(np.quantile(dif,.99)),
                exact_score_elements=sum(r['score_differences']['exact_elements'] for r in rs),score_elements=len(dif),
                max_abs_margin_change=max(abs(r['margin_difference']) for r in rs),
                minimum_winning_margin=min(r['winning_margin'] for r in rs))
            for field in ('raw','scaled'):
                v[field+'_max_abs']=max(r[field+'_differences']['max_abs'] for r in rs)
                v[field+'_mean_abs']=sum(r[field+'_differences']['mean_abs']*r[field+'_differences']['elements'] for r in rs)/sum(r[field+'_differences']['elements'] for r in rs)
                v[field+'_exact_elements']=sum(r[field+'_differences']['exact_elements'] for r in rs)
                v[field+'_elements']=sum(r[field+'_differences']['elements'] for r in rs)
            v['strict_numerical_pass']=v['score_max_abs']<=1e-4; numerical[group]=v
        initial={(r['domain'],r['condition'],r['case_id']):r for r in records if r['initial']}
        for domain,pop in public.items():
            # Sealed annotations are checked independently against graph semantics.
            file=('EVAL-ORACLE-'+domain[5:]+'.jsonl') if domain.startswith('FRESH') else ('UB42-ORACLE-'+domain[5:]+'.jsonl') if domain.startswith('UB42') else 'HISTORICAL-ORACLE.jsonl'
            truth={r['case_id']:r for r in rows(OUT/file)}
            for cond in CONDITIONS:
                ps=[p for p in proofs if p['domain']==domain and p['condition']==cond]
                correct=0; invalid=0; trace_changes=0
                for p in ps:
                    row=bycase[domain][p['case_id']]; target=label(row)
                    assert target==truth[p['case_id']]['label']; assert certificate(row,p)
                    correct+=p['valid'] and p['label']==target; invalid+=not p['valid']
                    rp=refproof[key(p)]
                    trace_changes+=any(p[k]!=rp[k] for k in ('steps','supporting','label','valid'))
                semantic[domain+'|'+cond]=dict(roots=len(ps),correct=int(correct),invalid_certificates=invalid,trace_changes=trace_changes)
                if domain.startswith('FRESH'):
                    actions=[]
                    for row in pop:
                        r=initial[(domain,cond,row['case_id'])]
                        actions.append(r['choice']==truth[row['case_id']]['local_target'])
                    paired=[actions[i] and actions[i+1] for i in range(0,len(actions),2)]
                    pairs[domain+'|'+cond]=dict(families=60,both_correct=sum(paired),states_correct=sum(actions))
        for r in records:
            if lane=='R' and not r['domain'].startswith('FRESH'):
                assert r['scores']==parent[key(r)]['scores']; parent_count+=len(r['scores'])
            if r['score_differences']['max_abs']>1e-4 or r['choice']!=r['reference_choice']:
                errors.append(r)
        result[lane]=dict(numerical=numerical,semantic=semantic,paired_fresh_local_actions=pairs,
            parent_reference_score_elements_exact=parent_count,
            fresh_decision_gate=numerical['FRESH']['changed_initial_actions']==0 and all(s['trace_changes']==0 for k,s in semantic.items() if k.startswith('FRESH')),
            strict_fresh_numerical_gate=numerical['FRESH']['strict_numerical_pass'])
    return result,errors

def timing_metrics():
    data=list(rows(OUT/'TIMING-ROWS.jsonl')); assert len(data)==2808
    initial={(r['case_id'],r['condition']):r for r in rows(OUT/'R-REQUESTS.jsonl') if r['initial'] and r['domain'].startswith('FRESH')}
    bygroup=defaultdict(list); maxdrift={k:0. for k in ('R','S','G')}; changed={k:0 for k in ('R','S','G')}
    for r in data:
        ref=initial[(r['case_id'],'mixed')]; diff=np.abs(np.array(r['scores'])-ref['scores'])
        maxdrift[r['lane']]=max(maxdrift[r['lane']],float(diff.max()))
        changed[r['lane']]+=r['choice']!=ref['choice']
        bygroup[r['lane']+'|'+r['workload']+'|'+str(r['menu_size'])].append(r)
    summary={}
    for k,rs in sorted(bygroup.items()):
        z=np.array([r['milliseconds'] for r in rs])
        v=dict(requests=len(rs),latency_ms=dict(median=float(np.median(z)),p95=float(np.quantile(z,.95))),
            cuda_peak_allocated_bytes=max(r['cuda_peak_allocated_bytes'] for r in rs))
        for name in ('encoder_sequences','encoder_batches','companion_packets','true_tokens','padded_tokens'):
            v[name]=sum(r[name] for r in rs)
        v['stage_median_ms']={name:float(np.median([r[name] for r in rs])) for name in
            ('render_ms','tokenization_ms','encoding_ms','pooling_ms','scaling_ms','head_ms')}
        if 'cumulative_ms' in rs[0]: v['cumulative_ms']=dict(median=float(np.median([r['cumulative_ms'] for r in rs])),p95=float(np.quantile([r['cumulative_ms'] for r in rs],.95)))
        summary[k]=v
    # Verify every counterbalanced triplet against the frozen input-only order.
    from timing import lane_order
    for i in range(0,len(data),3):
        block=data[i:i+3]; r=block[0]; variant=[] if r['workload']!='repeat' else [r['variant']]
        rep=0 if r['workload']=='repeat-preparation' else r['repeat']
        expected=lane_order(r['family_id'],r['state_index'],r['workload'],rep,r['menu_size'],*variant)
        assert [r['lane'] for r in block]==expected
        assert len({(r['family_id'],r['case_id'],r['workload'],r['repeat'],r['variant']) for r in block})==1
    r=summary['R|cold|36']['latency_ms']; g=summary['G|cold|36']['latency_ms']
    return dict(summary=summary,total_rows=len(data),counterbalanced_triplets_checked=len(data)//3,
        maximum_score_drift=maxdrift,changed_actions=changed,cold36_speedup_R_over_G=r['median']/g['median'],
        G_p95_not_worse=g['p95']<=r['p95'],material_efficiency_gate=r['median']/g['median']>=2 and g['p95']<=r['p95'])

def metrics():
    committed(); eq,errors=equivalence(); t=timing_metrics()
    return dict(equivalence=eq,timing=t,numerical_limit=1e-4,training_updates=0,protected_evaluation_opened=False),errors

def main():
    m,errors=metrics(); write(OUT/'METRICS.json',m); jsonl(OUT/'DISCREPANCIES.jsonl',errors)
    print('FF44_SCORED',[(k,v['numerical']['FRESH']['score_max_abs'],v['fresh_decision_gate']) for k,v in m['equivalence'].items()],flush=True)

if __name__=='__main__': main()
