"""Exact cumulative feature reuse and predeclared repeated R witnesses."""
import time
import numpy as np
from common import *
from engine import Engine

def witness(e,g):
    a=e.batch(g);b=e.batch(g)
    assert np.array_equal(a.view(np.uint32),b.view(np.uint32)),'ENCODER_REPEAT_MISMATCH'
    return a,hashlib.sha256(a.tobytes()).hexdigest()

def context():
    return dict(revision=REVISION,encoder_artifacts=canonical_sha(read(BASE/'EXTRACTION.json')['model_files']),
        head=sha(OUT/'MOVING-head.pt'),scaler=sha(OUT/'SELECTOR-SCALER.npz'),extractor=sha(HERE/'engine.py'),
        parent_manifests={origin:sha(root/'RUN-MANIFEST.json') for origin,root in PARENTS.items()},
        parent_feature_hashes={origin:sha(root/'EVAL-FEATURES.npy') for origin,root in PARENTS.items()},precision='FP32_TF32_OFF')

def cache_key(r,g,ctx):return canonical_sha(dict(ctx,text=r['text'],origin=r['origin'],source_batch=g['identity'],source_slot=r['source_slot']))

def main():
    check_freeze();e=Engine();started=time.perf_counter();ctx=context()
    raw={origin:np.load(root/'EVAL-FEATURES.npy',mmap_mode='r') for origin,root in PARENTS.items()}
    cats={origin:{r['text']:r for r in rows(root/'EVAL-CATALOG.jsonl')} for origin,root in PARENTS.items()}
    groups={origin:list(rows(root/'EVAL-SOURCE-BATCHES.jsonl')) for origin,root in PARENTS.items()}
    e.raw=np.empty((len(e.catalog),1536),np.float32);cache=[];known=0
    for r in e.catalog:
        if not r['historical']:continue
        origin=r['origin'];p=cats[origin][r['text']];g=e.groups[r['source_group']];old=groups[origin][p['source_group']]
        assert (g['identity'],g['payload'],g['length'],r['source_slot'])==(old['identity'],old['payload'],old['length'],p['source_slot'])
        e.raw[r['feature_id']]=raw[origin][r['parent_feature_id']];known+=1
        cache.append(dict(feature_id=r['feature_id'],origin=origin,parent_feature_id=r['parent_feature_id'],cache_identity=cache_key(r,g,ctx)))
    sample=read(OUT/'REPLAY-SAMPLE.json');ids=sorted(set(sample['known_R_group_ids']+sample['new_R_group_ids']))
    witnesses=[];cost=dict(batches=0,sequences=0,padded_tokens=0)
    for k,gid in enumerate(ids):
        g=e.groups[gid];value,h=witness(e,g)
        for t in g['targets']:
            r=e.catalog[t['feature_id']]
            if r['historical']:assert np.array_equal(value[t['slot']].view(np.uint32),e.raw[t['feature_id']].view(np.uint32))
            else:e.raw[t['feature_id']]=value[t['slot']]
        witnesses.append(dict(group_id=gid,all_rows_sha256=h,repeated_exact=True))
        cost['batches']+=2;cost['sequences']+=8;cost['padded_tokens']+=8*g['length']
        if k%200==0:print('ENCODER_WITNESS',k,'/',len(ids),flush=True)
    assert np.isfinite(e.raw).all()
    save_npy(OUT/'EVAL-FEATURES.npy',e.raw);jsonl(OUT/'CACHE-IDENTITIES.jsonl',cache);jsonl(OUT/'ENCODER-WITNESSES.jsonl',witnesses)
    names=['EVAL-FEATURES.npy','CACHE-IDENTITIES.jsonl','ENCODER-WITNESSES.jsonl']
    write(OUT/'EXTRACTION.json',dict(status='PASS',known_exact_reused_features=known,new_features=len(e.catalog)-known,
        source_groups_twice=len(ids),actual_encoder_work=cost,environment=e.environment,seconds=time.perf_counter()-started,
        files={n:sha(OUT/n) for n in names},EVAL_oracle_opened=False,protected_evaluation_opened=False))
    print('FF50_FEATURES_COMMITTED',known,'known',len(e.catalog)-known,'new',cost,flush=True)

if __name__=='__main__':main()
