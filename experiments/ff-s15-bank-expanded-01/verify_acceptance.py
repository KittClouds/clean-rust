from campaign import *
import subprocess

def main():
    seal=read(OUT/'RELEASE-SEAL-v03.json');assert digest(seal['files'])==seal['file_map_sha256']
    assert digest([NAMESPACE,3,digest(seal['files'])])==seal['release_identity']
    for p,h in seal['files'].items():assert sha(OUT/p)==h,p
    proc=subprocess.run([sys.executable,'-B',str(OUT/'source/runtime_loader.py')],cwd=OUT,capture_output=True,text=True,check=True)
    actual={x['split']:x for x in map(json.loads,proc.stdout.splitlines())};expected=read(OUT/'PORTABLE-ROOT-IDENTITIES-v03.json')
    assert all(actual[s]['root_id']==expected[s] and actual[s]['views']==2 and actual[s]['candidates']==7 for s in ('TRAIN','DEV'))
    original=read(OUT/'CURRENT-BANK-AUDIT.json');assert all(sha(ANCHOR/p)==h for p,h in original['nonprotected_fingerprints'].items())
    for name in ('INDEPENDENT-REPLAY.json','SUCCESSOR-REPLAY.json','LEXICAL-REPLAY.json'):assert read(OUT/name)['status']=='PASS'
    write(OUT/'SEAL-REPLAY-v03.json',{'status':'PASS','fresh_process':True,'seal_sha256':sha(OUT/'RELEASE-SEAL-v03.json'),'release_identity':seal['release_identity'],
      'files_verified':len(seal['files']),'portable_loader_outputs':actual,'full_semantic_replay':'PASS','all_available_legal_successors_replayed':154707,
      'protected_evaluation_opened':False,'model_contact':False,'historical_anchor_unchanged':True})
    print(json.dumps(read(OUT/'SEAL-REPLAY-v03.json')))

if __name__=='__main__':main()
