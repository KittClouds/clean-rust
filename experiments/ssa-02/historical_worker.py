"""R0 on newly authorized public inputs only; never writes the sealed ancestor.

Historical A1-seed-101 selected prospectively. Output remains Graph 0.1: later
comparison must explicitly restrict to its faithful common semantic fragment.
"""
import argparse
import hashlib
import json
import os
import sys
import time
from pathlib import Path


def run(inputs, destination):
    if 'ssa-01' in str(inputs).lower():
        raise ValueError('CLOSED_ANCESTOR_INPUT_CONTACT_FORBIDDEN')
    root = Path(destination)
    root.relative_to(Path('C:/phoenix-target-overgraph/ssa-02-20261011-v01'))
    root.mkdir(parents=True, exist_ok=False)
    predecessor = Path('C:/phoenix-target-overgraph/ssa-01-20261011-v01')
    sys.path.insert(0, str(predecessor / 'final-source'))
    from common import MODEL, sha, write, lines, jsonl
    from structured import GraphHead, token_record, decode
    from semantic import validate_input
    os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false')
    started = time.perf_counter()
    import torch
    from transformers import AutoModelForMaskedLM, AutoTokenizer
    torch.set_num_threads(4); torch.use_deterministic_algorithms(True)
    checkpoint = predecessor / 'matched-cpu-v01/A1-seed-101/HEAD.pt'
    seal = json.loads((predecessor / 'SEALED.json').read_text(encoding='utf-8'))
    expected = next(m for m in seal['members'] if m['path'].replace('\\', '/') == checkpoint.relative_to(predecessor).as_posix())
    assert checkpoint.stat().st_size == expected['bytes'] and sha(checkpoint) == expected['sha256']
    rows = list(lines(inputs))
    for row in rows: validate_input(row)
    tokenizer = AutoTokenizer.from_pretrained(MODEL, local_files_only=True, trust_remote_code=True)
    wrapper, info = AutoModelForMaskedLM.from_pretrained(MODEL, local_files_only=True, trust_remote_code=True,
        attn_implementation='eager', dtype=torch.float32, output_loading_info=True)
    assert not info['missing_keys'] and not info['unexpected_keys'] and not info['mismatched_keys'], info
    backbone = wrapper.lfm2.eval().requires_grad_(False)
    head = GraphHead(); head.load_state_dict(torch.load(checkpoint, weights_only=True, map_location='cpu')); head.eval()
    predictions = []
    for row in rows:
        record = token_record(tokenizer, row)
        with torch.no_grad():
            hidden = backbone(**{k: torch.tensor([v]) for k, v in record['encoded'].items()}, use_cache=False).last_hidden_state[0]
            predictions.append(decode(head, hidden, record))
    jsonl(root / 'PREDICTIONS.jsonl', predictions)
    write(root / 'RECEIPT.json', dict(status='PASS', historical_route='A1-seed-101', rows=len(rows),
        input_sha256=sha(inputs), checkpoint_sha256=sha(checkpoint), output_sha256=sha(root / 'PREDICTIONS.jsonl'),
        seconds=time.perf_counter()-started, references_loaded=False, predecessor_mutated=False,
        closed_qualification_contact=False, Graph01_cannot_express_full_Graph02=True, execution_authorized=False))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(); parser.add_argument('inputs', type=Path); parser.add_argument('destination')
    args = parser.parse_args(); run(args.inputs, args.destination)
