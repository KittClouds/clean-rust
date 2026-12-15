"""Post-commit paired local decisions, separate rollout checks and raw margins."""
import numpy as np
from common import *

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json')
    assert c['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    for n,h in c['files'].items(): assert sha(OUT/n)==h,n

def interval(values):
    x=np.asarray(values,dtype=np.float64); rng=np.random.default_rng(SEED)
    draws=x[rng.integers(len(x),size=(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(draws,.025)),hi95=float(np.quantile(draws,.975)),families=len(x))

def distribution(values):
    x=np.asarray(values,dtype=np.float64)
    return dict(n=len(x),min=float(x.min()),median=float(np.median(x)),mean=float(x.mean()),max=float(x.max()))

def calculate(predictions,logits,scores):
    public=list(rows(OUT/'PUBLIC-GRAPHS.jsonl')); truth=list(rows(OUT/'EVAL-ORACLE.jsonl'))
    hist=list(rows(OUT/'HISTORICAL-PUBLIC.jsonl')); ht=list(rows(OUT/'HISTORICAL-ORACLE.jsonl'))
    index=np.load(OUT/'FRESH-STATE-IDS.npy',mmap_mode='r')
    result={}; receipts=[]; errors=[]; family_flags={}; allview={}
    for condition in CONDITIONS:
        result[condition]={}
        for arm in MODELS:
            key=arm+'|FRESH|'+condition; pred=predictions[key]; z=logits[key]
            paired=[]; strict=[]; full=[]; aok=[]; bok=[]; controls=[]; down=[]; downexecuted=[]
            am=[]; bs=[]; bm=[]; delta=[]; bothstop=[]; trap_picked=0; unchanged_checks=0; exact_feature_checks=0
            for fi in range(60):
                ai,bi,ci=3*fi,3*fi+1,3*fi+2
                a,b,c=public[ai:ci+1]; ta,tb,tc=truth[ai:ci+1]
                current=a['start']; trap=ta['trap_slot']; edit=ta['edited_slot']
                za,zb,zc=z[ai,current],z[bi,current],z[ci,current]
                keep=np.arange(13)!=edit
                assert np.array_equal(za[keep],zb[keep])
                assert za[12]==zb[12] and za[trap]==zb[trap]
                assert np.array_equal(index[ai,current][np.arange(12)!=edit],index[bi,current][np.arange(12)!=edit])
                unchanged_checks+=int(keep.sum()); exact_feature_checks+=11
                ca,cb,cc=map(lambda s:int(s.argmax()),(za,zb,zc))
                gooda=ca==12; goodb=cb==edit; goodc=cc==12
                ma=float(za[12]-za[:12].max()); mb=float(zb[edit]-np.delete(zb,edit).max())
                ms=float(zb[edit]-zb[12]); change=float(zb[edit]-za[edit])
                pa,pb,pc=pred[ai:ci+1]
                localpair=gooda and goodb; rolloutpair=pa['valid'] and pb['valid'] and pa['label']==pb['label']==1
                terminal=tb['other']; dz=z[bi,terminal]; downstream=int(dz.argmax())==12
                executed=any(s['current']==terminal for s in pb['steps'])
                aok.append(gooda); bok.append(goodb); paired.append(localpair); strict.append(localpair and ma>0 and mb>0)
                full.append(rolloutpair); controls.append(goodc); down.append(downstream)
                downexecuted.append(executed and downstream); bothstop.append(ca==cb==12)
                am.append(ma); bs.append(ms); bm.append(mb); delta.append(change)
                trap_picked+=int(ca==trap)+int(cb==trap)
                receipt=dict(model=arm,condition=condition,family_id=a['family_id'],STOP_case=a['case_id'],CONTINUE_case=b['case_id'],
                    start=current,goal=a['goal'],other=terminal,trap_slot=trap,edited_slot=edit,
                    mixed_trap_form=a['public_statement_forms'][trap],mixed_edited_form=a['public_statement_forms'][edit],
                    STOP_scores=za.tolist(),CONTINUE_scores=zb.tolist(),STOP_choice=ca,CONTINUE_choice=cb,
                    correct_STOP=gooda,correct_CONTINUE=goodb,both_local_correct=localpair,
                    STOP_minus_best_premise=ma,outgoing_minus_STOP=ms,outgoing_minus_best_other=mb,
                    edited_score_change=change,trap_score_identical=True,STOP_score_identical=True,unchanged_scores_identical=True,
                    STOP_feature_ids=index[ai,current].tolist(),CONTINUE_feature_ids=index[bi,current].tolist(),
                    downstream_STOP_teacher_forced_correct=downstream,downstream_STOP_reached=executed,
                    both_uncorrected_rollouts_correct=bool(rolloutpair),single_incoming_control_correct=goodc)
                receipts.append(receipt)
                for wi,row,t,pr,chosen,target in ((ai,a,ta,pa,ca,12),(bi,b,tb,pb,cb,edit),(ci,c,tc,pc,cc,12)):
                    if chosen!=target or not pr['valid'] or pr['label']!=1:
                        errors.append(dict(model=arm,condition=condition,case_id=row['case_id'],family_id=row['family_id'],
                            state=t['state'],local_target=target,local_choice=chosen,local_correct=chosen==target,
                            local_scores=z[wi,current].tolist(),rollout=pr,oracle_trace=t['trace'],facts=row['facts']))
            name=arm+'|'+condition; family_flags[name]=np.asarray(paired,dtype=int); allview.setdefault(arm,[]).append(paired)
            local=dict(primary_states_correct=int(sum(aok)+sum(bok)),primary_states_total=120,
                STOP_correct=int(sum(aok)),CONTINUE_correct=int(sum(bok)),both_siblings_correct=int(sum(paired)),
                strict_positive_margin_pairs=int(sum(strict)),pairs_total=60,pair_CI=interval(paired),
                per_state_accuracy_CI=interval((np.asarray(aok,dtype=float)+np.asarray(bok,dtype=float))/2),
                both_siblings_STOP=int(sum(bothstop)),incoming_goal_trap_chosen=trap_picked,
                A_STOP_minus_best_premise=distribution(am),B_outgoing_minus_STOP=distribution(bs),
                B_outgoing_minus_best_other_action=distribution(bm),edited_score_B_minus_A=distribution(delta),
                exact_unchanged_score_checks=unchanged_checks,exact_unchanged_feature_id_checks=exact_feature_checks,
                trap_and_STOP_identity_pairs=60,unchanged_logit_max_abs_delta=0.0,
                tied_primary_decisions=sum(int(np.sum(z[wi,public[wi]['start']]==z[wi,public[wi]['start']].max())>1)
                    for fi in range(60) for wi in (3*fi,3*fi+1)))
            bygrammar={}
            for form in FORMS:
                rs=[r for r in receipts if r['model']==arm and r['condition']==condition and r['mixed_edited_form']==form]
                bygrammar[form]=dict(families=len(rs),both_correct=sum(r['both_local_correct'] for r in rs))
            fresh=dict(local=local,secondary=dict(both_uncorrected_rollouts_correct=int(sum(full)),
                full_pair_CI=interval(full),downstream_STOP_teacher_forced_correct=int(sum(down)),downstream_STOP_total=60,
                downstream_STOP_reached=sum(any(s['current']==truth[3*i+1]['other'] for s in pred[3*i+1]['steps']) for i in range(60)),
                downstream_STOP_executed_correct=int(sum(downexecuted)),
                single_incoming_local_STOP_correct=int(sum(controls)),single_incoming_total=60,
                single_incoming_valid_rollouts=sum(p['valid'] and p['label']==1 for p in pred[2::3]),
                first_failure_records=sum(not p['valid'] for p in pred)),by_mixed_edited_form=bygrammar)
            hp=predictions[arm+'|HISTORY|'+condition]; cm=np.zeros((3,4),int); groups={}
            for row,t,p in zip(hist,ht,hp):
                cm[t['label'],p['label']]+=1
                groups.setdefault(row['family_id'],[]).append(p['valid'] and p['label']==t['label'])
            fresh['history']=dict(correct=int(np.trace(cm[:,:3])),total=720,
                families_all_correct=sum(all(v) for v in groups.values()),families_total=len(groups),
                confusion_TFU_by_TFU_INVALID=cm.tolist(),historical_not_fresh=True)
            result[condition][arm]=fresh
        one=family_flags['UB40|'+condition]; old=family_flags['UB28|'+condition]
        result[condition]['UB40_minus_UB28_pair_rate']=interval(one-old)
    robustness={arm:dict(all_four_conditions_both_correct=int(np.asarray(v).all(0).sum()),total=60) for arm,v in allview.items()}
    metrics=dict(identity='FF-UB-41',results=result,all_view_family_robustness=robustness,
        primary='mixed both siblings locally correct/60',bootstrap_replicates=5000,
        independent_units=60,training_updates=0,protected_evaluation_opened=False)
    return metrics,receipts,errors

def load_outputs():
    pred={}; logits={}
    for arm in MODELS:
        for domain in ('FRESH','HISTORY'):
            for c in CONDITIONS:
                name=arm+'|'+domain+'|'+c; file=name.replace('|','-')
                pred[name]=list(rows(OUT/(file+'-PREDICTIONS.jsonl')))
                logits[name]=np.load(OUT/(file+'-LOGITS.npy'),mmap_mode='r')
    return pred,logits,np.load(OUT/'CATALOG-SCORES.npz')

def main():
    check_freeze(); committed(); p,z,s=load_outputs(); m,r,e=calculate(p,z,s)
    write(OUT/'METRICS.json',m); jsonl(OUT/'PAIRED-SCORES.jsonl',r); jsonl(OUT/'ERRORS.jsonl',e)
    for c in CONDITIONS:
        print(c,{a:m['results'][c][a]['local']['both_siblings_correct'] for a in MODELS},flush=True)

if __name__=='__main__': main()
