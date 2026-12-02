"""Prospective acquisition contract; no model fitting or DEV scoring."""
from common import *
lock()
sources={p.name:sha(p) for p in HERE.glob('*.py') if p.name in
    ('common.py','data.py','model.py','acquisition.py','losses.py','assemble.py','fit.py','freeze_fit.py')}
receipt(OUT/'FIT-SPECIFICATION-v01.json',{
    'sources':sources,'release_seal_sha256':sha(BANK/'RELEASE-SEAL-v03.json'),
    'target_map_sha256':sha(OUT/'TARGET-MAP.json'),
    'TRAIN_census_sha256':sha(OUT/'SEMANTIC-AND-CONTEXT-AUDIT.json'),
    'substrate_revision':REVISION,'frozen_backbone':True,'old_E_reused':False,
    'families':['linear','tiny','unary','cross','main'],
    'epochs':{k:24 for k in ('linear','tiny','unary','cross','main')},
    'main_schedules':['curriculum','mixed'],'seed':0,'optimizer':'AdamW',
    'learning_rate':3e-4,'weight_decay':.01,'gradient_clip':1.,
    'endpoint':'fixed final epoch, DEV reporting only',
    'optimizer_batch':'8 complete seed families; roots normalized within eligible family, both renderings averaged',
    'dataset_normalization':'none; learned per-vector LayerNorm only; vocabularies TRAIN public fields only',
    'curriculum':{'1-4':['effects'],'5-8':['effects','goal'],
        '9-16':['effects','goal','numeric'],'17-20':['effects','goal','numeric','ordering'],
        '21-24':['effects','goal','numeric','ordering']},
    'mixed':'all heads throughout, identical total root exposures',
    'losses':{'effects':'balanced positive/negative BCE separately per root and each of four fields',
        'goal':'three independent BCE outputs',
        'reach':'dead_end / policy-unreachable / terminal BCE',
        'regression':'finite-only smooth L1, scales 8/24/24 from TRAIN ranges',
        'classification':'finite-only CE, distance 0..8, costs 0..24',
        'ordinal':'finite-only squared cumulative probability error',
        'ordering':'root-average softplus over certified strictly distance-ordered legal pairs, unary inference head'},
    'head_loss_weights':'1 each; no selected-ID training; partial/unavailable and illegal successor targets masked',
    'effect_targets':['actual_facts_added','actual_facts_removed','effects_add','effects_remove'],
    'no_composite_capability_score':True,'protected_evaluation_opened':False,
    'scientific_fit_started':False})
print('FIT CONTRACT FROZEN',flush=True)
