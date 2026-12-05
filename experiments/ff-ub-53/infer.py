"""Frozen R/Q/N score collection and uncorrected execution before oracle scoring."""
import time
import numpy as np
import torch
from common import *
from engine import Engine
from runtime import executor


POLICIES = ('R', 'Q', 'N')


def load_populations():
    populations = {'FRESH': list(rows(OUT / 'PUBLIC.jsonl'))}
    for row in rows(OUT / 'REGRESSION-PUBLIC.jsonl'):
        populations.setdefault(row['domain'], []).append(row)
    return populations


def rollout_records(states, menus, populations):
    proofs = []
    for domain, population in populations.items():
        surfaces = sorted({menu['surface'] for menu in menus if menu['domain'] == domain})
        for surface in surfaces:
            for condition in CONDITIONS:
                for row in population:
                    for policy in POLICIES:
                        def select(current, _row=row, _domain=domain, _surface=surface,
                                   _condition=condition, _policy=policy):
                            request = states[(_domain, _row['case_id'], _surface, _condition, current)]
                            return request['choices'][_policy]
                        result = executor().execute(row, select)
                        assert executor().verify_proof(row, result)
                        proofs.append(dict(domain=domain, case_id=row['case_id'], family_id=row['family_id'],
                                           surface=surface, condition=condition, policy=policy, **result))
        print('FF53_PROOFS', domain, len(population), flush=True)
    return proofs


def main():
    check_freeze()
    for name, digest in read(OUT / 'EXTRACTION.json')['files'].items():
        assert sha(OUT / name) == digest
    engine = Engine()
    engine.raw = np.load(OUT / 'EVAL-FEATURES.npy', mmap_mode='r')
    menus = list(rows(OUT / 'REQUEST-MENUS.jsonl'))
    populations = load_populations()
    public = {domain: {row['case_id']: row for row in population}
              for domain, population in populations.items()}
    states, head_seconds = {}, 0.0
    torch.cuda.reset_peak_memory_stats()
    torch.cuda.synchronize()
    started = time.perf_counter()
    for index, menu in enumerate(menus):
        request = engine.evaluate_menu(menu)
        key = (menu['domain'], menu['case_id'], menu['surface'], menu['condition'], menu['current'])
        assert key not in states
        states[key] = request
        if index % 500 == 0:
            print('FF53_SCORE_MENU', index, '/', len(menus), flush=True)
    torch.cuda.synchronize()
    head_seconds += time.perf_counter() - started
    jsonl(OUT / 'REQUESTS.jsonl', states.values())
    proofs = rollout_records(states, menus, populations)
    jsonl(OUT / 'PROOFS.jsonl', proofs)
    write(OUT / 'INFERENCE-COST.json', dict(
        model_load_seconds=engine.load_seconds, menu_decisions=len(menus), policies=list(POLICIES),
        head_forwards=4 * len(menus), head_rows=64 * 4 * len(menus),
        encoder_work=read(OUT / 'EXTRACTION.json')['actual_encoder_work'],
        score_and_commit_seconds=head_seconds,
        cuda_peak_memory_bytes=int(torch.cuda.max_memory_allocated()),
        TF32=False, precision='FP32', oracle_opened=False, protected_evaluation_opened=False))
    files = ('REQUESTS.jsonl', 'PROOFS.jsonl', 'INFERENCE-COST.json', 'EVAL-FEATURES.npy',
             'EVAL-CATALOG.jsonl', 'REQUEST-MENUS.jsonl')
    commit = dict(status='ALL_R_Q_N_LOGITS_CHOICES_AND_TRACES_COMMITTED_BEFORE_ORACLE_SCORING',
                  files={name: sha(OUT / name) for name in files}, parent_manifest=UB51_MANIFEST,
                  training_updates=0, backbone_updates=0, threshold_search=False,
                  protected_evaluation_opened=False)
    write(OUT / 'PREDICTION-COMMIT.json', commit)
    ledger = HERE.parent / 'frozen-fabrique-exposure-ledger'
    write(ledger / (NAMESPACE + '-MODEL-CONTACT.json'), dict(experiment='FF-UB-53',
        commit_sha256=sha(OUT / 'PREDICTION-COMMIT.json'), policies=list(POLICIES), fitting=False,
        calibration=False, protected_evaluation='CLOSED'))
    print('FF53_PREDICTIONS_COMMITTED', len(states), len(proofs), flush=True)


if __name__ == '__main__':
    main()
