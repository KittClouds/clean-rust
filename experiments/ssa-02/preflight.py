"""Local corpus/tests/performance receipts. No backbone or closed panel contact."""
import subprocess
import sys
import time
from collections import Counter
from common import ANCESTOR, ENGINE, PACKAGE, SOURCE, lines, predecessor_member, read, sha, write
from graph import validate


def run():
    directory = PACKAGE / 'development-v01'
    manifest = read(directory / 'MANIFEST.json')
    for name, expected in manifest['files'].items():
        assert sha(directory / name) == expected, name
    rows = list(lines(directory / 'INPUTS.jsonl')); refs = list(lines(directory / 'REFERENCES.jsonl'))
    split = read(directory / 'SPLIT.json')
    assert len(rows) == len(refs) == manifest['rows']
    assert len({r['id'] for r in rows}) == len(rows)
    assert {r['family'] for r in rows if split[r['id']] == 'TRAIN_FIT'}.isdisjoint(
        {r['family'] for r in rows if split[r['id']] == 'TRAIN_VAL'})
    for row, graph in zip(rows, refs):
        assert row['id'] == graph['input_id']
        validate(row, graph)
    begin = time.perf_counter(); iterations = 20
    for _ in range(iterations):
        for row, graph in zip(rows, refs):
            validate(row, graph)
    elapsed = time.perf_counter()-begin
    test = subprocess.run([sys.executable, '-B', '-m', 'unittest', 'discover', '-s', str(SOURCE),
                           '-p', 'test_*.py', '-v'], capture_output=True, text=True)
    assert test.returncode == 0, test.stderr
    ancestry = []
    for name in ('semantic.py', 'structured.py', 'matched.py', 'score.py', 'projection.py'):
        frozen = ANCESTOR / 'final-source' / name
        ancestry.append(predecessor_member(frozen))
        assert sha(frozen) == sha(SOURCE.parent / 'ssa-01' / name), name
    engine_hash = sha(ENGINE)
    assert engine_hash == 'b8990d3b51ec4b2599d69c2ea926692c7aa1e2233def862f7d4af840e1ca4941'
    result = dict(status='PASS', tests_stdout=test.stdout, tests_stderr=test.stderr,
                  corpus_rows=len(rows), split_counts=dict(Counter(split.values())),
                  structural_validation_benchmark=dict(iterations=iterations, cases=len(rows)*iterations,
                      seconds=elapsed, microseconds_per_graph=elapsed*1e6/(len(rows)*iterations)),
                  benchmark_not_model_inference=True,
                  predecessor_seal_sha256=sha(ANCESTOR / 'SEALED.json'), verified_source_members=ancestry,
                  engine_sha256=engine_hash, engine_unchanged=True,
                  source_sha256={p.name: sha(p) for p in SOURCE.iterdir() if p.is_file()},
                  model_fits=0, backbone_inference_calls=0, GPU_used=False,
                  closed_qualification_contact=False, independent_qualification_contact=False,
                  semantic_contract_review='PENDING_CHIEF_DIRECT_USER_CONFIRMATION',
                  operational_authority=False, semantic_qualification=False)
    write(PACKAGE / 'preflight-v01/RECEIPT.json', result)
    print('PREFLIGHT_PASS', 'rows', len(rows), 'validation_us', result['structural_validation_benchmark']['microseconds_per_graph'], flush=True)


if __name__ == '__main__':
    run()
