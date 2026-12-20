from core import *
from model import Grounding
from train import predict
from metrics import classification,compose

def main():
 torch.set_num_threads(4);torch.backends.cuda.matmul.allow_tf32=True
 folder=OUT/'runs/G-rehearsal-continued';a=torch.load(folder/'model.pt',map_location=DEVICE,weights_only=False)
 model=Grounding(a['kind'],a['layers']).to(DEVICE);model.load_state_dict(a['state']);d=load('TRAIN');pred=predict(model,d)
 y=np.asarray(d['labels']);c=np.asarray(d['candidate']);exact=0;unknown=0;false=0
 for i,m in enumerate(d['meta']):
  start,end=d['query_offsets'][i:i+2];part=c[start:end];p=pred[start:end]
  statuses=[compose(p[part==j]) for j in range(len(m['ids']))];exact+=statuses==m['true_status']
  for a,b in zip(statuses,m['true_status']):unknown+=b=='UNRESOLVED';false+=b=='UNRESOLVED' and a!='UNRESOLVED'
 write(folder/'TRAIN-DIAGNOSTIC.json',{'TRAIN_query':classification(y,pred),'TRAIN_clauses':classification(y[c>=0],pred[c>=0]),'exact_full_roots':exact,'roots':len(d['meta']),'exact_full_root_rate':exact/len(d['meta']),'false_certainty_rate':false/max(1,unknown),'checkpoint_sha256':sha(folder/'model.pt'),'no_threshold_or_model_selection':True})
 print(json.dumps(read(folder/'TRAIN-DIAGNOSTIC.json')))

if __name__=='__main__':main()
