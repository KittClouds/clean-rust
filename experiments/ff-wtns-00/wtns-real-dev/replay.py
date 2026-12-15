"""Stage pinned real-source development inputs and replay unchanged WTNS arms."""
from collections import Counter
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
ROOT = PROJECT.parents[1]


def digest(data):
    return hashlib.sha256(data).hexdigest()


def write_json(path, value):
    path.write_bytes((json.dumps(value, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))


def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args])


def stage_revision(case, revision):
    path = case["path"]
    commit = revision["commit"]
    if git("rev-parse", f"{commit}:{path}").strip().decode("ascii") != revision["blob"]:
        raise ValueError(f"Git blob mismatch for {commit}:{path}")
    return (
        {"source_id": path, "version_id": commit, "sha256": revision["sha256"]},
        git("cat-file", "blob", revision["blob"]),
    )


def load_pair(case):
    if "existing_request" in case:
        path = PROJECT / case["existing_request"]
        request = json.loads(path.read_bytes())
        if request["subject"] != case["subject"]:
            raise ValueError(f"Subject mismatch for {case['id']}")
        return [
            (request[key], (path.parent / request[key]["path"]).read_bytes())
            for key in ("before", "after")
        ]
    before, after = case["revisions"]
    git("merge-base", "--is-ancestor", before["commit"], after["commit"])
    return [stage_revision(case, revision) for revision in (before, after)]


def stage_case(case, pair, folder):
    folder.mkdir()
    request = {"subject": case["subject"]}
    for key, (source, raw) in zip(("before", "after"), pair, strict=True):
        name = key + ".md"
        (folder / name).write_bytes(raw)
        request[key] = {**source, "path": name}
    write_json(folder / "request.json", request)
    write_json(folder / "question.json", {
        "case": case["id"], "family": case["family"], "question": case["question"],
    })


def verify_spans(spans, request):
    pinned = json.loads(request.read_bytes())
    sources = {
        (row["source_id"], row["version_id"]): (
            row["sha256"], (request.parent / row["path"]).read_bytes()
        )
        for row in (pinned["before"], pinned["after"])
    }
    for span in spans:
        evidence = span["evidence"]
        pin, raw = sources[evidence["source_id"], evidence["version_id"]]
        start, end = evidence["byte_start"], evidence["byte_end"]
        cut = raw[start:end]
        if not (
            0 <= start < end <= len(raw)
            and evidence["source_sha256"] == pin
            and digest(cut) == evidence["span_sha256"]
            and cut.decode("utf-8") == evidence["snippet"]
        ):
            raise ValueError(f"Invalid span receipt on {request}: {start}..{end}")


def replay(binary, request):
    command = [str(binary), "compare", str(request)]
    output = subprocess.check_output(command)
    if subprocess.check_output(command) != output:
        raise ValueError(f"Byte replay mismatch on {binary.name}: {request}")
    result = json.loads(output)
    envelope = result.get("resolved", result)
    decision = envelope["decision"]
    trace = result.get("trace", {})
    spans = trace.get("spans", [])
    verify_spans(spans, request)
    return output, {
        "outcome": decision["outcome"],
        "issued_current_state": decision["current_state"] is not None,
        "prior_claims": len(decision["prior_claims"]),
        "replacement_claims": len(decision["replacement_claims"]),
        "unresolved_spans": len(decision["unread_spans"]),
        "structural_exclusions": len(envelope["excluded_spans"]),
        "admissions": dict(Counter(span["admission"] for span in spans)) if trace else None,
        "potentially_adverse_by_admission": dict(Counter(
            span["admission"] for span in spans if span["potentially_adverse"]
        )) if trace else None,
        "interpretations": len(trace["interpretations"]) if trace else None,
        "trace_spans_verified": len(spans),
        "byte_exact_replay": True,
        "output_sha256": digest(output),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New directory for inputs and replay evidence")
    parser.add_argument("--markdown", type=Path, required=True)
    parser.add_argument("--context", type=Path, required=True)
    args = parser.parse_args()
    cases = json.loads((HERE / "cohort.json").read_bytes())["cases"]
    pairs = [load_pair(case) for case in cases]
    arms = {"wtns01": args.markdown.resolve(strict=True), "wtns002": args.context.resolve(strict=True)}
    for pair in pairs:
        for source, raw in pair:
            raw.decode("utf-8", errors="strict")
            if digest(raw) != source["sha256"]:
                raise ValueError(f"Source pin changed: {source['source_id']} @ {source['version_id']}")
    output = args.output.resolve()
    outputs = output / "engineering"
    review = output / "review-inputs"
    output.mkdir(parents=True, exist_ok=False)
    review.mkdir()
    outputs.mkdir()
    shutil.copyfile(HERE / "REVIEW.md", review / "REVIEW.md")
    results = {}
    for case, pair in zip(cases, pairs, strict=True):
        folder = review / case["id"]
        stage_case(case, pair, folder)
        results[case["id"]] = {}
        for arm, binary in arms.items():
            raw, summary = replay(binary, folder / "request.json")
            (outputs / f"{case['id']}.{arm}.json").write_bytes(raw)
            results[case["id"]][arm] = summary
    write_json(outputs / "receipt.json", {
        "schema": "wtns.real-source-development.replay.v1",
        "cases": len(cases),
        "git_revision_pairs": sum("revisions" in case for case in cases),
        "source_pins_verified": sum(map(len, pairs)),
        "independently_adjudicated_cases_scored": 0,
        "protected_cases_opened": 0,
        "runtime_request_uses_subject_only": True,
        "binary_sha256": {arm: digest(binary.read_bytes()) for arm, binary in arms.items()},
        "results": results,
    })
    print(outputs / "receipt.json")


if __name__ == "__main__":
    main()
