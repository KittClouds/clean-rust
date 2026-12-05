"""Verify whether the proposed D08 antisymmetric readout is already D07's decoder."""
from __future__ import annotations

import hashlib
import json
import os
import sys
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1',
                  CUDA_VISIBLE_DEVICES='', TOKENIZERS_PARALLELISM='false')

HERE = Path(__file__).resolve().parent
ROOT = Path(r'C:\phoenix-target-overgraph\ssa-d07-two-axis-binding-20261018-v01')
OUT = Path(r'C:\phoenix-target-overgraph\ssa-d08-role-equivariance-preflight-20261018-v01')
EXPECTED_FINAL = 'f1d11c84b9bf0155e5668ef07e55a3fd881dcba2d36dd4110c182365b382540e'
EXPECTED_FEATURES = 'fb8829163c383f39592baf09bc1daa61441ffea86282f08cc4096c3621902fa5'

sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE.parent / 'ssa-d05'))

import torch
from readouts_d05 import new_model, pair_scores


def _sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def _verify_d07() -> tuple[dict, dict]:
    final_path = ROOT / 'FINAL-RECEIPT.json'
    if _sha(final_path) != EXPECTED_FINAL:
        raise ValueError('D08_D07_FINAL_RECEIPT_CHANGED')
    final = json.loads(final_path.read_text(encoding='utf-8'))
    for relative, expected in final['output_hashes'].items():
        path = ROOT / relative
        if not path.is_file() or _sha(path) != expected:
            raise ValueError('D08_D07_OUTPUT_HASH:' + relative)
    frozen = json.loads((ROOT / 'FROZEN-IMPLEMENTATION.json').read_text(encoding='utf-8'))
    if frozen['identity'] != 'SSA-D07-TWO-AXIS-BINDING-v01':
        raise ValueError('D08_D07_IDENTITY')
    feature_receipt = json.loads((ROOT / 'FEATURE-RECEIPT.json').read_text(encoding='utf-8'))
    if feature_receipt['sha256'] != EXPECTED_FEATURES:
        raise ValueError('D08_D07_FEATURE_LINEAGE')
    return final, frozen


def audit() -> dict:
    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    if torch.cuda.is_initialized():
        raise ValueError('D08_UNEXPECTED_CUDA_INITIALIZATION')
    final, frozen = _verify_d07()
    feature_path = ROOT / 'FEATURES.pt'
    if _sha(feature_path) != EXPECTED_FEATURES:
        raise ValueError('D08_FEATURE_CACHE_HASH')
    cache = torch.load(feature_path, map_location='cpu', weights_only=True)
    x = cache['eval_x']
    if tuple(x.shape) != (512, 2, 640):
        raise ValueError('D08_FEATURE_ABI:' + str(tuple(x.shape)))
    fit_results = json.loads((ROOT / 'FIT-RESULTS.json').read_text(encoding='utf-8'))
    rows = []
    for fit in fit_results['fits']:
        if fit['arm'] != 'high_diversity':
            continue
        checkpoint_path = ROOT / fit['selected_checkpoint']
        if _sha(checkpoint_path) != fit['selected_checkpoint_sha256']:
            raise ValueError('D08_CHECKPOINT_HASH:' + fit['fit_id'])
        checkpoint = torch.load(checkpoint_path, map_location='cpu', weights_only=True)
        if checkpoint['seed'] != fit['seed'] or checkpoint['update'] != 64:
            raise ValueError('D08_CHECKPOINT_CONTRACT:' + fit['fit_id'])
        model = new_model(fit['seed'])
        model.load_state_dict(checkpoint['state_dict'], strict=True)
        model.eval().requires_grad_(False)
        with torch.no_grad():
            logits = pair_scores(model, x)
            margin = logits[:, 0] - logits[:, 1]
            antisymmetric_centered = torch.stack((margin / 2, -margin / 2), dim=1)
            swapped_logits = pair_scores(model, x.flip(1))
            base_decisions = logits.argmax(dim=1)
            antisym_decisions = antisymmetric_centered.argmax(dim=1)
            swapped_decisions = swapped_logits.argmax(dim=1)
            ties = logits[:, 0] == logits[:, 1]
            row = {
                'fit_id': fit['fit_id'],
                'checkpoint_sha256': fit['selected_checkpoint_sha256'],
                'evaluation_rows': int(x.shape[0]),
                'antisymmetric_centered_decisions_equal': int((base_decisions == antisym_decisions).sum()),
                'antisymmetric_centered_softmax_max_abs_delta': float(
                    (logits.softmax(-1) - antisymmetric_centered.softmax(-1)).abs().max()),
                'candidate_swap_logits_exactly_exchange': bool(
                    torch.equal(swapped_logits, logits.flip(1))),
                'exact_tie_rows': int(ties.sum()),
                'candidate_swap_decisions_complement': int(
                    (swapped_decisions[~ties] == 1 - base_decisions[~ties]).sum()),
                'non_tie_rows': int((~ties).sum()),
            }
        if row['antisymmetric_centered_decisions_equal'] != 512:
            raise ValueError('D08_DECISION_IDENTITY:' + fit['fit_id'])
        if row['antisymmetric_centered_softmax_max_abs_delta'] != 0.0:
            raise ValueError('D08_SOFTMAX_IDENTITY:' + fit['fit_id'])
        if not row['candidate_swap_logits_exactly_exchange']:
            raise ValueError('D08_SWAP_LOGITS:' + fit['fit_id'])
        if row['candidate_swap_decisions_complement'] != row['non_tie_rows']:
            raise ValueError('D08_SWAP_DECISIONS:' + fit['fit_id'])
        rows.append(row)
    if len(rows) != 2:
        raise ValueError('D08_MODEL_SUPPORT')
    return {
        'identity': 'SSA-D08-ROLE-EQUIVARIANCE-PREFLIGHT-v01',
        'status': 'PROPOSED_STRUCTURAL_TREATMENT_IS_ALREADY_PRESENT',
        'd07_identity': frozen['identity'],
        'd07_final_receipt_sha256': EXPECTED_FINAL,
        'd07_feature_cache_sha256': EXPECTED_FEATURES,
        'd07_listed_output_count': len(final['output_hashes']),
        'cuda_initialized': bool(torch.cuda.is_initialized()),
        'models': rows,
        'conclusion': (
            'For this shared scalar ordered-pair scorer, [s(a,b),s(b,a)] and '
            '[(s(a,b)-s(b,a))/2,(s(b,a)-s(a,b))/2] have identical softmax '
            'probabilities and decisions. Candidate-order exchange already swaps '
            'the two existing logits. The proposed D08 Arm B is therefore not a '
            'new representational treatment.'
        ),
        'no_fit_or_new_panel': True,
        'qualification_or_protected_material_accessed': False,
    }


def main() -> None:
    receipt = audit()
    OUT.mkdir(parents=True, exist_ok=True)
    output = OUT / 'PREFLIGHT-RESULTS.json'
    if output.exists():
        raise FileExistsError('D08_PREFLIGHT_OUTPUT_EXISTS:' + str(output))
    output.write_text(json.dumps(receipt, indent=2, sort_keys=True) + '\n',
                      encoding='utf-8', newline='\n')
    receipt['receipt_sha256'] = _sha(output)
    print(json.dumps(receipt, indent=2, sort_keys=True))


if __name__ == '__main__':
    main()
