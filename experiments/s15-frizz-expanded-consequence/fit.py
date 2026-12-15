"""Fixed-dose consequence fits, TRAIN-only, final epochs, resumable checkpoints."""
import random
from data import *
from acquisition import Acquisition
from losses import consequence_loss

def root_stream(split,vocab,epoch=0):
    paths=sorted((CACHE/split).glob('*.pt'))
    if split=='TRAIN':random.Random(epoch).shuffle(paths)
    count=0
    for p in paths:
        cached=load(p);targets=load(CACHE/(split+'-targets')/p.name)
        groups=[list(range(i,min(i+2,len(cached)))) for i in range(0,len(cached),2)]
        if split=='TRAIN':random.Random(epoch+int(p.stem)).shuffle(groups)
        for group in groups:
            if len(group)!=2 or cached[group[0]]['family_id']!=cached[group[1]]['family_id']:
                raise ValueError('family grouping violated')
            available=sum(bool(targets[i]['teachers']['legal_successor_mask'].any()) for i in group)
            for i in group:
                c,t=cached[i],targets[i]
                t['family_available_roots']=available
                if c['root_id']!=t['root_id']:raise ValueError('training join mismatch')
                inputs=[observable_features(v,x,vocab) for v,x in zip(t['public_views'],c['views'],strict=True)]
                yield inputs,t;count+=1
    if count!={'TRAIN':42000,'DEV':6900}[split]:raise ValueError('population incomplete')

def device_dict(x,device):
    return {k:v.to(device) if isinstance(v,torch.Tensor) else v for k,v in x.items()}

def phase(epoch,schedule):
    if schedule!='curriculum':return ('effects','goal','numeric','ordering')
    if epoch<=4:return ('effects',)
    if epoch<=8:return ('effects','goal')
    if epoch<=16:return ('effects','goal','numeric')
    return ('effects','goal','numeric','ordering')

def run(family,schedule):
    spec=read(OUT/'FIT-SPECIFICATION-v01.json')
    for name,h in spec['sources'].items():
        if sha(HERE/name)!=h:raise ValueError('fit source drift '+name)
    if read(OUT/'MASKED-DATASET-READY.json')['status']!='PASS':raise ValueError('dataset incomplete')
    vocab=read(OUT/'PUBLIC-TRAIN-VOCABULARY.json');torch.manual_seed(0);random.seed(0)
    torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=False
    model=Acquisition(vocab,family).cuda();optimizer=torch.optim.AdamW(model.parameters(),lr=3e-4,weight_decay=.01)
    dose=spec['epochs'][family]
    run_id=family+'-'+schedule;folder=OUT/run_id;folder.mkdir(exist_ok=True)
    checkpoints=sorted(folder.glob('epoch-*.pt'));first=1
    if checkpoints:
        checkpoint=load(checkpoints[-1]);model.load_state_dict(checkpoint['model']);optimizer.load_state_dict(checkpoint['optimizer'])
        torch.set_rng_state(checkpoint['torch_rng']);torch.cuda.set_rng_state_all(checkpoint['cuda_rng']);first=checkpoint['epoch']+1
        if checkpoint['fit_spec_sha256']!=sha(OUT/'FIT-SPECIFICATION-v01.json'):raise ValueError('checkpoint specification mismatch')
    start=time.perf_counter();history=[]
    for epoch in range(first,dose+1):
        model.train();optimizer.zero_grad(set_to_none=True);total=0.;roots=0;trained=0;parts_total={}
        for views,t in root_stream('TRAIN',vocab,epoch):
            teachers=device_dict(t['teachers'],'cuda');roots+=1
            if teachers['legal_successor_mask'].any():
                loss=0;parts={}
                for x in views:
                    out=model(device_dict(x,'cuda'));value,p=consequence_loss(out,teachers,phase(epoch,schedule))
                    loss=loss+value/2
                    for k,v in p.items():parts[k]=parts.get(k,0.)+float(v.detach())/2
                (loss/(8*t['family_available_roots'])).backward();total+=float(loss.detach());trained+=1
                for k,v in parts.items():parts_total[k]=parts_total.get(k,0.)+v
            # Sixteen canonical roots are eight whole seed families. Both
            # renderings and available siblings contribute before stepping.
            if roots%16==0:
                torch.nn.utils.clip_grad_norm_(model.parameters(),1.);optimizer.step();optimizer.zero_grad(set_to_none=True)
            if roots%2000==0:print(run_id,'epoch',epoch,'roots',roots,'TRAIN loss',total/max(1,trained),flush=True)
        if roots%16:
            # Correct the final partial accumulation to an equal-root mean.
            for p in model.parameters():
                if p.grad is not None:p.grad.mul_(16/(roots%16))
            torch.nn.utils.clip_grad_norm_(model.parameters(),1.);optimizer.step();optimizer.zero_grad(set_to_none=True)
        record={'epoch':epoch,'roots':roots,'eligible_roots':trained,'TRAIN_loss':total/max(1,trained),
            'parts':{k:v/max(1,trained) for k,v in parts_total.items()},'active_heads':phase(epoch,schedule)}
        receipt(folder/f'epoch-{epoch:02d}.json.record',record);history.append(record)
        save(folder/f'epoch-{epoch:02d}.pt',{'model':model.state_dict(),'optimizer':optimizer.state_dict(),
            'epoch':epoch,'torch_rng':torch.get_rng_state(),'cuda_rng':torch.cuda.get_rng_state_all(),
            'fit_spec_sha256':sha(OUT/'FIT-SPECIFICATION-v01.json')})
    if not (folder/'TRAIN-FIT-COMPLETE.json').exists():
        receipt(folder/'TRAIN-FIT-COMPLETE.json',{'status':'FINAL_EPOCH_COMPLETE_NOT_SEALED',
            'family':family,'schedule':schedule,'final_epoch':dose,'checkpoint_sha256':sha(folder/f'epoch-{dose:02d}.pt'),
            'parameters':sum(p.numel() for p in model.parameters()),'invocation_seconds':time.perf_counter()-start,
            'peak_cuda_bytes':torch.cuda.max_memory_allocated(),'DEV_scored':False,'protected_evaluation_opened':False})
if __name__=='__main__':run(sys.argv[1],sys.argv[2] if len(sys.argv)>2 else 'mixed')
