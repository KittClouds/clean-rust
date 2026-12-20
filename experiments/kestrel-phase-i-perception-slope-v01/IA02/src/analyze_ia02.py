"""CPU-only IA02 analysis of already committed IA01 predictions and Phase 0 logits.

This script does not import Torch/Transformers, execute an encoder, load feature
tensors, train a model, or modify historical artifacts. See the frozen IA02
analysis contract for metric definitions and scope.
"""
from __future__ import annotations

import hashlib
import json
import math
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np


ROOT = Path(__file__).resolve().parents[4]
PHASE = ROOT / "experiments/kestrel-phase-i-perception-slope-v01"
IA02 = PHASE / "IA02"
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
DEV = REL / "pilot/dataset-r13-unique-train-full-dev/dev"
DEV_INDEX = REL / "pilot/features/pretrained/dev-index.json"
METRICS = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA01\scoring\IA01_DEV_METRICS_V01.json")
RUNS = Path(r"D:\kestrel-heavy\kestrel-phase-i-perception-slope-v01\runs\IA01")
P0 = REL / "phase0-capability-anatomy"
P0_DIAG = P0 / "diagnostics/K2_PRETRAINED_seed101_mention_audit"
P0_LOCK = P0 / "diagnostics/K2_PRETRAINED_seed101_subset16/native/predictions.jsonl"
CONTRACT = IA02 / "IA02_ANALYSIS_CONTRACT_V01.json"
MAX_WIDTH = 32
ENTITY_TYPES = ["person", "organization", "place", "object", "animal", "event", "unknown"]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def f1(tp: int, fp: int, fn: int) -> dict:
    p = tp / (tp + fp) if tp + fp else 0.0
    r = tp / (tp + fn) if tp + fn else 0.0
    return {"tp": tp, "fp": fp, "fn": fn, "precision": p, "recall": r,
            "f1": 2 * p * r / (p + r) if p + r else 0.0}


def summarize_values(values: list[float]) -> dict | None:
    if not values:
        return None
    a = np.asarray(values, dtype=np.float64)
    return {"n": int(a.size), "mean": float(a.mean()), "median": float(np.median(a)),
            "min": float(a.min()), "p10": float(np.quantile(a, .1)), "p90": float(np.quantile(a, .9)),
            "max": float(a.max())}


def expected_hashes(contract: dict) -> dict[str, str]:
    return {row["path"]: row["sha256"] for row in contract["source_populations"]}


def verify_sources(contract: dict) -> list[dict]:
    results = []
    for relative, expected in expected_hashes(contract).items():
        path = Path(relative) if Path(relative).is_absolute() else ROOT / relative
        actual = sha256(path)
        if actual != expected:
            raise RuntimeError(f"source hash mismatch: {path} expected {expected}, got {actual}")
        results.append({"path": relative, "sha256": actual, "verified": True})
    return results


def byte_maps(text: str) -> tuple[list[int], dict[int, int]]:
    c2b = [0]
    for char in text:
        c2b.append(c2b[-1] + len(char.encode("utf-8")))
    return c2b, {byte: char for char, byte in enumerate(c2b)}


def token_key_for_gold(text: str, offsets: list[list[int]], span: dict) -> tuple[int, int] | None:
    """Replicate the frozen R13 mention-span alignment without importing its model stack."""
    c2b, b2c = byte_maps(text)
    start_b, end_b = span["start_byte"], span["end_byte"]
    if start_b not in b2c or end_b not in b2c:
        return None
    start_c, end_c = b2c[start_b], b2c[end_b]
    for i, (a, b) in enumerate(offsets):
        if b <= a or a > start_c or b <= start_c:
            continue
        for j in range(i, len(offsets)):
            c, d = offsets[j]
            if d <= c or c > end_c or d < end_c or a > start_c or d < end_c:
                continue
            if not (text[a:start_c].isspace() or a == start_c):
                continue
            if not (text[end_c:d].isspace() or d == end_c):
                continue
            if text[start_c:end_c] != span["text"]:
                continue
            if start_c - a not in (0, 1):
                continue
            return i, j + 1
    return None


def all_span_keys(offsets: list[list[int]], max_width: int) -> list[tuple[int, int]]:
    valid = [i for i, (a, b) in enumerate(offsets) if b > a]
    return [(i, j + 1) for pos, i in enumerate(valid)
            for j in valid[pos:pos + max_width] if j - i + 1 <= max_width]


def emitted_bytes(text: str, offsets: list[list[int]], key: tuple[int, int]) -> tuple[int, int]:
    a = offsets[key[0]][0]
    b = offsets[key[1] - 1][1]
    while a < b and text[a].isspace():
        a += 1
    while b > a and text[b - 1].isspace():
        b -= 1
    c2b, _ = byte_maps(text)
    return c2b[a], c2b[b]


def relation_tags(pred: tuple[int, int], gold_spans: list[tuple[int, int]]) -> set[str]:
    tags: set[str] = set()
    ps, pe = pred
    for gs, ge in gold_spans:
        if ps == gs and pe == ge:
            continue
        if ps < ge and gs < pe:
            if gs <= ps and pe <= ge:
                tags.add("truncated")
            elif ps <= gs and ge <= pe:
                tags.add("expanded")
            else:
                tags.add("partial_overlap")
    if not tags and not any(ps < ge and gs < pe for gs, ge in gold_spans):
        tags.add("disjoint_false_admission")
    return tags


def doc_span_widths(text: str, offsets: list[list[int]], mentions: list[dict]) -> dict[tuple[int, int], int | None]:
    out = {}
    for m in mentions:
        key = token_key_for_gold(text, offsets, m["span"])
        out[(m["span"]["start_byte"], m["span"]["end_byte"])] = None if key is None else key[1] - key[0]
    return out


