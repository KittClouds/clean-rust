"""Freeze the evaluator and commit predictions using the source-only packet."""
import argparse
from collections import Counter
from importlib import import_module
from pathlib import Path
import platform
import sys
from tempfile import TemporaryDirectory
from time import perf_counter_ns
import tracemalloc
from zipfile import ZipFile

from contract import (
    ARMS, CANDIDATE, EVALUATOR, MAX_REGIONS, MAX_TOKENS, PINS, REVIEW_REGIONS,
    TIMING_REPEATS, arm_manifests, cases_from, checked_span, digest, load,
    pin, require, sources_for, verify_definition, write,
)


def freeze(path):
    arm_manifests()
    here = Path(__file__).resolve().parent
    path.parent.mkdir(exist_ok=True, parents=True)
    write(path, {
        "id": "WTNS-005-fresh-v01",
        "evaluator": {name: pin(here / name) for name in EVALUATOR},
        "candidate_manifests": {str(root): hash_ for root, hash_ in PINS.items()},
        "python": platform.python_version(),
        "limits": {"tokens": MAX_TOKENS, "regions": MAX_REGIONS, "timing_repeats": TIMING_REPEATS,
                   "review_sample_per_case_arm": REVIEW_REGIONS},
    })


def load_frozen(temp):
    with ZipFile(CANDIDATE / "source.zip") as archive:
        for name in ("incumbent_propose.py", "evidence_menu.py"):
            (temp / name).write_bytes(archive.read(name))
    sys.path.insert(0, str(temp))
    return import_module("incumbent_propose"), import_module("evidence_menu")


def incumbent_menu(case, root, incumbent, menu):
    rows, omitted = incumbent.menu(case, root)
    chosen, used = [], 0
    for source in rows[:MAX_REGIONS]:
        head = menu.tokens(source["heading"])
        cost = head + menu.tokens(source["text"])
        if used + cost <= MAX_TOKENS:
            chosen.append({**source, "cost": cost, "contextual_overhead": head})
            used += cost
    return chosen, {"token_limit":MAX_TOKENS, "token_charge":used, "omissions":len(omitted),
                    "budget_dropped":len(rows) - len(chosen)}


def contextual_menu(case, root, menu, budget):
    raw = menu.read_sources(case, root)
    rows, trace = menu.select(case, raw, "context", token_limit=max(1, budget))
    if budget == 0:
        require(not rows and trace["token_charge"] == 0, "zero-spend case exceeded baseline")
        trace["token_limit"] = 0
    for row in rows:
        lo, hi = row["evidence"]["byte_start"], row["evidence"]["byte_end"]
        row["contextual_overhead"] = row["cost"] - menu.tokens(raw[row["side"]][lo:hi].decode())
    return rows, trace


def measure(case, raw, compute, incumbent, menu, repeats):
    rows, trace = compute()
    timings = []
    for _ in range(repeats):
        start = perf_counter_ns()
        replay = compute()
        timings.append((perf_counter_ns() - start) / 1e6)
        require(replay == (rows, trace), "menu failed exact replay")
    tracemalloc.start()
    compute()
    _, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    counts = Counter(row["side"] for row in rows)
    require(len(rows) <= MAX_REGIONS and all(n <= 12 for n in counts.values()), "region budget exceeded")
    require(sum(row["cost"] for row in rows) == trace["token_charge"] <= trace["token_limit"],
            "token accounting mismatch")
    locations = {}
    valid_spans = 0
    for i, row in enumerate(rows):
        checked_span(case, raw, row["evidence"], row["side"])
        locations[i] = row["side"]
        for span in row.get("context", []):
            checked_span(case, raw, span, row["side"])
        valid_spans += 1 + len(row.get("context", []))
    adapted = [menu.lexical_adapter(row) for row in rows]
    proposals = incumbent.propose(case, adapted)
    require(proposals == incumbent.propose(case, [dict(row) for row in adapted]),
            "unchanged proposer failed same-menu replay")
    for row in proposals:
        proposal = row["proposal"]
        index = int(proposal["id"].removeprefix("candidate-"))
        row["side"] = locations[index]
        require(proposal["evidence"] == [rows[index]["evidence"]], "proposal citation drift")
    return {"regions":rows, "trace":trace, "proposals":proposals, "valid_spans":valid_spans,
            "timings_ms":timings, "peak_python_traced_bytes":peak,
            "contextual_overhead":sum(row["contextual_overhead"] for row in rows)}


