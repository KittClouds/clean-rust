"""Pre-oracle v02 repair: complete the historical canonical packet registry only."""
import shutil
import time
import numpy as np
from common import *

OLD=Path('C:/phoenix-target-overgraph/ff-ub-48-20261018-v01')
OLD_ATTEMPT_SHA='1c1fe2d6ec31e7e54bc75e3f5d12930ded9f361c1e215bab1991aa86a87e842b'

def prepare():
    from transformers import AutoTokenizer
    from catalog import evaluation
    assert not OUT.exists() and sha(OLD/'ATTEMPT-MANIFEST.json')==OLD_ATTEMPT_SHA
    for name,h in read(OLD/'ATTEMPT-MANIFEST.json')['files'].items():assert sha(OLD/name)==h
    assert not (OLD/'PREDICTION-COMMIT.json').exists()
    OUT.mkdir();(OUT/'source').mkdir();(OUT/'engineering-lineage').mkdir()
    skip={'DESIGN-FREEZE.json','EVAL-CATALOG.jsonl','EVAL-SOURCE-BATCHES.jsonl','EVAL-FEATURES.npy',
          'EVAL-BATCH-WITNESSES.jsonl','EVAL-EXTRACTION.json','REPLAY-SAMPLE.json','FAILED-ATTEMPT.json','ATTEMPT-MANIFEST.json'}
    for file in OLD.iterdir():
        if file.name=='source' or file.name in skip:continue
        if file.is_dir():shutil.copytree(file,OUT/file.name)
        else:shutil.copy2(file,OUT/file.name)
    for name in ('DESIGN-FREEZE.json','FAILED-ATTEMPT.json','ATTEMPT-MANIFEST.json','EVAL-EXTRACTION.json'):
        shutil.copy2(OLD/name,OUT/'engineering-lineage'/name)
    for file in HERE.glob('*.py'):shutil.copy2(file,OUT/'source'/file.name)
    tokenizer=AutoTokenizer.from_pretrained(str(MODEL),local_files_only=True,trust_remote_code=True)
    catalog,groups=evaluation(tokenizer,list(rows(OUT/'PUBLIC.jsonl')))
    jsonl(OUT/'EVAL-CATALOG.jsonl',catalog);jsonl(OUT/'EVAL-SOURCE-BATCHES.jsonl',groups)
    original=list(rows(OLD/'EVAL-CATALOG.jsonl'));lookup={r['text']:r for r in original}
    added=[r for r in catalog if r['text'] not in lookup]
    assert added and all(r['historical'] and r['question']=='Which premise gives the immediate container of Entity0? The goal is Entity1.' for r in added)
    assert all(r['text'] in {x['text'] for x in catalog} for r in original)
    sample=read(OLD/'REPLAY-SAMPLE.json')
    sample['EVAL']=sorted(g['group_id'] for kind in ('KNOWN_R','NEW_R_SOURCE') for g in
        sorted((x for x in groups if x['provenance']==kind),key=lambda x:stable([NAMESPACE,'replay','EVAL',x['identity']]))[:64])
    write(OUT/'REPLAY-SAMPLE.json',sample)
    write(OUT/'ENGINEERING-CORRECTION.json',dict(status='REGISTRY_EXTENSION_FROZEN_BEFORE_RESTART_AND_ORACLE',
        previous_attempt=str(OLD),previous_attempt_manifest_sha256=OLD_ATTEMPT_SHA,added_canonical_packets=len(added),
        original_packets_retained=len(original),new_public_families=0,training_rerun=False,heads_unchanged=True,
        original_predictions_committed=False,oracle_opened=False,protected_evaluation_opened=False,
        scope='Canonical historical regression registry only;fresh inputs,semantics,weights,thresholds and scientific endpoints unchanged'))
    plan=read(OLD/'DESIGN-FREEZE.json');plan['status']='ENGINEERING_CORRECTION_FROZEN_WITH_EXISTING_FINAL_HEADS'
    plan['original_pre_fitting_freeze_sha256']=sha(OLD/'DESIGN-FREEZE.json')
    plan['engineering_correction']=read(OUT/'ENGINEERING-CORRECTION.json')
    plan['source_sha256']={p.name:sha(p) for p in HERE.glob('*.py')}
    plan['input_sha256']={p.name:sha(p) for p in OUT.iterdir() if p.is_file()}
    write(OUT/'DESIGN-FREEZE.json',plan)
    ledger=HERE.parent/'frozen-fabrique-exposure-ledger'
    write(ledger/(NAMESPACE+'-ENGINEERING-v02.json'),dict(experiment='FF-UB-48',new_artifact=str(OUT),
        freeze_sha256=sha(OUT/'DESIGN-FREEZE.json'),previous_attempt_manifest_sha256=OLD_ATTEMPT_SHA,
        fitting=False,thresholding=False,EVAL_oracle_opened=False,protected_evaluation='CLOSED'))
    print('FF48_V02_REGISTRY_FROZEN',len(catalog),'added',len(added),flush=True)