def width_bucket(width: int | None) -> str:
    if width is None: return "unalignable"
    if width == 1: return "1"
    if width <= 4: return "2-4"
    if width <= 8: return "5-8"
    if width <= 16: return "9-16"
    return "17-32"


def analyze_ia01(contract: dict, hashes: list[dict]) -> tuple[dict, list[dict]]:
    inputs = read_jsonl(DEV / "input.jsonl")
    targets = read_jsonl(DEV / "targets.jsonl")
    source_map = read_jsonl(DEV / "source_map.jsonl")
    index = json.loads(DEV_INDEX.read_text(encoding="utf-8"))
    metrics = json.loads(METRICS.read_text(encoding="utf-8"))
    if not (len(inputs) == len(targets) == len(source_map) == len(index) == 640):
        raise RuntimeError("expected aligned 640-document IA01/DEV population")
    by_id = {r["document_id"]: i for i, r in enumerate(inputs)}
    if len(by_id) != len(inputs):
        raise RuntimeError("duplicate DEV document id")
    for i in range(len(inputs)):
        did = inputs[i]["document_id"]
        if any(row["document_id"] != did for row in (targets[i], source_map[i], index[i])):
            raise RuntimeError(f"DEV row alignment failure at {i}")

    expected_predictions = {(r["arm"], str(r["seed"])): r["prediction_sha256"] for r in metrics["prediction_commits"]}
    result: dict = {"schema": "kestrel.ia02.error-anatomy.v1", "source_hashes": hashes,
                    "population": {"documents": 640, "families": sorted({r["family_id"] for r in source_map}),
                                   "independent_roots": len({r["counterfactual_root_id"] for r in source_map}),
                                   "family_units": {fam:{"documents":sum(r["family_id"]==fam for r in source_map),
                                                         "roots":len({r["counterfactual_root_id"] for r in source_map if r["family_id"]==fam}),
                                                         "unique_texts":len({r["text_sha256"] for r in source_map if r["family_id"]==fam})}
                                                   for fam in sorted({r["family_id"] for r in source_map})},
                                   "developmental_reuse": True, "prediction_scores_retained": False},
                    "run_results": {}, "family_results": {}, "root_results": {},
                    "width_results": {}, "nested_mentions": {}, "diagnostic_limits": []}
    minimal: list[dict] = []
    root_arm_counts: dict[tuple[str, str, str], Counter] = defaultdict(Counter)
    family_arm_counts: dict[tuple[str, str, str], Counter] = defaultdict(Counter)

    for arm in ("uniform_control", "overlap_curriculum"):
        for seed in ("101", "202", "303"):
            pred_path = RUNS / arm / "prediction_workspace/predictions/K2_PRETRAINED" / f"seed-{seed}/dev-predictions.jsonl"
            actual = sha256(pred_path)
            if actual != expected_predictions[(arm, seed)]:
                raise RuntimeError(f"locked prediction hash mismatch: {arm}/{seed}")
            rows = read_jsonl(pred_path)
            if len(rows) != 640:
                raise RuntimeError(f"expected 640 predictions for {arm}/{seed}, got {len(rows)}")
            pred_by_id = {r["document_id"]: r["prediction"] for r in rows}
            if set(pred_by_id) != set(by_id):
                raise RuntimeError(f"prediction document identity mismatch for {arm}/{seed}")
            typed = Counter(); boundary = Counter(); errors = Counter()
            by_family = defaultdict(Counter); by_root = defaultdict(Counter); by_width = defaultdict(Counter)
            nested = Counter(); cap_docs = 0; candidate_drops = 0; record_drops = 0
            witness_candidates: dict[str, list[dict]] = defaultdict(list)
            for i, inp in enumerate(inputs):
                did = inp["document_id"]
                gold = targets[i]["mentions"]
                pred = pred_by_id[did].get("mentions", [])
                src = source_map[i]
                family, root = src["family_id"], src["counterfactual_root_id"]
                offsets = index[i]["offsets_char"]
                gold_keys = {(m["span"]["start_byte"], m["span"]["end_byte"], m["entity_type"]) for m in gold}
                pred_keys = {(m["span"]["start_byte"], m["span"]["end_byte"], m["entity_type"]) for m in pred}
                gold_boundaries = {(a, b) for a, b, _ in gold_keys}
                pred_boundaries = {(a, b) for a, b, _ in pred_keys}
                tp_t = len(gold_keys & pred_keys); fp_t = len(pred_keys - gold_keys); fn_t = len(gold_keys - pred_keys)
                tp_b = len(gold_boundaries & pred_boundaries); fp_b = len(pred_boundaries - gold_boundaries); fn_b = len(gold_boundaries - pred_boundaries)
                typed.update(tp=tp_t, fp=fp_t, fn=fn_t); boundary.update(tp=tp_b, fp=fp_b, fn=fn_b)
                for bucket in (by_family[family], by_root[root], family_arm_counts[(arm, seed, family)], root_arm_counts[(arm, seed, root)]):
                    bucket.update(tp=tp_t, fp=fp_t, fn=fn_t, boundary_tp=tp_b, boundary_fp=fp_b, boundary_fn=fn_b)

                gold_by_boundary = defaultdict(list)
                for g in gold:
                    gold_by_boundary[(g["span"]["start_byte"], g["span"]["end_byte"])].append(g)
                widths = doc_span_widths(inp["text"], offsets, gold)
                gold_spans = [(a, b) for a, b in gold_boundaries]
                for g in gold:
                    a, b = g["span"]["start_byte"], g["span"]["end_byte"]
                    w = widths.get((a, b))
                    bucket_name = "unalignable" if w is None else ("1" if w == 1 else ("2-4" if w <= 4 else ("5-8" if w <= 8 else "9-32" if w <= 32 else ">32")))
                    correct = (a, b, g["entity_type"]) in pred_keys
                    bw = by_width[bucket_name]
                    bw["gold"] += 1; bw["exact_typed_recovered"] += int(correct)
                    fitbucket = family_arm_counts[(arm, seed, family)]
                    fitbucket.setdefault("width_gold", Counter())[bucket_name] += 1
                    fitbucket.setdefault("width_recovered", Counter())[bucket_name] += int(correct)
                    key = token_key_for_gold(inp["text"], offsets, g["span"])
                    enumerated = key is not None and key[1] - key[0] <= MAX_WIDTH and emitted_bytes(inp["text"], offsets, key) == (a, b)
                    bw["candidate_enumerated"] += int(enumerated)
                    fitbucket.setdefault("width_enumerated", Counter())[bucket_name] += int(enumerated)
                    if not correct:
                        if (a, b) in pred_boundaries:
                            why = "type_error_at_exact_boundary"
                        else:
                            overlaps = [p for p in pred_boundaries if p[0] < b and a < p[1]]
                            tags = set()
                            for p in overlaps:
                                if a <= p[0] and p[1] <= b: tags.add("truncated_output")
                                elif p[0] <= a and b <= p[1]: tags.add("expanded_output")
                                else: tags.add("partial_overlap_output")
                            if tags: why = "+".join(sorted(tags))
                            elif not enumerated: why = "candidate_generation_omission"
                            else: why = "generated_candidate_not_emitted_cause_unlocalized_without_logits"
                        errors[why] += 1
                        by_family[family]["gold_miss:" + why] += 1
                        by_root[root]["gold_miss:" + why] += 1
                        # Save one deterministic high-confidence/closest-margin witness per miss class later.

                for p in pred:
                    span = (p["span"]["start_byte"], p["span"]["end_byte"])
                    exact_gold = gold_by_boundary.get(span, [])
                    if exact_gold and not any(p["entity_type"] == g["entity_type"] for g in exact_gold):
                        errors["wrong_type_exact_boundary_prediction"] += 1
                    elif not exact_gold:
                        for tag in relation_tags(span, gold_spans):
                            errors["false_prediction:" + tag] += 1
                nested_gold = set()
                for gi, g in enumerate(gold):
                    gs = (g["span"]["start_byte"], g["span"]["end_byte"])
                    for hj, h in enumerate(gold):
                        if gi == hj: continue
                        hs = (h["span"]["start_byte"], h["span"]["end_byte"])
                        if hs[0] <= gs[0] and gs[1] <= hs[1] and gs != hs:
                            nested_gold.add((gs[0], gs[1], g["entity_type"]))
                            break
                nested["gold_nested"] += len(nested_gold)
                nested["gold_nested_recovered"] += sum(k in pred_keys for k in nested_gold)
                # Prediction instrumentation is output-only; it cannot localize which raw candidate won.
                diag = rows[next(j for j, r in enumerate(rows) if r["document_id"] == did)].get("diagnostics", {})
                cap_docs += int(bool(diag.get("candidate_entity_cap_activated", False)))
                record_drops += int(diag.get("candidate_record_cap_dropped", 0) or 0)
                for p in pred:
                    if p.get("confidence") is not None and (p["span"]["start_byte"], p["span"]["end_byte"], p["entity_type"]) not in gold_keys:
                        tags = sorted(relation_tags((p["span"]["start_byte"], p["span"]["end_byte"]), gold_spans))
                        tag = tags[0] if tags else "wrong_type_exact_boundary"
                        witness_candidates[tag].append({"source": "IA01_LOCKED_PREDICTION", "arm": arm, "seed": int(seed),
                                                        "document_id": did, "family": family, "root": root,
                                                        "counterfactual_variant": src.get("variant_index"),
                                                        "error": "false_typed_span", "predicted_span": p["span"],
                                                        "predicted_type": p["entity_type"], "confidence": p["confidence"],
                                                        "boundary_tags": tags, "gold_span_count": len(gold),
                                                        "text": inp["text"]})

            expected = metrics["overall_by_arm_and_seed"][arm][seed]["mention_span_type"]
            computed = f1(typed["tp"], typed["fp"], typed["fn"])
            if any(computed[k] != expected[k] for k in ("tp", "fp", "fn")):
                raise RuntimeError(f"locked mention metric does not reproduce for {arm}/{seed}: {computed} vs {expected}")
            runkey = f"{arm}/seed-{seed}"
            result["run_results"][runkey] = {
                "prediction_sha256": actual, "documents": len(rows),
                "exact_typed_span": computed, "exact_boundary": f1(boundary["tp"], boundary["fp"], boundary["fn"]),
                "conditional_type_accuracy_given_exact_boundary": boundary["tp"] and (typed["tp"] / boundary["tp"]) or 0.0,
                "family_metrics": {fam: {"exact_typed_span": f1(c["tp"], c["fp"], c["fn"]),
                                          "exact_boundary": f1(c["boundary_tp"], c["boundary_fp"], c["boundary_fn"]),
                                          "gold_miss_reasons": {k.split(":",1)[1]: v for k,v in c.items() if k.startswith("gold_miss:")}}
                                   for fam,c in sorted(by_family.items())},
                "width_metrics": {k: {"gold_mentions": v["gold"], "candidate_enumerated": v["candidate_enumerated"],
                                      "exact_typed_recovered": v["exact_typed_recovered"],
                                      "candidate_coverage": v["candidate_enumerated"] / v["gold"] if v["gold"] else None,
                                      "typed_recall": v["exact_typed_recovered"] / v["gold"] if v["gold"] else None}
                                  for k,v in sorted(by_width.items())},
                "gold_miss_attribution": dict(errors),
                "nested_mentions": {"gold_nested_mentions": nested["gold_nested"], "recovered_exact_typed": nested["gold_nested_recovered"]},
                "decoder_observations": {"entity_cap_activated_documents": cap_docs,
                                          "candidate_record_cap_dropped_sum": candidate_drops,
                                          "record_cap_dropped_sum_duplicate_field": record_drops,
                                          "individual_raw_candidate_suppression_unavailable": True},
                "limitations": ["IA01 saved final predictions, not per-span logits; existence rejection, ranking, and postprocessing suppression cannot be separated for generated-but-unemitted gold spans.",
                                "B1 has a limited number of unique texts in this reused DEV panel; the observed count is reported in population.family_units."]
            }
            for error_class, candidates in sorted(witness_candidates.items()):
                if candidates:
                    witness = max(candidates, key=lambda r:(r["confidence"], r["document_id"], r["predicted_span"]["start_byte"], r["predicted_span"]["end_byte"]))
                    witness["witness_class"] = error_class
                    minimal.append(witness)
            result["family_results"][runkey] = result["run_results"][runkey]["family_metrics"]
            for fam, counts in result["family_results"][runkey].items():
                counts["population_units"] = result["population"]["family_units"][fam]
            for root, c in by_root.items():
                result["root_results"].setdefault(runkey, {})[root] = f1(c["tp"], c["fp"], c["fn"])
            result["width_results"][runkey] = result["run_results"][runkey]["width_metrics"]

    # Pair uniform and overlap root metrics without treating documents or seeds as independent.
    paired = {}
    for seed in ("101", "202", "303"):
        roots = sorted({r for arm, s, r in root_arm_counts if s == seed})
        deltas = []
        per_root = {}
        for root in roots:
            u = root_arm_counts[("uniform_control", seed, root)]
            o = root_arm_counts[("overlap_curriculum", seed, root)]
            uf = f1(u["tp"],u["fp"],u["fn"])["f1"]
            of = f1(o["tp"],o["fp"],o["fn"])["f1"]
            per_root[root] = {"uniform_f1": uf, "overlap_f1": of, "paired_delta": of-uf}
            deltas.append(of-uf)
        paired[seed] = {"roots": len(roots), "mean_root_paired_delta": float(np.mean(deltas)) if deltas else None,
                        "root_delta_summary": summarize_values(deltas), "per_root": per_root}
    result["paired_root_differences"] = paired
    result["scope_caveats"] = ["The six IA01 predictions are complete locked outputs on the reused 640-document developmental DEV set.",
                               "Per-root and per-family values are descriptive, clustered observations, not independent qualification evidence.",
                               "Exact span and exact typed span are recomputed from immutable prediction files and targets; other semantic metrics remain referenced from the existing scorer receipt."]
    return result, minimal


