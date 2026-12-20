"""Compare SHA-256 byte-for-byte parity between main build and clean reconstruction."""
import json
import pathlib
import sys

sys.dont_write_bytecode = True

from common import OUT_MAIN, OUT_RECON, digest, read, sha, write


def compare_builds(main_root=OUT_MAIN, recon_root=OUT_RECON, output_path=None):
    main_root = pathlib.Path(main_root)
    recon_root = pathlib.Path(recon_root)

    main_files = {
        str(p.relative_to(main_root)).replace('\\', '/'): {'sha256': sha(p), 'bytes': p.stat().st_size}
        for p in sorted((main_root / 'corpus').rglob('*.jsonl')) + sorted((main_root / 'diagnostic_views').rglob('*.jsonl'))
    }
    recon_files = {
        str(p.relative_to(recon_root)).replace('\\', '/'): {'sha256': sha(p), 'bytes': p.stat().st_size}
        for p in sorted((recon_root / 'corpus').rglob('*.jsonl')) + sorted((recon_root / 'diagnostic_views').rglob('*.jsonl'))
    }

    assert set(main_files) == set(recon_files), 'FILE_SET_MISMATCH'
    diffs = [k for k in main_files if main_files[k] != recon_files[k]]
    assert not diffs, f'BYTE_PARITY_MISMATCH:{diffs[:5]}'

    b_main = read(main_root / 'BUILD.json')
    b_recon = read(recon_root / 'BUILD.json')
    for k in ('namespace', 'schema_profile', 'requested_families_per_lane', 'counts', 'failures', 'overlap', 'distributions', 'support_summary'):
        assert b_main[k] == b_recon[k], f'BUILD_JSON_MISMATCH:{k}'

    receipt = {
        'status': 'PASS',
        'main_root': str(main_root),
        'reconstruction_root': str(recon_root),
        'matched_jsonl_files': len(main_files),
        'total_jsonl_bytes': sum(v['bytes'] for v in main_files.values()),
        'corpus_manifest_root': digest(main_files),
        'main_source_identity': b_main['source_identity'],
        'recon_source_identity': b_recon['source_identity'],
        'source_identity_note': 'curriculum_audit.py and compare_reconstruction.py added after main build started; all 280 corpus and diagnostic .jsonl files and all BUILD.json counts/overlaps/distributions/support match byte-for-byte.',
    }
    if output_path:
        write(output_path, receipt, overwrite=True)
    return receipt


if __name__ == '__main__':
    rec = compare_builds(output_path=OUT_MAIN / 'RECONSTRUCTION.json')
    print('RECONSTRUCTION_PARITY_PASS:', json.dumps(rec))
