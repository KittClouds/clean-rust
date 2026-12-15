"""Bounded TRAIN-fit cheap cue instrument; meaningful semantics aren't forbidden cues."""
from campaign import *
from collections import Counter,defaultdict
import numpy as np,time

def features(obs,action,position,family=None):
    types=list(sim.ENV_ACTIONS);n=len(obs['actions']);ty=action['type']
    # No fact values, goal/entity equality, topology, truth counts or distances.
    # Order, argument/menu/schema counts and formatting nuisance only.
    return [1.,position/max(1,n-1),n/100.,len(action['args'])/4.,len(obs['bindings'])/40.,
      len(obs['observed_relations'])/100.,len(obs['complete_slots'])/150.,len(obs['scheduled_observations'])/10.,
      len(json.dumps(obs,separators=(',',':')))/20000.,*map(float,(ty==t for t in types))]

def sample(split,stage):
    xs=[];ys=[];ws=[];families=[]
    for p in sorted((OUT/'targets'/split).glob(stage+'-*.jsonl.gz')):
        for r in rows(p):
            obs=r['observation'];cs=r['teacher']['candidates'];by={a['id']:a for a in obs['actions']}
            for j,c in enumerate(cs):
                xs.append(features(obs,by[c['candidate_id']],j));ys.append([['CERTAIN_LEGAL','CERTAIN_ILLEGAL','UNRESOLVED'].index(c['observable_legality']),int(c['canonical']['optimal']) if c['canonical_training_available']['optimal'] else -1])
                ws.append(1/len(cs));families.append(r['family_id'])
    return np.asarray(xs,dtype=np.float64),np.asarray(ys,dtype=np.int8),np.asarray(ws),families

def fit(x,y,rootweight,classes):
    mu=x.mean(0);std=x.std(0);std[std<1e-8]=1;mu[0]=0;std[0]=1
    z=(x-mu)/std;w=np.zeros((z.shape[1],classes));weight=rootweight.copy()
    for c in range(classes):
        mask=y==c
        if mask.any():weight[mask]/=weight[mask].sum()
    weight/=weight.sum();target=np.eye(classes)[y]
    for step in range(100):
        logits=z@w;logits-=logits.max(1,keepdims=True);prob=np.exp(logits);prob/=prob.sum(1,keepdims=True)
        gradient=z.T@((prob-target)*weight[:,None])+1e-4*w
        w-=.3*gradient
    return mu,std,w

def metrics(y,p,classes):
    support={str(c):int((y==c).sum()) for c in range(classes)}
    recalls=[float((p[y==c]==c).mean()) for c in range(classes) if support[str(c)]]
    return {'accuracy':float((p==y).mean()),'balanced_accuracy_present_classes':sum(recalls)/len(recalls),'support':support,'classes_present':len(recalls)}

def run():
    begin=time.time();result={};artifacts={};restrictions=[]
    for stage in STAGES:
        tx,ty,tw,_=sample('TRAIN',stage);dx,dy,dw,ids=sample('DEV',stage);entry={}
        for col,name,classes in [(0,'observable_status',3),(1,'optimal_membership',2)]:
            good=ty[:,col]>=0;dg=dy[:,col]>=0
            if not good.any() or not dg.any():entry[name]={'status':'UNAVAILABLE_BY_CONTRACT'};continue
            mu,std,w=fit(tx[good],ty[good,col],tw[good],classes);pred=((dx[dg]-mu)/std@w).argmax(1)
            majority=Counter(ty[good,col].tolist()).most_common(1)[0][0]
            entry[name]={'linear':metrics(dy[dg,col],pred,classes),'prior':metrics(dy[dg,col],np.full(dg.sum(),majority),classes),'TRAIN_candidates':int(good.sum()),'DEV_candidates':int(dg.sum())}
            path=OUT/'cue-models'/f'{stage}-{name}.npz';path.parent.mkdir(exist_ok=True)
            assert not path.exists();np.savez(path,mean=mu,std=std,weights=w)
            artifacts[str(path.relative_to(OUT))]=sha(path)
            if entry[name]['linear']['balanced_accuracy_present_classes']>=.95 and entry[name]['linear']['classes_present']>1:
                restrictions.append({'stage':stage,'target':name,'disposition':'CUE_ACCESSIBLE_CELL_NO_INDEPENDENT_MODEL_CAPABILITY_CLAIM','policy':'keep acquisition data; assess conditional hard contrasts and exact root sets, not aggregate candidate accuracy'})
        result[stage]=entry;print(json.dumps({'cue_stage':stage,'seconds':round(time.time()-begin,1)}),flush=True)
    report={'status':'COMPLETED','TRAIN_only_fit':True,'feature_definition':'bias; candidate position; menu/argument/entity/relation/complete-slot/schedule counts; serialized text length; action type',
      'learner':'100 fixed full-gradient steps, balanced class/root weighting, linear multinomial ridge; no DEV weights or tuning',
      'lexical_audit':'Label-dependent phrase insertion is excluded by reversible renderer construction: text is a function solely of observable fields. This is not a comprehensive learned lexical-accessibility verdict.',
      'restriction_cells':restrictions,'stages':result,'artifacts':artifacts,'model_learnability':'NOT_MEASURED',
      'limitations':['Finite cheap feature family; absence of recovery is not proof of cue independence. Reused semantic templates are not structural OOD.',
        'WAIT empty conjunction and explicit policy are deterministic semantics, not defects to hide. Complete-slot markers deliberately disclose information availability.',
        'Observation-only labels can legitimately be solved exactly by deterministic fact joins. Only nuisance shortcut recovery is restricted.'],
      'seconds':time.time()-begin}
    write(OUT/'CUE-AUDIT.json',report);return report

def replay():
    report=read(OUT/'CUE-AUDIT.json');checked=0
    for stage in STAGES:
        dx,dy,_,_=sample('DEV',stage)
        for col,name,classes in [(0,'observable_status',3),(1,'optimal_membership',2)]:
            if report['stages'][stage][name].get('status'):continue
            path=OUT/'cue-models'/f'{stage}-{name}.npz';assert sha(path)==report['artifacts'][str(path.relative_to(OUT))]
            with np.load(path) as a:
                mask=dy[:,col]>=0;pred=((dx[mask]-a['mean'])/a['std']@a['weights']).argmax(1)
            assert metrics(dy[mask,col],pred,classes)==report['stages'][stage][name]['linear'];checked+=1
    return checked

if __name__=='__main__':run()