def logsumexp_rows(a: np.ndarray) -> np.ndarray:
    m = np.max(a, axis=1)
    return m + np.log(np.exp(a - m[:, None]).sum(axis=1))


def grouped_candidates(logits: np.ndarray, text: str, offsets: list[list[int]]) -> list[dict]:
    keys = all_span_keys(offsets, MAX_WIDTH)
    if len(keys) != logits.shape[0]:
        raise RuntimeError(f"Phase0 candidate rows {logits.shape[0]} do not match reconstructed enumeration {len(keys)}")
    groups: dict[tuple[int,int], list[dict]] = defaultdict(list)
    for n, key in enumerate(keys):
        bspan = emitted_bytes(text, offsets, key)
        if bspan[0] >= bspan[1]:
            continue
        row = logits[n].astype(np.float64)
        smax = float(row[1:].max() - row[0])
        slse = float(logsumexp_rows(row[None,1:])[0] - row[0])
        pos_cls = int(np.argmax(row[1:]) + 1)
        groups[bspan].append({"byte_span": bspan, "token_key": key, "width": key[1]-key[0],
                              "smax": smax, "slse": slse, "positive_class": pos_cls,
                              "logits": row.tolist(), "token_row": n})
    out=[]
    for span, rows in groups.items():
        srow=max(rows,key=lambda r:(r["smax"],-r["token_key"][0],-r["token_key"][1]))
        lrow=max(rows,key=lambda r:(r["slse"],-r["token_key"][0],-r["token_key"][1]))
        out.append({"byte_span":span,"rows":rows,"native":srow,"smax":srow["smax"],"slse":lrow["slse"],
                    "slse_row":lrow,"token_width":srow["width"],"token_key":srow["token_key"]})
    return out


