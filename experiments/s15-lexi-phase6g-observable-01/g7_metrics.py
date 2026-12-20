"""Observable statuses, identifiable sets, and unchanged production selection."""
from g7 import *

def classification(y,p,k):
    cm=np.zeros((k,k),np.int64);np.add.at(cm,(y,p),1);per={}
    for i in range(k):
        tp=int(cm[i,i]);support=int(cm[i].sum());guessed=int(cm[:,i].sum())
        per[str(i)]={'precision':tp/max(1,guessed),'recall':tp/max(1,support),'F1':2*tp/max(1,support+guessed),'support':support,'predicted_support':guessed}
    return {'classes':per,'macro_F1':float(np.mean([v['F1'] for v in per.values()])),'accuracy':float(np.trace(cm)/max(1,cm.sum())),'confusion':cm.tolist()}

def selection(scores,p,selected,types,off,roots,labels=('fully_resolved_same_type','partially_unresolved_same_type')):
    output={}
    for group,take in [(labels[0],roots),(labels[1],~roots)]:
        ranks=[];exactroots=set()
        for row in np.where(take)[0]:
            a,b=off[row:row+2];sel=int(selected[row]);typ=types[a+sel]
            valid=(types[a:b]==typ)&(p[a:b]!=ILLEGAL)
            ids=np.where(valid)[0];order=ids[np.argsort(-scores[row,ids],kind='stable')]
            where=np.where(order==sel)[0];ranks.append(int(where[0]+1) if len(where) else 0)
            exactroots.add(row//2)
        rr=np.array(ranks);output[group]={'rows':len(ranks),'roots':len(exactroots),'top1':float((rr==1).mean()) if len(rr) else None,'MRR':float(np.where(rr>0,1/np.maximum(rr,1),0).mean()) if len(rr) else None,'excluded_selected':int((rr==0).sum()),'filter':'CERTAIN_ILLEGAL only removed; UNRESOLVED retained'}
    return output

def record(split,p,clauses=None):
    y,target,tokens,toff=arrays(split);X,_,off=e6.packed(split);d=d6.load(split);types=d['types'][d['mask']];p=np.asarray(p)
    target=np.array(target);resolved=target!=UNRESOLVED;result={'candidate':classification(target,p,3),
      'coverage':float((p!=UNRESOLVED).mean()),'abstention_rate':float((p==UNRESOLVED).mean()),
      'observable_certain_candidates':int(resolved.sum()),'observable_unresolved_candidates':int((~resolved).sum()),
      'false_certainty_rate_on_true_unknown':float((p[~resolved]!=UNRESOLVED).mean()) if (~resolved).any() else None}
    full=[];same=[];certainlegal=[];certainillegal=[];rootresolved=[];partial=[]
    for row in range(len(off)-1):
        a,b=off[row:row+2];typ=types[a+d['selected'][row]];live=types[a:b]==typ
        full.append(bool(np.array_equal(p[a:b],target[a:b])))
        same.append(bool(np.array_equal(p[a:b][live],target[a:b][live])))
        certainlegal.append(bool(np.array_equal(p[a:b]==LEGAL,target[a:b]==LEGAL)))
        certainillegal.append(bool(np.array_equal(p[a:b]==ILLEGAL,target[a:b]==ILLEGAL)))
        rootresolved.append(bool((target[a:b][live]!=UNRESOLVED).all()))
        competitor=live.copy();competitor[d['selected'][row]]=False
        partial.append(bool((target[a:b][competitor]==UNRESOLVED).any()))
    result['sets']={'rows':len(full),'paired_roots':len(full)//2,'exact_observable_status_vector':float(np.mean(full)),
      'exact_certain_legal_set':float(np.mean(certainlegal)),'exact_certain_illegal_set':float(np.mean(certainillegal)),
      'exact_same_type_observable_status_set':float(np.mean(same)),'exact_same_type_root_both_renderers':float(np.all(np.array(same).reshape(-1,2),axis=1).mean()),
      'fully_resolved_same_type_rows':int(sum(rootresolved)),'partially_unresolved_same_type_rows':int(len(rootresolved)-sum(rootresolved)),
      'same_type_exact_by_scope':{name:float(np.array(same)[take].mean()) if np.any(take) else None for name,take in [('fully_resolved',np.array(rootresolved)),('partially_unresolved',~np.array(rootresolved))]}}
    result['observable_scopes']={'certain':classification(target[resolved],p[resolved],3),'unresolved':classification(target[~resolved],p[~resolved],3)}
    scores=np.load(d6.c6.P6/'cache'/split/'T0-production.npy');result['selection']=selection(scores,p,d['selected'],types,off,np.array(rootresolved))
    result['selection_unresolved_competitor_scope']=selection(scores,p,d['selected'],types,off,~np.array(partial),('no_unresolved_same_type_competitors','unresolved_same_type_competitors'))
    if clauses is not None:
        factor={};names=read(OUT/'SPEC.json')['names']
        for k,n in enumerate(names):
            live=y[:,k]!=NA;metrics=classification(np.array(y[live,k]),clauses[live,k],3);exact=[]
            for row in range(len(off)-1):
                a,b=off[row:row+2];take=live[a:b]
                if take.any():exact.append((row//2,bool((y[a:b,k][take]==clauses[a:b,k][take]).all())))
            groups={}
            for r,ok in exact:groups.setdefault(r,[]).append(ok)
            metrics['exact_applicable_root']=float(np.mean([all(v) for v in groups.values()])) if groups else None;metrics['applicable_roots']=len(groups)
            factor[n]=metrics
        result['clauses']=factor
        for pred in ['AT','STATE']:
            ks=[i for i,n in enumerate(names) if ':'+pred+':' in n];yy=np.array(y[:,ks]);pp=clauses[:,ks];active=yy!=NA
            result[pred+'_clauses']=classification(yy[active],pp[active],3)
    result['_same_type_correct_rows']=same
    return result

def baselines(split):
    d=d6.load(split);r={}
    for name,folder,t in [('Phase6D',d6.OUT/'heads/entity_final-tiny_MLP',read(d6.OUT/'heads/entity_final-tiny_MLP/RESULT.json')['threshold_TRAIN']),('Phase6E',e6.OUT,read(e6.OUT/'THRESHOLD.json')['threshold_TRAIN'])]:
        z=np.load(folder/(split+'-logits.npy'));p=np.where(d6.c6.sigmoid(z)[d['mask']]>=t,LEGAL,ILLEGAL)
        r[name]=record(split,p)
    spec=read(f6.OUT/'SPEC.json');ts=read(f6.OUT/'THRESHOLDS.json')['values'];z=np.load(f6.OUT/(split+'-logits.npy'));_,_,types=f6.gold(split);legal,values=f6.compose(spec,z,ts,types)
    # Old factor outputs are binary, with their own public-type scope, not hidden-NA borrowing.
    oldclauses=np.where(values,SAT,VIOL).astype(np.int8)
    r['Phase6F']=record(split,np.where(legal,LEGAL,ILLEGAL),oldclauses)
    return r

def bootstrap(a,b):
    delta=(np.array(a,float)-np.array(b,float)).reshape(-1,2).mean(1);rng=np.random.default_rng(SEED)
    sampled=np.array([delta[rng.integers(len(delta),size=len(delta))].mean() for _ in range(2000)])
    return {'gain':float(delta.mean()),'paired_roots':len(delta),'bootstrap95':np.quantile(sampled,[.025,.975]).tolist()}
