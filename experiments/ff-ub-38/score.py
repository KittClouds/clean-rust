"""Family-grouped local decoding, complete menus, counterfactuals and all orders."""
import numpy as np
from common import *
from data import CASES,PERMS,UNIFORM,key,permutation,coarse_pool

SYSTEMS=('probe','production')

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json')
    assert c['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    assert c['model_freeze_sha256']==sha(OUT/'MODEL-FREEZE.json')
    for n,h in c['files'].items(): assert sha(OUT/n)==h

def interval(values,name):
    x=np.asarray(values,np.float64); rng=np.random.default_rng(stable([SEED,name]))
    boot=x[rng.integers(0,len(x),(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(boot,.025)),hi95=float(np.quantile(boot,.975)),families=len(x),replicates=5000)

def classification(y,z):
    guess=z>=0; cm=np.zeros((2,2),np.int64)
    np.add.at(cm,(y.astype(int),guess.astype(int)),1)
    recall=np.diag(cm)/cm.sum(1)
    precision=np.divide(np.diag(cm),cm.sum(0),out=np.zeros(2),where=cm.sum(0)>0)
    f1=np.divide(2*precision*recall,precision+recall,out=np.zeros(2),where=precision+recall>0)
    return dict(correct=int((guess==y).sum()),support=len(y),accuracy=float((guess==y).mean()),
        BA=float(recall.mean()),macro_F1=float(f1.mean()),confusion_UNREACHABLE_REACHABLE=cm.tolist(),
        recall=recall.tolist(),precision=precision.tolist(),threshold=0)

def menu(target,z):
    choice=z.argmax(1); correct=choice==target; pairs=correct.reshape(-1,2)
    flips=choice.reshape(-1,2)
    margins=np.array([z[i,y]-z[i,1-y] for i,y in enumerate(target)])
    response=[]
    for i in range(0,len(target),2):
        for c in (0,1):
            good=i if target[i]==c else i+1; bad=i+1 if good==i else i
            response.append(float(z[good,c]-z[bad,c]))
    return dict(worlds=len(target),families=len(pairs),correct=int(correct.sum()),accuracy=float(correct.mean()),
        both_correct_pairs=int(pairs.all(1).sum()),one_correct_pairs=int((pairs.sum(1)==1).sum()),
        both_wrong_pairs=int((~pairs.any(1)).sum()),choice_changed_pairs=int((flips[:,0]!=flips[:,1]).sum()),
        unchanged_choice_pairs=int((flips[:,0]==flips[:,1]).sum()),ties=int((z[:,0]==z[:,1]).sum()),
        family_accuracy=pairs.mean(1).tolist(),family_both_correct=pairs.all(1).astype(int).tolist(),
        correct_minus_other_margin=dict(minimum=float(margins.min()),mean=float(margins.mean()),maximum=float(margins.max())),
        same_candidate_reachable_minus_unreachable=dict(support=len(response),positive=int(sum(d>0 for d in response)),
            minimum=min(response),mean=float(np.mean(response)),maximum=max(response)))

def position(row,candidate,order):
    # Scorer-side diagnostics only, constructed after prediction commitment.
    pool=coarse_pool(row); destination=row['edges'][candidate]['destination']
    first=next(j for j,e in enumerate(pool) if destination in (e['source'],e['destination']))
    edge=pool[first]; intermediate=edge['destination'] if edge['source']==destination else edge['source']
    second=next(j for j,e in enumerate(pool) if j!=first and intermediate in (e['source'],e['destination']))
    p=permutation(row,order); return p.index(first),p.index(second)

def slices(truth,z,index,texts,worlds,view,order):
    result={k:{} for k in ('candidate_id','middle_position','terminal_position','permutation','grammar')}
    for j,t in enumerate(truth):
        y=t['correct_candidate']; predicted=int(z[j].argmax()); row=worlds[t['world_index']]
        r=texts[int(index[j,y])]; middle,terminal=position(row,y,order)
        values=dict(candidate_id=str(y),middle_position=str(middle),terminal_position=str(terminal),
            permutation='/'.join(map(str,permutation(row,order))),grammar=r['candidate_form']+'/'+'/'.join(r['continuation_forms']))
        margin=float(z[j,y]-z[j,1-y])
        for category,value in values.items():
            cell=result[category].setdefault(value,dict(support=0,correct=0,margins=[],first_error=None))
            cell['support']+=1; cell['correct']+=int(predicted==y); cell['margins'].append(margin)
            if predicted!=y and cell['first_error'] is None:
                cell['first_error']=dict(world_id=t['world_id'],family_id=t['family_id'],predicted=predicted,correct=y,
                    correct_minus_other_margin=margin,feature_ids=index[j].tolist())
    for cells in result.values():
        for cell in cells.values():
            m=np.asarray(cell.pop('margins')); cell['accuracy']=cell['correct']/cell['support']
            cell['margin_min_mean_max']=[float(m.min()),float(m.mean()),float(m.max())]
    return result

def calculate(pred):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); worlds=list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    ids=np.load(OUT/'FEATURE-IDS.npz'); texts=list(rows(OUT/'TEXTS.jsonl'))
    target=np.array([t['correct_candidate'] for t in truth]); wi=[t['world_index'] for t in truth]
    y=np.stack((target==0,target==1),axis=1)
    results={}; errors=[]; diagnostics={}; matrices={s:[] for s in SYSTEMS}; locals=[]
    for view,order in CASES+(('mixed','INPUT_ORDER'),('mixed','REVERSED_ORDER')):
        name=key(view,order); index=ids[name][wi]; assert (index>=0).all()
        z={s:pred[s][index] for s in SYSTEMS}; cell={}; diagnostics[name]={}
        local=classification(y.ravel(),z['probe'].ravel())
        local_family=((z['probe']>=0)==y).reshape(60,4).mean(1)
        for s in SYSTEMS:
            r=menu(target,z[s]); r['accuracy_CI']=interval(r['family_accuracy'],name+s)
            r['both_correct_CI']=interval(r['family_both_correct'],'pairs'+name+s); cell[s]=r
            diagnostics[name][s]=slices(truth,z[s],index,texts,worlds,view,order)
            if view=='mixed' and order.startswith('P'): matrices[s].append(z[s])
        if view=='mixed' and order.startswith('P'): locals.append(z['probe'])
        cell['probe_local']=local; cell['probe_local_accuracy_CI']=interval(local_family,'local'+name)
        cell['probe_minus_production']=dict(
            accuracy_CI=interval(np.asarray(cell['probe']['family_accuracy'])-cell['production']['family_accuracy'],'diff'+name),
            pair_CI=interval(np.asarray(cell['probe']['family_both_correct'])-cell['production']['family_both_correct'],'pairdiff'+name))
        results[name]=cell
        for j,t in enumerate(truth):
            for c in (0,1):
                if bool(z['probe'][j,c]>=0)!=bool(y[j,c]):
                    errors.append(dict(kind='PROBE_LOCAL',view=view,order=order,world_id=t['world_id'],family_id=t['family_id'],
                        candidate=c,label=int(y[j,c]),logit=float(z['probe'][j,c]),feature_id=int(index[j,c])))
            for s in SYSTEMS:
                p=int(z[s][j].argmax())
                if p!=t['correct_candidate']:
                    errors.append(dict(kind=s.upper()+'_MENU',view=view,order=order,world_id=t['world_id'],family_id=t['family_id'],
                        correct_candidate=t['correct_candidate'],predicted=p,scores=z[s][j].tolist(),feature_ids=index[j].tolist()))
    exhaustive={}; family_acc={}; family_pairs={}
    for s in SYSTEMS:
        z=np.stack(matrices[s]); correct=z.argmax(2)==target[None,:]; pairs=correct.reshape(24,60,2).all(2)
        fa=correct.reshape(24,60,2).mean((0,2)); fp=pairs.mean(0)
        family_acc[s]=fa; family_pairs[s]=fp
        choice=z.argmax(2)
        exhaustive[s]=dict(menu_correct=int(correct.sum()),menu_exposures=2880,accuracy=float(correct.mean()),
            both_correct_pair_exposures=int(pairs.sum()),pair_exposures=1440,
            families_all24_pairs_correct=int(pairs.all(0).sum()),families=60,
            worlds_choice_changes_across_orders=int((choice!=choice[0]).any(0).sum()),worlds=120,
            accuracy_CI=interval(fa,'all24'+s),pair_rate_CI=interval(fp,'all24pairs'+s),
            family_accuracy=fa.tolist(),family_pair_rate=fp.tolist(),family_all24_pairs=pairs.all(0).astype(int).tolist())
    allz=np.stack(locals); ally=np.broadcast_to(y,allz.shape)
    local=classification(ally.ravel(),allz.ravel())
    local['family_accuracy_CI']=interval(((allz>=0)==ally).reshape(24,60,4).mean((0,2)),'all24local')
    reversal={}
    for s in SYSTEMS:
        a=pred[s][ids[key('mixed','INPUT_ORDER')][wi]]; b=pred[s][ids[key('mixed','REVERSED_ORDER')][wi]]
        reversal[s]=dict(changed_choices=int((a.argmax(1)!=b.argmax(1)).sum()),worlds=120,
            reversed_minus_input_accuracy_CI=interval(np.asarray(results[key('mixed','REVERSED_ORDER')][s]['family_accuracy'])-
                results[key('mixed','INPUT_ORDER')][s]['family_accuracy'],'reversal'+s))
    metrics=dict(identity='FF-UB-38',independent_EVAL_families=60,paired_EVAL_worlds=120,results=results,
        all24_mixed=dict(probe_local=local,systems=exhaustive,probe_minus_production=dict(
            accuracy_CI=interval(family_acc['probe']-family_acc['production'],'all24diff'),
            pair_rate_CI=interval(family_pairs['probe']-family_pairs['production'],'all24pairdiff'))),
        primary='mixed|INPUT_ORDER',pool_reversal=reversal,
        production_local_classification='Undefined:menu-CE scorer has no calibrated absolute binary threshold',
        goal_name_or_word_multiset_only=dict(correct=60,worlds=120,both_correct_pairs=0),
        oracle_and_finite_text_rule=dict(correct=120,worlds=120,both_correct_pairs=60),
        denominator_note='All24 orders and every grammar view reuse60 paired families. Local packets and permutations are not independent samples.',
        protected_evaluation_opened=False)
    return metrics,errors,diagnostics

def main():
    check_freeze(); committed(); m,e,d=calculate(dict(np.load(OUT/'PREDICTIONS.npz')))
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e); write(OUT/'FAILURE-SLICES.json',d)
    r=m['results'][m['primary']]
    print('PRIMARY',{s:(r[s]['correct'],r[s]['both_correct_pairs']) for s in SYSTEMS},'LOCAL',r['probe_local'],flush=True)
    print('ALL24',m['all24_mixed'],flush=True)

if __name__=='__main__': main()
