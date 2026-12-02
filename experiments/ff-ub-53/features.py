"""Exact parent feature reuse and repeated canonical-R feature extraction."""
import time
import numpy as np
from common import *
from engine import Engine


def witness(engine, group):
    first = engine.batch(group)
    second = engine.batch(group)
    assert np.array_equal(first.view(np.uint32), second.view(np.uint32)), 'ENCODER_REPEAT_MISMATCH'
    return first, hashlib.sha256(first.tobytes()).hexdigest()


def context():
    parent_manifest = sha(UB51 / 'RUN-MANIFEST.json')
    return dict(revision=REVISION, encoder_artifacts=canonical_sha(read(BASE / 'EXTRACTION.json')['model_files']),
        head=sha(OUT / 'MOVING-head.pt'), scaler=sha(OUT / 'SELECTOR-SCALER.npz'),
        extractor=sha(HERE / 'engine.py'), parent_manifest=parent_manifest,
        parent_features=sha(UB51 / 'EVAL-FEATURES.npy'), precision='FP32_TF32_OFF')


def cache_key(record, group, ctx):
    return canonical_sha(dict(context=ctx, text=record['text'], origin=record['origin'],
                              source_batch=group['identity'], source_slot=record['source_slot']))


def main():
    check_freeze()
    started = time.perf_counter()
    engine = Engine()
    parent_raw = np.load(UB51 / 'EVAL-FEATURES.npy', mmap_mode='r')
    cache_context = context()
    raw = np.empty((len(engine.catalog), 1536), np.float32)
    cache, known = [], 0
    for record in engine.catalog:
        if not record['historical']:
            continue
        raw[record['feature_id']] = parent_raw[record['parent_feature_id']]
        known += 1
        cache.append(dict(feature_id=record['feature_id'], origin='FF51',
                          parent_feature_id=record['parent_feature_id'],
                          cache_identity=cache_key(record, engine.groups[record['source_group']], cache_context)))
    sample = read(OUT / 'REPLAY-SAMPLE.json')['group_ids']
    witnesses, cost = [], dict(batches=0, sequences=0, padded_tokens=0)
    for index, group_id in enumerate(sample):
        group = engine.groups[group_id]
        value, digest = witness(engine, group)
        for target in group['targets']:
            record = engine.catalog[target['feature_id']]
            if group['provenance'] == 'PARENT_R':
                parent_record = record
                assert np.array_equal(value[target['slot']].view(np.uint32),
                                      parent_raw[parent_record['parent_feature_id']].view(np.uint32))
            else:
                raw[target['feature_id']] = value[target['slot']]
        witnesses.append(dict(group_id=group_id, rows_sha256=digest, repeated_exact=True,
                              provenance=group['provenance']))
        cost['batches'] += 2
        cost['sequences'] += 8
        cost['padded_tokens'] += 8 * group['length']
        if index % 200 == 0:
            print('FF53_SOURCE_GROUP', index, '/', len(sample), flush=True)
    assert np.isfinite(raw).all()
    save_npy(OUT / 'EVAL-FEATURES.npy', raw)
    jsonl(OUT / 'CACHE-IDENTITIES.jsonl', cache)
    jsonl(OUT / 'ENCODER-WITNESSES.jsonl', witnesses)
    names = ('EVAL-FEATURES.npy', 'CACHE-IDENTITIES.jsonl', 'ENCODER-WITNESSES.jsonl')
    write(OUT / 'EXTRACTION.json', dict(status='PASS', known_exact_reused_features=known,
        new_features=len(engine.catalog) - known, source_groups_reencoded_twice=len(sample),
        actual_encoder_work=cost, environment=engine.environment,
        model_load_seconds=engine.load_seconds, seconds=time.perf_counter() - started,
        files={name: sha(OUT / name) for name in names}, oracle_opened=False,
        protected_evaluation_opened=False))
    print('FF53_FEATURES_COMMITTED', known, 'known', len(engine.catalog) - known, 'new', cost, flush=True)


if __name__ == '__main__':
    main()
