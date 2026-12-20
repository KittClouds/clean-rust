"""Exact-provenance encoder cache, independent repeated R witnesses."""
import time
import numpy as np
from common import *
from engine import Engine

def witness(e,group):
    first=e.batch(group);second=e.batch(group)
    assert np.array_equal(first.view(np.uint32),second.view(np.uint32)),'ENCODER_REPEAT_MISMATCH'
    return first,hashlib.sha256(first.tobytes()).hexdigest()

def cache_context():
    return dict(parent_feature_file_sha256=sha_cached(),revision=REVISION,head=sha(OUT/'MOVING-head.pt'),
        scaler=sha(OUT/'SELECTOR-SCALER.npz'),extractor=sha(HERE/'engine.py'),precision='FP32_TF32_OFF',parent_manifest=UB48_MANIFEST,
        encoder_artifact_manifest=canonical_sha(read(BASE/'EXTRACTION.json')['model_files']))

def main():
    check_freeze();e=Engine();started=time.perf_counter();old=np.load(UB48/'EVAL-FEATURES.npy',mmap_mode='r')
    e.raw=np.empty((len(e.catalog),1536),np.float32)
    oldrecords={r['text']:r for r in rows(UB48/'EVAL-CATALOG.jsonl')};oldgroups=list(rows(UB48/'EVAL-SOURCE-BATCHES.jsonl'))
    parentw={r['group_id']:r['all_rows_sha256'] for r in rows(UB48/'EVAL-BATCH-WITNESSES.jsonl')}
    known=0;identities=[]
    context=cache_context()
    for r in e.catalog:
        if not r['historical']:continue
        p=oldrecords[r['text']];g=e.groups[r['source_group']];pg=oldgroups[p['source_group']]
        assert g['identity']==pg['identity'] and g['payload']==pg['payload'] and g['length']==pg['length'] and r['source_slot']==p['source_slot']
        e.raw[r['feature_id']]=old[r['parent_feature_id']];known+=1
        key=canonical_sha(dict(context,text=r['text'],source_batch=g['identity'],source_slot=r['source_slot']))
        identities.append(dict(feature_id=r['feature_id'],cache_identity=key,parent_feature_id=r['parent_feature_id']))
    sample=read(OUT/'REPLAY-SAMPLE.json');gids=sorted(set(sample['known_R_group_ids']+sample['new_R_group_ids']))
    witnesses=[];work=dict(batches=0,sequences=0,padded_tokens=0)
    for gid in gids:
        g=e.groups[gid];value,h=witness(e,g)
        for t in g['targets']:
            r=e.catalog[t['feature_id']]
            if r['historical']:
                assert np.array_equal(value[t['slot']].view(np.uint32),e.raw[t['feature_id']].view(np.uint32))
                assert h==parentw[oldrecords[r['text']]['source_group']]
            else:e.raw[t['feature_id']]=value[t['slot']]
        witnesses.append(dict(group_id=gid,all_rows_sha256=h,repeated_exact=True))
        work['batches']+=2;work['sequences']+=8;work['padded_tokens']+=8*g['length']
    assert np.isfinite(e.raw).all()
    save_npy(OUT/'EVAL-FEATURES.npy',e.raw);jsonl(OUT/'ENCODER-WITNESSES.jsonl',witnesses);jsonl(OUT/'CACHE-IDENTITIES.jsonl',identities)
    files=['EVAL-FEATURES.npy','ENCODER-WITNESSES.jsonl','CACHE-IDENTITIES.jsonl']
    write(OUT/'EXTRACTION.json',dict(status='PASS',known_exact_reused_features=known,new_features=len(e.catalog)-known,
        independent_repeat_source_groups=len(gids),actual_encoder_work=work,environment=e.environment,
        seconds=time.perf_counter()-started,files={n:sha(OUT/n) for n in files},EVAL_oracle_opened=False,protected_evaluation_opened=False))
    print('FF49_FEATURES_COMMITTED',known,'reused',len(e.catalog)-known,'new','witness groups',len(gids),flush=True)

def sha_cached():
    # One immutable file identity, not per-packet disk I/O.
    if not hasattr(sha_cached,'value'):sha_cached.value=sha(UB48/'EVAL-FEATURES.npy')
    return sha_cached.value

if __name__=='__main__':main()
