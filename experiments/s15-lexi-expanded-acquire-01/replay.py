from core import *
from model import Grounding
from train import predict
from metrics import evaluate

def main():
 torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=True
 d=load('DEV');runs={};start=time.perf_counter()
 for folder in sorted((OUT/'runs').iterdir()):
  if not (folder/'RESULT.json').exists():continue
  result=read(folder/'RESULT.json');artifact=torch.load(folder/'model.pt',map_location=DEVICE,weights_only=False)
  assert sha(folder/'model.pt')==result['checkpoint_sha256']
  model=Grounding(artifact['kind'],artifact['layers']).to(DEVICE);model.load_state_dict(artifact['state'])
  p=predict(model,d);expected=np.load(folder/'DEV-pred.npy');assert np.array_equal(p,expected),'Prediction replay mismatch'
  metrics,roots=evaluate(d,p);assert digest(metrics)==digest(result['DEV']),'Full metric replay mismatch'
  runs[folder.name]={'status':'PASS','predictions':len(p),'roots':len(roots),'checkpoint_sha256':sha(folder/'model.pt'),'metrics_sha256':digest(metrics)}
  print('REPLAY_PASS',folder.name,flush=True)
 assert len(runs)>=6
 seal=read(BANK/'RELEASE-SEAL-v03.json');assert seal['release_identity']==read(OUT/'ABI.json')['bank_release_identity']
 assert all(sha(BANK/p)==h for p,h in seal['files'].items())
 abi=read(OUT/'ABI.json');assert all(sha(MODEL/n)==h for n,h in abi['substrate'].items())
 write(OUT/'REPLAY.json',{'status':'PASS','fresh_process':True,'runs':runs,'bank_unchanged':True,'substrate_unchanged':True,'protected_evaluation_opened':False,'seconds':time.perf_counter()-start})

if __name__=='__main__':main()
