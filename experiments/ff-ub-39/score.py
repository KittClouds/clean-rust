"""Family-exact choices, local operations, STOP and first-failure diagnostics."""
from collections import Counter
import numpy as np
from common import *

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json'); assert c['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    assert c['model_freeze_sha256']==sha(OUT/'MODEL-FREEZE.json')
    for n,h in c['files'].items(): assert sha(OUT/n)==h

def interval(values,name):
    x=np.asarray(values,np.float64); rng=np.random.default_rng(stable([SEED,name]))
    b=x[rng.integers(0,len(x),(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(b,.025)),hi95=float(np.quantile(b,.975)),families=len(x))

def choices_summary(target,choices):
    correct=choices==target; pairs=correct.reshape(60,2); p=choices.reshape(60,2)
    return dict(correct=int(correct.sum()),worlds=120,accuracy=float(correct.mean()),
        both_correct_pairs=int(pairs.all(1).sum()),one_correct_pairs=int((pairs.sum(1)==1).sum()),
        both_wrong_pairs=int((~pairs.any(1)).sum()),choice_changed_pairs=int((p[:,0]!=p[:,1]).sum()),
        invalid_worlds=int((choices<0).sum()),family_accuracy=pairs.mean(1).tolist(),family_both_correct=pairs.all(1).astype(int).tolist())

def operation_metrics(truth,logits,worlds,condition,predictions):
    cells={name:dict(support=0,correct=0,margins=[],first_error=None) for name in ('ALL','EDGE','STOP','FIRST_JOIN','SECOND_OPERATION')}
    syntax_cells={}; errors=[]; branch_correct=accepted=0; first_failures=Counter()
    for t,p in zip(truth,predictions):
        wi=t['world_index']; row=worlds[wi]
        for bt,branch in zip(t['branch_traces'],p['branches']):
            expected=0 if bt['reaches_goal'] else 1
            branch_correct+=int(branch['valid'] and branch['label']==expected)
            accepted+=int(branch['valid'])
            for s in bt['trace']:
                z=logits[wi,s['current']]; y=s['target']; selected=int(z.argmax())
                margin=float(z[y])-max(float(v) for j,v in enumerate(z) if j!=y)
                form='STOP' if y==12 else (row['public_statement_forms'][y] if condition=='mixed' else condition)
                categories=['ALL','STOP' if y==12 else 'EDGE','FIRST_JOIN' if s['operation']==1 else 'SECOND_OPERATION']
                for name in categories:
                    r=cells[name]; r['support']+=1; r['correct']+=int(selected==y); r['margins'].append(margin)
                    if selected!=y and r['first_error'] is None:
                        r['first_error']=dict(world_id=t['world_id'],candidate=bt['candidate'],**s,predicted=selected,margin=margin)
                sc=syntax_cells.setdefault(form,dict(support=0,correct=0)); sc['support']+=1; sc['correct']+=int(selected==y)
                if selected!=y:
                    errors.append(dict(kind='LOCAL_OPERATION',condition=condition,world_id=t['world_id'],family_id=t['family_id'],
                        candidate=bt['candidate'],**s,predicted=selected,gold_form=form,scores=z.tolist(),margin=margin))
        if p['first_failure'] is not None:
            fail=p['first_failure']; first_failures[str(fail['operation'])+':'+fail['reason']]+=1
            errors.append(dict(kind='ROLLOUT',condition=condition,world_id=t['world_id'],family_id=t['family_id'],
                failure=fail,branches=p['branches']))
    for r in cells.values():
        margins=r.pop('margins'); r['accuracy']=r['correct']/r['support']
        r['margin_min_mean_max']=[min(margins),float(np.mean(margins)),max(margins)]
    return dict(teacher_forced=cells,by_gold_form=syntax_cells,branches_correct=branch_correct,branches=240,
        accepted_branch_certificates=accepted,first_failures=dict(first_failures),
        actual_decision_calls=sum(p['decision_calls'] for p in predictions),
        executed_steps=sum(len(b['steps']) for p in predictions for b in p['branches']),
        invalid_choices_never_repaired=True),errors

def calculate(predictions,logits,pooled):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); worlds=list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    ids=np.load(OUT/'FEATURE-IDS.npz'); target=np.array([t['correct_candidate'] for t in truth])
    results={}; errors=[]
    for condition in CONDITIONS:
        seq=np.array([p['selected_candidate'] for p in predictions[condition]])
        q=choices_summary(target,seq)
        q['accuracy_CI']=interval(q['family_accuracy'],'seq'+condition)
        q['pair_CI']=interval(q['family_both_correct'],'seqpairs'+condition)
        operations,local_errors=operation_metrics(truth,logits[condition],worlds,condition,predictions[condition]); errors+=local_errors
        result=dict(sequential=q,operations=operations,pooled={},sequential_minus_pooled={})
        view='mixed' if condition=='mixed' else condition+'__'+condition
        for order in ORDERS:
            z=pooled[ids['SHARED_POOL|'+view+'|'+order]]; pc=z.argmax(1); r=choices_summary(target,pc)
            r['accuracy_CI']=interval(r['family_accuracy'],condition+order)
            r['pair_CI']=interval(r['family_both_correct'],'poolpairs'+condition+order)
            margins=[float(z[i,y]-z[i,1-y]) for i,y in enumerate(target)]
            r['margin_min_mean_max']=[min(margins),float(np.mean(margins)),max(margins)]
            result['pooled'][order]=r
            result['sequential_minus_pooled'][order]=dict(
                accuracy_CI=interval(np.asarray(q['family_accuracy'])-r['family_accuracy'],'diff'+condition+order),
                pair_CI=interval(np.asarray(q['family_both_correct'])-r['family_both_correct'],'pairdiff'+condition+order))
            for i,t in enumerate(truth):
                if pc[i]!=target[i]: errors.append(dict(kind='POOLED_MENU',condition=condition,order=order,world_id=t['world_id'],
                    family_id=t['family_id'],correct_candidate=int(target[i]),predicted=int(pc[i]),scores=z[i].tolist(),
                    feature_ids=ids['SHARED_POOL|'+view+'|'+order][i].tolist()))
        results[condition]=result
    return dict(identity='FF-UB-39',primary_condition='mixed',primary_order='INPUT_ORDER',results=results,
        primary_independent_families=60,worlds=120,
        deterministic_finite_grammar_and_graph_ceiling=dict(worlds_correct=120,pairs_correct=60),
        supervision_and_compute_matched=False,training_updates=0,
        denominator_note='Every condition and pooled order reuses the same60 paired families. Teacher-forced steps include states after any rollout error;actual execution is reported separately.',
        programmed_responsibilities=['initial two-branch enumeration','state and visited memory','verification','transitivity','goal detection','complete-terminal rejection','branch endpoint comparison'],
        protected_evaluation_opened=False),errors

def main():
    check_freeze(); committed()
    predictions={c:list(rows(OUT/(c+'-PREDICTIONS.jsonl'))) for c in CONDITIONS}
    logits={c:np.load(OUT/(c+'-LOGITS.npy')) for c in CONDITIONS}
    m,e=calculate(predictions,logits,np.load(OUT/'POOLED-SCORES.npy'))
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    for c,r in m['results'].items(): print(c,'SEQ',r['sequential']['correct'],r['sequential']['both_correct_pairs'],
        'POOL',r['pooled']['INPUT_ORDER']['correct'],r['pooled']['INPUT_ORDER']['both_correct_pairs'],
        'OPS',{k:(v['correct'],v['support']) for k,v in r['operations']['teacher_forced'].items()},flush=True)

if __name__=='__main__': main()
