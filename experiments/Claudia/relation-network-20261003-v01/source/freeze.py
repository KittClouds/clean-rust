"""Freeze the experiment contract BEFORE any DEV scoring (create-only SPECIFICATION.json)."""
from common import OUT, RELEASE_IDENTITY, SOURCE, receipt, read, sha

CODE = ['common.py', 'data.py', 'model.py', 'pairs.py', 'tournament.py', 'metrics.py', 'train.py', 'support.py', 'overfit_check.py', 'score.py', 'compare.py',
        'qualify.py', 'replay.py', 'seal.py', 'verify_inputs.py', 'freeze.py', 'dose_diagnostic.py', 'test_model.py', 'test_pairs.py', 'test_tournament.py']


def main():
    receipt(OUT / 'SPECIFICATION.json', {
        'status': 'FROZEN_BEFORE_DEV_SCORING',
        'question': 'Does an explicit antisymmetric candidate-vs-candidate relation function recover within-type preference that unary scoring cannot?',
        'release_identity': RELEASE_IDENTITY,
        'input_identity_sha256': sha(OUT / 'INPUT-IDENTITY.json'),
        'pair_support_sha256': sha(OUT / 'PAIR-SUPPORT.json'),
        'overfit_check_sha256': sha(OUT / 'OVERFIT-CHECK.json'),
        'source_hashes': {n: sha(SOURCE / n) for n in CODE + ['SPECIFICATION.md']},
        'arms': {'unary_bt': 'u_i = f(P(x_i)); r_ij = u_i - u_j; head 96->297->192->1; 145,450 parameters',
                 'relation_net': 'h = P(x); r_ij = phi([hi;hj;hi-hj;hi*hj]) - phi([hj;hi;hj-hi;hj*hi]); phi 384->192->64->1; 145,569 parameters (primary)'},
        'candidate_projection': '365 -> 128 -> GELU -> 96, identical initial weights in both arms',
        'population': 'endpoint-eligible roots only: TRAIN 1,333, DEV 333',
        'strata': {'S1': 'selected > same-type legal-other, all pairs, weight 1.00', 'S2': 'selected > legal-other, all pairs, weight 0.50',
                   'S3': 'legal-other > illegal, <= 8 pairs/root, weight 0.25', 'S4': 'selected > illegal, <= 8 pairs/root, weight 0.25',
                   'sampling': 'numpy default_rng([seed, epoch, root]); identical tables for both arms'},
        'loss': 'pairwise logistic; root-mean within stratum, mean over roots having the stratum, frozen weighted sum',
        'tournament': {'primary': 'mean relation (Borda); within-type = gold-type-ONLY tournament', 'secondary': ['full-universe then restrict', 'Copeland win fraction, ties by Borda']},
        'training': {'seed': 0, 'epochs': 12, 'optimizer': 'AdamW', 'lr': 3e-4, 'weight_decay': 0.01, 'grad_clip': 1.0, 'schedule': 'cosine to 0, per step, no warmup',
                     'root_batch': 32, 'precision': 'FP32', 'primary_endpoint': 'epoch 12 (CPU/FP32)', 'checkpoint_selection': 'none'},
        'expected_denominators': {'TRAIN_eligible': 1333, 'DEV_eligible': 333, 'S1_DEV_roots': 134, 'S1_DEV_pairs': 185, 'S1_TRAIN_roots': 556, 'S1_TRAIN_pairs': 714},
        'survival_rule': {'ranking_route': 'gold-type top1 delta >= +0.05 with paired 95% lower bound > 0, OR gold-type MRR delta >= +0.03 with lower bound > 0',
                          'guard': 'unrestricted selected top1 delta >= -0.02 (point estimate)',
                          'mechanism': 'S1 root-mean pair accuracy delta >= +0.10 with positive paired 95% lower bound',
                          'SURVIVES': 'route AND guard AND mechanism', 'RANKING_IMPROVED_MECHANISM_NOT_SUPPORTED': 'route AND guard, mechanism not met',
                          'otherwise': 'DOES_NOT_SURVIVE; seal without widening', 'confirmation': 'seeds 1 and 2 under this frozen design only if SURVIVES'},
        'bootstrap': {'unit': 'canonical root', 'repetitions': 2000, 'seed': 20261003},
        'secondary_diagnostic': {'script': 'dose_diagnostic.py', 'dose': {'lr': 3e-3, 'epochs': 60}, 'status': 'pre-declared; run regardless of the primary result; outside the survival rule'},
        'not_included': ['self-attention', 'cross-attention', 'recurrence', 'LoRA', 'legality head', 'Plackett-Luce', 'set-cardinality head', 'graph machinery',
                         'gold legality / selected / optimal ID / transition distance / simulator state / candidate order as inputs'],
        'evaluation_opened': False, 'protected_opened': False})
    print('FROZEN')


if __name__ == '__main__':
    main()
