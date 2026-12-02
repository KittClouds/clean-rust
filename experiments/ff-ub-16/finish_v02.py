"""Replay-only JSON tuple/list normalization; frozen inference remains intact."""
import json
from pathlib import Path

import finish
import prepare
from common import OUT, canonical_sha, read, sha

ORIGINAL_BUILD = prepare.build


def json_normalized_build():
    value = ORIGINAL_BUILD()
    normalized = json.loads(json.dumps(value, allow_nan=False))
    assert canonical_sha(value) == canonical_sha(normalized)
    return normalized


def main():
    spec = read(OUT / 'REPLAY-ADAPTER-FREEZE-v02.json')
    assert sha(Path(__file__)) == spec['wrapper_sha256']
    assert sha(OUT / 'DESIGN-FREEZE.json') == spec['original_design_sha256']
    for name, digest in spec['prediction_sha256'].items():
        assert sha(OUT / name) == digest
    prepare.build = json_normalized_build
    finish.main()


if __name__ == '__main__':
    main()
