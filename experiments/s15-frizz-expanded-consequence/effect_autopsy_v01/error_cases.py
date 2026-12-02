"""Post-selection error description only: no new procedure or tuning."""
import json
from collections import defaultdict
import numpy as np
from core import *
from role_control_v02 import role_first


def main():
    cal=read(OUT/'CALIBRATION.json');cases=[];binding=defaultdict(lambda:[0,0,0,0])
    for row in rows():
        if row['partition']!='TRAIN_val_audit':continue
        logits,y,legal=arrays(row)
        raw=logits>0;p=role_first(row,logits,'role_first_zero',cal)
        for i,action in enumerate(row['actions']):
            if not legal[i]:continue
            for j,sig in enumerate(row['structure']['signatures'][i]):
                tokens=json.loads(sig)[1]
                category='other_entity' if 'OTHER_ENTITY' in tokens else 'candidate_roles_and_literals_only'
                for k in range(2):
                    binding[category+'/'+FIELDS[k]][int(y[i,j,k])*2+int(raw[i,j,k])]+=1
            if np.array_equal(p[i,:,:2],y[i,:,:2]):continue
            errors=np.argwhere(p[i,:,:2]!=y[i,:,:2])
            cases.append({'root_id':row['root_id'],'family_id':row['family_id'],
                'action':action,'stage':row['metadata'][0]['stage'],
                'has_schedule':row['structure']['any_schedule'],
                'errors':[{'key':row['keys'][j],'field':FIELDS[k],
                           'truth':bool(y[i,j,k]),'prediction':bool(p[i,j,k]),
                           'scheduled':row['structure']['scheduled'][j],
                           'mean_logit':float(logits[i,j,k])} for j,k in errors]})
    receipt(OUT/'ERROR-CASES.json',{'role_first_residual_candidates':cases,
            'baseline_argument_categories':{k:{'tn':v[0],'fp':v[1],'fn':v[2],'tp':v[3]} for k,v in binding.items()},
            'post_selection_descriptive_only':True,'source_sha256':sha(__file__)})
    print('ERROR CASES',len(cases),flush=True)


if __name__=='__main__':main()
