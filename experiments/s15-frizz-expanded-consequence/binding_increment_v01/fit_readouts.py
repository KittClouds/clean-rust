"""Exactly two matched small readouts; immutable trunk and prospective fixed dose."""
import os
os.environ['CUBLAS_WORKSPACE_CONFIG']=':4096:8'
import argparse
import subprocess
import sys
import time
from collections import Counter
from core import *
from measure import evaluate,bootstrap


def freeze():
    spec=guard()
    from closeout import tests
    tested=tests()
    split=read(REDUCED/'TRAIN-SPLIT.json')
    if set(split['fit_probe_families'])&set(split['TRAIN_val_families']):
        raise ValueError('TRAIN fit/validation family overlap')
    if set(spec['families'])!=set(split['fit_probe_families'])|set(split['TRAIN_val_families']):
        raise ValueError('family population drift')
    receipt(OUT/'FIT-FREEZE.json',{'contract_sha256':sha(OUT/'CONTRACT.json'),
            'data_sha256':sha(OUT/'DATA.json'),'sources':{str(p):sha(p) for p in sorted(SRC.glob('*.py'))},
            'tests':tested,'family_disjoint':True,
            'before_any_fit':True,'before_any_audit_prediction':True})
    print('FIT FROZEN',flush=True)


def fitguard():
    guard();spec=read(OUT/'FIT-FREEZE.json')
    if sha(OUT/'DATA.json')!=spec['data_sha256']: raise ValueError('data index drift')
    for p,h in spec['sources'].items():
        if sha(p)!=h: raise ValueError('fit source drift '+p)


def panels():
    pieces={part:[] for part in PARTS};unscored=Counter()
    for r in rows():
        legal=r['legal'].bool();part=r['partition']
        if not legal.any(): unscored[part]+=1;continue
        actions=[a for a,l in zip(r['actions'],legal) if l]
        r['x']=r['x'][legal].flatten(0,1).clone()
        r['z']=r['z'][:,legal].clone();r['truth']=r['truth'][legal].clone()
        r['y']=r['y'][legal].flatten(0,1).clone();r['actions']=actions
        del r['legal']
        pieces[part].append(r)
    result={}
    for part,rr in pieces.items():
        xx=[];yy=[];zz=[];ci=[];ww=[];cursor=candidate=0
        for r in rr:
            c=len(r['actions']);f=len(r['keys']);count=c*f
            r['start']=cursor;r['end']=cursor+count;cursor+=count
            xx.append(r.pop('x'));yy.append(r.pop('y'));zz.append(r.pop('z'))
            ci.append(torch.arange(candidate,candidate+c).repeat_interleave(f));candidate+=c
            ww.append(torch.full((count,),1/count))
        w=torch.cat(ww);w/=w.mean()
        result[part]={'rows':rr,'x':torch.cat(xx),'y':torch.cat(yy).long(),
                      'z':torch.cat(zz,dim=1),'ci':torch.cat(ci),'w':w,'unscored_roots':unscored[part]}
    return result


def normalization(panel):
    z=panel['z'].flatten(0,1)
    return z.mean(0),z.std(0,unbiased=False).clamp_min(.001)


def gpu(panel,mean,std):
    return {k:(v.to('cuda') if isinstance(v,torch.Tensor) else v) for k,v in
            {**panel,'z':(panel['z']-mean)/std}.items()}


def predict(net,panel,arm):
    out=[];n=len(panel['x'])
    with torch.inference_mode():
        for view in (0,1):
            batches=[]
            for start in range(0,n,8192):
                end=min(start+8192,n);x=panel['x'][start:end]
                z=panel['z'][view,panel['ci'][start:end]]
                if arm=='no_z': z=torch.zeros_like(z)
                batches.append(net(x,z).cpu())
            out.append(torch.cat(batches))
    return torch.stack(out).numpy()


def initial(arm):
    # Same full-shaped initialization even for zero-padded no-z.
    setup();return Readout().cuda()


