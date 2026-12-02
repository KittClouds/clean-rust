"""Prospective contract and read-only cached frozen-trunk z recovery."""
import argparse
import os
os.environ['CUBLAS_WORKSPACE_CONFIG']=':4096:8'
import sys
import time
from collections import Counter
from core import *


def freeze():
    if read(AUTO/'SEAL-REPLAY.json')['status']!='PASS': raise ValueError('autopsy not replayed')
    old=read(AUTO/'CONTRACT.json')
    deps=dict(old['legacy_sources'])
    deps.update(read(AUTO/'BANK-RUNTIME-INTEGRITY.json')['source_bindings'])
    paths=[REDUCED/'main/epoch-16.pt',REDUCED/'TRAIN-SPLIT.json',OLD/'PUBLIC-TRAIN-VOCABULARY.json']
    for p in (PACKAGE,AUTO):
        paths += [p/'SEALED.json',p/'ARTIFACT-MANIFEST.json']
    paths += [AUTO/'SEAL-REPLAY.json',AUTO/'CONTRACT.json',AUTO/'TRAIN-PREDICTIONS.json',
              AUTO/'CALIBRATION.json',AUTO/'ROLE-FIRST-RESULTS-v02.json']
    spec={'identity':OUT.name,'question':'Incremental transition competence of frozen z beyond identical public bindings',
          'inputs':{str(p):sha(p) for p in paths},'dependencies':deps,
          'sources':{str(SRC/n):sha(SRC/n) for n in ('core.py','prepare.py','test_binding.py')},
          'families':old['families'],'family_counts':old['family_counts'],
          'population':'Existing fixed 2138-root TRAIN fit probe and 1088-root selection / 1088-root audit halves; not full TRAIN fit',
          'historical_exposure':'Both TRAIN-val halves were used in the sealed autopsy; original main used combined TRAIN-val for stopping. No pristine generalization claim. Audit untouched by this diagnostic until selection frozen.',
          'features':feature_names(),'forbidden_inputs':['operator add/remove lists','positive-effect templates','teacher targets as features','IDs/names/family/stage/renderer','DEV','protected evaluation'],
          'public_semantics':'Predicate; positional literals; role presence/equality; fact-argument role equality; explicit positive/negative, complete-slot and unknown/conflict flags; public schedule membership/current/next validity and tick. No effect prediction rules.',
          'trunk':'Original main epoch16, immutable, z128 on each of two cached renderers; no backbone loading, no extraction, no trunk update',
          'arms':ARMS,'architecture':'Identical (public_width+128)->96 ReLU->96 ReLU->6; no_z has 128 zeros, plus_z has fit-only standardized frozen state. Identical initialization, row order, optimizer, loss and dose. Effective nonzero input capacity necessarily differs.',
          'targets':['actual ternary','operator ternary'],'categories':['UNCHANGED','ADD','REMOVE'],
          'mask':'Original legal_successor_mask only, no unknown/inapplicable negative fabrication; known empty retained; no WAIT hard rule',
          'loss':'Unweighted mean two-head categorical cross-entropy on all applicable fact pairs, equal root weight through root/candidate/fact inverse weights; both renderers balanced',
          'optimizer':{'name':'Adam','lr':0.003,'weight_decay':0.,'batch_size':2048},
          'dose':{'epochs':12,'assessment_epochs':[4,8,12],'seeds':[271828],'maximum_fits':2,'repairs':'Engineering only, no architecture/dose/loss search'},
          'selection':'For each arm independently select epoch 4/8/12 with highest actual equal-root candidate exact on TRAIN_val_select; ties actual nonempty exact then earlier epoch. No threshold tuning. Audit after both choices frozen.',
          'inference':'Argmax three-way per head; paired mean logits plus per-renderer predictions; no structural projection',
          'controls':'Original decoder and sealed role_first_consistent_zero scaffold metrics on identical populations, explicitly additional positive-effect grammar, not inputs to learned readouts',
          'uncertainty':'2000 paired family bootstrap resamples on audit; candidate, nonempty, root exact differences plus_z minus no_z. One training seed, not seed-robust inference.',
          'decision':'Material incremental evidence requires >=1 percentage point candidate exact gain with paired family-bootstrap 95% lower bound above zero. Report slices independently. No-z saturation >=99% candidate and nonempty exact precludes claiming transition learning from comparable z performance.',
          'tests':'Synthetic binding/literal/time/mask/renaming tests before data collection, frozen source tests again before fits',
          'replay':'Fresh-process full readout predictions/metrics; 32 frozen-trunk roots with full legacy forward parity; hash verification of both original sealed packages',
          'no_new_DEV_contact':True,'protected_evaluation_opened':False}
    receipt(OUT/'CONTRACT.json',spec)
    print('FROZEN',sha(OUT/'CONTRACT.json'),'features',len(feature_names()),flush=True)


