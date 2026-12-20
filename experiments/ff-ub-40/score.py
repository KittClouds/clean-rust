"""Fresh STOP/direction repair, learned termination margins and historical retention."""
import numpy as np
from common import *

def committed():
    c=read(OUT/'PREDICTION-COMMIT.json'); assert c['status']=='COMMITTED_BEFORE_EVAL_ORACLE_SCORING'
    assert c['model_freeze_sha256']==sha(OUT/'MODEL-FREEZE.json')
    for n,h in c['files'].items(): assert sha(OUT/n)==h

def interval(x,name):
    x=np.asarray(x,np.float64); rng=np.random.default_rng(stable([SEED,name]))
    b=x[rng.integers(0,len(x),(5000,len(x)))].mean(1)
    return dict(estimate=float(x.mean()),lo95=float(np.quantile(b,.025)),hi95=float(np.quantile(b,.975)),families=len(x))

def distribution(values):
    a=np.asarray(values,np.float64)
    return dict(support=len(a),minimum=float(a.min()),mean=float(a.mean()),median=float(np.median(a)),
        maximum=float(a.max()),strictly_positive=int((a>0).sum()))

def fresh_margins(truth,worlds,logits):
    edge=[]; edge_goal=[]; stop=[]; stop_incoming=[]
    for wi,t in enumerate(truth):
        row=worlds[wi]
        for b in t['branch_traces']:
            for s in b['trace']:
                z=logits[wi,s['current']]
                if s['target']!=12:
                    edge.append(float(z[s['target']])-float(z[12]))
                    if row['edges'][s['target']]['destination']==row['goal']:
                        edge_goal.append(float(z[s['target']])-float(z[12]))
                else:
                    stop.append(float(z[12])-max(map(float,z[:12])))
                    candidates=[j for j,e in enumerate(row['edges']) if e['source']==row['goal'] and e['destination']==s['current']]
                    assert len(candidates)==1; j=candidates[0]
                    stop_incoming.append(float(z[12])-float(z[j]))
    return dict(correct_edge_minus_STOP=distribution(edge),valid_outward_to_goal_minus_STOP=distribution(edge_goal),
        STOP_minus_best_premise=distribution(stop),STOP_minus_incoming_goal=distribution(stop_incoming))

def history_metrics(truth,pred,logits):
    target=np.array([t['label'] for t in truth]); labels=np.array([p['label'] for p in pred]); correct=labels==target
    cm=np.zeros((3,4),int)
    for y,p in zip(target,labels): cm[y,p]+=1
    edges=[]; stops=[]; edge_correct=stop_correct=0
    for i,t in enumerate(truth):
        for s in t['oracle_trace']:
            z=logits[i,s['current']]; selected=int(z.argmax())
            if s['stop']:
                stop_correct+=int(selected==12); stops.append(float(z[12])-max(map(float,z[:12])))
            else:
                edge_correct+=int(selected==s['target']); edges.append(float(z[s['target']])-float(z[12]))
    families=correct.reshape(180,4)
    depths={}
    for depth in (3,4,5):
        mask=np.array([t['depth']==depth for t in truth]); depths[str(depth)]=dict(correct=int(correct[mask].sum()),support=int(mask.sum()))
    return dict(correct=int(correct.sum()),roots=720,accuracy=float(correct.mean()),
        family_accuracy=families.mean(1).tolist(),family_all_correct=families.all(1).astype(int).tolist(),
        families_all_correct=int(families.all(1).sum()),families=180,confusion_TFU_by_TFU_INVALID=cm.tolist(),
        recall_TFU=(np.diag(cm[:,:3])/cm.sum(1)).tolist(),by_depth=depths,
        EDGE=dict(correct=edge_correct,support=len(edges),gold_minus_STOP=distribution(edges)),
        STOP=dict(correct=stop_correct,support=len(stops),STOP_minus_best_premise=distribution(stops)),
        invalid_roots=int((labels==3).sum()))

