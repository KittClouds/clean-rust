from core import *
from model import Grounding,objective
from metrics import evaluate
import subprocess

def order_for(d,schedule,epoch):
 if schedule=='mixed':ids=np.arange(len(d['meta']))
 else:
  phase=min(epoch//2,3)
  groups=[['grounding'],['legality-single'],['legality-composed','effects'],['consequence','same-type-comparison','mixed','uncertainty','integrated-acquisition','integration']]
  allowed=set(sum(groups[:phase+1],[])) if schedule=='rehearsal' else set(groups[phase])
  ids=np.asarray([i for i,m in enumerate(d['meta']) if m['stage'] in allowed])
 # Both siblings stay in one batch; paired renderings are one identical typed view.
 pairs={}
 for i in ids:pairs.setdefault(d['meta'][i]['family_id'],[]).append(i)
 groups=list(pairs.values());np.random.default_rng(SEED+epoch).shuffle(groups)
 return np.asarray([i for group in groups for i in group])

def predict(model,d):
 model.eval();out=np.empty(len(d['labels']),np.int8)
 with torch.inference_mode():
  for start in range(0,len(d['meta']),64):
   ids=np.arange(start,min(start+64,len(d['meta'])));f,q,y=batch(d,ids);p=model(f,q).argmax(-1).cpu().numpy()
   for j,i in enumerate(ids):a,b=d['query_offsets'][i:i+2];out[a:b]=p[j,:b-a]
 return out

def run(identity,kind,schedule,epochs,layers=1,parent=None,lr=.001):
 folder=OUT/'runs'/identity
 if (folder/'DONE.json').exists():return
 folder.mkdir(parents=True,exist_ok=True)
 assert not (folder/'model.pt').exists(),'Preserve existing completed checkpoint'
 torch.manual_seed(SEED);model=Grounding(kind,layers).to(DEVICE)
 if parent:
  inherited=torch.load(OUT/'runs'/parent/'model.pt',map_location=DEVICE,weights_only=False);model.load_state_dict(inherited['state'])
 opt=torch.optim.AdamW(model.parameters(),lr=lr,weight_decay=1e-4)
 train,dev=load('TRAIN'),load('DEV');weights=torch.as_tensor(np.load(OUT/'class_weights.npy'),device=DEVICE)
 if DEVICE=='cuda':torch.cuda.reset_peak_memory_stats()
 start=time.perf_counter();curve=[]
 for epoch in range(epochs):
  model.train();order=order_for(train,schedule,epoch);total=0.;nb=0
  for at in range(0,len(order),128):
   f,q,y=batch(train,order[at:at+128]);z=model(f,q);loss=objective(z,y,q,weights)
   if not torch.isfinite(loss):raise ValueError('Nonfinite objective')
   opt.zero_grad(set_to_none=True);loss.backward();torch.nn.utils.clip_grad_norm_(model.parameters(),2.);opt.step();total+=loss.detach().item();nb+=1
  sample=np.arange(0,len(train['meta']),max(1,len(train['meta'])//256))[:256]
  with torch.inference_mode():
   f,q,y=batch(train,sample);p=model(f,q).argmax(-1);valid=y>=0;acc=float((p[valid]==y[valid]).float().mean())
  curve.append({'epoch':epoch+1,'loss':total/nb,'training_roots':len(order),'TRAIN_sample_query_accuracy':acc,'seconds':time.perf_counter()-start})
  print(json.dumps({'run':identity,**curve[-1]}),flush=True)
  torch.save({'state':model.state_dict(),'epoch':epoch+1},folder/f'epoch-{epoch+1:02d}.pt')
 artifact={'state':model.state_dict(),'kind':kind,'layers':layers,'schedule':schedule,'epochs':epochs,'seed':SEED};torch.save(artifact,folder/'model.pt')
 pred=predict(model,dev);np.save(folder/'DEV-pred.npy',pred);metrics,roots=evaluate(dev,pred)
 np.save(folder/'root-exact.npy',np.asarray([r['exact_full_menu'] for r in roots],np.bool_))
 # Fixed TRAIN sample checks underfit; never redefines targets or selects DEV threshold.
 latency_ids=np.arange(32);f,q,y=batch(dev,latency_ids)
 with torch.inference_mode():
  for _ in range(3):model(f,q)
  if DEVICE=='cuda':torch.cuda.synchronize()
  timing=time.perf_counter()
  for _ in range(10):model(f,q)
  if DEVICE=='cuda':torch.cuda.synchronize()
 latency=(time.perf_counter()-timing)/10
 result={'identity':identity,'architecture':{'kind':kind,'layers':layers,'d_model':128,'heads':2,'parameters':sum(p.numel() for p in model.parameters()),'frozen_backbone':True},
  'training':{'schedule':schedule,'epochs':epochs,'optimizer':f'AdamW lr{lr} wd1e-4 clip2','parent':parent,'seed':SEED,'selection':'fixed final epoch, no DEV selection','curve':curve},
  'DEV':metrics,'cost':{'total_seconds':time.perf_counter()-start,'batch32_inference_seconds':latency,'device':DEVICE,'peak_gpu_allocated_bytes':torch.cuda.max_memory_allocated() if DEVICE=='cuda' else None},
  'checkpoint_sha256':sha(folder/'model.pt'),'prediction_sha256':sha(folder/'DEV-pred.npy'),'bank_identity':read(OUT/'ABI.json')['bank_release_identity'],'protected_evaluation_opened':False}
 write(folder/'RESULT.json',result);write(folder/'DONE.json',{'status':'TRAINED_EVALUATED_PENDING_FRESH_REPLAY','result_sha256':sha(folder/'RESULT.json')})
 print(json.dumps({'run_complete':identity,'exact_root':metrics['sets']['exact_full_menu_rate'],'query_accuracy':metrics['all_queries']['accuracy']}),flush=True)

def main():
 torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=True
 plans=[('A-linear','linear','mixed',4,1),('B-tiny','tiny','mixed',4,1),('C-pooled','pooled','mixed',4,1),
   ('D-structured-mixed','attention','mixed',8,1),('E-structured-staged','attention','staged',8,1),('F-structured-rehearsal','attention','rehearsal',8,1)]
 write(OUT/'TRAINING-PLAN.json',{'plans':plans,'freeze':'before any training; no DEV tuning; TRAIN factor balancing; final checkpoint; main architecture 128d two heads one layer','backbone':'frozen LFM symbol interface, no raw-local legacy mixing','protected_evaluation_opened':False})
 for plan in plans:run(*plan)

if __name__=='__main__':main()
