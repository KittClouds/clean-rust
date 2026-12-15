"""Co-primary joint performance,margins,and first failure by grammatical cell."""
import numpy as np
from common import *

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json'); assert c['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    assert c['model_freeze_sha256']==sha(OUT/'MODEL-FREEZE.json')
    for n,h in c['files'].items(): assert sha(OUT/n)==h

def interval(values,key):
    x=np.asarray(values,np.float64); rng=np.random.default_rng(stable([SEED,key]))
    b=x[rng.integers(0,len(x),(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(b,.025)),hi95=float(np.quantile(b,.975)),
        families=len(x),replicates=5000)

def summary(target,z):
    choice=z.argmax(1); correct=choice==target; pairs=correct.reshape(-1,2); switches=choice.reshape(-1,2)
    margins=np.array([z[j,y]-z[j,1-y] for j,y in enumerate(target)])
    response=[]
    for i in range(0,len(target),2):
        for c in (0,1):
            forward=i if target[i]==c else i+1; back=i+1 if forward==i else i
            response.append(float(z[forward,c]-z[back,c]))
    return dict(worlds=len(target),families=len(pairs),correct=int(correct.sum()),accuracy=float(correct.mean()),
        both_correct_pairs=int(pairs.all(1).sum()),both_wrong_pairs=int((~pairs.any(1)).sum()),
        choice_changed_pairs=int((switches[:,0]!=switches[:,1]).sum()),
        ties=int((z[:,0]==z[:,1]).sum()),family_accuracy=pairs.mean(1).tolist(),family_both_correct=pairs.all(1).astype(int).tolist(),
        correct_minus_other_margin=dict(minimum=float(margins.min()),mean=float(margins.mean()),maximum=float(margins.max()),
            quantiles_0_10_50_90_100=np.quantile(margins,[0,.1,.5,.9,1]).tolist()),
        same_candidate_correct_minus_incorrect_contract_score=dict(support=len(response),positive=int(sum(d>0 for d in response)),
            minimum=min(response),mean=float(np.mean(response)),maximum=max(response)))

def grammar_summary(selected,z,index,texts):
    cells={}
    for i,t in enumerate(selected):
        y=t['correct_candidate']; r=texts[int(index[i,y])]; key=r['candidate_form']+'/'+r['continuation_form']
        cell=cells.setdefault(key,dict(support=0,correct=0,margins=[],first_error=None))
        p=int(z[i].argmax()); margin=float(z[i,y]-z[i,1-y])
        cell['support']+=1; cell['correct']+=int(p==y); cell['margins'].append(margin)
        if p!=y and cell['first_error'] is None:
            wrong=texts[int(index[i,p])]
            cell['first_error']=dict(world_id=t['world_id'],family_id=t['family_id'],world_index=t['world_index'],
                correct_candidate=y,predicted=p,correct_minus_other_margin=margin,
                selected_wrong_packet_grammar=wrong['candidate_form']+'/'+wrong['continuation_form'])
    for r in cells.values():
        x=np.array(r.pop('margins')); r['margin']=dict(minimum=float(x.min()),mean=float(x.mean()),
            quantiles_0_10_50_90_100=np.quantile(x,[0,.1,.5,.9,1]).tolist())
    return cells

def calculate(pred):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); ids=np.load(OUT/'FEATURE-IDS.npz'); texts=list(rows(OUT/'TEXTS.jsonl'))
    results={}; comparisons={}; errors=[]
    for view in VIEWS:
        results[view]={}; comparisons[view]={}
        for condition in CONDITIONS:
            selected=[r for r in truth if r['condition']==condition]; wi=[r['world_index'] for r in selected]
            target=np.array([r['correct_candidate'] for r in selected]); index=ids[view][wi]; assert (index>=0).all()
            results[view][condition]={}
            for arm in ARMS:
                z=pred[arm][index]; r=summary(target,z)
                r['accuracy_CI']=interval(r['family_accuracy'],view+condition+arm)
                r['both_correct_CI']=interval(r['family_both_correct'],'pairs'+view+condition+arm)
                r['by_correct_packet_grammar']=grammar_summary(selected,z,index,texts)
                results[view][condition][arm]=r
                for j,t in enumerate(selected):
                    choice=int(z[j].argmax())
                    if choice!=t['correct_candidate']:
                        errors.append(dict(view=view,arm=arm,**t,predicted=choice,scores=z[j].tolist(),
                            inputs=[texts[int(k)] for k in index[j]]))
            a=results[view][condition]['TWO_NEGATIVE']; comparisons[view][condition]={}
            for baseline in ('CONTROL','TEACHING'):
                b=results[view][condition][baseline]
                comparisons[view][condition][baseline]=dict(
                    accuracy=interval(np.asarray(a['family_accuracy'])-b['family_accuracy'],'diff'+view+condition+baseline),
                    both_correct=interval(np.asarray(a['family_both_correct'])-b['family_both_correct'],'pairdiff'+view+condition+baseline))
    joint={}; jointcomparisons={}
    for arm in ARMS:
        flags=np.logical_and.reduce([np.array(results['mixed'][c][arm]['family_both_correct'],bool) for c in CONDITIONS])
        allflags=np.logical_and.reduce([np.array(results[v][c][arm]['family_both_correct'],bool) for v in VIEWS for c in CONDITIONS])
        joint[arm]=dict(independent_families=60,all_four_mixed_worlds_correct=int(flags.sum()),family_joint=flags.astype(int).tolist(),
            all_conditions_and_all_grammar_views_correct=int(allflags.sum()),joint_CI=interval(flags,'joint'+arm))
    for baseline in ('CONTROL','TEACHING'):
        jointcomparisons[baseline]=interval(np.array(joint['TWO_NEGATIVE']['family_joint'])-joint[baseline]['family_joint'],'jointdiff'+baseline)
    return dict(identity='FF-UB-35',co_primary=dict(view='mixed',conditions=list(CONDITIONS),independent_families=60),
        views=results,paired_candidate_minus_comparators=comparisons,joint_mixed=joint,paired_joint_candidate_minus_comparators=jointcomparisons,
        baseline_ceiling='Finite visible-text direction check and independent graph oracle agree on every target;no rule output feeds the models',
        goal_name_menu_baseline=dict(REFERENCE=dict(correct=120,both_correct_pairs=60),INCIDENT=dict(correct=60,both_correct_pairs=0)),
        denominator_note='All ten views share60 EVAL families;each condition120worlds. Nine secondary grammar views add no independent families.',
        local_direction_accuracy='Not calibrated for scalar menu-CE heads;decision endpoint is two-candidate argmax',
        protected_evaluation_opened=False),errors

def main():
    check_freeze(); committed(); m,e=calculate(dict(np.load(OUT/'PREDICTIONS.npz')))
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    write(OUT/'FIRST-ERRORS-BY-GRAMMAR.json',{v:{c:{a:r['by_correct_packet_grammar'] for a,r in arms.items()}
        for c,arms in conditions.items()} for v,conditions in m['views'].items()})
    for v,result in m['views'].items():
        print(v,{c:{a:(r['correct'],r['both_correct_pairs']) for a,r in values.items()} for c,values in result.items()},flush=True)

if __name__=='__main__': main()
