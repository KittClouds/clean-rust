"""Independent semantics, separate numerical/decision/efficiency gates."""
import math
import numpy as np
from common import *
from panels import public_panels
from verify import label,certificate

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json'); assert c['status']=='ALL_LANES_COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    for n,h in c['files'].items(): assert sha(OUT/n)==h,n

def numbers(values):
    a=np.asarray(values,dtype=np.float64)
    return dict(n=len(a),mean=float(a.mean()),median=float(np.median(a)),p95=float(np.quantile(a,.95)),max=float(a.max()))

def equivalence():
    public=public_panels(); index={(d,r['case_id']):r for d,pop in public.items() for r in pop}
    targets={k:label(r) for k,r in index.items()}
    for domain in public:
        file=('EVAL-ORACLE-'+domain[5:]+'.jsonl') if domain.startswith('FRESH') else ('UB42-ORACLE-'+domain[5:]+'.jsonl') if domain.startswith('UB42-') else 'HISTORICAL-ORACLE.jsonl'
        for t in rows(OUT/file): assert targets[(domain,t['case_id'])]==t['label']
    refproof={(r['domain'],r['condition'],r['case_id']):r for r in rows(OUT/'R-PROOFS.jsonl')}
    result={}; errors=[]
    for lane in ('R','C','K'):
        stats={}
        for r in rows(OUT/(lane+'-REQUESTS.jsonl')):
            kind='FRESH' if r['domain'].startswith('FRESH') else 'UB42' if r['domain'].startswith('UB42') else 'HISTORY'
            s=stats.setdefault(kind,dict(scores=[],exact=0,elements=0,raw_max=0.,scaled_max=0.,raw_sum=0.,scaled_sum=0.,raw_n=0,
                head_shape_max=0.,initial=0,changed=0,changed_all=0,numeric_failures=0,raw_p99=[],scaled_p99=[],margin_changes=[]))
            diff=np.abs(np.asarray(r['scores'],np.float64)-np.asarray(r['reference_scores'],np.float64)); s['scores'].extend(diff.tolist())
            n=r['score_differences']; a=r['raw_differences']; b=r['scaled_differences']
            s['exact']+=n['exact_elements']; s['elements']+=n['elements']; s['raw_max']=max(s['raw_max'],a['max_abs']); s['scaled_max']=max(s['scaled_max'],b['max_abs'])
            s['raw_sum']+=a['mean_abs']*a['elements']; s['scaled_sum']+=b['mean_abs']*b['elements']; s['raw_n']+=a['elements']
            s['raw_p99'].append(a['p99_abs']); s['scaled_p99'].append(b['p99_abs']); s['margin_changes'].append(abs(r['margin_difference']))
            if r['same_reference_raw_K_head']: s['head_shape_max']=max(s['head_shape_max'],r['same_reference_raw_K_head']['max_abs'])
            changed=r['choice']!=r['reference_choice']; s['changed_all']+=int(changed)
            s['numeric_failures']+=int(n['max_abs']>1e-4)
            if r['initial']: s['initial']+=1; s['changed']+=int(changed)
            if changed or n['max_abs']>1e-4: errors.append(r)
        metrics={}
        for kind,s in stats.items():
            d=np.asarray(s['scores']); metrics[kind]=dict(score_max_abs=float(d.max()),score_mean_abs=float(d.mean()),score_p99_abs=float(np.quantile(d,.99)),
                exact_score_elements=s['exact'],score_elements=s['elements'],raw_max_abs=s['raw_max'],scaled_max_abs=s['scaled_max'],
                raw_mean_abs=s['raw_sum']/s['raw_n'],scaled_mean_abs=s['scaled_sum']/s['raw_n'],
                raw_p99_per_request_summary=numbers(s['raw_p99']),scaled_p99_per_request_summary=numbers(s['scaled_p99']),
                same_raw_head_shape_max_abs=s['head_shape_max'],absolute_margin_change=numbers(s['margin_changes']),
                initial_decisions=s['initial'],changed_initial_actions=s['changed'],changed_all_actions=s['changed_all'],
                numerical_failure_requests=s['numeric_failures'],strict_numerical_pass=s['numeric_failures']==0)
        semantic={}
        for p in rows(OUT/(lane+'-PROOFS.jsonl')):
            key=(p['domain'],p['condition'],p['case_id']); row=index[(p['domain'],p['case_id'])]
            target=targets[(p['domain'],p['case_id'])]; assert certificate(row,p)
            s=semantic.setdefault(p['domain']+'|'+p['condition'],dict(roots=0,correct=0,valid_certificates=0,trace_changes=0,groups={}))
            okay=p['valid'] and p['label']==target; s['roots']+=1; s['correct']+=int(okay); s['valid_certificates']+=int(p['valid'])
            ref=refproof[key]; s['trace_changes']+=int(any(p[k]!=ref[k] for k in ('steps','supporting','visited','valid','label','reason')))
            s['groups'].setdefault(p['family_id'],[]).append(bool(okay))
        for s in semantic.values():
            s['families']=len(s['groups']); s['families_all_correct']=sum(all(v) for v in s.pop('groups').values())
        result[lane]=dict(numerical=metrics,semantic=semantic)
    return result,errors

