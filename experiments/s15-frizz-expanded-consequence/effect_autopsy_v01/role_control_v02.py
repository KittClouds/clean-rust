"""Role pruning must precede ADD/REMOVE competition on aliased fact queries."""
import argparse
import time
import numpy as np
from core import *
import analyze


def role_first(row,logits,method,calibration):
    margins=logits.copy()
    for i,action in enumerate(row['actions']):
        for j,sig in enumerate(row['structure']['signatures'][i]):
            for field in range(4):
                templates=calibration['role_templates'].get(action['type']+'/'+str(field))
                if templates is not None and sig not in templates and not (
                        field<2 and row['structure']['scheduled'][j]):
                    margins[i,j,field]=-np.inf
    if method=='role_first_consistent_zero':
        for j,present in enumerate(row['structure']['observed']):
            if present is True:margins[:,j,0]=-np.inf
            elif present is False:margins[:,j,1]=-np.inf
        for i,action in enumerate(row['actions']):
            if action['type']=='WAIT':
                margins[i,:,2:]=-np.inf
                if not row['structure']['any_schedule']:margins[i,:,:2]=-np.inf
    return exclusive(margins)


def run(mode):
    specpath=OUT/'ROLE-FIRST-CONTRACT-v02.json'
    if mode=='freeze':
        receipt(specpath,{'source_sha256':sha(__file__),
                'base_contract_sha256':sha(OUT/'CONTRACT.json'),
                'timing':'Before calibration/selection/results; static code review correction',
                'reason':'Exclusive-first discards a true polarity before role/literal masks can separate colliding STATE queries',
                'methods':['role_first_zero','role_first_consistent_zero'],
                'threshold':0.,'templates':'Same fit-only templates, no new fitting',
                'selection':False,'preserve_v01':True,'new_DEV_contact':False})
        return
    spec=read(specpath)
    if sha(__file__)!=spec['source_sha256']:raise ValueError('role-first source drift')
    if sha(OUT/'CONTRACT.json')!=spec['base_contract_sha256']:raise ValueError('base drift')
    start=time.perf_counter();samples=list(rows());cal=read(OUT/'CALIBRATION.json')
    analyze.decode=role_first
    result={}
    for name in ('TRAIN_fit_probe','TRAIN_val_select','TRAIN_val_audit','TRAIN_val_combined'):
        subset=[r for r in samples if r['partition']==name or
                (name=='TRAIN_val_combined' and r['partition'].startswith('TRAIN_val_'))]
        print('ROLE FIRST',name,flush=True)
        result[name]=analyze.evaluate(subset,cal,methods=tuple(spec['methods']),
                                      stratify=name=='TRAIN_val_audit')
    if mode=='run':receipt(OUT/'ROLE-FIRST-RESULTS-v02.json',result)
    else:
        if result!=read(OUT/'ROLE-FIRST-RESULTS-v02.json'):raise ValueError('role-first replay')
        receipt(OUT/'ROLE-FIRST-REPLAY-v02.json',{'status':'PASS','fresh_process':True,
                'all_saved_roots':len(samples),'seconds':time.perf_counter()-start,
                'results_sha256':sha(OUT/'ROLE-FIRST-RESULTS-v02.json')})
    print('ROLE FIRST',mode,'COMPLETE',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['freeze','run','replay'])
    run(p.parse_args().mode)
