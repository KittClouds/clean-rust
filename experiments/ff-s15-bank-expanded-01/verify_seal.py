"""Separate interpreter acceptance of completed packaging bytes."""
from campaign import *

def main():
    seal=read(OUT/'RELEASE-SEAL.json');assert seal['file_map_sha256']==digest(seal['files'])
    assert seal['release_identity']==digest([NAMESPACE,digest(seal['files'])])
    for p,h in seal['files'].items():assert sha(OUT/p)==h,p
    for split in ('TRAIN','DEV'):
        m=read(OUT/f'{split}-MANIFEST.json');assert all(m['bindings'].values())
        assert digest(m['bindings'])==m['binding_hash']
        assert m['counts']['roots']==seal['counts'][split+'_roots']
    original=read(OUT/'CURRENT-BANK-AUDIT.json')
    assert all(sha(ANCHOR/p)==h for p,h in original['nonprotected_fingerprints'].items())
    replay=read(OUT/'INDEPENDENT-REPLAY.json');assert replay['status']=='PASS'
    write(OUT/'SEAL-REPLAY.json',{'status':'PASS','fresh_process':True,'seal_sha256':sha(OUT/'RELEASE-SEAL.json'),'release_identity':seal['release_identity'],
      'files_verified':len(seal['files']),'all_split_bindings_nonempty':True,'historical_anchor_unchanged':True,'protected_evaluation_opened':False,
      'semantic_replay_receipt_sha256':sha(OUT/'INDEPENDENT-REPLAY.json')})
    print(json.dumps(read(OUT/'SEAL-REPLAY.json')))

if __name__=='__main__':main()
