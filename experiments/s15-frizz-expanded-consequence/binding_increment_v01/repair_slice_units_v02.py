"""Versioned reporting-only fix: group action/role calls by unique roots."""
import argparse
from collections import defaultdict
from core import *
from fit_readouts import panels,fitguard
from measure import unpack


def add(bucket,name,root,truth,pred):
    exact=(truth==pred).reshape(len(truth),-1).all(-1)
    cell=bucket[name].setdefault(root,[0,0])
    cell[0]+=int(exact.sum());cell[1]+=len(exact)


def compute():
    result={};pp=panels()
    for part,panel in pp.items():
        result[part]={}
        for arm in ARMS:
            logits=load(OUT/'predictions'/f'{part}-{arm}.pt')['logits'].numpy()
            bucket=defaultdict(dict)
            for r in panel['rows']:
                p,pv=unpack(r,logits);y=r['truth'].numpy();root=r['root_id']
                for i,a in enumerate(r['actions']):
                    names=['action/'+a['type']]
                    if a['type'] in ('ACTIVATE','DEACTIVATE','OPEN','CLOSE'):names+=['STATE/actions']
                    if a['type']=='WAIT':
                        names+=['WAIT/scheduled' if r['structure']['any_schedule'] else 'WAIT/unscheduled']
                        if y[i,:,:2].any():names+=['WAIT/nonempty_actual']
                    for name in names:add(bucket,name,root,y[i:i+1,:,:2],p[i:i+1,:,:2])
                    if a['type']=='MOVE':
                        for role in ('src','dst','other'):
                            ix=[j for j,k in enumerate(r['keys']) if k[0]=='AT' and k[1]==a['args']['agent'] and
                                (k[2]==a['args'][role] if role!='other' else k[2] not in (a['args']['src'],a['args']['dst']))]
                            if ix:add(bucket,'MOVE/fact_role/'+role,root,y[i:i+1][:,ix,:2],p[i:i+1][:,ix,:2])
                for pred in PREDS:
                    ix=[j for j,k in enumerate(r['keys']) if k[0]==pred]
                    if ix:add(bucket,'predicate/'+pred,root,y[:,ix,:2],p[:,ix,:2])
                for i,m in enumerate(r['metadata']):add(bucket,'renderer/'+m['renderer'],root,y[...,:2],pv[i][...,:2])
            result[part][arm]={}
            old=read(OUT/'RESULTS.json')['panels'][part][arm]['slices']
            if set(old)!=set(bucket):raise ValueError('slice population changed')
            for name,groups in sorted(bucket.items()):
                if sum(v[1] for v in groups.values())!=old[name]['candidates'] or sum(v[0] for v in groups.values())!=old[name]['exact_candidates']:
                    raise ValueError('candidate metrics changed')
                correct=sum(a==b for a,b in groups.values())
                result[part][arm][name]={'unique_roots':len(groups),'exact_roots':correct,
                        'root_exact':correct/len(groups),
                        'root_balanced_candidate_exact':sum(a/b for a,b in groups.values())/len(groups)}
    return result


def main(mode):
    fitguard()
    contract=OUT/'SLICE-UNIT-CORRECTION-v02.json'
    if mode=='freeze':
        b=defaultdict(dict);y=np.zeros((1,1,2),bool);p=y.copy()
        add(b,'a','root',y,p);p[0,0,0]=True;add(b,'a','root',y,p)
        if b['a']!={'root':[1,2]}:raise ValueError('synthetic grouped-root test')
        receipt(contract,{'source_sha256':sha(__file__),'results_sha256':sha(OUT/'RESULTS.json'),
                'reason':'Action/role v01 slices reported candidate metric calls as roots; candidate metrics and global root metrics are unchanged',
                'change':'Only unique-root support, root exact and equal-root candidate exact for slices',
                'model_changes':False,'selection_changes':False,'additional_fits':0,'synthetic_test':'PASS'})
        return
    spec=read(contract)
    if sha(__file__)!=spec['source_sha256'] or sha(OUT/'RESULTS.json')!=spec['results_sha256']:raise ValueError('correction drift')
    got=compute()
    if mode=='run':receipt(OUT/'SLICE-ROOT-METRICS-v02.json',got)
    else:
        if got!=read(OUT/'SLICE-ROOT-METRICS-v02.json'):raise ValueError('slice-unit replay mismatch')
        receipt(OUT/'SLICE-ROOT-REPLAY-v02.json',{'status':'PASS','fresh_process':True,
                'candidate_metrics_unchanged':True,'results_sha256':sha(OUT/'SLICE-ROOT-METRICS-v02.json')})
    print('SLICE ROOT',mode,'PASS',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['freeze','run','replay']);main(p.parse_args().mode)
