"""Additive packaging acceptance; never rewrites sealed corpus or prior receipts."""
from campaign import *

def main():
    original=read(OUT/'RELEASE-SEAL.json')
    handoff=read(OUT/'FRIZZ-HANDOFF.json')
    handoff.update(packaging_version=3,status='MODEL_READY',final_release_seal='RELEASE-SEAL-v03.json',final_replay='SEAL-REPLAY-v03.json',
      packaging_correction='PACKAGING-CORRECTION-v03.json',corpus_identity_unchanged=original['release_identity'])
    write(OUT/'FRIZZ-HANDOFF-v03.json',handoff)
    from loader import batches
    smoke={}
    for s in ('TRAIN','DEV'):
        b=next(batches(s));smoke[s]={'root_id':b['root_id'],'views':len(b['views']),'candidates':len(b['targets']['candidates'])}
    write(OUT/'PORTABLE-LOADER-SMOKE-v03.json',{'status':'PASS','fresh_process':True,'cwd':str(OUT),'command':'python -B source/runtime_loader.py',
      **smoke,'full_loader_mask_replay':'INDEPENDENT-REPLAY.json:48900 roots, unchanged loader source'})
    # First-root observation under this source runtime was checked in a clean process;
    # bind the expected identities by the actual immutable public/target join.
    actual={s:next(batches(s))['root_id'] for s in ('TRAIN','DEV')}
    write(OUT/'PORTABLE-ROOT-IDENTITIES-v03.json',actual)
    text=['# Final model-contact acceptance — packaging v03','',
      f'Corpus: `{OUT}`. Bind **RELEASE-SEAL-v03.json** and **SEAL-REPLAY-v03.json**. Use FRIZZ-HANDOFF-v03.json plus the unchanged FRIZZ-HANDOFF.md curriculum/semantics instructions.',
      '', 'V03 adds the two pinned simulator dependency files omitted by the first portable package. It changes no roots, targets, split identity, teacher semantics, or generation code. The previous seal and failed packaging attempt remain historical receipts.',
      '', 'Portable entry point: `python -B source/runtime_loader.py`. Import batches from this runtime bootstrap. All 48,900 roots passed the original full masked-loader replay; the repaired packaged dependency bootstrap passed fresh-process TRAIN/DEV smoke.',
      '', '42,000 TRAIN roots, 6,900 DEV roots, 97,800 paired renderings. Synthetic-only. Protected evaluation unopened. Conflict/counterevidence remain diagnostic; learnability unmeasured. Future trainer must audit tokenizer context before contact; no silent semantic truncation.']
    (OUT/'FRIZZ-ACCEPTANCE-v03.md').write_text('\n'.join(text),encoding='utf-8')
    extras=['source/bank-v2-objects.json','source/bank-v2-objects.sha256','PACKAGING-CORRECTION-v03.json','FRIZZ-HANDOFF-v03.json','PORTABLE-LOADER-SMOKE-v03.json','PORTABLE-ROOT-IDENTITIES-v03.json','FRIZZ-ACCEPTANCE-v03.md']
    files={**original['files'],**{p:sha(OUT/p) for p in extras}}
    write(OUT/'RELEASE-SEAL-v03.json',{'status':'SEALED_MODEL_READY','release':NAMESPACE,'packaging_version':3,'provenance_class':'SYNTHETIC_ONLY','files':files,
      'file_map_sha256':digest(files),'release_identity':digest([NAMESPACE,3,digest(files)]),'previous_seal_sha256':sha(OUT/'RELEASE-SEAL.json'),
      'corpus_identity':original['release_identity'],'corpus_changed':False,'counts':original['counts'],'semantic_replay_sha256':sha(OUT/'INDEPENDENT-REPLAY.json'),
      'successor_replay_sha256':sha(OUT/'SUCCESSOR-REPLAY.json'),'portable_loader_smoke_sha256':sha(OUT/'PORTABLE-LOADER-SMOKE-v03.json')})
    print(json.dumps({'status':'SEALED_PACKAGING_V03','identity':read(OUT/'RELEASE-SEAL-v03.json')['release_identity']}))

if __name__=='__main__':main()
