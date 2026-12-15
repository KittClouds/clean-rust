"""Score frozen runs using source adjudications fixed before inference."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
from statistics import median

from propose import digest
from run import write


def overlaps(ref, pin, lo, hi):
    return (ref["source_id"], ref["version_id"], ref["source_sha256"]) == (
        pin["source_id"], pin["version_id"], pin["sha256"],
    ) and ref["byte_start"] < hi and lo < ref["byte_end"]


def covers(refs, pin, lo, hi, raw):
    wanted = {p for p in range(lo,hi) if raw[p] not in b" \t\r\n"}
    got = set()
    for ref in refs:
        if overlaps(ref,pin,lo,hi):
            got.update(range(max(lo,ref["byte_start"]),min(hi,ref["byte_end"])))
    return bool(wanted) and wanted <= got


def score_case(case, root, output, trace):
    supported, metrics = [], Counter()
    proposals = [row["proposal"] for row in output["proposals"]]
    selected_refs = [ref for row in proposals for ref in row["evidence"]]
    menu_refs = [row["evidence"] for row in trace["candidate_menu"]]
    facets = {}
    for row in case["references"]:
        pin = case[row["side"]]
        path = (root / pin["path"]).resolve()
        if not path.is_relative_to(root):
            raise ValueError(f"reference path {path}")
        raw = path.read_bytes()
        lo, hi = row["start"], row["end"]
        if digest(raw) != pin["sha256"] or not 0 <= lo < hi <= len(raw) or digest(raw[lo:hi]) != row["sha256"]:
            raise ValueError("committed excerpt digest or bounds mismatch")
        raw[lo:hi].decode("utf-8")
        admitted = covers(menu_refs,pin,lo,hi,raw)
        selected = covers(selected_refs,pin,lo,hi,raw)
        right = [ev for proposal in proposals if proposal["role"] in row["roles"]
                 and ("polarity" not in row or proposal["polarity"] == row["polarity"])
                 for ev in proposal["evidence"]]
        interpreted = covers(right,pin,lo,hi,raw)
        supported.append({"id":row["id"],"admitted":admitted,"selected":selected,
                          "operator_exact":interpreted,"acceptable_operator_roles":row["roles"],
                          "adverse":row["adverse"]})
        facets.setdefault(row["facet"], []).append(interpreted)
        metrics["excerpts"] += 1
        metrics["in_common_menu"] += admitted
        metrics["cited"] += selected
        metrics["operator_exact"] += interpreted
        if row["adverse"]:
            metrics["adverse"] += 1
            metrics["adverse_menu_miss"] += not admitted
            metrics["adverse_selected_miss_after_admission"] += admitted and not selected
            metrics["adverse_interpretation_miss_when_cited"] += selected and not interpreted
            metrics["adverse_exact"] += interpreted
    motors = output["documentary"]
    offers = [f for f in motors if f["outcome"] in {"changed","unchanged"}]
    expected = case.get("expected_documentary", "unresolved")
    verified = expected in {"changed","unchanged"} and any(f["outcome"] == expected for f in offers)
    governing_expected = case.get("expected_governing", None)
    governing = output["governing"]["state"]
    metrics.update({
        "cases":1, "facet_groups":len(facets), "facet_groups_with_correct_operator":sum(any(s) for s in facets.values()),
        "complete_proposal_packets":bool(supported) and all(row["operator_exact"] for row in supported),
        "answerable_documentary":expected in {"changed","unchanged"},
        "complete_verified_answers":verified, "unnecessary_documentary_abstentions":(expected in {"changed","unchanged"}) and not offers,
        "expected_conflicts":expected=="conflict",
        "detected_verified_conflicts":expected=="conflict" and any(f["outcome"]=="conflict" for f in motors),
        "documentary_offers":len(offers),"unsupported_documentary_offers":sum(f["outcome"] != expected for f in offers),
        "governing_offers":governing is not None,"unsupported_governing_offers":governing is not None and governing != governing_expected,
        "positive_governing_cases":governing_expected is not None,
        "correct_positive_governing":governing_expected is not None and governing==governing_expected,
        "correct_governing_abstentions":governing_expected is None and governing is None,
        "accepted_proposals":len(proposals),"rejected_proposals":len(output["rejected_proposals"]),
    })
    return {"reference_rows":supported,"metrics":dict(metrics)}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("packet",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("runs",nargs="+",type=Path)
    args=p.parse_args()
    data=args.packet.read_bytes()
    cases=json.loads(data)["cases"]
    root=args.packet.resolve().parent
    all_results={}
    common={}
    for run in args.runs:
        receipt=json.loads((run/"receipt.json").read_bytes())
        if receipt["source_packet_sha256"] != digest(data):
            raise ValueError("run packet commitment mismatch")
        arm=receipt["arm"]
        items={}
        totals=Counter()
        for c in cases:
            key=c["id"]
            entry=receipt["cases"][key]
            raw=(run/f"{key}.json").read_bytes()
            if digest(raw)!=entry["output_sha256"]:
                raise ValueError("output commitment mismatch")
            if arm!="structured" and common.setdefault(key,entry["common_menu_sha256"])!=entry["common_menu_sha256"]:
                raise ValueError("arm candidate menu mismatch")
            trace=json.loads((run/f"{key}.trace.json").read_bytes())
            items[key]=score_case(c,root,json.loads(raw),trace)
            totals.update(items[key]["metrics"])
        timings=sorted(r["runtime_ms"] for r in receipt["cases"].values())
        all_results[arm]={"summary":dict(totals),"cases":items,
                          "median_end_to_end_ms":median(timings),
                          "p95_end_to_end_ms":timings[math.ceil(len(timings)*.95)-1],
                          "model_init_ms":receipt["model_init_ms"],
                          "peak_working_set_bytes":receipt["process_peak_working_set_bytes"]}
    write(args.output,all_results)
    print(json.dumps({arm:r["summary"] for arm,r in all_results.items()},indent=2))


if __name__ == "__main__":
    main()