def execution(packet, repeats):
    all_cases = cases_from(packet)
    predictions, sources = {}, {}
    with TemporaryDirectory(prefix="wtns005-frozen-selector-") as tmp:
        incumbent, menu = load_frozen(Path(tmp))
        for case_id, case in all_cases.items():
            root = packet.parent.resolve()
            raw = sources[case_id] = sources_for(case, root)
            original = measure(case, raw, lambda:incumbent_menu(case,root,incumbent,menu),
                               incumbent, menu, repeats)
            spend = original["trace"]["token_charge"]
            matched = measure(case, raw, lambda:contextual_menu(case,root,menu,spend),
                              incumbent, menu, repeats)
            full = measure(case, raw, lambda:contextual_menu(case,root,menu,MAX_TOKENS),
                           incumbent, menu, repeats)
            predictions[case_id] = dict(zip(ARMS,(original,matched,full),strict=True))
    return all_cases, sources, predictions


def review_packet(packet_sha, cases, raw, rows):
    public, mapping = {}, {}
    for case_id, arms in rows.items():
        case = cases[case_id]
        shown = {}
        region_map, arm_map = {}, {}
        for arm, result in arms.items():
            arm_id = digest(f"{packet_sha}/{case_id}/{arm}".encode())[:10]
            proposals = []
            for record in result["proposals"]:
                p = record["proposal"]
                side = record["side"]
                proposals.append({"id":p["id"],"side":side,"evidence":p["evidence"],
                                  "text":p["proposition"],"role":p["role"],"polarity":p["polarity"]})
            shown[arm_id] = proposals
            regions = result["regions"]
            ranked = sorted(regions,key=lambda r:digest(
                f"{packet_sha}/{case_id}/{r['side']}/{r['evidence']['span_sha256']}".encode()))
            sample = []
            for r in ranked[:REVIEW_REGIONS]:
                spans = [r["evidence"], *r.get("context",[])]
                context = "|".join(f"{s['byte_start']}:{s['byte_end']}:{s['span_sha256']}" for s in spans)
                ident = digest(f"{case_id}/{r['side']}/{r['evidence']['span_sha256']}/"
                               f"{r['heading']}/{context}".encode())[:18]
                sample.append(ident)
                if ident not in region_map:
                    region_map[ident] = {
                        "side":r["side"], "heading":r["heading"],
                        "source_regions":[{"span":span,"text":checked_span(case,raw[case_id],span,r["side"])}
                                          for span in spans],
                    }
            # Sample membership is kept with the scorer, separate from the blinded review.
            arm_map[arm_id] = {"arm":arm, "region_sample":sample}
        public[case_id] = {"question":case["question"], "proposal_bundles":dict(sorted(shown.items())),
                           "region_sample":dict(sorted(region_map.items()))}
        mapping[case_id] = arm_map
    return public, mapping


def run(packet, commitment, evaluator, out):
    freeze_ = verify_definition(evaluator)
    require(freeze_["python"] == platform.python_version(), "prediction runtime changed")
    arm_manifests()
    committed = load(commitment)
    packet_sha = pin(packet)
    require(committed["packet_sha256"] == packet_sha, "input packet fails reviewer pin")
    require(len(committed["references_sha256"]) == 64, "reference commitment missing")
    out.mkdir(exist_ok=False,parents=True)
    write(out / "run-start.json", {"packet_sha256":packet_sha,"reviewer_commitment_sha256":pin(commitment),
                                  "evaluator_sha256":pin(evaluator),"reference_bytes_read":False})
    cases, raw, predictions = execution(packet,TIMING_REPEATS)
    pred_path = out / "predictions.json"
    write(pred_path, {"packet_sha256":packet_sha,"cases":predictions})
    blind, mapping = review_packet(packet_sha, cases, raw, predictions)
    blind_path = out / "review-input.json"
    write(blind_path, {"cases":blind})
    map_path = out / "score-map.json"
    write(map_path, {"cases":mapping})
    write(out / "prediction-receipt.json", {
        "packet_sha256":packet_sha, "reviewer_commitment_sha256":pin(commitment),
        "references_sha256_from_commitment":committed["references_sha256"],
        "evaluator_sha256":pin(evaluator),"predictions_sha256":pin(pred_path),
        "review_input_sha256":pin(blind_path),"score_map_sha256":pin(map_path),
        "source_refs_verified":sum(arm["valid_spans"] for case in predictions.values() for arm in case.values()),
        "cases":len(cases),"reference_bytes_read":False,
    })


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    create = modes.add_parser("freeze")
    create.add_argument("out", type=Path)
    predict = modes.add_parser("run")
    for name in ("packet","commitment","evaluator","out"):
        predict.add_argument(name,type=Path)
    args = parser.parse_args()
    if args.mode == "freeze":
        freeze(args.out)
    else:
        run(args.packet,args.commitment,args.evaluator,args.out)


if __name__ == "__main__":
    main()
