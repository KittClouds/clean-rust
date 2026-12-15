"""Replay a scoped WITNESS development candidate on the pinned review inputs."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import time

from adjudication import digest, evidence_side, load, require

# Query selectors only. Gold claims and offsets never enter the CLI requests.
FACETS = {
    "episode-assignment": ["IMPLEMENTATION", "DATASET_READINESS"],
    "candle-integration": ["PREREQUISITES", "INTEGRATION"],
    "bank-v5": ["CONSTRUCTION", "QUALIFICATION_LIMITS"],
}


def run(binary, request):
    return subprocess.check_output([str(binary), "compare", str(request)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("adjudication", type=Path)
    parser.add_argument("freeze", type=Path)
    parser.add_argument("binary", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--runs", type=int, default=10)
    args = parser.parse_args()
    if args.runs < 2:
        parser.error("use at least two fresh processes per case")
    cases = load(args.adjudication, args.freeze)
    args.output.mkdir(exist_ok=False)
    results = {}
    for name, case in cases.items():
        inputs = (args.adjudication / "source-packet" / name).resolve()
        question = json.loads((inputs / "question.json").read_bytes())["question"]
        request = {"pair": dict(case.request), "question": question, "facets": FACETS[name]}
        for side in case.sources:
            source = case.request[side]
            request["pair"][side] = {**source, "path": str(inputs / source["path"])}
        path = args.output / f"{name}.request.json"
        path.write_text(json.dumps(request, indent=2), encoding="utf-8")
        sample = run(args.binary, path)
        raw = json.loads(sample)
        timings = []
        for _ in range(args.runs):
            start = time.perf_counter_ns()
            require(sample == run(args.binary, path), f"{name} byte replay mismatch")
            timings.append((time.perf_counter_ns() - start) / 1e6)
        for span in raw["trace_spans"]:
            require(evidence_side(span["evidence"], case).upper() == span["side"], "scope span source")
        (args.output / f"{name}.json").write_bytes(sample)
        results[name] = {
            "findings": raw["findings"],
            "governing": raw["governing"],
            "output_sha256": digest(sample),
            "trace_spans_verified": len(raw["trace_spans"]),
            "atoms_emitted": len(raw["interpretations"]),
            "fresh_process_p50_ms": round(statistics.median(timings), 3),
        }
    receipt = {"binary_sha256": digest(args.binary.read_bytes()),
               "replays_per_case": args.runs, "results": results}
    (args.output / "replay.json").write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({name: {"atoms": row["atoms_emitted"],
                             "findings": [f["outcome"] for f in row["findings"]]}
                      for name, row in results.items()}, indent=2))


if __name__ == "__main__":
    main()
