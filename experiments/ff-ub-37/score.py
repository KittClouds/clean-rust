"""Matched join-order comparison;position,identity,grammar and reversal diagnostics."""
import numpy as np
from common import *
from data import key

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
        correct_minus_other_margin=dict(minimum=float(margins.min()),mean=float(margins.mean()),maximum=float(margins.max())),
        same_candidate_correct_minus_incorrect_contract_score=dict(support=len(response),positive=int(sum(d>0 for d in response)),
            minimum=min(response),mean=float(np.mean(response)),maximum=max(response)))

def slices(truth,z,index,texts,lookup,arm,view,order):
    result={k:{} for k in ('candidate_id','actual_matching_position','shared_matching_position','actual_terminal_position','shared_terminal_position','shared_position_pair','shared_permutation','grammar')}
    for i,t in enumerate(truth):
        y=t['correct_candidate']; p=int(z[i].argmax()); wi=t['world_index']; receipt=lookup[arm,view,order,wi,y]
        r=texts[int(index[i,y])]; grammar=r['candidate_form']+'/'+'/'.join(r['continuation_forms'])
        values=dict(candidate_id=str(y),actual_matching_position=str(receipt['matching_position']),
            shared_matching_position=str(receipt['shared_matching_position']),actual_terminal_position=str(receipt['terminal_position']),
            shared_terminal_position=str(receipt['shared_terminal_position']),
            shared_position_pair=str(receipt['shared_matching_position'])+'/'+str(receipt['shared_terminal_position']),
            shared_permutation='/'.join(map(str,receipt['shared_pool_premise_ids'])),grammar=grammar)
        margin=float(z[i,y]-z[i,1-y])
        for category,value in values.items():
            cell=result[category].setdefault(value,dict(support=0,correct=0,margins=[],first_error=None))
            cell['support']+=1; cell['correct']+=int(p==y); cell['margins'].append(margin)
            if p!=y and cell['first_error'] is None:
                cell['first_error']=dict(world_id=t['world_id'],family_id=t['family_id'],world_index=wi,
                    correct_candidate=y,predicted=p,correct_minus_other_margin=margin)
    for cells in result.values():
        for cell in cells.values():
            x=np.array(cell.pop('margins')); cell['accuracy']=cell['correct']/cell['support']
            cell['margins']=dict(minimum=float(x.min()),mean=float(x.mean()),
                quantiles_0_10_50_90_100=np.quantile(x,[0,.1,.5,.9,1]).tolist())
    return result

def calculate(pred):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); ids=np.load(OUT/'FEATURE-IDS.npz'); texts=list(rows(OUT/'TEXTS.jsonl'))
    lookup={(r['arm'],r['view'],r['order'],r['world_index'],r['candidate']):r for r in rows(OUT/'RETRIEVAL-RECEIPT.jsonl')}
    target=np.array([r['correct_candidate'] for r in truth]); wi=[r['world_index'] for r in truth]
    results={}; comparisons={}; errors=[]; reversal={}
    for view in VIEWS:
        results[view]={}; comparisons[view]={}
        for order in ORDERS:
            results[view][order]={}
            for arm in ARMS:
                index=ids[key(arm,view,order)][wi]; assert (index>=0).all()
                z=pred[arm][index]; r=summary(target,z)
                r['accuracy_CI']=interval(r['family_accuracy'],view+order+arm)
                r['both_correct_CI']=interval(r['family_both_correct'],'pairs'+view+order+arm)
                r['slices']=slices(truth,z,index,texts,lookup,arm,view,order)
                results[view][order][arm]=r
                for j,t in enumerate(truth):
                    choice=int(z[j].argmax())
                    if choice!=t['correct_candidate']:
                        errors.append(dict(view=view,order=order,arm=arm,**t,predicted=choice,scores=z[j].tolist(),
                            correct_packet_receipt=lookup[arm,view,order,t['world_index'],t['correct_candidate']],
                            inputs=[texts[int(k)] for k in index[j]]))
            a=results[view][order]['JOIN_ORDERED']; b=results[view][order]['SHARED_POOL']
            comparisons[view][order]=dict(accuracy=interval(np.asarray(a['family_accuracy'])-b['family_accuracy'],'diff'+view+order),
                both_correct=interval(np.asarray(a['family_both_correct'])-b['family_both_correct'],'pairdiff'+view+order))
        reversal[view]={}
        for arm in ARMS:
            a=pred[arm][ids[key(arm,view,ORDERS[0])][wi]]; b=pred[arm][ids[key(arm,view,ORDERS[1])][wi]]
            reversal[view][arm]=dict(changed_choices=int((a.argmax(1)!=b.argmax(1)).sum()),worlds=120,
                scores_max_abs_difference=float(np.max(np.abs(a-b))),
                reversed_minus_original_accuracy_CI=interval(np.asarray(results[view][ORDERS[1]][arm]['family_accuracy'])-
                    results[view][ORDERS[0]][arm]['family_accuracy'],'reverse'+view+arm))
    return dict(identity='FF-UB-37',primary=dict(view='mixed',order='INPUT_ORDER',families=60),
        results=results,paired_join_ordered_minus_shared=comparisons,pool_reversal=reversal,
        baseline_ceiling='Visible finite grammar join+direction rule and separate graph oracle solve120/120;neither supplies neural outputs',
        goal_name_or_word_multiset_only=dict(correct=60,worlds=120,both_correct_pairs=0),
        denominator_note='All views and pool orders reuse the same60 EVAL families,120worlds. No independent replication claim.',
        protected_evaluation_opened=False),errors

def main():
    check_freeze(); committed(); m,e=calculate(dict(np.load(OUT/'PREDICTIONS.npz')))
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    write(OUT/'FAILURE-SLICES.json',{v:{o:{a:r['slices'] for a,r in arms.items()} for o,arms in orders.items()} for v,orders in m['results'].items()})
    for v,result in m['results'].items():
        print(v,{o:{a:(r['correct'],r['both_correct_pairs']) for a,r in arms.items()} for o,arms in result.items()},flush=True)

if __name__=='__main__': main()
