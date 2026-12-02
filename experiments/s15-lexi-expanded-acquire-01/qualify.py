from core import *
from model import Grounding
from metrics import evaluate

def main():
 abi=read(OUT/'ABI.json');parent=read(Path('C:/phoenix-target-overgraph/lexi-phase6d-raw-legality-20261002-v01')/'SPEC.json')
 assert abi['substrate']==parent['model'],'Historical frozen substrate changed'
 receipts={}
 for split in ('TRAIN','DEV'):
  d=load(split);fids={};hidden=0
  for i,m in enumerate(d['meta']):
   fids.setdefault(m['family_id'],[]).append(i)
  assert all(len(ids)==2 for ids in fids.values())
  for ids in fids.values():
   i,j=ids
   if d['meta'][i]['stage']!='uncertainty':continue
   a,b=d['fact_offsets'][i:i+2];c,e=d['fact_offsets'][j:j+2]
   assert np.array_equal(d['facts'][a:b],d['facts'][c:e])
   a,b=d['query_offsets'][i:i+2];c,e=d['query_offsets'][j:j+2]
   assert np.array_equal(d['queries'][a:b],d['queries'][c:e]);assert np.array_equal(d['labels'][a:b],d['labels'][c:e]);hidden+=1
  receipts[split]={'roots':len(d['meta']),'families':len(fids),'hidden_twins_verified':hidden}
  if split=='TRAIN':train_ids=set(fids)
  else:assert not train_ids.intersection(fids)
 torch.manual_seed(SEED);d=load('DEV');model=Grounding('attention').to(DEVICE);f,q,y=batch(d,np.arange(8));z=model(f,q)
 assert z.shape==(*y.shape,3);assert torch.isfinite(z).all()
 # Exercise full metrics serialization before expensive fitting.
 dummy=np.zeros(len(d['labels']),np.int8);metrics,_=evaluate(d,dummy);json.dumps(metrics,allow_nan=False)
 write(OUT/'QUALIFICATION.json',{'status':'PASS','tests':5,'public_target_replay':'every query in prepare','scopes':receipts,'historical_substrate_hash_match':True,
  'untrained_forward':'finite logits correct shape','full_metric_serialization':'PASS','protected_evaluation_opened':False})
 print('QUALIFIED',flush=True)

if __name__=='__main__':main()
