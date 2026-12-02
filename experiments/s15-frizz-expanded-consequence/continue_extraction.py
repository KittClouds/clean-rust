"""Own-process continuation; no successful scientific seal before completion."""
import subprocess
from common import *
def call(name,*args):
    p=subprocess.run([sys.executable,'-B',str(HERE/name),*args],cwd=HERE,check=False)
    if p.returncode:
        receipt(OUT/(name.replace('.py','')+'-execution-failure.json'),{'status':'FAIL','exit_code':p.returncode,
            'scientific_fit_started':False,'source_sha256':sha(HERE/name)})
        raise SystemExit(p.returncode)
def main():
    while not (OUT/'SEMANTIC-AND-CONTEXT-AUDIT.json').exists():time.sleep(5)
    if read(OUT/'SEMANTIC-AND-CONTEXT-AUDIT.json')['status']!='PASS':raise ValueError('audit not passed')
    if not (OUT/'EXTRACTION-SPECIFICATION.json').exists():call('freeze_extraction.py')
    if not (OUT/'EXTRACTION-QUALIFICATION.json').exists():call('extract.py','--qualify')
    if not (OUT/'extraction-complete.json').exists():call('extract.py')
    receipt(OUT/'cache-ready-for-acquisition.json',{'status':'CACHE_READY_NOT_SCIENTIFIC_COMPLETE',
        'no_training_yet':True,'required_next':'freeze dose/losses from TRAIN census, assemble features, baseline panel and consequence curriculum',
        'protected_evaluation_opened':False})
if __name__=='__main__':main()
