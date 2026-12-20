"""Project grouping metadata and compare saved primary-depth decisions."""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path


CONFIGURATION = "PCW_Omega_v2"
METADATA = ("query_id", "track", "regime", "subcase")
DECISIONS = (
    "family", "shape", "outcome", "class", "witness_in_pool", "witness_in_menu",
    "complete_packed", "complete_std_proxy", "sufficient_claim", "false_sufficiency",
)


def read_pinned(path, expected):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != expected:
        raise ValueError("Input SHA-256 mismatch")
    return json.loads(data)


def keyed(rows):
    result = {}
    expected = set(METADATA + DECISIONS)
    for row in rows:
        if set(row) != expected:
            raise ValueError("Unexpected primary-depth record fields")
        key = row["query_id"]
        if not isinstance(key, str) or not key or key in result:
            raise ValueError("Missing or duplicate query identity")
        result[key] = row
    if not result:
        raise ValueError("Empty primary-depth reference")
    return result


def compare(old, new):
    common = old.keys() & new.keys()
    changes = Counter()
    mismatched = 0
    for key in common:
        different = [field for field in (*METADATA[1:], *DECISIONS)
                     if old[key][field] != new[key][field]]
        changes.update(different)
        mismatched += bool(different)
    return {
        "old_count": len(old),
        "new_count": len(new),
        "unmatched_old_count": len(old.keys() - new.keys()),
        "unmatched_new_count": len(new.keys() - old.keys()),
        "matched_query_count": len(common),
        "queries_with_mismatches": mismatched,
        "field_mismatch_counts": dict(sorted(changes.items())),
        "saved_field_parity": old.keys() == new.keys() and mismatched == 0,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("historical", type=Path)
    parser.add_argument("historical_sha256")
    parser.add_argument("output", type=Path)
    parser.add_argument("--replay-receipt", type=Path)
    parser.add_argument("--replay-receipt-sha256")
    args = parser.parse_args()
    if bool(args.replay_receipt) != bool(args.replay_receipt_sha256):
        parser.error("Supply both the replay receipt and its SHA-256")
    if args.output.exists():
        raise ValueError("Output already exists")
    if args.output.resolve().is_relative_to(Path(__file__).resolve().parents[3]):
        raise ValueError("Use an output path outside the source workspace")
    anatomy = read_pinned(args.historical, args.historical_sha256)
    historical = keyed(anatomy["terminal"][CONFIGURATION])
    if args.replay_receipt:
        receipt = read_pinned(args.replay_receipt, args.replay_receipt_sha256)
        if (receipt["schema"], receipt["system"], receipt["split"], receipt["primary_depth"]) != (
            "phoenix.wild02.primary-replay.v1", CONFIGURATION, "terminal_wild", 32
        ):
            raise ValueError("Replay receipt identity mismatch")
        replayed = keyed(read_pinned(args.replay_receipt.with_name("decisions.json"), receipt["decisions_sha256"]))
        if len(replayed) != receipt["primary_records"]:
            raise ValueError("Replay record count differs from receipt")
        value = {"historical_sha256": args.historical_sha256,
                 "replay_decisions_sha256": receipt["decisions_sha256"],
                 "system": CONFIGURATION, "depth": receipt["primary_depth"],
                 **compare(historical, replayed)}
    else:
        value = [{field: row[field] for field in METADATA} for row in historical.values()]
    with args.output.open("x", encoding="utf-8") as stream:
        json.dump(value, stream, indent=2)
        stream.write("\n")
    return int(bool(args.replay_receipt) and not value["saved_field_parity"])


if __name__ == "__main__":
    raise SystemExit(main())
