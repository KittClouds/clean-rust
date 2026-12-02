"""One-time conversion of the verified BANK-v3-expanded corpus into compact typed root records (TRAIN/DEV only).

Streams the packaged runtime loader (sha-verified shards, public model_inputs only + safe training targets). Keeps ONLY what
the world-representation campaign needs; teacher/diagnostic truth is never placed in the input side of a record.

record = {root, family, stage, split, inp: {...typed inputs...}, tgt: {...acquisition targets...}, same_structured: bool}
"""
import json
import pickle
import sys
import time
from pathlib import Path

BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')
sys.path.insert(0, str(BANK / 'source'))
sys.path.insert(0, str(BANK / 'source' / 'vendor'))
from loader import batches  # noqa: E402

CACHE = Path(__file__).resolve().parents[1] / 'cache'
STAGES = ['grounding', 'legality-single', 'legality-composed', 'effects', 'consequence', 'same-type-comparison', 'mixed', 'uncertainty',
          'integrated-acquisition', 'integration']
STRUCT_KEYS = ['actions', 'bindings', 'complete_slots', 'fact_queries', 'gates', 'goal', 'observed_relations', 'policy', 'scheduled_observations', 'tick', 'transition_actions']


def convert(b, stage, split):
    v0, v1 = b['views']
    same = all(v0[k] == v1[k] for k in STRUCT_KEYS)
    t = b['targets']
    inp = {k: v0[k] for k in STRUCT_KEYS}
    cands = []
    for c in t['candidates']:
        cands.append({'id': c['candidate_id'], 'legality': c['observable_legality'], 'permission': c['observable_permission'], 'authority': c['observable_authority'],
                      'clauses': [(p['clause_id'], p['observable_status']) for p in c['clauses']],
                      'legal_canonical': c['supervised_canonical'].get('legal')})
    return {'root': b['root_id'], 'family': b['family_id'], 'stage': stage, 'split': split, 'inp': inp, 'same_structured': same,
            'tgt': {'candidates': cands, 'fact_queries': [(tuple(q['query']), q['status']) for q in t['fact_query_targets']], 'disposition': t['disposition'],
                    'global': t['global']}}


def main():
    CACHE.mkdir(exist_ok=True)
    for split in ('TRAIN', 'DEV'):
        out, t0 = [], time.time()
        for stage in STAGES:
            n0 = len(out)
            for b in batches(split, stage):
                out.append(convert(b, stage, split))
            print(split, stage, len(out) - n0, f'{time.time() - t0:.0f}s', flush=True)
        with (CACHE / f'roots-{split}.pkl').open('wb') as f:
            pickle.dump(out, f, protocol=4)
        print(split, 'total', len(out), flush=True)


if __name__ == '__main__':
    main()