def calculate(pred,logits,scores):
    truth=list(rows(OUT/'EVAL-ORACLE.jsonl')); worlds=list(rows(OUT/'PUBLIC-GRAPHS.jsonl'))
    ht=list(rows(OUT/'HISTORICAL-ORACLE.jsonl')); results={}; errors=[]
    parent=frozen('score',UB39)
    for condition in CONDITIONS:
        results[condition]=dict(fresh={},history={})
        for arm in MODELS:
            k=arm+'|FRESH|'+condition
            target=np.array([r['correct_candidate'] for r in truth]); choices=np.array([p['selected_candidate'] for p in pred[k]])
            r=parent.choices_summary(target,choices)
            ops,ee=parent.operation_metrics(truth,logits[k],worlds,condition,pred[k])
            r['operations']=ops; errors += [dict(arm=arm,domain='FRESH',**e) for e in ee]
            r['margins']=fresh_margins(truth,worlds,logits[k])
            r['accuracy_CI']=interval(r['family_accuracy'],'fresh'+k)
            r['pair_CI']=interval(r['family_both_correct'],'freshpairs'+k)
            results[condition]['fresh'][arm]=r
            hk=arm+'|HISTORY|'+condition
            history=history_metrics(ht,pred[hk],logits[hk])
            history['accuracy_CI']=interval(history['family_accuracy'],'history'+hk)
            results[condition]['history'][arm]=history
            for i,(t,p) in enumerate(zip(ht,pred[hk])):
                if p['label']!=t['label']: errors.append(dict(kind='HISTORICAL_ROOT',arm=arm,condition=condition,
                    case_id=t['case_id'],family_id=t['family_id'],label=t['label'],prediction=p))
        results[condition]['teaching_minus_control']={}
        a=results[condition]['fresh']['TEACHING']; b=results[condition]['fresh']['CONTROL']
        results[condition]['teaching_minus_control']['fresh']=dict(
            accuracy_CI=interval(np.asarray(a['family_accuracy'])-b['family_accuracy'],'diff'+condition),
            pair_CI=interval(np.asarray(a['family_both_correct'])-b['family_both_correct'],'pairdiff'+condition))
        a=results[condition]['history']['TEACHING']; b=results[condition]['history']['CONTROL']
        results[condition]['teaching_minus_control']['history_accuracy_CI']=interval(
            np.asarray(a['family_accuracy'])-b['family_accuracy'],'histdiff'+condition)
    texts={a:list(rows(OUT/(a+'-TEXTS.jsonl'))) for a in FORMS}; critical={}
    for arm in MODELS:
        checkpoint=read(OUT/'INFERENCE-COST.json')[arm]; stop=checkpoint['stop_bias']; critical[arm]={}
        for ai,a in enumerate(FORMS):
            backward=frozen('language',UB26).render(1,0,a)['text']; forward=frozen('language',UB26).render(0,1,a)['text']
            lookup={r['text']:i for i,r in enumerate(texts[a])}
            back=float(scores[arm][ai,lookup[backward]]); outward=float(scores[arm][ai,lookup[forward]])
            critical[arm][a]=dict(STOP=stop,incoming_goal_premise=back,STOP_minus_incoming=stop-back,
                valid_outward_premise=outward,valid_outward_minus_STOP=outward-stop)
    return dict(identity='FF-UB-40',fresh_families=60,historical_families=180,results=results,critical_canonical_packets=critical,
        original_initialization_scaler_and_budget=True,CONTROL_reproduces_UB28=True,
        denominator_note='Fresh views reuse60 paired families. Historical views reuse180 four-root families;already-inspected public regression,not fresh evidence.',
        limits='Critical canonical negative explicitly taught;fresh-world/menu repair,not unseen grammar or learned search.',
        protected_evaluation_opened=False),errors

def main():
    check_freeze(); committed(); pred={}; logits={}
    for arm in MODELS:
        for d in ('FRESH','HISTORY'):
            for c in CONDITIONS:
                key=arm+'|'+d+'|'+c; name=key.replace('|','-')
                pred[key]=list(rows(OUT/(name+'-PREDICTIONS.jsonl'))); logits[key]=np.load(OUT/(name+'-LOGITS.npy'))
    m,e=calculate(pred,logits,dict(np.load(OUT/'CATALOG-SCORES.npz')))
    write(OUT/'METRICS.json',m); jsonl(OUT/'ERRORS.jsonl',e)
    for c,r in m['results'].items():
        print(c,{a:dict(worlds=r['fresh'][a]['correct'],pairs=r['fresh'][a]['both_correct_pairs'],
            STOP=r['fresh'][a]['operations']['teacher_forced']['STOP']['correct'],
            EDGE=r['fresh'][a]['operations']['teacher_forced']['EDGE']['correct'],history=r['history'][a]['correct']) for a in MODELS},flush=True)

if __name__=='__main__': main()
