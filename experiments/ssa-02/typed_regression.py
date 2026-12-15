"""Public typed BANK regression only; predecessor audit populations never read."""
import subprocess
import time
from pathlib import Path
from common import ANCESTOR, ENGINE, PACKAGE, lines, predecessor_member, read, sha, write

BANK = Path('C:/phoenix-data/banks/BANK-v4-20261003-v01')


def run(baseline_path, destination):
    baseline_path = Path(baseline_path)
    predecessor_member(baseline_path)
    baseline = read(baseline_path)
    root = PACKAGE / destination; root.mkdir(parents=True, exist_ok=False)
    engine_hash = sha(ENGINE)
    assert engine_hash == 'b8990d3b51ec4b2599d69c2ea926692c7aa1e2233def862f7d4af840e1ca4941'
    items = []
    for expected in baseline['items']:
        partition, lane = expected['partition'], expected['lane']
        directory = root / partition / lane; directory.mkdir(parents=True)
        inputs = BANK / 'corpus' / partition / lane / 'inputs.jsonl'
        output = directory / 'outputs.jsonl'
        started = time.perf_counter()
        result = subprocess.run([str(ENGINE), 'batch', str(inputs), str(output)], capture_output=True, text=True)
        receipt = dict(returncode=result.returncode, stdout=result.stdout, stderr=result.stderr,
                       seconds=time.perf_counter()-started, input_sha256=sha(inputs), engine_sha256=engine_hash)
        write(directory / 'RUN.json', receipt)
        assert result.returncode == 0, receipt
        count = sum(1 for _ in lines(output)); actual = sha(output)
        assert count == expected['views'] and actual == expected['sha256'], (partition, lane, count, actual)
        items.append(dict(partition=partition, lane=lane, views=count, sha256=actual, seconds=receipt['seconds']))
        print('TYPED_PASS', partition, lane, count, flush=True)
    assert sum(item['views'] for item in items) == 71680
    write(root / 'REGRESSION.json', dict(status='PASS', views=71680, items=items,
          predecessor_receipt_sha256=sha(baseline_path), engine_sha256=engine_hash,
          semantic_model_contact=False, protected_truth_contact=False, closed_SSA01_panel_contact=False,
          TRANSFER='Construction-exposed typed engineering regression, not untouched confirmation'))


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(); parser.add_argument('baseline'); parser.add_argument('destination')
    args = parser.parse_args(); run(args.baseline, args.destination)