def average_precision_and_curve(scores: list[float], labels: list[int], tie_keys: list[tuple]) -> tuple[float, list[dict]]:
    order=sorted(range(len(scores)),key=lambda i:(-scores[i],tie_keys[i]))
    positives=sum(labels)
    if positives == 0:
        return 0.0, []
    tp=fp=0; ap_sum=0.0; curve=[]; cursor=0
    while cursor < len(order):
        score=scores[order[cursor]]; end=cursor
        while end < len(order) and scores[order[end]] == score:
            idx=order[end]; tp += labels[idx]; fp += 1-labels[idx]; end += 1
        precision=tp/(tp+fp); recall=tp/positives
        ap_sum += (end-cursor) and sum(labels[order[k]]*precision for k in range(cursor,end)) / positives
        curve.append({"threshold":float(score),"tp":tp,"fp":fp,"precision":precision,"recall":recall})
        cursor=end
    return ap_sum, curve


def rank_map(candidates: list[dict], score_name: str) -> dict[tuple[int,int], int]:
    rows = sorted(candidates,key=lambda c:(-c[score_name], c["byte_span"][0], c["byte_span"][1], c["token_key"]))
    return {c["byte_span"]: rank for rank,c in enumerate(rows,1)}


def analyze_phase0(contract: dict) -> tuple[dict, dict, list[dict]]:
    inputs=read_jsonl(DEV/"input.jsonl"); targets=read_jsonl(DEV/"targets.jsonl"); source=read_jsonl(DEV/"source_map.jsonl")
    index=json.loads(DEV_INDEX.read_text(encoding="utf-8"))
    gold_rows=json.loads((P0_DIAG/"gold_rows.json").read_text(encoding="utf-8"))
    control_rows=json.loads((P0_DIAG/"control_rows.json").read_text(encoding="utf-8"))
    audit=json.loads((P0/"receipts/K2_SEED101_MENTION_DECISION_AUDIT_PHASE0_R13_V01.json").read_text(encoding="utf-8"))
    npz=np.load(P0_DIAG/"candidate_span_logits.npz")
    if len(gold_rows)!=360 or len(control_rows)!=48964 or len(npz.files)!=64:
        raise RuntimeError("Phase0 saved artifact counts do not match frozen audit receipt")
    gold_by_doc=defaultdict(list)
    for r in gold_rows: gold_by_doc[r["document_index"]].append(r)
    controls_by_doc=defaultdict(list)
    for r in control_rows: controls_by_doc[r["document_index"]].append(r)
    doc_results={}; family_summary=defaultdict(lambda:Counter()); family_rank=defaultdict(Counter)
    score_pool={"smax":{"scores":[],"labels":[],"keys":[]},"slse":{"scores":[],"labels":[],"keys":[]}}
    missed_examples=[]; false_examples=[]; topk={k:Counter() for k in (1,3,5,10)}
    per_width=defaultdict(Counter); local_margin_by_width=defaultdict(list)
    local_rank_values=[]; type_correct=defaultdict(Counter); enumeration=defaultdict(Counter); margin_gold=[]; margin_non=[]
    decoder_parity={"documents":0,"exact_span_type_matches":0,"mismatches":[]}
    inputs_by_id={r["document_id"]:r for r in inputs}
    source_by_id={r["document_id"]:r for r in source}
    index_by_id={r["document_id"]:r for r in index}
    target_by_id={r["document_id"]:r for r in targets}
    locked_rows=read_jsonl(P0_LOCK)
    locked_by_id={r["document_id"]:r["prediction"] for r in locked_rows}
    if len(locked_by_id)!=64:
        raise RuntimeError("Phase0 native prediction lock is not the expected 64-document subset")

    for key in sorted(npz.files,key=lambda k:int(k.split("_")[1])):
        d=int(key.split("_")[1]); inp=inputs[d]; did=inp["document_id"]
        if source_by_id[did]["document_id"]!=did or index_by_id[did]["document_id"]!=did:
            raise RuntimeError("Phase0 row alignment failure")
        logits=npz[key]
        cands=grouped_candidates(logits,inp["text"],index[d]["offsets_char"])
        gold_spans={}
        for m in targets[d]["mentions"]:
            span=(m["span"]["start_byte"],m["span"]["end_byte"])
            gold_spans[span]=m
        cand_by_span={c["byte_span"]:c for c in cands}
        if not set(gold_spans).issubset(cand_by_span):
            raise RuntimeError(f"gold output span not present in Phase0 candidate universe: {did}")
        family=source[d]["family_id"]; root=source[d]["counterfactual_root_id"]
        s_rank=rank_map(cands,"smax"); l_rank=rank_map(cands,"slse")
        gold_type_rank={}
        for cls in range(1, len(ENTITY_TYPES)+1):
            by_gold_type=[]
            for candidate in cands:
                margin=max(float(r["logits"][cls]-r["logits"][0]) for r in candidate["rows"])
                by_gold_type.append({"candidate":candidate,"margin":margin})
            by_gold_type.sort(key=lambda x:(-x["margin"],x["candidate"]["byte_span"][0],
                                            x["candidate"]["byte_span"][1],x["candidate"]["token_key"]))
            gold_type_rank[cls]={x["candidate"]["byte_span"]:rank for rank,x in enumerate(by_gold_type,1)}
        candidates_sorted=sorted(cands,key=lambda c:(-c["smax"],c["byte_span"][0],c["byte_span"][1],c["token_key"]))
        gold_rank_rows=[]
        for span,g in gold_spans.items():
            c=cand_by_span[span]; best=c["native"]; gt=ENTITY_TYPES.index(g["entity_type"])+1
            typed_margin=float(max(r["logits"][gt]-r["logits"][0] for r in c["rows"]))
            type_pred=int(np.argmax(np.asarray(best["logits"])[1:])+1)
            type_correct[family]["gold"] += 1
            type_correct[family]["correct"] += int(type_pred==gt)
            type_correct["_all"]["gold"] += 1; type_correct["_all"]["correct"] += int(type_pred==gt)
            family_rank[family]["gold"]+=1
            family_rank[family]["conditional_type_correct"]+=int(type_pred==gt)
            family_rank[family]["smax_rank_sum"]+=s_rank[span]
            family_rank[family]["smax_top1"]+=int(s_rank[span]<=1)
            family_rank[family]["smax_top3"]+=int(s_rank[span]<=3)
            family_rank[family]["smax_top5"]+=int(s_rank[span]<=5)
            family_rank[family]["smax_top10"]+=int(s_rank[span]<=10)
            family_rank[family]["slse_top1"]+=int(l_rank[span]<=1)
            family_rank[family]["slse_top3"]+=int(l_rank[span]<=3)
            family_rank[family]["slse_top5"]+=int(l_rank[span]<=5)
            family_rank[family]["slse_top10"]+=int(l_rank[span]<=10)
            family_rank[family]["correct_type_margin_top1"]+=int(gold_type_rank[gt][span]<=1)
            family_rank[family]["correct_type_margin_top3"]+=int(gold_type_rank[gt][span]<=3)
            family_rank[family]["correct_type_margin_top5"]+=int(gold_type_rank[gt][span]<=5)
            family_rank[family]["correct_type_margin_top10"]+=int(gold_type_rank[gt][span]<=10)
            score_pool["smax"]["scores"].append(c["smax"]); score_pool["smax"]["labels"].append(1); score_pool["smax"]["keys"].append((d,span[0],span[1]))
            score_pool["slse"]["scores"].append(c["slse"]); score_pool["slse"]["labels"].append(1); score_pool["slse"]["keys"].append((d,span[0],span[1]))
            margin_gold.append(c["smax"])
            family_summary[family]["gold"]+=1; family_summary[family]["enumerated"]+=1
            gtkey=token_key_for_gold(inp["text"],index[d]["offsets_char"],g["span"])
            gold_width=None if gtkey is None else gtkey[1]-gtkey[0]
            wb=width_bucket(gold_width)
            per_width[wb]["gold"]+=1
            per_width[wb]["conditional_type_correct"]+=int(type_pred==gt)
            per_width[wb]["native_positive"]+=int(c["smax"]>0)
            per_width[wb]["smax_rank_sum"]+=s_rank[span]
            per_width[wb]["smax_top1"]+=int(s_rank[span]<=1)
            per_width[wb]["smax_top3"]+=int(s_rank[span]<=3)
            per_width[wb]["smax_top5"]+=int(s_rank[span]<=5)
            per_width[wb]["smax_top10"]+=int(s_rank[span]<=10)
            if gtkey is None or emitted_bytes(inp["text"],index[d]["offsets_char"],gtkey)!=span:
                enumeration[family]["gold_alignment_failure"]+=1
            else:
                # local neighborhood rank against candidates within one token at both boundaries.
                local=[x for x in cands if abs(x["token_key"][0]-gtkey[0])<=1 and abs(x["token_key"][1]-gtkey[1])<=1]
                local.sort(key=lambda x:(-x["smax"],x["byte_span"][0],x["byte_span"][1],x["token_key"]))
                local_rank=next(i for i,x in enumerate(local,1) if x["byte_span"]==span)
                local_competitors=[x["smax"] for x in local if x["byte_span"]!=span]
                local_margin=(c["smax"]-max(local_competitors)) if local_competitors else None
                if local_margin is not None: local_margin_by_width[wb].append(local_margin)
                per_width[wb]["local_rank1"]+=int(local_rank==1)
                family_rank[family]["local_rank1"]+=int(local_rank==1)
                if local_margin is not None: per_width[wb]["local_margin_sum"]+=local_margin
                local_rank_values.append({"family":family,"root":root,"document_id":did,"gold_span":span,"rank":local_rank,"neighborhood_candidates":len(local),"best_competitor_margin":local_margin,"token_width":gold_width})
            gold_rank_rows.append({"span":span,"type":g["entity_type"],"smax_rank":s_rank[span],"slse_rank":l_rank[span],
                                   "correct_type_margin_rank":gold_type_rank[gt][span],"correct_type_margin":typed_margin,
                                   "conditional_type_correct":type_pred==gt,"native_positive_prediction":c["smax"]>0,
                                   "token_width":gold_width,"local_boundary_rank":local_rank if gtkey is not None else None})
            for k in topk:
                topk[k]["gold"]+=1; topk[k]["smax_hit"]+=int(s_rank[span]<=k); topk[k]["slse_hit"]+=int(l_rank[span]<=k)
                topk[k]["correct_type_margin_hit"]+=int(gold_type_rank[gt][span]<=k)
            if c["smax"]<0 and type_pred==gt:
                missed_examples.append({"source":"PHASE0_SAVED_LOGITS","family":family,"root":root,"document_id":did,
                                        "gold_span":span,"text":inp["text"].encode("utf-8")[span[0]:span[1]].decode("utf-8"),
                                        "gold_type":g["entity_type"],"smax":c["smax"],"slse":c["slse"],
                                        "conditional_type_prediction":ENTITY_TYPES[type_pred-1],"counterexample":"correct candidate/type, rejected by native existence argmax"})
        # non-gold unique output candidates and score distributions.
        gold_set=set(gold_spans)
        non_gold=[c for c in cands if c["byte_span"] not in gold_set]
        for c in non_gold:
            for metric in ("smax","slse"):
                score_pool[metric]["scores"].append(c[metric]); score_pool[metric]["labels"].append(0); score_pool[metric]["keys"].append((d,c["byte_span"][0],c["byte_span"][1]))
            margin_non.extend(c["smax"] for _ in [0])
            family_summary[family]["non_gold_candidates"]+=1
        if non_gold:
            top_false=max(non_gold,key=lambda c:(c["smax"],-c["byte_span"][0],-c["byte_span"][1]))
            if top_false["smax"]>0:
                false_examples.append({"source":"PHASE0_SAVED_LOGITS","family":family,"root":root,"document_id":did,
                                       "span":top_false["byte_span"],"text":inp["text"].encode("utf-8")[top_false["byte_span"][0]:top_false["byte_span"][1]].decode("utf-8"),
                                       "smax":top_false["smax"],"slse":top_false["slse"],"predicted_type":ENTITY_TYPES[top_false["native"]["positive_class"]-1],
                                       "counterexample":"highest native-existence false admission in document"})
        # Reproduce the frozen native pointwise argmax, byte-span dedup, cap=20, and output sort.
        predicted=[c for c in cands if c["smax"]>0]
        predicted.sort(key=lambda c:(-c["smax"],c["byte_span"][0],c["byte_span"][1],c["token_key"]))
        kept=predicted[:20]
        out_set={(c["byte_span"][0],c["byte_span"][1],ENTITY_TYPES[c["native"]["positive_class"]-1]) for c in kept}
        locked=locked_by_id[did]
        locked_set={(m["span"]["start_byte"],m["span"]["end_byte"],m["entity_type"]) for m in locked.get("mentions",[])}
        decoder_parity["documents"]+=1
        decoder_parity["exact_span_type_matches"]+=int(out_set==locked_set)
        if out_set!=locked_set and len(decoder_parity["mismatches"])<10:
            decoder_parity["mismatches"].append({"document_id":did,"reconstructed_count":len(out_set),"locked_count":len(locked_set),"extra":sorted(out_set-locked_set)[:5],"missing":sorted(locked_set-out_set)[:5]})
        doc_results[did]={"family":family,"root":root,"documents_candidates":len(cands),"gold_mentions":len(gold_spans),
                          "non_gold_candidates":len(non_gold),"smax_positive_candidates":sum(c["smax"]>0 for c in cands),
                          "native_cap_active":len(predicted)>20,"gold_ranks":gold_rank_rows}

    if decoder_parity["exact_span_type_matches"]!=decoder_parity["documents"]:
        raise RuntimeError(f"saved-logit decoder reproduction differs from Phase0 lock: {decoder_parity}")

    pr_results={}; atlas_metrics={}
    for metric,block in score_pool.items():
        ap,curve=average_precision_and_curve(block["scores"],block["labels"],block["keys"])
        pr_results[metric]={"candidate_count":len(block["scores"]),"positive_gold_spans":sum(block["labels"]),
                            "negative_spans":len(block["labels"])-sum(block["labels"]),"average_precision":ap,"curve":curve,
                            "curve_convention":"one point per distinct score after all ties at threshold are included"}
        # Fixed false-positive budgets: select exactly B*64 non-gold candidates then measure all positives above their cutoff.
        neg_indices=[i for i,y in enumerate(block["labels"]) if y==0]
        neg_indices.sort(key=lambda i:(-block["scores"][i],block["keys"][i]))
        budget_rows=[]
        for per_doc in (1,2,4,8,16):
            n=min(per_doc*64,len(neg_indices)); anchor=neg_indices[n-1] if n else None
            if anchor is None: tp=fp=0; threshold=None
            else:
                cutoff_key=(block["scores"][anchor],block["keys"][anchor])
                selected=[i for i in range(len(block["scores"])) if (-block["scores"][i],block["keys"][i]) <= (-cutoff_key[0],cutoff_key[1])]
                tp=sum(block["labels"][i] for i in selected); fp=sum(1-block["labels"][i] for i in selected); threshold=cutoff_key[0]
            budget_rows.append({"target_non_gold_admissions_per_document":per_doc,"target_total_non_gold_admissions":n,
                                "realized_non_gold_admissions":fp,"gold_recovered":tp,"gold_total":sum(block["labels"]),
                                "gold_recall":tp/sum(block["labels"]) if sum(block["labels"]) else None,"score_at_budget":threshold})
        atlas_metrics[metric]={"average_precision":ap,"false_positive_budget_recall":budget_rows}

    # Candidate rank summaries and per-family breakdown.
    all_gold_rank=[row for d in doc_results.values() for row in d["gold_ranks"]]
    rank_summary={"gold_candidate_enumeration": {"gold_mentions":len(all_gold_rank),"present_in_candidate_output":len(all_gold_rank),
                    "coverage":1.0,"historical_phase0_receipt_status_counts":audit["gold_status_counts"]},
                  "conditional_type_accuracy_at_exact_gold_boundary": {"correct":type_correct["_all"]["correct"],"denominator":type_correct["_all"]["gold"],
                    "accuracy":type_correct["_all"]["correct"]/type_correct["_all"]["gold"]},
                  "full_menu_rank": {str(k):{"gold":topk[k]["gold"],"smax_top_k":topk[k]["smax_hit"],"smax_recall":topk[k]["smax_hit"]/topk[k]["gold"],
                                                    "slse_top_k":topk[k]["slse_hit"],"slse_recall":topk[k]["slse_hit"]/topk[k]["gold"],
                                                    "correct_type_margin_top_k":topk[k]["correct_type_margin_hit"],
                                                    "correct_type_margin_recall":topk[k]["correct_type_margin_hit"]/topk[k]["gold"]} for k in topk},
                  "local_boundary_rank_smax": {"gold_mentions":len(local_rank_values),"median_rank":float(np.median([x["rank"] for x in local_rank_values])),
                                                "p90_rank":float(np.quantile([x["rank"] for x in local_rank_values],.9)),
                                                "top1":sum(x["rank"]==1 for x in local_rank_values),
                                                "best_competitor_margin":summarize_values([x["best_competitor_margin"] for x in local_rank_values if x["best_competitor_margin"] is not None])},
                  "per_width": {wb:{"gold_mentions":int(cn["gold"]),"conditional_type_correct":int(cn["conditional_type_correct"]),
                                    "conditional_type_accuracy":cn["conditional_type_correct"]/cn["gold"] if cn["gold"] else None,
                                    "native_positive_gold":int(cn["native_positive"]),"smax_top1":int(cn["smax_top1"]),
                                    "smax_top3":int(cn["smax_top3"]),"smax_top5":int(cn["smax_top5"]),"smax_top10":int(cn["smax_top10"]),
                                    "median_full_menu_rank":float(np.median([r["smax_rank"] for doc in doc_results.values() for r in doc["gold_ranks"] if width_bucket(r["token_width"])==wb])),
                                    "local_rank1":int(cn["local_rank1"]),"local_rank1_rate":cn["local_rank1"]/cn["gold"] if cn["gold"] else None,
                                    "local_best_competitor_margin":summarize_values(local_margin_by_width[wb])}
                               for wb,cn in sorted(per_width.items())},
                  "native_decoder_replay":decoder_parity,
                  "score_margins": {"gold_smax":summarize_values(margin_gold),"non_gold_smax":summarize_values(margin_non)},
                  "per_family": {fam:{"gold_mentions":int(c["gold"]),"candidate_enumeration_coverage":1.0,
                                       "conditional_type_accuracy":family_rank[fam]["conditional_type_correct"]/family_rank[fam]["gold"] if family_rank[fam]["gold"] else None,
                                       "mean_smax_rank":family_rank[fam]["smax_rank_sum"]/family_rank[fam]["gold"] if family_rank[fam]["gold"] else None,
                                       "smax_top1":int(family_rank[fam]["smax_top1"]),"smax_top3":int(family_rank[fam]["smax_top3"]),
                                       "smax_top5":int(family_rank[fam]["smax_top5"]),"smax_top10":int(family_rank[fam]["smax_top10"]),
                                       "slse_top1":int(family_rank[fam]["slse_top1"]),"slse_top3":int(family_rank[fam]["slse_top3"]),
                                       "slse_top5":int(family_rank[fam]["slse_top5"]),"slse_top10":int(family_rank[fam]["slse_top10"]),
                                       "correct_type_margin_top1":int(family_rank[fam]["correct_type_margin_top1"]),
                                       "correct_type_margin_top3":int(family_rank[fam]["correct_type_margin_top3"]),
                                       "correct_type_margin_top5":int(family_rank[fam]["correct_type_margin_top5"]),
                                       "correct_type_margin_top10":int(family_rank[fam]["correct_type_margin_top10"]),
                                       "local_rank1":int(family_rank[fam]["local_rank1"]),
                                       "unique_non_gold_candidates":int(c["non_gold_candidates"])} for fam,c in sorted(family_summary.items())}}
    atlas={"schema":"kestrel.ia02.candidate-ranking-atlas.v1","developmental_only":True,
           "population":{"source":"historical Phase 0 K2 seed-101 diagnostic","documents":64,"independent_roots":16,"families":8,
                         "gold_mentions":360,"saved_logit_candidate_arrays":64,"class_count":8,"entity_types":ENTITY_TYPES},
           "candidate_metrics":rank_summary,"per_document":doc_results,
           "limitations":["This is a reused, one-seed 16-root diagnostic subset; values are not qualification evidence.",
                          "Candidates are pointwise spans from the frozen Phase 0 interface. The analysis does not establish what a different boundary representation would expose.",
                          "Token spans that trim to one emitted byte interval are deduplicated score-wise according to the frozen analysis contract."]}
    pr={"schema":"kestrel.ia02.existence-pr-curves.v1","developmental_only":True,
        "population":{"documents":64,"roots":16,"candidate_unit":"deduplicated emitted UTF-8 byte span","gold_positives":360},
        "score_definitions":{"smax":"max(z[1:])-z[0]","slse":"logsumexp(z[1:])-z[0]"},"metrics":pr_results,
        "diagnostic_budget_metrics":atlas_metrics,"limitations":atlas["limitations"]}
    # Select deterministic examples: highest-scoring missed gold and false admission in each family, plus top overall.
    minimal=[]
    for label, rows in (("correct_typed_candidate_below_native_existence_boundary",missed_examples),
                        ("high_scoring_non_gold_admission",false_examples)):
        byfam=defaultdict(list)
        for r in rows: byfam[r["family"]].append(r)
        for fam, group in sorted(byfam.items()):
            selected=max(group,key=lambda r:(r.get("smax",-math.inf),r["document_id"],r.get("gold_span",r.get("span"))))
            selected["witness_class"]=label
            minimal.append(selected)
    return atlas,pr,minimal


