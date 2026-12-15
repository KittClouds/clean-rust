"""Bounded interpretation diagnostic over shared raw candidate strings."""

import argparse
import hashlib
import json
from pathlib import Path
import sys
import tempfile


HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from ff09_smoke import run  # noqa: E402


def bind(path):
    raw = path.read_bytes()
    probes = json.loads(raw)
    ids = set()
    for row in probes:
        if set(row) not in ({"id", "question", "candidate"}, {"id", "question", "source"}):
            raise ValueError("expected input-only probes")
        if row["id"] in ids:
            raise ValueError("duplicate probe ID")
        ids.add(row["id"])
        if "source" in row:
            source = row["source"]
            contents = (path.parent / source["path"]).read_bytes()
            if hashlib.sha256(contents).hexdigest() != source["sha256"]:
                raise ValueError(f"source pin mismatch: {row['id']}")
            start, end = source["start"], source["end"]
            if not 0 <= start < end <= len(contents):
                raise ValueError("invalid source span")
            row["candidate"] = contents[start:end].decode("utf-8")
        candidate = row["candidate"]
        if not candidate or "\n" in candidate or "\r" in candidate or not candidate.endswith("."):
            raise ValueError("diagnostic candidates must be one line ending with a period")
    if not 1 <= len(probes) <= 32:
        raise ValueError("diagnostic accepts 1–32 probes")
    return probes, hashlib.sha256(raw).hexdigest()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path)
    args = parser.parse_args()
    probes, input_sha256 = bind(args.inputs)
    with tempfile.TemporaryDirectory(prefix="wtns-01-native-") as scratch:
        result = run(Path(scratch), raw_probes=probes)
    result["input_sha256"] = input_sha256
    print(json.dumps(result, indent=2, allow_nan=False))