def model():
    sys.path.insert(0,str(LEGACY))
    from acquisition import Acquisition
    setup()
    net=Acquisition(read(OLD/'PUBLIC-TRAIN-VOCABULARY.json'),'main').cuda().eval()
    ckpt=REDUCED/'main/epoch-16.pt'
    if sha(ckpt)!='42437a5a02d82bd70aee803dd2fb481ee0f7f329314fcbbd2b22f20bcd8f533a': raise ValueError('checkpoint drift')
    net.load_state_dict(torch.load(ckpt,mmap=True,weights_only=False)['model'])
    net.requires_grad_(False)
    return net


def state(net,view,cached,full=False):
    from observable_features_v02 import observable_features
    from fit import device_dict
    x=observable_features(view,cached,read(OLD/'PUBLIC-TRAIN-VOCABULARY.json'))
    if full: return net(device_dict(x,'cuda'))['state'].cpu()
    x=device_dict({k:v for k,v in x.items() if not k.startswith('fact')},'cuda')
    arg=(net.entity(x['argument'].float())+net.arg_role(x['argument_role']))*x['argument_presence'][...,None]
    typed=net.argument(arg.flatten(-2))+net.action(x['action_type'])
    world=x['world'].float()
    return net.state(x['candidate'].float()[None],world[None],x['world_kind'][None],
             torch.ones(1,len(world),device='cuda',dtype=torch.bool),x['goal'].float()[None],typed[None])[0].cpu()


def source(name,group,split):
    p=CACHE/group/name
    expected=split['cache_chunk_bindings' if group=='TRAIN' else 'target_chunk_bindings'][name]
    if sha(p)!=expected: raise ValueError('original cache drift '+str(p))
    return torch.load(p,mmap=True,weights_only=False)


def record():
    spec=guard();start=time.perf_counter();net=model()
    split=read(REDUCED/'TRAIN-SPLIT.json');chunks={};count=0;part=Counter()
    with torch.inference_mode():
        for name,oldrows in old_rows():
            cached=source(name,'TRAIN',split);targets=source(name,'TRAIN-targets',split);batch=[]
            for old in oldrows:
                i=old['source_index'];c,t=cached[i],targets[i]
                if c['root_id']!=old['root_id'] or t['root_id']!=old['root_id'] or c['candidate_ids']!=t['candidate_ids']:
                    raise ValueError('join drift')
                xs=[];zs=[]
                for v,s in zip(t['public_views'],c['views'],strict=True):
                    if hashlib.sha256(v['input_text'].encode()).hexdigest()!=s['text_sha256']: raise ValueError('text drift')
                    xs.append(public_features(v,old['keys']));zs.append(state(net,v,s))
                if not torch.equal(xs[0],xs[1]): raise ValueError('public renderer semantic mismatch')
                if not torch.equal(t['teachers']['effects'].bool(),old['truth']): raise ValueError('truth drift')
                row={k:old[k] for k in ('root_id','family_id','partition','metadata','keys','actions','legal','truth','structure','source_chunk','source_index')}
                row.update(x=xs[0],z=torch.stack(zs),y=categories(old['truth']))
                if row['partition']!=spec['families'][row['family_id']]: raise ValueError('partition drift')
                batch.append(row);part[row['partition']]+=1
            p=OUT/'data'/name;save(p,batch);chunks[name]=sha(p);count+=len(batch)
            if count//200!=(count-len(batch))//200:
                print('RECOVERED',count,'seconds',round(time.perf_counter()-start,1),flush=True)
    if count!=4314: raise ValueError('incomplete roots')
    guard()
    receipt(OUT/'DATA.json',{'chunks':chunks,'roots':count,'partitions':dict(part),
            'seconds':time.perf_counter()-start,'contract_sha256':sha(OUT/'CONTRACT.json'),
            'peak_GPU_allocated':torch.cuda.max_memory_allocated(),'peak_GPU_reserved':torch.cuda.max_memory_reserved(),
            'GPU':torch.cuda.get_device_name(),'torch':torch.__version__,'backbone_contact':False,'gradient_updates':0,
            'public_views_identical':True,'z_views_preserved':True})
    print('DATA COMPLETE',count,flush=True)


def replay():
    guard();net=model();split=read(REDUCED/'TRAIN-SPLIT.json');count=0;name0=None
    with torch.inference_mode():
        for row in rows():
            name=row['source_chunk']
            if name!=name0:
                cached=source(name,'TRAIN',split);targets=source(name,'TRAIN-targets',split);name0=name
            i=row['source_index']
            for v,s,z in zip(targets[i]['public_views'],cached[i]['views'],row['z'],strict=True):
                if not torch.equal(public_features(v,row['keys']),row['x']): raise ValueError('feature replay')
                if not torch.equal(state(net,v,s),z): raise ValueError('state replay')
                if not torch.equal(state(net,v,s,full=True),z): raise ValueError('full legacy forward parity')
            count+=1
            if count==32: break
    receipt(OUT/'TRUNK-REPLAY.json',{'status':'PASS','fresh_process':True,'roots':count,
            'full_legacy_forward_bit_exact':True,'checkpoint_sha256':sha(REDUCED/'main/epoch-16.pt')})
    print('TRUNK REPLAY PASS',count,flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['freeze','record','replay'])
    {'freeze':freeze,'record':record,'replay':replay}[p.parse_args().mode]()
