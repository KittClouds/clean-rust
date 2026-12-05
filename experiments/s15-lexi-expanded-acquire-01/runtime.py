"""Observation-only estimates; never exports canonical truth as runtime state."""
from core import *
from model import Grounding
from metrics import compose

def infer(observation,checkpoint='G-rehearsal-continued'):
 torch.backends.cuda.matmul.allow_tf32=True
 torch.backends.cudnn.allow_tf32=True
 folder=OUT/'runs'/checkpoint;a=torch.load(folder/'model.pt',map_location=DEVICE,weights_only=False)
 model=Grounding(a['kind'],a['layers']).to(DEVICE);model.load_state_dict(a['state']);model.eval()
 fact=memory(observation);query,candidate,_=queries(observation)
 f=torch.as_tensor([fact],device=DEVICE);q=torch.as_tensor([query],device=DEVICE)
 with torch.inference_mode():p=model(f,q).softmax(-1)[0].cpu().numpy()
 status=p.argmax(-1);result=[]
 for j,action in enumerate(sorted(observation['actions'],key=lambda a:a['id'])):
  idx=[k for k,c in enumerate(candidate) if c==j];label=compose(status[idx]);permit=observation['policy']['permissions'][action['type']]
  authority='ABSTAIN_UNRESOLVED' if label=='UNRESOLVED' else 'REFUSE' if label=='CERTAIN_ILLEGAL' or not permit else 'LEGAL_ONLY_NOT_DECISION_AUTHORITY'
  result.append({'candidate_id':action['id'],'estimate.candidate_status':label,
   'estimate.clause_status':[{'query':query[k],'status':STATUS[status[k]],'probabilities':p[k].tolist()} for k in idx],
   'estimate.observable_authority':authority,'goal_relevance':'UNAVAILABLE','decision_competence':'UNAVAILABLE'})
 return {'provenance_class':'MODEL_ESTIMATE','runtime_availability':'AVAILABLE','checkpoint_sha256':sha(folder/'model.pt'),
  'symbol_cache_sha256':sha(OUT/'lfm-symbols.npy'),'candidate_estimates':result,'legality_algebra':'deterministic composition of neural estimates, not oracle legality',
  'permission_provenance':'OBSERVABLE_SCHEMA_RULE','competent_authorization_granted':False}