def extract():
    from engine import Engine
    check_freeze();e=Engine();started=time.perf_counter()
    oldcatalog={r['text']:r for r in rows(OLD/'EVAL-CATALOG.jsonl')};oldgroups=list(rows(OLD/'EVAL-SOURCE-BATCHES.jsonl'))
    oldraw=np.load(OLD/'EVAL-FEATURES.npy',mmap_mode='r');parent=np.load(UB47/'FEATURES.npy',mmap_mode='r')
    oldw={oldgroups[r['group_id']]['identity']:r['all_rows_sha256'] for r in rows(OLD/'EVAL-BATCH-WITNESSES.jsonl')}
    raw=np.empty((len(e.catalog),1536),np.float32);needed=set();reused=0
    for r in e.catalog:
        p=oldcatalog.get(r['text'])
        if p is None:needed.add(r['source_group']);continue
        assert e.groups[r['source_group']]['identity']==oldgroups[p['source_group']]['identity']
        assert r['source_slot']==p['source_slot'];raw[r['feature_id']]=oldraw[p['feature_id']];reused+=1
    witnesses=[];cost=dict(batches=0,sequences=0,padded_tokens=0)
    for group in e.groups:
        identity=group['identity']
        if group['group_id'] in needed:
            value=e.batch(group);w=hashlib.sha256(value.tobytes()).hexdigest()
            if identity in oldw:assert w==oldw[identity]
            for t in group['targets']:
                r=e.catalog[t['feature_id']];v=value[t['slot']]
                if r['historical']:assert np.array_equal(v.view(np.uint32),parent[r['parent_feature_id']].view(np.uint32))
                if r['text'] in oldcatalog:assert np.array_equal(v.view(np.uint32),raw[t['feature_id']].view(np.uint32))
                raw[t['feature_id']]=v
            cost['batches']+=1;cost['sequences']+=4;cost['padded_tokens']+=4*group['length']
        else:w=oldw[identity]
        witnesses.append(dict(group_id=group['group_id'],all_rows_sha256=w))
    assert np.isfinite(raw).all() and reused==len(oldcatalog)
    save_npy(OUT/'EVAL-FEATURES.npy',raw);jsonl(OUT/'EVAL-BATCH-WITNESSES.jsonl',witnesses)
    names=['EVAL-FEATURES.npy','EVAL-BATCH-WITNESSES.jsonl']
    write(OUT/'EVAL-EXTRACTION.json',dict(status='PASS',domain='EVAL',environment=e.environment,seconds=time.perf_counter()-started,
        files={n:sha(OUT/n) for n in names},reused_bit_exact_packet_values=reused,additional_R_work=cost,
        inherited_original_R_work=read(OLD/'EVAL-EXTRACTION.json')['source_work'],all_new_registry_targets_bit_exact_to_sealed_parent=True,
        original_attempt_feature_sha256=sha(OLD/'EVAL-FEATURES.npy'),EVAL_oracle_opened=False,protected_evaluation_opened=False))
    print('FF48_V02_FEATURES_COMMITTED','preserved',reused,'additional',cost,flush=True)

if __name__=='__main__':
    import sys
    (prepare if sys.argv[1]=='prepare' else extract)()
