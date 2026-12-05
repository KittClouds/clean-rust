"""Pre-result control: role pruning at original zero threshold, not tuned on audit."""
import argparse
import time
from core import *
from analyze import evaluate


def run(mode):
    if mode=='freeze':
        receipt(OUT/'ROLE-CONTROL-CONTRACT.json',{
            'source_sha256':sha(__file__),'base_contract_sha256':sha(OUT/'CONTRACT.json'),
            'timing':'Declared before any autopsy calibration, selection or result computation',
            'methods':['role_projected','role_consistent'],
            'thresholds':[0.,0.,0.,0.],
            'purpose':'Separate role pruning from global threshold recall loss',
            'templates':'Reuse fit-probe-only templates; no audit labels used',
            'selection':False,'gradient_updates':0,'new_DEV_contact':False})
        return
    spec=read(OUT/'ROLE-CONTROL-CONTRACT.json')
    if sha(__file__)!=spec['source_sha256']:raise ValueError('control source drift')
    if sha(OUT/'CONTRACT.json')!=spec['base_contract_sha256']:raise ValueError('base drift')
    start=time.perf_counter();samples=list(rows());cal=read(OUT/'CALIBRATION.json')
    cal['global_thresholds']=[0.]*4
    result={}
    for name in ('TRAIN_fit_probe','TRAIN_val_select','TRAIN_val_audit','TRAIN_val_combined'):
        subset=[r for r in samples if r['partition']==name or
                (name=='TRAIN_val_combined' and r['partition'].startswith('TRAIN_val_'))]
        print('ROLE ZERO',name,flush=True)
        result[name]=evaluate(subset,cal,methods=('role_projected','role_consistent'),
                              stratify=name=='TRAIN_val_audit')
    if mode=='run':receipt(OUT/'ROLE-CONTROL-RESULTS.json',result)
    else:
        if result!=read(OUT/'ROLE-CONTROL-RESULTS.json'):raise ValueError('role control replay')
        receipt(OUT/'ROLE-CONTROL-REPLAY.json',{'status':'PASS','fresh_process':True,
                'all_saved_roots':len(samples),'seconds':time.perf_counter()-start,
                'results_sha256':sha(OUT/'ROLE-CONTROL-RESULTS.json')})
    print('ROLE CONTROL',mode,'COMPLETE',flush=True)


if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('mode',choices=['freeze','run','replay'])
    run(p.parse_args().mode)