def timing_metrics():
    timed=list(rows(OUT/'TIMING-ROWS.jsonl')); groups={}
    for r in timed: groups.setdefault((r['lane'],r['workload'],r['menu_size']),[]).append(r)
    summary={}
    for (lane,work,n),rs in groups.items():
        v=numbers([r['milliseconds'] for r in rs]); look=sum(r['feature_lookups'] for r in rs); hits=sum(r['feature_hits'] for r in rs)
        summary[lane+'|'+work+'|'+str(n)]=dict(latency_ms=v,requests=len(rs),encoder_sequences=sum(r['encoder_sequences'] for r in rs),
            encoder_batches=sum(r['encoder_batches'] for r in rs),companions=sum(r['companion_packets'] for r in rs),
            true_tokens=sum(r['true_tokens'] for r in rs),padded_tokens=sum(r['padded_tokens'] for r in rs),
            CUDA_peak_bytes=max(r['cuda_peak_allocated_bytes'] for r in rs),cache_payload_peak_bytes=max(r['cache_payload_bytes'] for r in rs),
            feature_lookups=look,feature_hits=hits,hit_rate=hits/look if look else None,
            head_block_hits=sum(r['head_block_hits'] for r in rs),
            cumulative_ms=numbers([r['cumulative_ms'] for r in rs]) if work=='nested' else None,
            stage_means_ms={k:float(np.mean([r[k] for r in rs])) for k in ('render_ms','tokenization_ms','encoding_ms','pooling_ms','scaling_ms','head_ms','cache_ms')})
    r_latency=summary['R|cold|36']['latency_ms']; k_latency=summary['K|cold|36']['latency_ms']; gain=r_latency['median']/k_latency['median']
    breakeven={}
    for n in COUNTS:
        prep=summary['C|repeat-preparation|'+str(n)]['latency_ms']['median']
        rprep=summary['R|repeat-preparation|'+str(n)]['latency_ms']['median']
        saved=summary['R|repeat|'+str(n)]['latency_ms']['median']-summary['C|repeat|'+str(n)]['latency_ms']['median']
        breakeven[str(n)]=dict(C_preparation_ms=prep,R_preparation_ms=rprep,warm_saving_ms=saved,
            repeats_amortizing_full_C_preparation=math.ceil(prep/saved) if saved>0 else None,
            repeats_amortizing_extra_cache_preparation=math.ceil(max(prep-rprep,0)/saved) if saved>0 else None)
    # Compare each measured action to the already committed reference score audit.
    reference={(r['case_id'],r['current']):r for r in rows(OUT/'R-REQUESTS.jsonl') if r['domain'].startswith('FRESH') and r['condition']=='mixed'}
    choices=0; score_drift={a:[] for a in ('R','C','K')}
    starts={r['case_id']:r['start'] for n in COUNTS for r in rows(OUT/('PUBLIC-'+str(n)+'.jsonl'))}
    for r in timed:
        ref=reference[(r['case_id'],starts[r['case_id']])]
        drift=float(np.abs(np.array(r['scores'])-np.array(ref['scores'])).max()); changed=int(r['choice']!=ref['choice'])
        choices+=changed; score_drift[r['lane']].append(drift)
        g=summary[r['lane']+'|'+r['workload']+'|'+str(r['menu_size'])]
        g['maximum_score_drift']=max(g.get('maximum_score_drift',0.),drift); g['changed_actions']=g.get('changed_actions',0)+changed
    return dict(summary=summary,cold36_median_speedup_R_over_K=gain,K_p95_not_worse=k_latency['p95']<=r_latency['p95'],
        compact_material_efficiency_pass=gain>=2 and k_latency['p95']<=r_latency['p95'],cache_break_even=breakeven,
        timed_requests=len(timed),changed_timed_actions=choices,maximum_timed_score_drift={a:max(v) for a,v in score_drift.items()})

def main():
    check_freeze(); committed(); eq,errors=equivalence(); t=timing_metrics()
    m=dict(identity='FF-UB-43',equivalence=eq,timing=t,training_updates=0,threshold=1e-4,
        C_exact_score_pass=eq['C']['numerical']['FRESH']['exact_score_elements']==eq['C']['numerical']['FRESH']['score_elements'],
        K_strict_numerical_pass=eq['K']['numerical']['FRESH']['strict_numerical_pass'],
        K_primary_decision_pass=eq['K']['numerical']['FRESH']['initial_decisions']==1440 and eq['K']['numerical']['FRESH']['changed_initial_actions']==0,
        protected_evaluation_opened=False)
    write(OUT/'METRICS.json',m); jsonl(OUT/'NUMERICAL-OR-ACTION-DISCREPANCIES.jsonl',errors)
    print('GATES',dict(C_exact=m['C_exact_score_pass'],K_numerical=m['K_strict_numerical_pass'],K_decisions=m['K_primary_decision_pass'],speedup=t['cold36_median_speedup_R_over_K']),flush=True)

if __name__=='__main__': main()
