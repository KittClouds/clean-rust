"""Local decoding, complete-menu competition and independent-family switches."""
import numpy as np
from common import *

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json'); assert c['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    for n,h in c['files'].items(): assert sha(OUT/n)==h

def interval(values,key):
    x=np.asarray(values,np.float64); rng=np.random.default_rng(stable([SEED,key]))
    b=x[rng.integers(0,len(x),(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(b,.025)),hi95=float(np.quantile(b,.975)),
        families=len(x),replicates=5000)

def classification(y,z):
    guess=z>=0; cm=np.zeros((2,2),int)
    for a,b in zip(y,guess): cm[int(a),int(b)]+=1
    recall=np.diag(cm)/cm.sum(1); precision=np.divide(np.diag(cm),cm.sum(0),out=np.zeros(2),where=cm.sum(0)>0)
    f1=np.divide(2*precision*recall,precision+recall,out=np.zeros(2),where=precision+recall>0)
    return dict(correct=int((guess==y).sum()),support=len(y),accuracy=float((guess==y).mean()),
        BA=float(recall.mean()),macro_F1=float(f1.mean()),confusion_BACKWARD_FORWARD=cm.tolist(),
        recall=recall.tolist(),precision=precision.tolist(),threshold=0)

def menu(target,z):
    choice=z.argmax(1); correct=choice==target
    pairs=correct.reshape(-1,2); switches=choice.reshape(-1,2)
    margins=np.array([z[j,y]-z[j,1-y] for j,y in enumerate(target)])
    response=[]
    for i in range(0,len(target),2):
        for c in (0,1):
            forward=i if target[i]==c else i+1; backward=i+1 if forward==i else i
            response.append(float(z[forward,c]-z[backward,c]))
    return dict(worlds=len(target),families=len(pairs),correct=int(correct.sum()),accuracy=float(correct.mean()),
        both_correct_pairs=int(pairs.all(1).sum()),both_wrong_pairs=int((~pairs.any(1)).sum()),
        choice_changed_pairs=int((switches[:,0]!=switches[:,1]).sum()),
        ties=int((z[:,0]==z[:,1]).sum()),correct_minus_other_margin=dict(minimum=float(margins.min()),mean=float(margins.mean()),maximum=float(margins.max())),
        same_candidate_forward_minus_backward=dict(support=len(response),positive=int(sum(d>0 for d in response)),
            minimum=min(response),mean=float(np.mean(response)),maximum=max(response)),
        family_accuracy=pairs.mean(1).tolist())

def calculate(pred):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); texts=list(rows(OUT/'TEXTS.jsonl'))
    ids=np.load(OUT/'FEATURE-IDS.npz'); target=np.array([r['correct_candidate'] for r in truth]); wi=[r['world_index'] for r in truth]
    y=np.stack((target==0,target==1),axis=1).astype(np.int64)
    results={}; errors=[]; all_y=[]; all_z=[]
    for v in VIEWS:
        index=ids[v][wi]; probe=pred['probe'][index]; production=pred['production'][index]
        local=classification(y.ravel(),probe.ravel()); pm=menu(target,probe); om=menu(target,production)
        localfamilies=((probe>=0)==y).reshape(60,4).mean(1)
        diff=np.asarray(pm['family_accuracy'])-om['family_accuracy']
        results[v]=dict(probe_local=local,probe_menu=pm,production_menu=om,
            local_accuracy_CI=interval(localfamilies,'local:'+v),
            paired_probe_minus_production_menu_CI=interval(diff,'difference:'+v),
            goal_name_menu_correct=60,direction_checker_menu_correct=120)
        if v!='mixed': all_y.extend(y.ravel()); all_z.extend(probe.ravel())
        for j,t in enumerate(truth):
            pc=int(probe[j].argmax()); oc=int(production[j].argmax())
            for c in (0,1):
                if bool(probe[j,c]>=0)!=bool(y[j,c]):
                    errors.append(dict(kind='PROBE_LOCAL',view=v,**t,candidate=c,label=int(y[j,c]),
                        logit=float(probe[j,c]),input=texts[int(index[j,c])]))
            for system,choice in (('PROBE',pc),('PRODUCTION',oc)):
                if choice!=t['correct_candidate']:
                    scores=probe[j] if system=='PROBE' else production[j]
                    errors.append(dict(kind=system+'_MENU',view=v,**t,predicted=choice,scores=scores.tolist(),
                        inputs=[texts[int(k)] for k in index[j]]))
    return dict(identity='FF-UB-33',independent_EVAL_families=60,paired_EVAL_worlds=120,
        all_nine_packet_summary=classification(np.array(all_y),np.array(all_z)),views=results,
        denominator_note='2160 all-nine packet exposures,not2160 independent cases;60 paired families. Mixed view reuses same families/features.',
        production_local_classification='Not defined:pair-trained production scores have no calibrated absolute binary threshold',
        protected_evaluation_opened=False),errors

def main():
    check_freeze(); committed(); m,e=calculate(dict(np.load(OUT/'PREDICTIONS.npz')))
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    for v,r in m['views'].items(): print(v,'local',r['probe_local']['correct'],'probe menu',r['probe_menu']['correct'],
        'old menu',r['production_menu']['correct'],'probe pairs',r['probe_menu']['both_correct_pairs'],flush=True)

if __name__=='__main__': main()
