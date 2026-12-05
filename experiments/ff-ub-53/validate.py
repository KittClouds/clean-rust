"""Independent read-only FF-UB-53 release and decision validation."""
import numpy as np
from common import *
from contrast import choose


def main():
    manifest = read(OUT / 'RUN-MANIFEST.json')
    identity = read(OUT / 'RELEASE-IDENTITY.json')
    assert sha(OUT / 'RUN-MANIFEST.json') == identity['run_manifest_sha256']
    assert identity['identity'] == 'FF-UB-53-20261018-v02'
    inventory = {str(path.relative_to(OUT)).replace('\\', '/')
                 for path in OUT.rglob('*') if path.is_file()}
    assert inventory == set(manifest['files']) | {'RUN-MANIFEST.json', 'RELEASE-IDENTITY.json'}
    for name, digest in manifest['files'].items():
        assert sha(OUT / name) == digest, name
    assert manifest['identity'] == 'FF-UB-53'
    assert manifest['status'] == 'COMPLETE_AND_REPLAYED'
    assert manifest['training_updates'] == manifest['backbone_updates'] == 0
    assert manifest['protected_evaluation_opened'] is False
    assert read(OUT / 'REPLAY.json')['status'] == 'PASS'
    assert read(OUT / 'DISPOSITION.json')['protected_evaluation_opened'] is False

    public = {row['case_id']: row for row in rows(OUT / 'PUBLIC.jsonl')}
    counts = {'R': 0, 'Q': 0, 'N': 0}
    fresh_initial_menus = 0
    for record in rows(OUT / 'REQUESTS.jsonl'):
        n = record['premise_count']
        assert len(record['scores']) == n + 1
        assert len(record['q_contrasts']) == len(record['n_contrasts']) == n
        assert record['choices']['R'] == int(np.argmax(np.asarray(record['scores'], np.float32)))
        assert record['choices']['Q'] == choose(record['q_contrasts'])
        assert record['choices']['N'] == choose(record['n_contrasts'])
        assert len(record['incidence_eligible']) == n
        for contrast, eligible in zip(record['q_contrasts'], record['incidence_eligible']):
            assert (contrast is not None) == eligible
        for contrast, eligible in zip(record['n_contrasts'], record['incidence_eligible']):
            assert (contrast is not None) == eligible
        if record['domain'] == 'FRESH' and record['current'] == public[record['case_id']]['start']:
            fresh_initial_menus += 1
    assert fresh_initial_menus == 16800

    metrics = read(OUT / 'METRICS.json')
    assert set(metrics['primary']) == {'R', 'Q', 'N'}
    assert metrics['fresh_initial_score_requests'] == 16800
    assert metrics['protected_evaluation_opened'] is False
    assert metrics['symbolic_all_correct'] is True
    for policy in ('R', 'Q', 'N'):
        assert metrics['initial'][policy]['decisions'] == 16800
        assert metrics['initial'][policy]['stop_decisions'] == 8400
        assert metrics['initial'][policy]['continue_decisions'] == 8400
    assert len(list(rows(OUT / 'FAMILY-SUCCESS.jsonl'))) == 60
    assert len(list(rows(OUT / 'LOCAL-DECISION-LEDGER.jsonl'))) == 3 * sum(
        1 for _ in rows(OUT / 'REQUESTS.jsonl'))
    assert all(read(OUT / 'DISPOSITION.json')[key] == value for key, value in (
        ('training_updates', 0), ('backbone_updates', 0), ('threshold_search', False),
        ('post_eval_repair', False), ('reference_promoted', False)))

    width = None
    for line in (OUT / 'REPORT.md').read_text(encoding='utf-8').splitlines():
        if line.startswith('|'):
            if width is None:
                width = line.count('|')
            assert line.count('|') == width, line
        else:
            width = None
    print('FF53_INDEPENDENT_RELEASE_VALIDATION_PASS', len(manifest['files']),
          sha(OUT / 'RUN-MANIFEST.json'), flush=True)


if __name__ == '__main__':
    main()
