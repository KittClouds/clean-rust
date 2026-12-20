"""Phase 0 re-score of the R13 locked predictions under scorer v04 (partition-invariant correction).

Reads the frozen primary and gold-upstream prediction files (hash-checked against their locks), never writes to them.
Writes a NEW receipt under phase0-capability-anatomy/receipts/. v03 receipt is left untouched.
"""
import hashlib, importlib.util, json, sys, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REL = HERE.parent
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev" / "dev"
RECEIPTS = HERE / "receipts"
# The release receipts folder holds the primary-only receipt.
V03_RECEIPT = REL / "receipts" / "DEVELOPMENT_METRICS_R13_PRIMARY_ONLY_V01.json"

LANES = ["K0_PRIOR", "K0_LEX", "K1_RANDOM", "K2_PRETRAINED", "K3_LAYER_MIX"]
SEEDS = [101, 202, 303]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def rows(p):
    return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]


def load(path):
    spec = importlib.util.spec_from_file_location("scorer_v04", path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def score_file(S, inputs, targets, source, pred_path):
    preds = rows(pred_path)
    scored = []
    for x, y, s, pr in zip(inputs, targets, source, preds):
        if x["document_id"] != y["document_id"] or x["document_id"] != pr["document_id"]:
            raise SystemExit("join mismatch")
        scored.append({"family": s["family_id"], "root": s["counterfactual_root_id"], "sibling": s["sibling_index"],
                       "variant": s["variant_index"], "metrics": S.metric_doc(x["text"], y, pr["prediction"])})
    return scored


def summarise(S, scored):
    roots = {}
    for root in sorted({r["root"] for r in scored}):
        docs = [r for r in scored if r["root"] == root]
        roots[root] = {"documents": len(docs), "complete_root_exact": len(docs) == 4 and all(r["metrics"]["complete_document_exact"] for r in docs),
                       "metrics": S.aggregate(docs)}
    return {"overall": S.aggregate(scored),
            "family_metrics": {f: S.aggregate([r for r in scored if r["family"] == f]) for f in sorted({r["family"] for r in scored})},
            "counterfactual_roots": {"count": len(roots), "complete_root_exact": sum(v["complete_root_exact"] for v in roots.values()),
                                     "family_vector": [int(roots[k]["complete_root_exact"]) for k in sorted(roots)]}}


def key_metrics(o):
    return {
        "complete_document_exact": o["complete_document_exact"],
        "complete_document_rate": o["complete_document_rate"],
        "singleton_correct": o["singleton_mentions"]["correct_singletons"],
        "singleton_gold": o["singleton_mentions"]["gold_singletons"],
        "singleton_accuracy": o["singleton_mentions"]["accuracy"],
        "boundary_f1": o["boundary_only"]["f1"],
        "span_f1": o["mention_span_type"]["f1"],
        "coref_pairwise_f1": o["coreference_pairwise"]["f1"],
        "event_f1": o["event_detection"]["f1"],
        "relation_directed_f1": o["relation_directed"]["f1"],
        "relation_symmetric_f1": o["relation_symmetric"]["f1"],
        "relation_reciprocal_f1": o["relation_reciprocal"]["f1"],
        "complete_record_f1": o["complete_record"]["f1"],
        "false_merge_count": o["false_merge_count"],
    }


def main():
    S = load(REL / "phase0-capability-anatomy" / "score_r13_v04_phase0.py")
    scorer_path = HERE / "score_r13_v04_phase0.py"
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    source = rows(DATA / "source_map.jsonl")
    if not (len(inputs) == len(targets) == len(source) == 640):
        raise SystemExit("alignment")

    v03 = json.loads(V03_RECEIPT.read_text(encoding="utf-8"))
    locks = {(l["lane"], l["seed"]): l for l in v03["primary_locks"]}

    out = {"schema": "ff-kestrel-00n.r13-phase0-rescore-v04.v1", "scorer": {"path": "phase0-capability-anatomy/score_r13_v04_phase0.py",
           "sha256": sha(scorer_path), "correction_diff": "phase0-capability-anatomy/receipts/SCORER_V03_TO_V04_DIFF_PHASE0_R13.diff"},
           "source_receipt_v03": {"path": "receipts/DEVELOPMENT_METRICS_R13_PRIMARY_ONLY_V01.json", "sha256": sha(V03_RECEIPT)},
           "development_only": True, "qual_access": False, "protected_access": False, "model_forward_executed": False,
           "primary": {}, "gold_upstream_diagnostic": {}, "comparison_v03_to_v04": {}}
    t0 = time.time()
    for lane in LANES:
        for seed in ([101] if lane == "K0_PRIOR" else SEEDS):
            d = PILOT / "predictions" / lane / f"seed-{seed}"
            pp = d / "dev-predictions.jsonl"
            if sha(pp) != locks[(lane, seed)]["prediction_sha256"]:
                raise SystemExit(f"prediction hash mismatch {lane} {seed}")
            scored = score_file(S, inputs, targets, source, pp)
            s = summarise(S, scored)
            out["primary"].setdefault(lane, {})[str(seed)] = {**s, "prediction_sha256": sha(pp)}
            v3 = v03["conditions"][lane][str(seed)]["overall"]
            out["comparison_v03_to_v04"][f"{lane}/{seed}"] = {"v03": key_metrics(v3), "v04": key_metrics(s["overall"])}
    for seed in (101, 202):
        d = PILOT / "predictions" / "K0_LEX" / f"seed-{seed}" / "gold-upstream"
        lk = json.loads((d / "GOLD_UPSTREAM_LOCK.json").read_text(encoding="utf-8"))
        pp = d / "gold-upstream-predictions.jsonl"
        if sha(pp) != lk["prediction_file_sha256"] or not lk.get("diagnostic_only"):
            raise SystemExit("gold-upstream lock mismatch")
        scored = score_file(S, inputs, targets, source, pp)
        s = summarise(S, scored)
        out["gold_upstream_diagnostic"][f"K0_LEX/{seed}"] = {**s, "prediction_sha256": sha(pp), "lock_sha256": sha(d / "GOLD_UPSTREAM_LOCK.json"),
                                                            "validity": "valid diagnostic: lock hash and diagnostic_only verified; gold entity identity supplied; gold record labels not supplied; not end-to-end"}
    out["gold_upstream_not_scored"] = {"K0_LEX/303": "partial (45 of 640 lines), no lock; not scored", "other_lanes": "not started"}
    out["seconds"] = round(time.time() - t0, 1)
    RECEIPTS.mkdir(parents=True, exist_ok=True)
    dst = RECEIPTS / "DEVELOPMENT_METRICS_R13_V04_PHASE0_RESCORE_V01.json"
    if dst.exists():
        raise SystemExit("refusing to overwrite")
    dst.write_text(json.dumps(out, sort_keys=True, indent=1), encoding="utf-8")
    print("wrote", dst, out["seconds"], "s")


if __name__ == "__main__":
    main()
