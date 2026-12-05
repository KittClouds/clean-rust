"""Bounded prepared fit sequence, waiting for complete qualified extraction/index."""
import subprocess
from common import *
def main():
    while not (OUT/'MASKED-DATASET-READY.json').exists() or not (OUT/'extraction-complete.json').exists():time.sleep(5)
    for p in ('MASKED-DATASET-READY.json','extraction-complete.json'):
        if read(OUT/p)['status']!='PASS':raise ValueError('incomplete population '+p)
    runs=[('linear','mixed'),('tiny','mixed'),('unary','mixed'),('cross','mixed'),('main','curriculum'),('main','mixed')]
    for family,schedule in runs:
        if (OUT/(family+'-'+schedule)/'TRAIN-FIT-COMPLETE.json').exists():continue
        result=subprocess.run([sys.executable,'-B',str(HERE/'fit.py'),family,schedule],cwd=HERE)
        if result.returncode:
            receipt(OUT/('fit-failure-'+family+'-'+schedule+'.json'),{'exit_code':result.returncode,
                'status':'ENGINEERING_FAILURE_NOT_SCIENTIFIC_DISPOSITION','protected_evaluation_opened':False})
            raise SystemExit(result.returncode)
    receipt(OUT/'ALL-TRAIN-FITS-COMPLETE.json',{'status':'FITTED_NOT_SCORED_NOT_SEALED',
        'required_next':['fixed DEV metrics','counterfactual recorder','oracle substitutions','conditional reverse ablations','fresh-process replay','final seal'],
        'protected_evaluation_opened':False})
if __name__=='__main__':main()
