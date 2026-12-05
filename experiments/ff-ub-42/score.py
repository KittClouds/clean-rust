"""Post-commit nested competition metrics, individual margins and error identities."""
import numpy as np
from common import *

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json'); assert c['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    for n,h in c['files'].items(): assert sha(OUT/n)==h,n

def interval(values):
    x=np.asarray(values,dtype=np.float64); rng=np.random.default_rng(SEED)
    means=x[rng.integers(len(x),size=(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(means,.025)),hi95=float(np.quantile(means,.975)),families=len(x))

def distribution(values):
    x=np.asarray(values,dtype=np.float64)
    return dict(n=len(x),min=float(x.min()),median=float(np.median(x)),mean=float(x.mean()),max=float(x.max()))

def calculate(pred,logits):
    public={n:list(rows(OUT/('PUBLIC-'+str(n)+'.jsonl'))) for n in COUNTS}
    truth={n:list(rows(OUT/('EVAL-ORACLE-'+str(n)+'.jsonl'))) for n in COUNTS}
    result={}; ledger=[]; errors=[]; flags={}; state_records={}
    for n in COUNTS:
        result[str(n)]={}
        for condition in CONDITIONS:
            name='N'+str(n)+'|'+condition; z=logits[name]; ps=pred[name]
            pair=[]; stops=[]; continues=[]; strict=[]; full=[]; terminal=[]; falsepositives=0
            a_margin=[]; b_margin=[]; b_stop=[]; badscores=[]; added_scores=[]; primary_rows=[]
            for fi in range(60):
                sibling=[]; sibling_rollout=[]; correct=[]; margins=[]
                for state in (0,1):
                    ri=2*fi+state; row=public[n][ri]; t=truth[n][ri]; current=row['start']; edit=t['edited_slot']
                    values=z[ri,current]; chosen=int(values.argmax()); target=t['local_target']; ok=chosen==target
                    invalid=[j for j in range(n) if not state or j!=edit]
                    winner=max(invalid,key=lambda j:float(values[j])); strongest=float(values[winner]); stop=float(values[n])
                    margin=stop-strongest if state==0 else float(values[edit])-float(np.delete(values,edit).max())
                    added=[j for j in range(12,n)]; high=max(added,key=lambda j:float(values[j])) if added else None
                    crossing=next((j for j in added if float(values[j])>=stop),None)
                    first=next((j for j in invalid if float(values[j])>=stop),None)
                    forms=row['public_statement_forms'] if condition=='mixed' else [condition]*n
                    bad=dict(premise_id=winner,score=strongest,grammar=forms[winner],fact=row['facts'][winner],
                        added=winner>=12,kind=t['added_premise_kinds'][winner-12] if winner>=12 else 'original12')
                    receipt=dict(menu_size=n,condition=condition,family_id=row['family_id'],case_id=row['case_id'],state=t['state'],
                        local_target=target,local_choice=chosen,local_correct=ok,scores=values.tolist(),
                        STOP_score=stop,winning_margin=margin,strongest_incorrect=bad,
                        STOP_minus_best_premise=stop-float(values[:n].max()),
                        outgoing_minus_STOP=float(values[edit])-stop if state else None,
                        first_invalid_beats_or_ties_STOP=first,first_added_beats_or_ties_STOP=crossing,
                        first_added_crossing_fact=row['facts'][crossing] if crossing is not None else None,
                        max_added_incorrect_score=float(values[high]) if high is not None else None,
                        invalid_candidates_at_or_above_STOP=sum(float(values[j])>=stop for j in invalid),
                        rollout_valid=bool(ps[ri]['valid']),rollout_reason=ps[ri]['reason'])
                    state_records[(n,condition,ri)]=receipt; primary_rows.append(receipt)
                    correct.append(ok); margins.append(margin); sibling.append(values)
                    sibling_rollout.append(bool(ps[ri]['valid'] and ps[ri]['label']==1))
                    badscores.append(strongest)
                    if high is not None: added_scores.append(float(values[high]))
                    falsepositives+=int(chosen<n and chosen!=target)
                    if state==0: a_margin.append(margin)
                    else:
                        b_margin.append(margin); b_stop.append(float(values[edit])-stop)
                        terminal.append(int(z[ri,t['other']].argmax())==n)
                    if not ok or not ps[ri]['valid'] or ps[ri]['label']!=1:
                        errors.append(dict(**receipt,rollout=ps[ri],oracle_trace=t['trace']))
                # Same question and unchanged premises in STOP/CONTINUE siblings.
                edit=truth[n][2*fi]['edited_slot']; keep=np.ones(n+1,bool); keep[edit]=False
                assert np.array_equal(sibling[0][keep],sibling[1][keep])
                both=all(correct); pair.append(both); strict.append(both and min(margins)>0)
                full.append(all(sibling_rollout)); stops.append(correct[0]); continues.append(correct[1])
            for r in primary_rows: ledger.append(r)
            flags[(n,condition)]=np.asarray(pair,dtype=int)
            result[str(n)][condition]=dict(STOP_correct=sum(stops),CONTINUE_correct=sum(continues),local_states_total=120,
                both_siblings_correct=sum(pair),paired_families=60,strict_positive_margin_pairs=sum(strict),pair_CI=interval(pair),
                state_accuracy_CI=interval((np.asarray(stops,dtype=float)+np.asarray(continues,dtype=float))/2),
                terminal_STOP_margin=distribution(a_margin),CONTINUE_winning_margin=distribution(b_margin),
                outgoing_minus_STOP=distribution(b_stop),strongest_incorrect_score=distribution(badscores),
                max_added_incorrect_score=distribution(added_scores) if added_scores else None,
                false_positive_local_selections=falsepositives,invalid_candidates_at_or_above_STOP=sum(r['invalid_candidates_at_or_above_STOP'] for r in primary_rows),
                sibling_unchanged_scores_exact_pairs=60,
                secondary=dict(full_sibling_rollouts_correct=sum(full),later_STOP_correct=sum(terminal),later_STOP_total=60,
                    invalid_rollouts=sum(not p['valid'] for p in ps)),
                tie_decisions=sum(np.count_nonzero(z[i,r['start']]==z[i,r['start']].max())>1 for i,r in enumerate(public[n])))
            result[str(n)][condition]['tie_decisions']=int(result[str(n)][condition]['tie_decisions'])
    pressure={}; identities=0; monotone=0; first_events=[]
    for condition in CONDITIONS:
        for n in (24,36):
            before=logits['N'+str(n-12)+'|'+condition]; after=logits['N'+str(n)+'|'+condition]
            assert np.array_equal(before[:,:,:n-12],after[:,:,:n-12])
            assert np.array_equal(before[:,:,-1],after[:,:,-1]); identities+=120*(n-12+1)
        for ri in range(120):
            previous=None
            for n in COUNTS:
                r=state_records[(n,condition,ri)]
                if previous:
                    assert r['winning_margin']<=previous['winning_margin']
                    assert r['strongest_incorrect']['score']>=previous['strongest_incorrect']['score']; monotone+=1
                previous=r
            event=next((state_records[(n,condition,ri)] for n in COUNTS
                if state_records[(n,condition,ri)]['local_choice']<n and not state_records[(n,condition,ri)]['local_correct']),None)
            if event: first_events.append(dict(family_id=event['family_id'],condition=condition,state=event['state'],
                first_menu_size=event['menu_size'],selected_premise=event['local_choice'],
                selected_score=event['scores'][event['local_choice']],STOP_score=event['STOP_score'],
                strongest_incorrect=event['strongest_incorrect']))
        pressure[condition]=dict(pair_rate_change_24_minus_12=interval(flags[(24,condition)]-flags[(12,condition)]),
            pair_rate_change_36_minus_12=interval(flags[(36,condition)]-flags[(12,condition)]),
            all_sizes_pairs_correct=int(np.stack([flags[(n,condition)] for n in COUNTS]).all(0).sum()),total=60)
    metrics=dict(identity='FF-UB-42',results=result,pressure=pressure,
        exact_nested_retained_score_checks=identities,monotone_margin_and_invalid_max_checks=monotone,
        first_false_positive_selection_events=len(first_events),independent_families=60,bootstrap_replicates=5000,
        all_sizes_all_views_correct_families=int(np.stack(list(flags.values())).all(0).sum()),
        training_updates=0,protected_evaluation_opened=False)
    return metrics,ledger,errors,first_events

def load_outputs():
    pred={}; z={}
    for n in COUNTS:
        for c in CONDITIONS:
            name='N'+str(n)+'|'+c; file=name.replace('|','-')
            pred[name]=list(rows(OUT/(file+'-PREDICTIONS.jsonl')))
            z[name]=np.load(OUT/(file+'-LOGITS.npy'),mmap_mode='r')
    return pred,z

def main():
    check_freeze(); committed(); p,z=load_outputs(); m,r,e,f=calculate(p,z)
    write(OUT/'METRICS.json',m); jsonl(OUT/'INDIVIDUAL-SCORES.jsonl',r); jsonl(OUT/'ERRORS.jsonl',e)
    jsonl(OUT/'FIRST-FALSE-POSITIVES.jsonl',f)
    for n in COUNTS: print(n,{c:m['results'][str(n)][c]['both_siblings_correct'] for c in CONDITIONS},flush=True)

if __name__=='__main__': main()
