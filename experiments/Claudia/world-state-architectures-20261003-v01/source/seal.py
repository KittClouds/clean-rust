"""Seal the campaign: sha256 of every artifact (create-only SEALED.json), or verify an existing seal.   python -B seal.py [--verify]"""
import sys
from pathlib import Path

from common import EXP, read, receipt, sha

SKIP_DIRS = {'__pycache__'}


def files():
    out = []
    for p in sorted(EXP.rglob('*')):
        if p.is_file() and not (set(p.relative_to(EXP).parts) & SKIP_DIRS) and p.name != 'SEALED.json':
            out.append(p)
    return out


if __name__ == '__main__':
    if '--verify' in sys.argv:
        sealed = read(EXP / 'SEALED.json')['artifacts']
        bad = [k for k, v in sealed.items() if not (EXP / k).exists() or sha(EXP / k) != v]
        print('SEAL', 'PASS' if not bad else f'FAIL {bad[:5]}', len(sealed), 'artifacts')
        sys.exit(1 if bad else 0)
    arts = {str(p.relative_to(EXP).as_posix()): sha(p) for p in files()}
    receipt(EXP / 'SEALED.json', {'sealed': 'BANK-v3-expanded upstream architecture campaign', 'artifacts': arts, 'count': len(arts),
                                  'freeze': ['FREEZE.json', 'FREEZE-2.json'], 'bank': 'bank-v3-expanded-20261003-v02'})
    print('sealed', len(arts), 'artifacts')