def run():
    fitguard();setup();start=time.perf_counter();pp=panels();mean,std=normalization(pp[PARTS[0]])
    save(OUT/'NORMALIZATION.pt',{'mean':mean,'std':std,'population':PARTS[0]})
    train=gpu(pp[PARTS[0]],mean,std);select=gpu(pp[PARTS[1]],mean,std)
    n=len(train['x']);allhistory={};chosen={};initialhashes={}
    spec=read(OUT/'CONTRACT.json');dose=spec['dose'];opt=spec['optimizer']
    for arm in ARMS:
        net=initial(arm);save(OUT/arm/'initial.pt',net.state_dict())
        initialhashes[arm]=digest({k:v.detach().cpu().numpy().tobytes().hex() for k,v in net.state_dict().items()})
        optim=torch.optim.Adam(net.parameters(),lr=opt['lr']);rng=torch.Generator().manual_seed(271828)
        history=[];steps=0;armstart=time.perf_counter()
        for epoch in range(1,dose['epochs']+1):
            net.train();order=torch.randperm(2*n,generator=rng);loss_sum=0.;weight_sum=0.
            for start0 in range(0,len(order),opt['batch_size']):
                ix=order[start0:start0+opt['batch_size']].cuda();v=ix//n;ix=ix%n
                z=train['z'][v,train['ci'][ix]]
                if arm=='no_z': z=torch.zeros_like(z)
                logits=net(train['x'][ix],z)
                raw=torch.nn.functional.cross_entropy(logits.flatten(0,1),train['y'][ix].flatten(),reduction='none').reshape(-1,2).mean(1)
                w=train['w'][ix];loss=(raw*w).mean()
                optim.zero_grad(set_to_none=True);loss.backward();optim.step();steps+=1
                loss_sum+=float((raw.detach()*w).sum());weight_sum+=float(w.sum())
            record={'epoch':epoch,'weighted_cross_entropy':loss_sum/weight_sum,'steps':steps,
                    'seconds':time.perf_counter()-armstart}
            print('FIT',arm,epoch,'loss',round(record['weighted_cross_entropy'],7),'seconds',round(record['seconds'],1),flush=True)
            if epoch in dose['assessment_epochs']:
                net.eval();pfit=predict(net,train,arm);psel=predict(net,select,arm)
                record['TRAIN_fit']=evaluate(pp[PARTS[0]],pfit,rich=False)['metrics']
                record['TRAIN_val_select']=evaluate(pp[PARTS[1]],psel,rich=False)['metrics']
                save(OUT/arm/f'epoch-{epoch:02}.pt',{'model':{k:v.cpu() for k,v in net.state_dict().items()},
                       'arm':arm,'epoch':epoch,'contract_sha256':sha(OUT/'CONTRACT.json')})
                print('ASSESS',arm,epoch,record['TRAIN_fit']['actual']['candidate_exact'],
                      record['TRAIN_val_select']['actual']['candidate_exact'],flush=True)
            history.append(record);receipt(OUT/arm/f'epoch-{epoch:02}.json',record)
        options=[r for r in history if r['epoch'] in dose['assessment_epochs']]
        best=max(options,key=lambda r:(r['TRAIN_val_select']['actual']['root_balanced_candidate_exact'],
                     r['TRAIN_val_select']['actual']['nonempty_candidate_exact'],-r['epoch']))
        chosen[arm]={'epoch':best['epoch'],'checkpoint_sha256':sha(OUT/arm/f'epoch-{best["epoch"]:02}.pt')}
        allhistory[arm]=history
        del net,optim
    if len(set(initialhashes.values()))!=1: raise ValueError('not matched initial weights')
    fitguard()
    receipt(OUT/'SELECTION.json',{'arms':chosen,'initial_weight_digests':initialhashes,
               'audit_used':False,'history':allhistory,'contract_sha256':sha(OUT/'CONTRACT.json')})
    receipt(OUT/'FIT-RUNTIME.json',{'seconds':time.perf_counter()-start,'fits':2,
               'parameters_per_arm':sum(p.numel() for p in Readout().parameters()),'train_pair_rows_per_view':n,
               'peak_GPU_allocated':torch.cuda.max_memory_allocated(),'peak_GPU_reserved':torch.cuda.max_memory_reserved(),
               'checkpoint_unchanged':sha(REDUCED/'main/epoch-16.pt')==read(OUT/'CONTRACT.json')['inputs'][str(REDUCED/'main/epoch-16.pt')],
               'no_DEV_contact':True,'trunk_updates':0})
    print('FIT COMPLETE',chosen,flush=True)


def audit(replay=False):
    fitguard();setup();start=time.perf_counter();pp=panels();norm=load(OUT/'NORMALIZATION.pt')
    choice=read(OUT/'SELECTION.json');result={'selection_sha256':sha(OUT/'SELECTION.json'),'panels':{}}
    for part,panel in pp.items():
        gp=gpu(panel,norm['mean'],norm['std']);result['panels'][part]={}
        for arm in ARMS:
            path=OUT/arm/f'epoch-{choice["arms"][arm]["epoch"]:02}.pt'
            if sha(path)!=choice['arms'][arm]['checkpoint_sha256']: raise ValueError('selection checkpoint drift')
            net=initial(arm);net.load_state_dict(load(path)['model']);net.eval()
            logits=predict(net,gp,arm)
            dest=OUT/'predictions'/f'{part}-{arm}.pt'
            if replay:
                if not np.array_equal(logits,load(dest)['logits'].numpy()): raise ValueError('fresh readout prediction mismatch')
            else: save(dest,{'logits':torch.from_numpy(logits),'root_order':[r['root_id'] for r in panel['rows']]})
            result['panels'][part][arm]=evaluate(panel,logits)
            print('AUDIT' if not replay else 'REPLAY',part,arm,
                   result['panels'][part][arm]['metrics']['actual']['candidate_exact'],flush=True)
            del net
        result['panels'][part]['increment']=bootstrap(result['panels'][part]['no_z']['family_counts'],
                                                       result['panels'][part]['plus_z']['family_counts'])
        del gp
    if replay:
        if result!=read(OUT/'RESULTS.json'): raise ValueError('full metric replay mismatch')
        receipt(OUT/'READOUT-REPLAY.json',{'status':'PASS','fresh_process':True,'all_predictions_bit_exact':True,
                'all_metrics_identical':True,'seconds':time.perf_counter()-start,'results_sha256':sha(OUT/'RESULTS.json')})
    else:
        receipt(OUT/'RESULTS.json',result)
        receipt(OUT/'AUDIT-RUNTIME.json',{'seconds':time.perf_counter()-start,'selection_frozen_before_audit':True})
    print('READOUT REPLAY PASS' if replay else 'AUDIT COMPLETE',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['freeze','fit','audit','replay'])
    m=p.parse_args().mode
    if m=='freeze':freeze()
    elif m=='fit':run()
    else:audit(m=='replay')
