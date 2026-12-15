"""Run the fixed WITNESS comparison and commit byte-verified outputs."""
import argparse
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import statistics

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("wtns_process", HERE.parent / "wtns002" / "replay.py")
process = importlib.util.module_from_spec(spec)
spec.loader.exec_module(process)


def sha(raw):
    return hashlib.sha256(raw).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def write(root, name, data):
    path = root / name
    with path.open("x", encoding="utf-8", newline="\n") as stream:
        json.dump(data, stream, indent=2, ensure_ascii=False)
        stream.write("\n")
    return path


def evidence_nodes(value):
    if isinstance(value, dict):
        if {"source_id", "version_id", "source_sha256", "byte_start", "byte_end", "span_sha256"} <= value.keys():
            yield value
        else:
            for child in value.values():
                yield from evidence_nodes(child)
    elif isinstance(value, list):
        for child in value:
            yield from evidence_nodes(child)


def verify_evidence(result, sources):
    count = 0
    for span in evidence_nodes(result):
        key = (span["source_id"], span["version_id"], span["source_sha256"])
        source = sources[key]
        a, b = span["byte_start"], span["byte_end"]
        require(0 <= a < b <= len(source), f"invalid evidence bounds {key}")
        raw = source[a:b]
        require(sha(raw) == span["span_sha256"], f"invalid evidence digest {key}")
        decoded = raw.decode("utf-8")
        require("snippet" not in span or span["snippet"] == decoded, f"invalid snippet {key}")
        count += 1
    return count


def pin_case(root, case):
    pair = {key: case[key] for key in ("subject", "as_of") if case.get(key) is not None}
    sources = {}
    for side in ("before", "after"):
        pin = case[side]
        path = (root / pin["path"]).resolve()
        require(path.is_relative_to(root), f"source outside packet: {path}")
        raw = path.read_bytes()
        raw.decode("utf-8")
        require(sha(raw) == pin["sha256"], f"source pin mismatch {path}")
        pair[side] = {**pin, "path": str(path)}
        sources[(pin["source_id"], pin["version_id"], pin["sha256"])] = raw
    for excerpt in case.get("excerpts", []):
        pin = pair[excerpt["side"]]
        source = sources[(pin["source_id"], pin["version_id"], pin["sha256"])]
        a, b = excerpt["start"], excerpt["end"]
        require(0 <= a < b <= len(source), f"reference range: {excerpt['id']}")
        raw = source[a:b]
        require(sha(raw) == excerpt["sha256"], f"reference digest: {excerpt['id']}")
        raw.decode("utf-8")
    return pair, sources


def arm_inputs(case, pair):
    scoped = {"pair": pair, "question": case["question"], "facets": case["manual_facets"]}
    automatic = {"pair": pair, "question": case["question"]}
    if "governing_policy" in case:
        automatic["governing_policy"] = case["governing_policy"]
    return {"wtns002": pair, "scoped_manual": scoped, "wtns003": automatic}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("corpus", type=Path)
    parser.add_argument("freeze", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--runs", type=int, default=10)
    parser.add_argument("--arm", choices=["all", "wtns003"], default="all")
    args = parser.parse_args()
    require(args.runs >= 2, "two or more timed processes per case and arm")
    data = args.corpus.read_bytes()
    cohort = json.loads(data)
    root = args.corpus.resolve().parent
    manifest = json.loads((args.freeze / "manifest.json").read_bytes())
    wanted = list(manifest["binaries"]) if args.arm == "all" else ["wtns003"]
    binaries = {}
    for key in wanted:
        row = manifest["binaries"][key]
        binary = (args.freeze / row["file"]).resolve()
        require(sha(binary.read_bytes()) == row["sha256"], f"binary digest: {key}")
        binaries[key] = binary
    staged = [(case, *pin_case(root, case)) for case in cohort["cases"]]
    if any(arm != "wtns003" for arm in binaries):
        require(all("subject" in pair for _, pair, _ in staged), "legacy arms require the shared topic identity")
    args.output.mkdir(exist_ok=False)
    results = {}
    for case, pair, sources in staged:
        name = case["id"]
        results[name] = {}
        inputs = arm_inputs(case, pair)
        for arm, binary in binaries.items():
            folder = args.output / arm
            folder.mkdir(exist_ok=True)
            path = write(folder, f"{name}.request.json", inputs[arm]).resolve()
            expected = None
            samples, peaks = [], []
            failure = None
            for _ in range(args.runs):
                try:
                    raw, elapsed, peak = process.run(binary, path)
                except RuntimeError as error:
                    failure = str(error)
                    break
                require(expected is None or expected == raw, f"replay drift {name}/{arm}")
                expected = raw
                samples.append(elapsed)
                if peak is not None:
                    peaks.append(peak)
            if failure is not None:
                result = {"execution_error": failure, "successful_processes_before_error": len(samples)}
                artifact = write(folder, f"{name}.json", result)
                results[name][arm] = {"sha256": sha(artifact.read_bytes()), "execution_failed": True,
                                     "verified_evidence_references": 0}
                continue
            result = json.loads(expected)
            verified = verify_evidence(result, sources)
            (folder / f"{name}.json").write_bytes(expected)
            results[name][arm] = {
                "sha256": sha(expected), "verified_evidence_references": verified,
                "execution_failed": False,
                "p50_ms": round(statistics.median(samples), 3),
                "p95_ms": round(sorted(samples)[math.ceil(len(samples) * .95) - 1], 3),
                "peak_working_set_bytes": max(peaks, default=None),
                "process_ms": [round(sample, 3) for sample in samples],
            }
    write(args.output, "receipt.json", {
        "corpus_sha256": sha(data), "freeze_sha256": sha((args.freeze / "manifest.json").read_bytes()),
        "runner_sha256": sha(Path(__file__).read_bytes()),
        "method": "fresh processes with stdout capture; first run included; file cache not flushed",
        "runs_per_case_arm": args.runs, "cases": results,
    })
    print(args.output / "receipt.json")


if __name__ == "__main__":
    main()
