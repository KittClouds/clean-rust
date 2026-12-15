"""SSA-02 exclusive artifacts; no predecessor qualification readers."""
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True
SOURCE = Path(__file__).resolve().parent
PACKAGE = Path('C:/phoenix-target-overgraph/ssa-02-20261011-v01')
ANCESTOR = PACKAGE.parent / 'ssa-01-20261011-v01'
MODEL = Path('D:/codex-runs/encoder-contrast-01/models/LFM2.5-Encoder-230M')
REVISION = '0b649ad0c684378b03d4d8304f7577a662ab89bc'
ENGINE = PACKAGE.parent / 'frizz-bank-v4-engine-20261009-v01/bin/frizz-bank-v4-engine.exe'


def sha(path):
    with Path(path).open('rb') as stream:
        return hashlib.file_digest(stream, 'sha256').hexdigest()


def digest(value):
    return hashlib.sha256(json.dumps(value, sort_keys=True, ensure_ascii=False,
                                     separators=(',', ':')).encode()).hexdigest()


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError('DUPLICATE_KEY:' + key)
        result[key] = value
    return result


def read(path):
    return json.loads(Path(path).read_text(encoding='utf-8-sig'), object_pairs_hook=unique)


def lines(path):
    with Path(path).open(encoding='utf-8-sig') as stream:
        for line in stream:
            if line.strip():
                yield json.loads(line, object_pairs_hook=unique)


def write(path, value):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8', newline='\n') as stream:
        json.dump(value, stream, ensure_ascii=False, sort_keys=True, indent=2)
        stream.write('\n')


def jsonl(path, rows):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open('x', encoding='utf-8', newline='\n') as stream:
        for row in rows:
            stream.write(json.dumps(row, ensure_ascii=False, sort_keys=True,
                                    separators=(',', ':')) + '\n')


def predecessor_member(path):
    """Verify a specific authorized member without opening the closed panel."""
    path = Path(path)
    relative = path.relative_to(ANCESTOR).as_posix()
    if relative.startswith(('input-release', 'reference-release', 'qualification/')):
        raise ValueError('CLOSED_POPULATION_RECONTACT_FORBIDDEN')
    seal = read(ANCESTOR / 'SEALED.json')
    members = seal['members']
    if isinstance(members, list):
        expected = next(m for m in members if m['path'].replace('\\', '/') == relative)
    else:
        expected = members[str(path)]
    actual = dict(bytes=path.stat().st_size, sha256=sha(path))
    assert all(actual[k] == expected[k] for k in actual), path
    return dict(path=str(path), **actual)
