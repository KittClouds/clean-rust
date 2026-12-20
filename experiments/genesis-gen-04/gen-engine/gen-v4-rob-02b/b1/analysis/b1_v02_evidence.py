"""ROB-02B B1 V02: consolidate blind annotations, compute span ids, and evaluate the supported need
with the frozen ROB-02A operator (gamma/evaluate). No relevance information is used to select
observations; the operator is imported, not modified.

Outputs (local, contain source-quoted groundings; not for registration):
  v02/B1_V02_TYPED_OBSERVATIONS.json   all annotated passages, coverage + observations + span ids
  v02/B1_V02_EVIDENCE_RFC3986_N2.json  evidence bundle for rfc3986-N2 under the frozen operator
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
B1 = os.path.dirname(HERE)
OP_DIR = os.path.abspath(os.path.join(B1, "..", "..", "gen-v4-rob-02a", "analysis"))
sys.path.insert(0, OP_DIR)
import rob02a_operator as OP  # noqa: E402  (frozen; read-only use)

SAMPLE = json.load(open(os.path.join(B1, "v02", "ANNOTATION_SAMPLE_V02.json"), encoding="utf-8"))


def load_inputs():
    texts = {}
    for n in range(1, 7):
        for p in json.load(open(os.path.join(B1, "v02", "annot_inputs", f"batch_{n:02d}.json"), encoding="utf-8"))["passages"]:
            texts[p["passage_id"]] = p["text"]
    return texts


def load_outputs():
    ann = {}
    for n in range(1, 7):
        for a in json.load(open(os.path.join(B1, "v02", "annot_outputs", f"batch_{n:02d}.json"), encoding="utf-8"))["annotations"]:
            ann[a["passage_id"]] = a
    return ann


def span_of(text, grounding):
    s = text.find(grounding)
    if s < 0:
        return None
    return s, s + len(grounding)


def main():
    texts = load_inputs()
    ann = load_outputs()
    typed = {}
    grounded = set()
    failures = []
    wit_all = []
    for pid in sorted(ann):
        a = ann[pid]
        rows = []
        for i, o in enumerate(a["observations"]):
            sp = span_of(texts[pid], o["grounding"])
            if sp is None or len(o["grounding"].split()) > 40:
                failures.append({"passage_id": pid, "index": i, "reason": "grounding_not_exact_or_long"})
                rows.append({**o, "span_id": None})
                continue
            sid = f"{pid}@{sp[0]}-{sp[1]}"
            grounded.add(sid)
            rows.append({**o, "span_id": sid})
            pred = o["predicate"]
            # witnesses are only produced for closed-vocabulary predicates; others stay recorded
            wit_all.append({
                "wid": f"{pid}#{i}", "doc": pid.rsplit("-P", 1)[0], "pred": pred,
                "a1": {"id": o["operand1"]["entity"], "kind": o["operand1"]["kind"], "gran": o["granularity1"]},
                "a2": {"id": o["operand2"]["entity"], "kind": o["operand2"]["kind"], "gran": o["granularity2"]},
                "order": o["order"], "sigma": o["scope"], "t": o["revision"], "p": o["polarity"],
                "m": o["modality"], "alpha": o["authority"], "rho": [sid], "text": o["grounding"],
            })
        typed[pid] = {"coverage": a["coverage"], "observations": rows}
    # not_annotated: unsampled passages of the four selected development roots (coordinator-only)
    dev_roots = ["arxiv-2203.02155", "arxiv-2204.05862", "arxiv-2212.08073", "rfc4122", "rfc9562",
                 "rfc1023-rebalancing-coherence", "pypa-versioning-discussion"]
    seg = json.load(open(os.path.join(B1, "receipts", "B1_SEGMENTATION_ALL_V01.json"), encoding="utf-8"))["documents"]
    not_ann = 0
    for d in dev_roots:
        for i in range(len(seg[d]["passages"])):
            pid = f"{d}-P{i:04d}"
            if pid not in ann:
                not_ann += 1
    out = {
        "schema": "rob02b.b1_v02_typed_observations/v01",
        "annotated_passages": len(ann),
        "coverage_counts": {c: sum(1 for v in typed.values() if v["coverage"] == c)
                            for c in ("observed", "no_relation_asserted")},
        "not_annotated_passages_in_selected_dev_roots": not_ann,
        "grounding_failures": failures,
        "observations_total": sum(len(v["observations"]) for v in typed.values()),
        "passages": typed,
    }
    json.dump(out, open(os.path.join(B1, "v02", "B1_V02_TYPED_OBSERVATIONS.json"), "w", encoding="utf-8"),
              indent=1, ensure_ascii=False)

    # Evidence bundle for rfc3986-N2 over the supported root's witnesses only.
    root_wits = [w for w in wit_all if w["doc"] == "rfc3986" and w["pred"] in OP.SIGNATURES]
    queries = {
        "rfc3986-N2/reserved": {"pred": "member_of", "slots": ["?X", "reserved"]},
        "rfc3986-N2/unreserved": {"pred": "member_of", "slots": ["?X", "unreserved"]},
    }
    bundle = {"schema": "rob02b.b1_v02_evidence_bundle/v01", "need": "rfc3986-N2",
              "need_text": "Which characters are reserved as delimiters in a URI, and which are unreserved?",
              "witness_count": len(root_wits), "queries": {}}
    for qname, Q in queries.items():
        recs = OP.evaluate(Q, root_wits, grounded)
        states = {}
        for w in root_wits:
            r = recs[w["wid"]]
            states.setdefault(r["state"], []).append({
                "wid": w["wid"], "entity": w["a1"]["id"], "against": w["a2"]["id"], "reason": r["reason"]})
        bundle["queries"][qname] = {"query": Q,
                                    "state_counts": {k: len(v) for k, v in states.items()},
                                    "by_state": states}
    json.dump(bundle, open(os.path.join(B1, "v02", "B1_V02_EVIDENCE_RFC3986_N2.json"), "w", encoding="utf-8"),
              indent=1, ensure_ascii=False)
    print("annotated", len(ann), "observations", out["observations_total"], "failures", len(failures),
          "not_annotated(dev)", not_ann, "rfc3986 member_of/other witnesses", len(root_wits))
    for qname in queries:
        print(qname, bundle["queries"][qname]["state_counts"])


if __name__ == "__main__":
    main()
