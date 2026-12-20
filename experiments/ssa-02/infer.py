"""Input-only isolated semantic proposals. No scoring or reference loader."""
import argparse
import os
import time
from pathlib import Path
from common import MODEL, PACKAGE, SOURCE, jsonl, lines, read, sha, write


def run(inputs, checkpoint, arm, destination):
    root = PACKAGE / destination; root.mkdir(parents=True, exist_ok=False)
    os.environ.update(HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', TOKENIZERS_PARALLELISM='false')
    started = time.perf_counter()
    import torch
    import transformers
    from transformers import AutoModelForMaskedLM, AutoTokenizer
    from readout import Readout, token_record, decode, unresolved_graph
    from graph import validate_input
    torch.set_num_threads(4); torch.use_deterministic_algorithms(True)
    rows = list(lines(inputs)); assert len({r['id'] for r in rows}) == len(rows)
    for row in rows: validate_input(row)
    tokenizer = AutoTokenizer.from_pretrained(MODEL, trust_remote_code=True, local_files_only=True)
    head = Readout(arm)
    head.load_state_dict(torch.load(checkpoint / 'HEAD.pt', weights_only=True, map_location='cpu'), strict=True); head.eval()
    wrapper, info = AutoModelForMaskedLM.from_pretrained(MODEL, trust_remote_code=True, local_files_only=True,
        dtype=torch.float32, attn_implementation='eager', output_loading_info=True)
    assert not info['missing_keys'] and not info['unexpected_keys'] and not info['mismatched_keys'], info
    backbone = wrapper.lfm2.eval().requires_grad_(False)
    predictions = []; failures = []; tokens = 0
    for row in rows:
        try:
            record = token_record(tokenizer, row)
        except ValueError as error:
            if str(error) != 'OVERLENGTH_NO_TRUNCATION': raise
            predictions.append(unresolved_graph(row, 'OVER_CAPACITY'))
            failures.append(dict(id=row['id'], error=str(error))); continue
        tokens += len(record['offsets'])
        with torch.no_grad():
            encoded = {k: torch.tensor([v]) for k, v in record['encoded'].items()}
            hidden = backbone(**encoded, use_cache=False).last_hidden_state[0]
            predictions.append(decode(head, hidden, record))
    jsonl(root / 'PREDICTIONS.jsonl', predictions)
    write(root / 'PREDICTION-COMMIT.json', dict(status='COMMITTED', arm=arm, ordered_ids=[r['id'] for r in rows],
          rows=len(rows), tokens=tokens, failures=failures, input_sha256=sha(inputs),
          output_sha256=sha(root / 'PREDICTIONS.jsonl'), checkpoint_sha256=sha(checkpoint / 'HEAD.pt'),
          source_sha256={p.name: sha(p) for p in SOURCE.glob('*.py')},
          references_loaded=False, action_context_encoded=False, execution_authorized=False,
          device='cpu', GPU_used=False, seconds=time.perf_counter()-started,
          runtime=dict(torch=torch.__version__, transformers=transformers.__version__)))
    print('INPUT_ONLY_COMMIT', arm, len(rows), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(); parser.add_argument('inputs', type=Path); parser.add_argument('checkpoint', type=Path)
    parser.add_argument('arm', choices=['R1', 'R2']); parser.add_argument('destination')
    args = parser.parse_args(); run(args.inputs, args.checkpoint, args.arm, args.destination)
