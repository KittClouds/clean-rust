"""Claudia world-state architecture campaign: paths, hashing, create-only atomic receipts.

Self-contained under experiments/Claudia. READS the sealed BANK-v3-expanded corpus by path (never writes into it)."""
import hashlib
import json
import os
from pathlib import Path

SOURCE = Path(__file__).resolve().parent
EXP = SOURCE.parent
OUT = Path(os.environ['CLAUDIA_SMOKE_OUT']) if os.environ.get('CLAUDIA_SMOKE_OUT') else EXP
CACHE = EXP / 'cache'
BANK = Path('C:/phoenix-target-overgraph/bank-v3-expanded-20261003-v02')

STAGES = ['grounding', 'legality-single', 'legality-composed', 'effects', 'consequence', 'same-type-comparison', 'mixed', 'uncertainty',
          'integrated-acquisition', 'integration']
STATUS = ['SATISFIED', 'VIOLATED', 'UNKNOWN', 'NOT_APPLICABLE']
STATUS_INDEX = {s: i for i, s in enumerate(STATUS)}


def sha(path):
    digest = hashlib.sha256()
    with Path(path).open('rb') as stream:
        for block in iter(lambda: stream.read(8 << 20), b''):
            digest.update(block)
    return digest.hexdigest()


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'))


def _json_default(x):
    if hasattr(x, 'item'):
        return x.item()
    if hasattr(x, 'tolist'):
        return x.tolist()
    raise TypeError(type(x))


def receipt(path, value):
    """Create-only AND atomic: payload serialised first, so an error never leaves a half-written receipt."""
    path = Path(path)
    payload = json.dumps(value, indent=2, allow_nan=False, default=_json_default) + '\n'
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8') as stream:
        stream.write(payload)
