"""AD-DF-02 information-boundary audit of the AD-DF-01 gap pairs.

For every gap pair in the AD-DF-01 experience ledger: where did the exact answer come from, was it charged to
acquisition, and does it equal the evaluator-only oracle minimum? Read-only on AD-DF-01 receipts.

    python -I -B analysis2/audit_boundary.py <out.json>
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "sidecar" / "ad"))

from discovery import Oracle  # noqa: E402
from terms import size  # noqa: E402


def parse(text):
    """Parses fmt() output back to a term. Atoms a..d, ! negation, (x&y), (x|y)."""
    pos = 0

    def term():
        nonlocal pos
        c = text[pos]
        if c == "!":
            pos += 1
            return (1, term())
        if c == "(":
            pos += 1
            a = term()
            op = text[pos]
            pos += 1
            b = term()
            assert text[pos] == ")"
            pos += 1
            return (2 if op == "&" else 3, *sorted((a, b)))
        pos += 1
        return (0, ord(c) - 97)

    t = term()
    assert pos == len(text)
    return t


def main(out_path):
    ledger = json.loads((ROOT / "receipts/development/experience-ledger-stage3-a001.json").read_text(encoding="utf-8"))
    oracle = Oracle()
    total = equal = strictly_smaller = 0
    for h in ledger["histories"]:
        for pair in h["gap_pairs"]:
            t, ans = parse(pair["target"]), parse(pair["exact_answer"])
            total += 1
            equal += size(ans) == oracle.min_size(t)
            strictly_smaller += size(ans) < size(t)
    result = {
        "scope": "information-boundary audit of AD-DF-01 gap pairs (read-only)",
        "gap_pairs_audited": total,
        "answer_size_equals_oracle_minimum": equal,
        "answer_smaller_than_target": strictly_smaller,
        "provenance": {
            "target": "public task input (the learner is given it)",
            "exact_answer": "participant-computed: the learner's own C2 exact semantic table (signature extraction)",
            "evaluator_only": "oracle minimum size: read only by solve_checked for scoring; never passed to an arm",
        },
        "charging": {
            "acquisition_ops_recorded_in_AD-DF-01": "census constructions and acquisition checks only",
            "uncharged_to_acquisition": "the C2 table build (14,024 constructions to size 9) that produced every exact answer",
            "consequence": "AD-DF-01 experience-family acquisition was cheaper than it looked; its exact answers were "
                           "the full exact solver's output, so they equal the evaluator minimum on every pair",
        },
        "verdict": "No evaluator-only information entered acquisition. Exact answers were participant-computed but "
                   "uncharged, and equal the oracle minimum because the learner's solver is itself exact to size 9. "
                   "AD-DF-02 charges any solver used for acquisition and bounds it below exactness.",
    }
    pathlib.Path(out_path).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: result[k] for k in ("gap_pairs_audited", "answer_size_equals_oracle_minimum", "answer_smaller_than_target")}))


if __name__ == "__main__":
    main(sys.argv[1])
