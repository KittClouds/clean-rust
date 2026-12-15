"""Fresh-process replay of the committed D08-B prediction stream."""
from __future__ import annotations

import os
os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
                  TOKENIZERS_PARALLELISM='false', CUDA_VISIBLE_DEVICES='')

import sys
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
SSA = HERE.parent
for path in (HERE, SSA, SSA / 'ssa-d03', SSA / 'ssa-d05'):
    if str(path) not in sys.path:
        sys.path.insert(0, str(path))

import torch
from common import jsonl, lines, read, sha, write
from run_d08b import OUT, _verify_freeze, build_predictions


def main() -> None:
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    _verify_freeze()
    commitment = read(OUT / 'PREDICTION-COMMITMENT.json')
    if sha(OUT / 'PREDICTIONS.jsonl') != commitment['predictions_sha256']:
        raise ValueError('D08B_COMMITTED_PREDICTION_HASH')
    original = list(lines(OUT / 'PREDICTIONS.jsonl'))
    replayed = build_predictions()
    if len(original) != len(replayed) or original != replayed:
        raise ValueError('D08B_PREDICTION_REPLAY_MISMATCH')
    replay_path = OUT / 'PREDICTIONS-REPLAY.jsonl'
    jsonl(replay_path, replayed)
    write(OUT / 'REPLAY.json', {
        'status': 'PASS_FRESH_PROCESS_EXACT',
        'parent_pid': None,
        'replay_pid': os.getpid(),
        'prediction_rows': len(replayed),
        'original_sha256': sha(OUT / 'PREDICTIONS.jsonl'),
        'replay_sha256': sha(replay_path),
        'exact_record_equality': True,
        'target_files_opened': False,
        'pre_fit_freeze_sha256': sha(OUT / 'PRE-FIT-FREEZE.json')})
    print(f'fresh-process exact replay passed for {len(replayed)} prediction records')


if __name__ == '__main__':
    main()