def main() -> None:
    contract=json.loads(CONTRACT.read_text(encoding="utf-8"))
    if contract["status"]!="FROZEN_BEFORE_DERIVED_IA02_RECOMPUTATION":
        raise RuntimeError("IA02 analysis contract is not frozen")
    hashes=verify_sources(contract)
    anatomy,minimal_ia01=analyze_ia01(contract,hashes)
    atlas,pr,minimal_p0=analyze_phase0(contract)
    write_json(IA02/"results/IA02-ERROR-ANATOMY.json",anatomy)
    write_json(IA02/"results/IA02-CANDIDATE-RANKING-ATLAS.json",atlas)
    write_json(IA02/"results/IA02-EXISTENCE-PR-CURVES.json",pr)
    # Keep the candidate counterexamples compact and deterministic; no source text is reproduced here.
    # The local counterexample register stores identifiers, spans, logits and failure class only.
    rows=minimal_ia01+minimal_p0
    out=IA02/"results/IA02-MINIMAL-COUNTEREXAMPLES.jsonl"
    out.write_text("".join(json.dumps({k:v for k,v in r.items() if k!="text"},ensure_ascii=False,sort_keys=True)+"\n" for r in rows),encoding="utf-8")
    manifest={"schema":"kestrel.ia02.analysis-run-receipt.v3","analysis_version":"v03_family_and_width_conditioned_ranks",
              "script_sha256":sha256(Path(__file__)),"contract_sha256":sha256(CONTRACT),
              "supersedes":"receipts/IA02_ANALYSIS_RUN_V02.json",
              "prior_attempts_preserved_at":["receipts/IA02_ANALYSIS_RUN_ATTEMPT01.json","receipts/IA02_ANALYSIS_RUN_ATTEMPT02.json"],
              "source_verification":hashes,"training_updates":0,"new_encoder_forwards":0,
              "outputs":{p.name:sha256(p) for p in (IA02/"results/IA02-ERROR-ANATOMY.json",IA02/"results/IA02-CANDIDATE-RANKING-ATLAS.json",IA02/"results/IA02-EXISTENCE-PR-CURVES.json",out)},
              "prediction_lock_reproduction":"all six prediction files hash-match IA01 scoring commits; each recomputed exact typed span confusion matrix matches the locked scorer TP/FP/FN",
              "phase0_decoder_reproduction":atlas["candidate_metrics"]["native_decoder_replay"],
              "counterexample_count":len(rows),"scope":"historical developmental data only; no qualification or promotion"}
    write_json(IA02/"receipts/IA02_ANALYSIS_RUN_V03.json",manifest)
    print(json.dumps({"contract_sha256":manifest["contract_sha256"],"outputs":manifest["outputs"],
                      "IA01_run_count":len(anatomy["run_results"]),"Phase0_AP":{"smax":pr["metrics"]["smax"]["average_precision"],"slse":pr["metrics"]["slse"]["average_precision"]},
                      "Phase0_native_decoder_parity":atlas["candidate_metrics"]["native_decoder_replay"],
                      "counterexamples":len(rows)},indent=2))


if __name__=="__main__":
    main()
