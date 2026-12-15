from core import *
from runtime import infer
from metrics import compose

def main():
 d=load('DEV');pred=np.load(OUT/'runs/G-rehearsal-continued/DEV-pred.npy')
 manifest=read(BANK/'DEV-MANIFEST.json');checks=[]
 for relative in sorted(manifest['bindings']['targets']):
  row=next(iter(rows(BANK/relative)));o=row['observation']
  i=next(i for i,m in enumerate(d['meta']) if m['root_id']==row['root_id'])
  envelope=infer(o);a,b=d['query_offsets'][i:i+2];c=d['candidate'][a:b]
  expected=[compose(pred[a:b][c==j]) for j in range(len(d['meta'][i]['ids']))]
  assert [v['estimate.candidate_status'] for v in envelope['candidate_estimates']]==expected
  assert not envelope['competent_authorization_granted']
  assert all(v['decision_competence']=='UNAVAILABLE' for v in envelope['candidate_estimates'])
  checks.append({'root_id':row['root_id'],'candidates':len(expected),'match':True})
 write(OUT/'RUNTIME-SMOKE.json',{'status':'PASS','checks':checks,'provenance':'MODEL_ESTIMATE','no_truth_fields_enter_runtime':True})
 print('RUNTIME_SMOKE_PASS',len(checks))

if __name__=='__main__':main()
