"""Exact-set diagnostics, paired renderers and family-clustered uncertainty."""
from collections import defaultdict
from core import *


def ratio(a,b): return float(a/b) if b else None


class Metric:
    def __init__(self):
        self.count=np.zeros(4,np.int64)
        self.candidates=self.exact=self.nonempty=self.nonempty_exact=0
        self.roots=self.root_exact=self.view_equal=0
        self.root_mean=0.;self.families=set()

    def add(self,y,p,p0,p1,family):
        self.count += [(~y&~p).sum(),(~y&p).sum(),(y&~p).sum(),(y&p).sum()]
        exact=(y==p).reshape(len(y),-1).all(-1)
        nonempty=y.reshape(len(y),-1).any(-1)
        self.candidates+=len(y);self.exact+=int(exact.sum())
        self.nonempty+=int(nonempty.sum());self.nonempty_exact+=int(exact[nonempty].sum())
        self.roots+=1;self.root_exact+=int(exact.all());self.root_mean+=float(exact.mean())
        self.view_equal+=int((p0==p1).reshape(len(y),-1).all(-1).sum());self.families.add(family)

    def report(self):
        tn,fp,fn,tp=map(int,self.count)
        return dict(tn=tn,fp=fp,fn=fn,tp=tp,precision=ratio(tp,tp+fp),recall=ratio(tp,tp+fn),
                    micro_F1=ratio(2*tp,2*tp+fp+fn),candidate_exact=ratio(self.exact,self.candidates),
                    root_exact=ratio(self.root_exact,self.roots),root_balanced_candidate_exact=ratio(self.root_mean,self.roots),
                    nonempty_candidate_exact=ratio(self.nonempty_exact,self.nonempty),
                    renderer_set_agreement=ratio(self.view_equal,self.candidates),
                    candidates=self.candidates,exact_candidates=self.exact,nonempty_candidates=self.nonempty,
                    nonempty_exact_candidates=self.nonempty_exact,roots=self.roots,exact_roots=self.root_exact,
                    families=len(self.families))


def unpack(row,logits):
    c,f=len(row['actions']),len(row['keys'])
    a=logits[:,row['start']:row['end']].reshape(2,c,f,2,3)
    return binary(a.mean(0).argmax(-1)),[binary(a[i].argmax(-1)) for i in (0,1)]


def evaluate(panel,logits,rich=True):
    metrics={name:Metric() for name in ('actual','operator')}
    slices=defaultdict(Metric);family=defaultdict(lambda:np.zeros(6,np.int64))
    errors=[];contradictions=0;label_disagreement=0;labels=0
    for row in panel['rows']:
        y=row['truth'].numpy();p,pv=unpack(row,logits);fam=row['family_id']
        for k,name in ((0,'actual'),(2,'operator')):
            metrics[name].add(y[...,k:k+2],p[...,k:k+2],pv[0][...,k:k+2],pv[1][...,k:k+2],fam)
        exact=(y[...,:2]==p[...,:2]).all((1,2));nonempty=y[...,:2].any((1,2))
        family[fam] += [int(exact.sum()),len(exact),int(exact[nonempty].sum()),int(nonempty.sum()),int(exact.all()),1]
        contradictions+=int((p[...,0]&p[...,1]).sum())
        label_disagreement+=int((pv[0][...,:2]!=pv[1][...,:2]).sum());labels+=pv[0][...,:2].size
        if not rich: continue
        for i,a in enumerate(row['actions']):
            names=['action/'+a['type']]
            if a['type']=='WAIT':
                names += ['WAIT/scheduled' if row['structure']['any_schedule'] else 'WAIT/unscheduled']
                if nonempty[i]: names += ['WAIT/nonempty_actual']
            if a['type'] in ('ACTIVATE','DEACTIVATE','OPEN','CLOSE'): names += ['STATE/actions']
            for name in names:
                sl=slice(i,i+1)
                slices[name].add(y[sl,:,:2],p[sl,:,:2],pv[0][sl,:,:2],pv[1][sl,:,:2],fam)
            if not exact[i] and len(errors)<20:
                errors.append({'root':row['root_id'],'family':fam,'action':a,
                               'wrong_facts':[{'key':key,'gold':y[i,j,:2].astype(int).tolist(),
                                               'pred':p[i,j,:2].astype(int).tolist()}
                                              for j,key in enumerate(row['keys']) if not np.array_equal(y[i,j,:2],p[i,j,:2])]})
        for pred in PREDS:
            ix=[j for j,k in enumerate(row['keys']) if k[0]==pred]
            if ix:
                slices['predicate/'+pred].add(y[:,ix,:2],p[:,ix,:2],pv[0][:,ix,:2],pv[1][:,ix,:2],fam)
        for i,a in enumerate(row['actions']):
            if a['type']!='MOVE': continue
            for role in ('src','dst','other'):
                ix=[j for j,k in enumerate(row['keys']) if k[0]=='AT' and k[1]==a['args']['agent'] and
                    (k[2]==a['args'][role] if role!='other' else k[2] not in (a['args']['src'],a['args']['dst']))]
                if ix:
                    sl=slice(i,i+1)
                    slices['MOVE/fact_role/'+role].add(y[sl][:,ix,:2],p[sl][:,ix,:2],pv[0][sl][:,ix,:2],pv[1][sl][:,ix,:2],fam)
        for i,m in enumerate(row['metadata']):
            slices['renderer/'+m['renderer']].add(y[...,:2],pv[i][...,:2],pv[i][...,:2],pv[i][...,:2],fam)
    return {'metrics':{k:v.report() for k,v in metrics.items()},
            'slices':{k:v.report() for k,v in sorted(slices.items())},
            'family_counts':{k:v.tolist() for k,v in sorted(family.items())},
            'contradictory_actual_predictions':contradictions,
            'cross_renderer_label_disagreement':ratio(label_disagreement,labels),'error_examples':errors,
            'unscored_roots':panel['unscored_roots']}


def bootstrap(a,b):
    if set(a)!=set(b): raise ValueError('paired family populations differ')
    keys=sorted(a);x=np.array([a[k] for k in keys]);y=np.array([b[k] for k in keys])
    if not np.array_equal(x[:,[1,3,5]],y[:,[1,3,5]]): raise ValueError('paired supports differ')
    rng=np.random.default_rng(161803);draws=rng.integers(0,len(keys),(2000,len(keys)))
    aa=x[draws].sum(1);bb=y[draws].sum(1);result={}
    for name,i,j in (('candidate_exact',0,1),('nonempty_candidate_exact',2,3),('root_exact',4,5)):
        delta=bb[:,i]/bb[:,j]-aa[:,i]/aa[:,j]
        result[name]={'difference_plus_z_minus_no_z':float(y[:,i].sum()/y[:,j].sum()-x[:,i].sum()/x[:,j].sum()),
                      'family_bootstrap_95pct':np.quantile(delta,[.025,.975]).tolist()}
    return {'families':len(keys),'resamples':2000,'training_seeds':1,'metrics':result}
