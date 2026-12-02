"""Index sealed outputs for semantic review without copying the full span trace."""
import argparse
import json
from pathlib import Path

from run import require, sha, write


def pin(evidence):
    return [evidence[key] for key in ("source_id", "version_id", "byte_start", "byte_end")]


def view(raw):
    if "execution_error" in raw:
        return raw
    if "trace" in raw:
        trace = raw["trace"]["spans"]
        envelope = raw["resolved"]
        decision = envelope["decision"]
        return {
            "outcome": decision["outcome"],
            "current_state": decision["current_state"],
            "missing": decision["missing_obligations"],
            "authority": decision["unresolved_authority"],
            "atoms": [{**a, "source_range": pin(trace[a["evidence_span_id"]]["evidence"])}
                      for a in raw["trace"]["interpretations"]],
            "assertions": [
                {"value": claim["value"], "source_range": pin(claim["evidence"])}
                for claim in decision["prior_claims"] + decision["replacement_claims"]
            ],
        }
    spans = raw["trace_spans"]
    view = {
        "findings": raw["findings"],
        "governing": raw["governing"],
        "atoms": [{**a, "source_range": pin(spans[a["evidence_span_id"]]["evidence"])}
                  for a in raw["interpretations"]],
    }
    if "documentary_atoms" in raw:
        view["documentary_atoms"] = [
            {**a, "source_range": pin(spans[a["evidence_span_id"]]["evidence"])}
            for a in raw["documentary_atoms"]
        ]
    return view


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    receipt_file = args.run / "receipt.json"
    receipt = json.loads(receipt_file.read_bytes())
    args.output.mkdir(exist_ok=False)
    for case, arms in receipt["cases"].items():
        row = {}
        for arm, summary in arms.items():
            file = args.run / arm / f"{case}.json"
            data = file.read_bytes()
            require(sha(data) == summary["sha256"], str(file))
            row[arm] = view(json.loads(data))
        write(args.output, f"{case}.json", row)
    write(args.output, "index.json", {
        "origin": args.run.resolve().as_posix(),
        "origin_receipt_sha256": sha(receipt_file.read_bytes()),
        "cases": list(receipt["cases"]),
    })
