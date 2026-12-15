from common import *


def main():
    failed_attempt = {
        'attempt': 'VERIFY-01',
        'status': 'FAILED_VERIFIER_ASSERTION',
        'reason': 'empty missing_keys was represented as set(), while the verifier compared it to []',
        'checks_completed_before_assertion': [
            'semantic pairing and four-cell composition',
            'cached OO and PP feature identity',
            '16 new-text sample re-extractions',
            'fresh scores for both frozen heads',
            'prediction, metric, contrast, and parent-package checks',
        ],
        'model_or_head_changes': False,
        'source_preserved': 'source/verify.py',
    }
    write(OUT / 'VERIFY-ATTEMPT-01.json', failed_attempt)
    revision_dir = OUT / 'source' / 'revision-2'
    revision_dir.mkdir(exist_ok=False)
    files = {}
    old_names = set(read(OUT / 'SOURCE-SNAPSHOT.json')['files'])
    for source in sorted(HERE.glob('*.py')):
        if source.name in old_names:
            continue
        destination = revision_dir / source.name
        data = source.read_bytes()
        with destination.open('xb') as stream:
            stream.write(data)
        digest = bytes_sha(data)
        assert sha(source) == sha(destination) == digest
        files[source.name] = {'workspace_sha256': digest, 'snapshot_sha256': digest}
    assert 'verify_v02.py' in files
    write(OUT / 'SOURCE-SNAPSHOT-v02.json', {
        'reason': 'versioned verifier repair after VERIFY-01 metadata-only assertion failure',
        'source_directory': 'source/revision-2/',
        'files': files,
        'all_workspace_sources_equal_snapshot': True,
    })
    print('SOURCE_SNAPSHOT_V02_COMPLETE', sorted(files), flush=True)


if __name__ == '__main__':
    main()
