"""Versioned display-only repair for the FF-UB-53 report-table renderer."""
import shutil
from pathlib import Path
import finish
from common import *


def main():
    check_freeze()
    replay = read(OUT / 'REPLAY.json')
    assert replay['status'] == 'PASS' and replay['fresh_process'] is True
    assert not (OUT / 'REPORT.md').exists()
    assert not (OUT / 'RUN-MANIFEST.json').exists()
    metric_sha = sha(OUT / 'METRICS.json')
    replay_sha = sha(OUT / 'REPLAY.json')
    commit_sha = sha(OUT / 'PREDICTION-COMMIT.json')
    original_read = finish.read

    def report_read(path):
        value = original_read(path)
        if Path(path).name == 'METRICS.json':
            value = dict(value)
            value['semantics'] = {name.replace('|', ' / '): row
                                  for name, row in value['semantics'].items()}
        return value

    finish.read = report_read
    finish.report()
    finish.read = original_read
    assert sha(OUT / 'METRICS.json') == metric_sha
    assert sha(OUT / 'REPLAY.json') == replay_sha

    correction_dir = OUT / 'corrections'
    correction_dir.mkdir()
    shutil.copyfile(HERE / 'report_repair.py', correction_dir / 'report_repair.py')
    finish_log = Path('C:/phoenix-target-overgraph/ff-ub-53-20261018-v02-logs/finish.log')
    assert finish_log.exists()
    shutil.copyfile(finish_log, OUT / 'engineering-logs' / 'finish-attempt.log')
    receipt = dict(identity='FF-UB-53-REPORT-TABLE-CORRECTION-v01',
        status='DISPLAY_ONLY_REPAIR_AFTER_FULL_REPLAY_PASS',
        cause='The report assertion treated the domain|policy label delimiter as a Markdown column separator.',
        correction='The report renderer substitutes a display-only slash for the delimiter; METRICS.json and REPLAY.json are unchanged.',
        original_finish_source_sha256=read(OUT / 'DESIGN-FREEZE.json')['source_sha256']['finish.py'],
        correction_source_sha256=sha(correction_dir / 'report_repair.py'),
        failed_finalization_log_sha256=sha(OUT / 'engineering-logs' / 'finish-attempt.log'),
        metrics_sha256_before_and_after=metric_sha, replay_sha256=replay_sha,
        prediction_commit_sha256=commit_sha, model_contact_repeated=False,
        oracle_rescoring_repeated=False, protected_evaluation_opened=False)
    write(correction_dir / 'REPORT-CORRECTION-RECEIPT.json', receipt)

    ledger = HERE.parent / 'frozen-fabrique-exposure-ledger'
    write(ledger / (NAMESPACE + '-REPLAY.json'), dict(experiment='FF-UB-53', status='PASS',
        replay_sha256=replay_sha, protected_evaluation='CLOSED'))
    write(ledger / (NAMESPACE + '-REPORT-CORRECTION.json'), dict(experiment='FF-UB-53',
        correction_sha256=sha(correction_dir / 'REPORT-CORRECTION-RECEIPT.json'),
        metrics_changed=False, replay_changed=False, protected_evaluation='CLOSED'))
    for file in ledger.glob(NAMESPACE + '-*.json'):
        shutil.copyfile(file, OUT / 'exposure-ledger' / file.name)

    check_freeze()
    files = {str(path.relative_to(OUT)).replace('\\', '/'): sha(path)
             for path in sorted(OUT.rglob('*')) if path.is_file()}
    write(OUT / 'RUN-MANIFEST.json', dict(identity='FF-UB-53', status='COMPLETE_AND_REPLAYED',
        parent=UB51_MANIFEST, training_updates=0, backbone_updates=0,
        protected_evaluation_opened=False, files=files))
    write(OUT / 'RELEASE-IDENTITY.json', dict(identity='FF-UB-53-20261018-v02',
        run_manifest_sha256=sha(OUT / 'RUN-MANIFEST.json'), sealed_path=str(OUT),
        correction='FF-UB-53-REPORT-TABLE-CORRECTION-v01'))
    print('FF53_VERSIONED_REPORT_CORRECTION_SEALED', sha(OUT / 'RUN-MANIFEST.json'), flush=True)


if __name__ == '__main__':
    main()
