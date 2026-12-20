"""Pins and evidence accounting for the one-shot WTNS-005 comparison."""
from hashlib import sha256
import json
from pathlib import Path
from zipfile import ZipFile

PARENT = Path("D:/wtns004/v01-freeze")
CANDIDATE = Path("D:/wtns005/v01-freeze")
PINS = {
    PARENT: "9731cc24fac02784cee271639a346967c65a505a6f128eadcb7db9f85a1565a7",
    CANDIDATE: "7043861ce5a74c1eb66e3effc5c073b68369c846d7a137b2eb919b488b4d2014",
}
EVALUATOR = ("contract.py", "predict.py", "score.py", "authority.py", "PROTOCOL.md")
ARMS = ("incumbent", "matched", "full")
SIDES = ("before", "after")
MAX_REGIONS = 24
MAX_TOKENS = 2048
TIMING_REPEATS = 9
REVIEW_REGIONS = 5


def digest(raw):
    return sha256(raw).hexdigest()


def pin(path):
    return digest(path.read_bytes())


def load(path):
    def strict(pairs):
        row = dict(pairs)
        if len(row) != len(pairs):
            raise ValueError("duplicate JSON key")
        return row
    return json.loads(path.read_bytes(), object_pairs_hook=strict)


def write(path, data):
    with path.open("x", encoding="utf8", newline="\n") as handle:
        json.dump(data, handle, indent=2, ensure_ascii=False, allow_nan=False)
        handle.write("\n")


def require(test, message):
    if not test:
        raise ValueError(message)


def arm_manifests():
    result = {}
    for root, expected in PINS.items():
        path = root / "manifest.json"
        require(pin(path) == expected, f"freeze manifest changed: {root}")
        data = load(path)
        archive = root / "source.zip"
        require(pin(archive) == data["archive_sha256"], f"archive changed: {root}")
        with ZipFile(archive) as source:
            require(set(source.namelist()) == set(data["source"]), "archive membership mismatch")
            for name, expected_hash in data["source"].items():
                require(digest(source.read(name)) == expected_hash, f"source changed: {name}")
        binary = root / ("wtns-verify.exe" if root == PARENT else "wtns-verify-hardened.exe")
        require(pin(binary) == data["verifier_sha256"], f"verifier changed: {root}")
        result[root] = data
    require(result[PARENT]["source"]["propose.py"] ==
            result[CANDIDATE]["source"]["incumbent_propose.py"], "lexical proposer diverged")
    return result


def verify_definition(path):
    freeze = load(path)
    own = Path(__file__).resolve().parent
    require(set(freeze["evaluator"]) == set(EVALUATOR), "evaluator membership changed")
    for name, expected in freeze["evaluator"].items():
        require(pin(own / name) == expected, f"evaluator changed: {name}")
    require(freeze["candidate_manifests"] == {str(root): hash_ for root, hash_ in PINS.items()},
            "candidate pins changed")
    return freeze


def cases_from(path):
    result = {}
    for row in load(path)["cases"]:
        require(set(row) == {"id", "family", "subject", "scope", "question", *SIDES},
                "packet includes unknown fields or labels")
        require(all(isinstance(row[k], str) and row[k].strip()
                    for k in ("id", "family", "subject", "scope", "question")), "empty case field")
        require(row["id"] not in result, "duplicate case ID")
        result[row["id"]] = row
    require(bool(result), "empty packet")
    return result


def sources_for(case, root):
    result = {}
    root = root.resolve()
    for side in SIDES:
        source = case[side]
        require(set(source) == {"path", "source_id", "version_id", "sha256"}, "source pin schema")
        require(all(isinstance(v, str) and v.strip() for v in source.values()), "empty source pin")
        path = (root / source["path"]).resolve()
        require(path.is_relative_to(root), "source path escaped packet")
        require(path.stat().st_size <= 2_000_000, "source size exceeds frozen bound")
        raw = path.read_bytes()
        raw.decode("utf8")
        require(digest(raw) == source["sha256"], f"source pin failed: {case['id']}/{side}")
        result[side] = raw
    return result


def checked_span(case, sources, span, side):
    source = case[side]
    require(all(span[a] == source[b] for a, b in (
        ("source_id", "source_id"), ("version_id", "version_id"), ("source_sha256", "sha256"))),
        "span source identity mismatch")
    lo, hi = span["byte_start"], span["byte_end"]
    raw = sources[side]
    require(type(lo) is int and type(hi) is int and 0 <= lo < hi <= len(raw), "invalid byte bounds")
    chunk = raw[lo:hi]
    require(digest(chunk) == span["span_sha256"], "span digest mismatch")
    return chunk.decode("utf8")


def covers(raw, intervals, start, end):
    cursor = start
    for lo, hi in sorted(intervals):
        if hi <= cursor:
            continue
        if lo >= end:
            break
        if lo > cursor and raw[cursor:lo].strip():
            return False
        cursor = max(cursor, hi)
        if cursor >= end:
            return True
    return not raw[cursor:end].strip()


def covered_ids(case, raw, refs, rows, include_context):
    ranges = {side: [] for side in SIDES}
    for row in rows:
        side = row["side"]
        spans = [row["evidence"], *row.get("context", [])] if include_context else [row["evidence"]]
        for span in spans:
            checked_span(case, raw, span, side)
            ranges[side].append((span["byte_start"], span["byte_end"]))
    return {e["id"] for e in refs if covers(raw[e["side"]], ranges[e["side"]], e["start"], e["end"])}
