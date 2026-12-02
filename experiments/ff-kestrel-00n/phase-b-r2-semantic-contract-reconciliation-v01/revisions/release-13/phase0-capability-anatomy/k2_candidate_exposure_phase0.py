"""Phase 0: candidate exposure. Is each gold mention span / gold evidence span even in the decoder's enumerated candidate set?

This bounds recoverable performance independently of any learned score. Reads the frozen DEV inputs, the cached
offsets index and the DEV gold targets (after the predictions were committed). No model forward pass.
Writes one receipt under phase0-capability-anatomy/receipts/.
"""
import collections, hashlib, json, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REL = HERE.parent
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev" / "dev"
FEAT = PILOT / "features" / "pretrained"
sys.path.insert(0, str(PILOT))
import predict_r13 as P  # noqa: E402
from pilot_tasks import byte_maps, find_token_span  # noqa: E402


def jl(p):
    return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def main():
    lock = json.loads((HERE / "diagnostics" / "K2_PRETRAINED_seed101_subset16" / "PHASE0_DIAGNOSTIC_LOCK.json").read_text(encoding="utf-8"))
    inputs = jl(DATA / "input.jsonl")
    targets = jl(DATA / "targets.jsonl")
    srcmap = jl(DATA / "source_map.jsonl")
    index = json.loads((FEAT / "dev-index.json").read_text(encoding="utf-8"))
    roots = set(lock["roots"])
    idx = [i for i, r in enumerate(srcmap) if r["counterfactual_root_id"] in roots]

    mention = collections.Counter(); evid = collections.Counter(); by_family = collections.defaultdict(collections.Counter)
    misses = []
    for d in idx:
        text = inputs[d]["text"]; gold = targets[d]; offsets = index[d]["offsets_char"]
        c2b, b2c = byte_maps(text)
        mention_keys = set(P.all_span_keys(offsets, P.CFG["model"]["candidate_span_max_width_tokens"]))
        ev_keys = set(P.evidence_keys(offsets, text, P.CFG["model"]["evidence_candidate_span_max_width_tokens"]))
        fam = srcmap[d]["family_id"]
        for m in gold["mentions"]:
            mention["gold_mentions"] += 1; by_family[fam]["gold_mentions"] += 1
            hit = find_token_span(text, offsets, m["span"], c2b, b2c, evidence=False)
            if hit is None:
                mention["alignment_failed"] += 1; by_family[fam]["alignment_failed"] += 1; continue
            ok = (hit["start"], hit["end"]) in mention_keys
            mention["exposed" if ok else "not_exposed"] += 1
            by_family[fam]["exposed" if ok else "not_exposed"] += 1
            if not ok and len(misses) < 12:
                misses.append({"document_id": gold["document_id"], "family": fam, "span": m["span"]["text"][:60], "token_span": [hit["start"], hit["end"]],
                               "width_tokens": hit["end"] - hit["start"]})
        for r in gold["semantic_records"]:
            for alt in r["evidence_alternatives"][:1]:
                evid["gold_evidence_alternatives"] += 1; by_family[fam]["gold_evidence_alternatives"] += 1
                all_ok = True; any_align_fail = False
                for s in alt:
                    hit = find_token_span(text, offsets, s, c2b, b2c, evidence=True)
                    if hit is None:
                        any_align_fail = True; continue
                    if (hit["start"], hit["end"], hit["trim_left"]) not in ev_keys:
                        all_ok = False
                if any_align_fail:
                    evid["alignment_failed"] += 1; by_family[fam]["ev_alignment_failed"] += 1
                elif all_ok:
                    evid["exposed"] += 1; by_family[fam]["ev_exposed"] += 1
                else:
                    evid["not_exposed"] += 1; by_family[fam]["ev_not_exposed"] += 1

    def rate(n, d):
        return None if not d else n / d

    out = {"schema": "ff-kestrel-00n.r13-phase0-candidate-exposure.v1",
           "rule": "gold mention exposed iff its token span is in all_span_keys(offsets, width 32); gold evidence span exposed iff (start,end,trim) is in evidence_keys(offsets, text, width 48)",
           "documents": len(idx), "roots": sorted(roots), "lock_sha256_of_predictions_checked": lock["native_predictions_sha256"],
           "development_only": True, "qual_access": False, "protected_access": False,
           "mention_exposure": {**dict(mention), "exposure_rate": rate(mention["exposed"], mention["gold_mentions"])},
           "evidence_exposure_first_alternative": {**dict(evid), "exposure_rate": rate(evid["exposed"], evid["gold_evidence_alternatives"])},
           "by_family": {f: dict(c) for f, c in sorted(by_family.items())},
           "example_unexposed_mentions": misses}
    dst = HERE / "receipts" / "K2_SEED101_CANDIDATE_EXPOSURE_PHASE0_R13_V01.json"
    if dst.exists():
        raise SystemExit("refusing to overwrite")
    dst.write_text(json.dumps(out, indent=1, sort_keys=True), encoding="utf-8")
    print(json.dumps({k: out[k] for k in ("mention_exposure", "evidence_exposure_first_alternative")}, indent=1))


if __name__ == "__main__":
    main()
