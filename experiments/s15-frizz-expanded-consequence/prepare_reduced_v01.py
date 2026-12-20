"""Freeze adaptive two-arm contract using only sealed TRAIN targets/metadata."""
from collections import Counter, defaultdict
from datetime import datetime, timezone
from reduced_rules_v01 import *

SOURCE_NAMES = ('reduced_rules_v01.py', 'prepare_reduced_v01.py', 'reduced_fit_v01.py',
                'run_reduced_v01.py', 'test_reduced_campaign.py')


def main():
    torch.set_num_threads(4)
    shift = guard_shift()
    boundary = read(OUT / 'CURRENT-FIT-24-INDEPENDENT-RECHECK-v01.json')
    if boundary['status'] != 'PASS' or boundary['completed_epoch_triples'] != 24:
        raise ValueError('verified original epoch-24 boundary required')
    if REDUCED.exists():
        raise ValueError('preserve prepared reduced identity; do not overwrite')
    from test_reduced_campaign import run_controls
    controls = run_controls()
    families, roots, bindings = {}, set(), {}
    counts, numeric, supports = defaultdict(Counter), defaultdict(Counter), defaultdict(Counter)
    count = 0
    for path in sorted((CACHE / 'TRAIN-targets').glob('*.pt')):
        if int(path.stem) != count:
            raise ValueError('noncontiguous sealed TRAIN target index')
        rows = load(path)
        bindings[path.name] = sha(path)
        for target in rows:
            root, family, t = target['root_id'], target['family_id'], target['teachers']
            if root in roots:
                raise ValueError('duplicate TRAIN root')
            roots.add(root)
            families[family] = families.get(family, 0) + 1
            population = role(family)
            populations = [population] + (['fit_probe'] if family_bucket(family) == 1 else [])
            for key in populations:
                counts[key]['roots'] += 1
                counts[key]['candidates'] += len(target['candidate_ids'])
                legal = t['legal_successor_mask']
                counts[key]['eligible_roots'] += int(legal.any())
                counts[key]['legal_candidates'] += int(legal.sum())
                for k, name in enumerate(('distance', 'environment_cost', 'policy_cost')):
                    finite = legal & t['numeric_mask'][:, k]
                    if finite.any():
                        supports[key][name + '/finite_roots'] += 1
                        for value, amount in zip(*torch.unique(t['numeric'][finite, k], return_counts=True)):
                            numeric[key][name + '/' + str(int(value))] += int(amount)
                    supports[key][name + '/null_candidates'] += int((legal & ~finite).sum())
                for head in ('goal', 'reach'):
                    for k in range(3):
                        for label in (0, 1):
                            supports[key][head + '/' + str(k) + '/class-' + str(label) + '/roots'] += int((t[head][legal, k] == label).any())
            count += 1
        if count % 3200 == 0:
            print('REDUCED TRAIN SPLIT CENSUS', count, flush=True)
    if count != 42000 or len(families) != 21000 or any(n != 2 for n in families.values()):
        raise ValueError('TRAIN root/family census mismatch')
    cache_bindings = {path.name: read(path.with_suffix('.json'))['sha256']
                      for path in sorted((CACHE / 'TRAIN').glob('*.pt'))}
    if set(cache_bindings) != set(bindings):
        raise ValueError('sealed extraction and target chunk inventory mismatch')
    split = {'status': 'PASS_TRAIN_ONLY', 'rule': 'SHA256(domain + family UTF8) modulo 20',
             'domain': 'FRIZZ_REDUCED_TRAIN_SPLIT_V01\u0000',
             'TRAIN_val_bucket': 0, 'fit_probe_bucket': 1,
             'fit_families': sorted(f for f in families if role(f) == 'fit'),
             'TRAIN_val_families': sorted(f for f in families if role(f) == 'TRAIN_val'),
             'fit_probe_families': sorted(f for f in families if family_bucket(f) == 1),
             'counts': dict(counts), 'target_chunk_bindings': bindings,
             'cache_chunk_bindings': cache_bindings,
             'numeric_class_supports': dict(numeric), 'root_class_supports': dict(supports),
             'siblings_and_renderings_grouped': True, 'DEV_contact': False,
             'protected_evaluation_opened': False}
    guard_cache_headers(split)
    if min(counts[key]['eligible_roots'] for key in ('fit_probe', 'TRAIN_val')) < 400:
        raise ValueError('inadequate TRAIN-fit/holdout population; freeze a versioned split repair')
    REDUCED.mkdir()
    receipt(REDUCED / 'PREPARATION-CONTROLS.json', controls)
    receipt(SPLIT, split)
    inputs = {name: sha(OUT / name) for name in (
        'FIT-SPECIFICATION-v01.json', 'FIT-EXECUTION-REPAIR-v03.json',
        'MASKED-DATASET-READY.json', 'extraction-complete.json',
        'PUBLIC-TRAIN-VOCABULARY.json', 'TARGET-MAP.json',
        'CAMPAIGN-SUPERSESSION-v01.json')}
    receipt(CONTRACT, {'status': 'FROZEN_TRAIN_ONLY_ADAPTIVE_TWO_ARM_CONTRACT',
        'observed_utc': datetime.now(timezone.utc).isoformat(),
        'sources': {name: sha(HERE / name) for name in SOURCE_NAMES}, 'inputs': inputs,
        'current_fit_recheck_sha256': sha(OUT / 'CURRENT-FIT-24-INDEPENDENT-RECHECK-v01.json'),
        'TRAIN_split_sha256': sha(SPLIT), 'arms': ['tiny', 'main'], 'seed': 0,
        'architectures': {'tiny': 'Qualified Acquisition tiny: cached candidate+goal+global, 128 GELU 128',
                          'main': 'Qualified Acquisition main: two width-128 four-head typed candidate/world cross-attention blocks'},
        'substrate_revision': REVISION, 'frozen_backbone': True, 'old_E_reused': False,
        'ABI': 'Unchanged qualified expanded-bank candidate/global/goal/world/fact/entity/argument caches',
        'active_heads': list(ACTIVE), 'ordering_loss': False, 'selected_ID_loss': False,
        'utility_head': 'Untrained legacy head frozen; reported unary score is negative predicted distance regression',
        'optimizer': 'AdamW', 'learning_rate': 3e-4, 'weight_decay': .01,
        'gradient_clip': 1., 'cpu_threads': 4, 'TF32': False,
        'normalization': 'No fitted global normalization; existing learned LayerNorm only',
        'training_unit': 'Eight complete seed families; eligible siblings root-normalized; both renderings averaged',
        'loss_weights': 'Existing planned consequence losses, one each, excluding ordering',
        'target_semantics': 'Existing exact masks; null numeric never zero; four effects, native goal BOOLs, reachability, distance/environment/policy cost',
        'scheduler': RULES,
        'scheduler_population': 'Fixed TRAIN fit-probe and disjoint family-held-out TRAIN-val; mean per-view task losses, equal eligible-family weighting',
        'fit_probe_is_training_data': True, 'TRAIN_val_never_updates_weights': True,
        'evaluation_endpoint': 'Last fixed four-epoch boundary chosen by declared TRAIN-only adequacy; no best checkpoint',
        'DEV_is_reporting_only': True, 'protected_evaluation_opened': False,
        'no_composite_capability_score': True, 'legacy_linear_not_matched_dose_or_heldout': True,
        'deferred': ['oracle substitutions', 'reverse ablations', 'full downstream decision/readiness campaign'],
        'scientific_fit_started': False})
    print('REDUCED CONTRACT FROZEN', canonical(dict(counts)), flush=True)


if __name__ == '__main__':
    main()
