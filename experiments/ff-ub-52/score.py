"""Separate oracle worker: fixed Goal-field effects, never a new decision rule."""
import sys
from collections import defaultdict
import numpy as np
from common import *
sys.path.insert(0,str(DEPENDENCIES))
from scipy.stats import beta
from surfaces import language

def interval(k,n):return [float(beta.ppf(.025,k,n-k+1)) if k else 0.,float(beta.ppf(.975,k+1,n-k)) if k<n else 1.]
def summary(values):
    a=np.asarray(values,np.float64)
    return dict(minimum=float(a.min()),median=float(np.median(a)),maximum=float(a.max()),p05=float(np.quantile(a,.05)))

def metrics():
    for name,h in read(OUT/'PREDICTION-COMMIT.json')['files'].items():assert sha(OUT/name)==h
    ps=list(rows(OUT/'PROBE-PUBLIC.jsonl'));scores={r['probe_id']:r for r in rows(OUT/'PROBE-SCORES.jsonl')}
    oracle={r['probe_id']:r for r in rows(OUT/'EVAL-ORACLE.jsonl')};catalog=list(rows(OUT/'EVAL-CATALOG.jsonl'))
    raw=np.load(OUT/'EVAL-FEATURES.npy',mmap_mode='r');scaler=np.load(OUT/'SELECTOR-SCALER.npz');std=scaler['std'].astype(np.float64)
    grouped=defaultdict(dict)
    for p in ps:
        child,parent=language().parse(p['fact']);valid=p['query_alias']==child
        assert valid==oracle[p['probe_id']]['applicable']
        assert (child,parent)==((p['anchor'],p['other']) if p['direction']=='OUT' else (p['other'],p['anchor']))
        k=tuple(p[x] for x in ('domain','family_id','kind','direction','form','goal_view'))
        grouped[k][p['query_role']]=(p,scores[p['probe_id']])
    contrasts=[];index={};matrix_groups=defaultdict(list)
    for k,group in grouped.items():
        p,a=group['ANCHOR'];q,b=group['OTHER'];delta=a['score']-b['score'];expected=1 if p['direction']=='OUT' else -1
        assert p['fact']==q['fact'] and p['goal_alias']==q['goal_alias']
        value=dict(**{name:p[name] for name in ('domain','family_id','kind','stratum','anchor','other','direction','form','goal_view','goal_alias')},
            anchor_probe_id=p['probe_id'],other_probe_id=q['probe_id'],anchor_score=a['score'],other_score=b['score'],contrast=delta,
            expected_sign=expected,strict_direction_correct=delta*expected>0,zero_tie=delta==0,
            anchor_feature_id=p['feature_id'],other_feature_id=q['feature_id'],
            anchor_minus_raw_STOP=a['score']-a['STOP_score'],other_minus_raw_STOP=b['score']-b['STOP_score'])
        contrasts.append(value);index[k]=value
        matrix_groups[p['domain'],p['stratum'],p['kind'],p['form'],p['goal_view']].append(value)
    effects=[]
    for d in contrasts:
        if d['goal_view']!='OTHER':continue
        base=tuple(d[x] for x in ('domain','family_id','kind','direction','form'))
        for view in ('NEUTRAL_MATCHED','NEUTRAL_CHANGED','EXTERNAL1','PUBLIC_GOAL','ANCHOR'):
            other=index[base+(view,)];movement=[];counts=True;offsets=True
            for role in ('anchor','other'):
                a=d[role+'_feature_id'];b=other[role+'_feature_id'];x=catalog[a]['tokenization'];y=catalog[b]['tokenization']
                counts &= x['signature']==y['signature'];offsets &= x['offsets']==y['offsets']
                diff=raw[b].astype(np.float64)-raw[a].astype(np.float64);scaled=diff/std
                movement.append(dict(query_role=role,raw_Q_l2=float(np.linalg.norm(diff[:768])),raw_E_l2=float(np.linalg.norm(diff[768:])),
                    scaled_Q_l2=float(np.linalg.norm(scaled[:768])),scaled_E_l2=float(np.linalg.norm(scaled[768:]))))
            effects.append(dict(**{name:d[name] for name in ('domain','family_id','kind','stratum','direction','form')},
                baseline_goal='OTHER',comparison_goal=view,baseline_contrast=d['contrast'],comparison_contrast=other['contrast'],
                contrast_shift=other['contrast']-d['contrast'],baseline_correct=d['strict_direction_correct'],comparison_correct=other['strict_direction_correct'],
                sign_changed=d['contrast']*other['contrast']<0,counts_matched=bool(counts),offsets_matched=bool(offsets),feature_movement=movement))
    witness={}
    for direction in ('IN','OUT'):
        for form in FORMS:
            for view in ('OTHER','ANCHOR','PUBLIC_GOAL','EXTERNAL1','NEUTRAL_MATCHED','NEUTRAL_CHANGED'):
                witness[direction+'|'+form+'|'+view]=index['WITNESS_CONTROL','C17_N1','GOAL_NEIGHBOR',direction,form,view]
    original=witness['IN|contains|OTHER'];neutral=witness['IN|contains|NEUTRAL_MATCHED']
    assert original['anchor_score']==-3.2341229915618896 and original['other_score']==-6.12976598739624
    family_rows=list(rows(OUT/'FAMILIES.jsonl'));families=[];joint={};a=[];b=[]
    for f in family_rows:
        values={}
        for view in ('OTHER','ANCHOR','PUBLIC_GOAL','EXTERNAL1','NEUTRAL_MATCHED','NEUTRAL_CHANGED'):
            ds=[d for d in contrasts if d['domain']=='FRESH' and d['family_id']==f['family_id'] and d['goal_view']==view]
            assert len(ds)==12
            values[view]=dict(correct=sum(d['strict_direction_correct'] for d in ds),total=12,joint=all(d['strict_direction_correct'] for d in ds))
        families.append(dict(family_id=f['family_id'],stratum=f['stratum'],goals=values));a.append(values['OTHER']['correct']/12);b.append(values['NEUTRAL_MATCHED']['correct']/12)
    for stratum in ('FAMILIAR_RANGE','EXTENDED_RANGE'):
        rs=[r for r in families if r['stratum']==stratum];joint[stratum]={}
        for view in families[0]['goals']:
            count=sum(r['goals'][view]['joint'] for r in rs)
            joint[stratum][view]=dict(joint_correct=count,families=len(rs),exact_95_interval=interval(count,len(rs)))
    rng=np.random.default_rng(stable([NAMESPACE,'bootstrap']))
    draws=np.concatenate((rng.integers(0,30,(5000,30)),rng.integers(30,60,(5000,30))),axis=1)
    diff=np.asarray(b)-np.asarray(a);boot=diff[draws].mean(1)
    matrix=[]
    for k,ds in sorted(matrix_groups.items()):matrix.append(dict(domain=k[0],stratum=k[1],kind=k[2],form=k[3],goal_view=k[4],
        correct=sum(d['strict_direction_correct'] for d in ds),contrasts=len(ds),zero_ties=sum(d['zero_tie'] for d in ds),
        signed_direction_margin=summary([d['expected_sign']*d['contrast'] for d in ds])))
    expected={r['regression_id']:r for r in rows(OUT/'REGRESSION-EXPECTED.jsonl')};reg=list(rows(OUT/'REGRESSION-SCORES.jsonl'))
    assert len(reg)==632
    for r in reg:assert r['score']==expected[r['regression_id']]['score'] and r['STOP_score']==expected[r['regression_id']]['STOP_score']
    status='WITNESS_GOAL_FIELD_INTERACTION_SUPPORTED' if original['contrast']>0 and neutral['contrast']<0 else 'WITNESS_INVERSION_PERSISTS_WITH_SEPARATE_GOAL'
    m=dict(disposition=status,primary_witness=original,primary_neutral=neutral,witness=witness,fresh_joint=joint,matrix=matrix,
        fresh_neutral_minus_OTHER_effect=dict(mean_accuracy_difference=float(diff.mean()),stratified_family_bootstrap_95_interval=np.quantile(boot,[.025,.975]).tolist(),
            resamples=5000,unit='60wholefamilies,stratified30perrange;allwithin-familygoal,direction,grammar,query,edgekindrepeatskepttogether'),
        scores=len(ps),contrasts=len(contrasts),preservation_exact_scores=len(reg),preservation_exact_STOP_scores=len(reg),
        protected_evaluation_opened=False,no_new_policy=True,training_updates=0)
    return m,contrasts,effects,families

def main():
    check_freeze();m,c,e,f=metrics();write(OUT/'METRICS.json',m)
    for name,value in [('CONTRAST-LEDGER.jsonl',c),('GOAL-INTERVENTION-LEDGER.jsonl',e),('FAMILY-SUCCESS.jsonl',f)]:jsonl(OUT/name,value)
    write(HERE.parent/'frozen-fabrique-exposure-ledger'/(NAMESPACE+'-SCORING.json'),dict(experiment='FF-UB-52',
        prediction_commit_sha256=sha(OUT/'PREDICTION-COMMIT.json'),metrics_sha256=sha(OUT/'METRICS.json'),new_policy=False,protected_evaluation='CLOSED'))
    print('FF52_METRICS_COMMITTED',m['disposition'],flush=True)

if __name__=='__main__':main()
