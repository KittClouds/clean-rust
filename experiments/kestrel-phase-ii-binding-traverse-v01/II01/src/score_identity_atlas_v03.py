"""Development-only scoring of the locked II01 IA04-V2 identity replay.

The script opens DEV targets only after validating the committed prediction
manifest, source identities, and this scorer's separate frozen scoring lock.
It does not change model parameters or invoke UltraBERT.
"""
from __future__ import annotations

import gzip
import hashlib
import itertools
import json
import math
import random
import unicodedata
from collections import Counter, defaultdict
from pathlib import Path


ROOT = Path(__file__).resolve().parents[4]
REL = ROOT / "experiments/ff-kestrel-00n/phase-b-r2-semantic-contract-reconciliation-v01/revisions/release-13"
PILOT = REL / "pilot"
II01 = ROOT / "experiments/kestrel-phase-ii-binding-traverse-v01/II01"
HEAVY = Path(r"D:\kestrel-heavy\kestrel-phase-ii-binding-traverse-v01\runs\II01")
ATTEMPT = HEAVY / "predictions/IA04-V2/attempt-003"
LOCK = II01 / "II01-SCORING-CONTRACT-V03.json"
OUTPUT = HEAVY / "scores/II01-IDENTITY-ATLAS-V03.json"
SEEDS = (101, 202, 303)
METHODS = ("I0_NATIVE", "I_SINGLETON", "I_LEXICAL", "I1_T0", "I1_T05", "I1_T1", "I1_T2", "I1_T4", "I2_COMPLETE", "I3_SIGNED", "I4_EXACT")


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def rows(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def require(condition: bool, message: str) -> None:
    if not condition:
        raise RuntimeError(message)


def cluster_pair_counts(gold: list[str], pred: list[str]) -> dict:
    tp = fp = fn = tn = 0
    for i in range(len(gold)):
        for j in range(i + 1, len(gold)):
            gs, ps = gold[i] == gold[j], pred[i] == pred[j]
            if gs and ps:
                tp += 1
            elif ps:
                fp += 1
            elif gs:
                fn += 1
            else:
                tn += 1
    return {"tp": tp, "fp": fp, "fn": fn, "tn": tn}


def prf(c: dict) -> dict:
    if c["tp"] + c["fp"] + c["fn"] == 0:
        return {**c, "precision": None, "recall": None, "f1": None}
    p = c["tp"] / (c["tp"] + c["fp"]) if c["tp"] + c["fp"] else 0.0
    r = c["tp"] / (c["tp"] + c["fn"]) if c["tp"] + c["fn"] else 0.0
    return {**c, "precision": p, "recall": r, "f1": 2 * p * r / (p + r) if p + r else 0.0}


def b3_sums(gold: list[str], pred: list[str]) -> dict:
    gold_members: dict[str, set[int]] = defaultdict(set)
    pred_members: dict[str, set[int]] = defaultdict(set)
    for i, c in enumerate(gold):
        gold_members[c].add(i)
    for i, c in enumerate(pred):
        pred_members[c].add(i)
    pn = rn = 0.0
    for i, (g, p) in enumerate(zip(gold, pred)):
        overlap = len(gold_members[g] & pred_members[p])
        pn += overlap / len(pred_members[p])
        rn += overlap / len(gold_members[g])
    return {"precision_sum": pn, "recall_sum": rn, "n": len(gold)}


class DSU:
    def __init__(self, n: int):
        self.p = list(range(n))
        self.size = [1] * n

    def find(self, x: int) -> int:
        while self.p[x] != x:
            self.p[x] = self.p[self.p[x]]
            x = self.p[x]
        return x

    def union(self, a: int, b: int) -> None:
        a, b = self.find(a), self.find(b)
        if a == b:
            return
        if self.size[a] < self.size[b]:
            a, b = b, a
        self.p[b] = a
        self.size[a] += self.size[b]

    def labels(self) -> list[int]:
        ids: dict[int, int] = {}
        out = []
        for i in range(len(self.p)):
            r = self.find(i)
            if r not in ids:
                ids[r] = len(ids)
            out.append(ids[r])
        return out


def lexical_key(text: str) -> str:
    return " ".join(unicodedata.normalize("NFKC", text).casefold().split())


def threshold_partition(n: int, margins: dict[tuple[int, int], float], threshold: float) -> list[int]:
    d = DSU(n)
    for (i, j), m in margins.items():
        if m >= threshold:
            d.union(i, j)
    return d.labels()


def complete_link(n: int, margins: dict[tuple[int, int], float], spans: list[tuple[int, int]]) -> list[int]:
    groups = [{i} for i in range(n)]
    while True:
        choices = []
        for ai in range(len(groups)):
            for bi in range(ai + 1, len(groups)):
                cross = [margins[tuple(sorted((i, j)))] for i in groups[ai] for j in groups[bi]]
                if cross and min(cross) >= 0.0:
                    tie = min(spans[i] for i in groups[ai] | groups[bi])
                    choices.append((-min(cross), tie, ai, bi))
        if not choices:
            break
        _, _, a, b = min(choices)
        groups[a] |= groups[b]
        del groups[b]
    return labels_from_groups(n, groups)


def signed_agglomerative(n: int, margins: dict[tuple[int, int], float], spans: list[tuple[int, int]]) -> list[int]:
    groups = [{i} for i in range(n)]
    while True:
        choices = []
        for ai in range(len(groups)):
            for bi in range(ai + 1, len(groups)):
                score = sum(margins[tuple(sorted((i, j)))] for i in groups[ai] for j in groups[bi])
                if score > 0.0:
                    tie = min(spans[i] for i in groups[ai] | groups[bi])
                    choices.append((-score, tie, ai, bi))
        if not choices:
            break
        _, _, a, b = min(choices)
        groups[a] |= groups[b]
        del groups[b]
    return labels_from_groups(n, groups)


def labels_from_groups(n: int, groups: list[set[int]]) -> list[int]:
    out = [-1] * n
    for cid, group in enumerate(groups):
        for i in group:
            out[i] = cid
    return out


def exact_small_component(nodes: list[int], margins: dict[tuple[int, int], float]) -> list[set[int]]:
    best_score = -math.inf
    best: list[set[int]] | None = None

    def visit(pos: int, groups: list[set[int]]) -> None:
        nonlocal best_score, best
        if pos == len(nodes):
            score = 0.0
            for group in groups:
                for i, j in itertools.combinations(sorted(group), 2):
                    score += margins[tuple(sorted((i, j)))]
            canon = tuple(tuple(sorted(g)) for g in groups)
            best_canon = tuple(tuple(sorted(g)) for g in best) if best is not None else None
            if score > best_score + 1e-12 or (abs(score - best_score) <= 1e-12 and (best is None or (len(groups), canon) < (len(best), best_canon))):
                best_score, best = score, [set(g) for g in groups]
            return
        item = nodes[pos]
        for k in range(len(groups)):
            groups[k].add(item)
            visit(pos + 1, groups)
            groups[k].remove(item)
        groups.append({item})
        visit(pos + 1, groups)
        groups.pop()

    visit(0, [])
    return best or [{i} for i in nodes]


def exact_partition(n: int, margins: dict[tuple[int, int], float]) -> tuple[list[int], dict]:
    adj = [set() for _ in range(n)]
    for (i, j), m in margins.items():
        if m > 0.0:
            adj[i].add(j)
            adj[j].add(i)
    seen: set[int] = set()
    groups: list[set[int]] = []
    exact_components = large_components = 0
    for start in range(n):
        if start in seen:
            continue
        stack, comp = [start], []
        seen.add(start)
        while stack:
            u = stack.pop()
            comp.append(u)
            for v in adj[u]:
                if v not in seen:
                    seen.add(v)
                    stack.append(v)
        if len(comp) <= 8:
            groups.extend(exact_small_component(sorted(comp), margins))
            exact_components += 1
        else:
            # The contract caps exhaustive search at eight; larger positive
            # components use the already specified signed-agglomerative rule.
            labels = signed_agglomerative(n, margins, [(i, i) for i in range(n)])
            large_set = set(comp)
            remap: dict[int, set[int]] = defaultdict(set)
            for i in comp:
                remap[labels[i]].add(i)
            groups.extend(remap.values())
            large_components += 1
    return labels_from_groups(n, groups), {"exact_components": exact_components, "large_components_fallback": large_components}


def pair_class(g1: dict, g2: dict, unresolved: dict[str, set[str]]) -> int | None:
    c1, c2 = g1.get("entity_cluster_id"), g2.get("entity_cluster_id")
    if c1 is not None and c2 is not None:
        return 1 if c1 == c2 else 0
    if (c1 is None) == (c2 is None):
        return None
    u, c = (g1, c2) if c1 is None else (g2, c1)
    return 2 if c in unresolved.get(u.get("mention_id", ""), set()) else 0


def conf_update(conf: list[list[int]], y: int, p: int) -> None:
    conf[y][p] += 1


def class_prf(conf: list[list[int]]) -> dict:
    vals = {}
    for c in range(len(conf)):
        tp = conf[c][c]
        fp = sum(conf[y][c] for y in range(len(conf)) if y != c)
        fn = sum(conf[c][p] for p in range(len(conf)) if p != c)
        pr = tp / (tp + fp) if tp + fp else 0.0
        rc = tp / (tp + fn) if tp + fn else 0.0
        vals[str(c)] = {"support": sum(conf[c]), "precision": pr if tp + fp else None,
                        "recall": rc if tp + fn else None,
                        "f1": 2 * pr * rc / (pr + rc) if pr + rc else (0.0 if tp + fp + fn else None)}
    defined = [vals[str(c)]["f1"] for c in range(len(conf)) if vals[str(c)]["f1"] is not None]
    vals["macro_f1"] = sum(defined) / len(defined) if defined else None
    return vals


def run() -> None:
    lock = json.loads(LOCK.read_text(encoding="utf-8"))
    require(sha(Path(__file__)) == lock["scoring_script_sha256"], "scorer source differs from frozen lock")
    require(sha(ATTEMPT / "II01-NATIVE-PAIR-SCORE-MANIFEST.json") == lock["prediction_manifest_sha256"], "prediction manifest hash mismatch")
    for row in lock["prediction_files"]:
        p = ATTEMPT / row["name"]
        require(p.stat().st_size == row["bytes"] and sha(p) == row["sha256"], f"locked pair file mismatch: {p.name}")
    for name, expected in lock["source_files"].items():
        require(sha(Path(name)) == expected, f"source hash mismatch: {name}")
    target_path = PILOT / "dataset-r13-unique-train-full-dev/dev/targets.jsonl"
    require(sha(target_path) == lock["target_sha256"], "DEV target hash differs from prior frozen R13 identity")

    # Prediction artifacts are fully committed and all hashes are checked above.
    # Only now are labels opened for the declared developmental scoring.
    targets = rows(target_path)
    sources = rows(PILOT / "dataset-r13-unique-train-full-dev/dev/source_map.jsonl")
    require(len(targets) == len(sources) == 640, "DEV row count changed")
    target_by_doc = {r["document_id"]: r for r in targets}
    source_by_doc = {r["document_id"]: r for r in sources}
    require(len(target_by_doc) == 640 and len(source_by_doc) == 640, "duplicate document IDs")

    all_rows: dict[str, list[dict]] = {}
    family_records: dict[str, dict] = {}
    for seed in SEEDS:
        pair_path = ATTEMPT / f"seed-{seed}-pairwise.jsonl.gz"
        with gzip.open(pair_path, "rt", encoding="utf-8") as f:
            preds = [json.loads(line) for line in f if line]
        require(len(preds) == 640, f"seed {seed} row count mismatch")
        docs = []
        for pred in preds:
            doc = pred["document_id"]
            require(doc in target_by_doc and doc in source_by_doc, f"unknown doc id {doc}")
            target, src = target_by_doc[doc], source_by_doc[doc]
            require(target["document_id"] == src["document_id"] == doc, "document alignment mismatch")
            ann = target
            gold_mentions = ann["mentions"]
            span_map: dict[tuple[int, int], list[dict]] = defaultdict(list)
            for gm in gold_mentions:
                span_map[(gm["span"]["start_byte"], gm["span"]["end_byte"])].append(gm)
            unresolved = {u["mention_id"]: set(u["candidate_cluster_ids"]) for u in ann.get("unresolved_references", [])}
            pm = pred["mentions"]
            aligned: dict[int, dict] = {}
            ambiguous_alignments = 0
            status_correct = status_n = false_resolved = missed_resolved = 0
            for i, m in enumerate(pm):
                sp = m["span"]
                hits = span_map.get((sp["start_byte"], sp["end_byte"]), [])
                if len(hits) == 1:
                    aligned[i] = hits[0]
                    status_n += 1
                    gold_status = "resolved" if hits[0].get("entity_cluster_id") is not None else "unresolved"
                    status_correct += int(m["identity_status"] == gold_status)
                    false_resolved += int(m["identity_status"] == "resolved" and gold_status == "unresolved")
                    missed_resolved += int(m["identity_status"] == "unresolved" and gold_status == "resolved")
                elif len(hits) > 1:
                    ambiguous_alignments += 1
            pair_conf = [[0, 0, 0] for _ in range(3)]
            pair_seen = pair_skip_unmatched = 0
            pair_margin_correct = pair_margin_n = 0
            class2_seen = class2_correct = 0
            margin_by_occ: dict[tuple[int, int], float] = {}
            pred_index_pairs = {(p["i"], p["j"]): p for p in pred["pairs"]}
            for pair in pred["pairs"]:
                i, j = pair["i"], pair["j"]
                if i not in aligned or j not in aligned:
                    pair_skip_unmatched += 1
                    continue
                y = pair_class(aligned[i], aligned[j], unresolved)
                if y is None:
                    continue
                logits = pair["logits"]
                pclass = int(max(range(3), key=lambda c: (logits[c], -c)))
                conf_update(pair_conf, y, pclass)
                pair_seen += 1
                g1, g2 = aligned[i], aligned[j]
                if g1.get("entity_cluster_id") is not None and g2.get("entity_cluster_id") is not None:
                    margin = float(logits[1] - logits[0])
                    margin_by_occ[tuple(sorted((i, j)))] = margin
                    pair_margin_n += 1
                    pair_margin_correct += int((margin > 0) == (y == 1))
                elif y in (0, 2):
                    class2_seen += int(y == 2 or g1.get("entity_cluster_id") is None or g2.get("entity_cluster_id") is None)
                    class2_correct += int(y == 2 and pclass == 2)

            # Candidate selection and clustering are inference-only: every
            # predicted-resolved mention participates, including unmatched
            # mentions and occurrences whose gold identity is unresolved.
            eval_indices = [i for i, gm in aligned.items() if gm.get("entity_cluster_id") is not None]
            gold_labels = [str(aligned[i]["entity_cluster_id"]) for i in eval_indices]
            op_eligible = [i for i, m in enumerate(pm) if m["identity_status"] == "resolved"]
            op_local = {occ: k for k, occ in enumerate(op_eligible)}
            op_spans = [(pm[i]["span"]["start_byte"], pm[i]["span"]["end_byte"]) for i in op_eligible]
            op_margins: dict[tuple[int, int], float] = {}
            for pair in pred["pairs"]:
                i, j = pair["i"], pair["j"]
                if i in op_local and j in op_local:
                    logits = pair["logits"]
                    op_margins[tuple(sorted((op_local[i], op_local[j])))] = float(logits[1] - logits[0])
            require(len(op_margins) == len(op_eligible) * (len(op_eligible) - 1) // 2,
                    f"incomplete inference-time pair menu for {seed}/{doc}")

            op_labels: dict[str, list[str]] = {}
            native_group: dict[str, str] = {}
            lexical_ids: dict[str, int] = {}
            lexical_labels = []
            for k, occ in enumerate(op_eligible):
                m = pm[occ]
                native_group[str(k)] = f"native:{m['cluster_id']}"
                text_key = lexical_key(m["span"].get("text", ""))
                lexical_labels.append(str(lexical_ids.setdefault(text_key, len(lexical_ids))))
            op_labels["I_SINGLETON"] = [str(k) for k in range(len(op_eligible))]
            op_labels["I_LEXICAL"] = lexical_labels
            thresholds = (("I1_T0", 0.0), ("I1_T05", 0.5), ("I1_T1", 1.0), ("I1_T2", 2.0), ("I1_T4", 4.0))
            for name, t in thresholds:
                op_labels[name] = [str(x) for x in threshold_partition(len(op_eligible), op_margins, t)]
            op_labels["I2_COMPLETE"] = [str(x) for x in complete_link(len(op_eligible), op_margins, op_spans)]
            op_labels["I3_SIGNED"] = [str(x) for x in signed_agglomerative(len(op_eligible), op_margins, op_spans)]
            i4, i4_cov = exact_partition(len(op_eligible), op_margins)
            op_labels["I4_EXACT"] = [str(x) for x in i4]
            native_ids = {v: i for i, v in enumerate(dict.fromkeys(native_group.values()))}
            op_labels["I0_NATIVE"] = [str(native_ids[native_group[str(k)]]) for k in range(len(op_eligible))]

            partition_labels: dict[str, list[str]] = {}
            for name, labels in op_labels.items():
                mapping = {occ: labels[k] for k, occ in enumerate(op_eligible)}
                projected = []
                for rank, occ in enumerate(eval_indices):
                    projected.append(f"g:{mapping[occ]}" if occ in mapping else f"unresolved-singleton:{rank}")
                partition_labels[name] = projected
            partitions = {}
            for name, labels in partition_labels.items():
                counts = cluster_pair_counts(gold_labels, labels)
                b3 = b3_sums(gold_labels, labels)
                partitions[name] = {"pairs": counts, "b3": b3, "eligible_gold_resolved_mentions": len(eval_indices),
                                    "operational_predicted_resolved_candidates": len(op_eligible)}
            docs.append({
                "document_id": doc, "family": src["family_id"], "root": src["counterfactual_root_id"],
                "seed": seed, "gold_mentions": len(gold_mentions), "predicted_mentions": len(pm),
                "exact_aligned_mentions": len(aligned), "ambiguous_span_alignments": ambiguous_alignments,
                "identity_status": {"correct": status_correct, "n": status_n, "false_resolved": false_resolved, "missed_resolved": missed_resolved},
                "pair_classifier": {"confusion": pair_conf, "n": pair_seen, "skipped_unmatched": pair_skip_unmatched,
                                    "resolved_pair_margin_correct": pair_margin_correct, "resolved_pair_margin_n": pair_margin_n,
                                    "unresolved_candidate_pairs": class2_seen, "unresolved_candidate_correct": class2_correct},
                "partitions": partitions, "i4_coverage": i4_cov,
                "operational_resolved_indices": op_eligible, "operational_partition_labels": op_labels,
            })
        all_rows[str(seed)] = docs

    def sum_pair(rows_: list[dict], method: str) -> dict:
        c = Counter()
        b3 = Counter()
        for r in rows_:
            c.update(r["partitions"][method]["pairs"])
            b3.update(r["partitions"][method]["b3"])
        return {"pairwise": prf({k: int(c[k]) for k in ("tp", "fp", "fn", "tn")}),
                "b3": {"precision": b3["precision_sum"] / b3["n"] if b3["n"] else 0.0,
                       "recall": b3["recall_sum"] / b3["n"] if b3["n"] else 0.0,
                       "n": int(b3["n"]), "precision_sum": b3["precision_sum"], "recall_sum": b3["recall_sum"]}}

    result = {
        "schema": "kestrel.ii01.identity-atlas.v3", "development_only": True, "qualification": False,
        "prediction_status": "all_three_seed_native_replay_exact", "scoring_lock_sha256": sha(LOCK),
        "prediction_manifest_sha256": lock["prediction_manifest_sha256"], "target_sha256": lock["target_sha256"],
        "unit_note": "640 repeated DEV documents per seed; 160 source roots total; seeds are repeated fits, not independent data.",
        "per_seed": {}, "macro_family": {}, "document_rows": all_rows, "root_rows": {}, "method_comparisons": {},
        "limitations": ["Previously inspected developmental DEV; no qualification claim.",
                        "Pair observer excludes unresolved/unresolved pairs by its training contract.",
                        "Partition methods operate over all inference-time predicted-resolved occurrences, including unmatched predictions and false-resolved gold-unresolved occurrences; metrics project clusters onto exact-span-aligned gold-resolved mentions.",
                        "I4 uses exact additive partition optimization for positive-edge components of at most eight mentions and I3 fallback for larger components."],
    }
    for seed, docs in all_rows.items():
        pair_conf = [[sum(r["pair_classifier"]["confusion"][i][j] for r in docs) for j in range(3)] for i in range(3)]
        status = Counter()
        pc = Counter()
        for r in docs:
            status.update(r["identity_status"])
            pc.update({"n": r["pair_classifier"]["n"], "resolved_pair_margin_correct": r["pair_classifier"]["resolved_pair_margin_correct"],
                       "resolved_pair_margin_n": r["pair_classifier"]["resolved_pair_margin_n"],
                       "unresolved_candidate_pairs": r["pair_classifier"]["unresolved_candidate_pairs"],
                       "unresolved_candidate_correct": r["pair_classifier"]["unresolved_candidate_correct"]})
        gold_mention_count = sum(r["gold_mentions"] for r in docs)
        result["per_seed"][seed] = {
            "documents": len(docs), "predicted_mentions": sum(r["predicted_mentions"] for r in docs),
            "exact_aligned_mentions": sum(r["exact_aligned_mentions"] for r in docs),
            "gold_mentions": gold_mention_count,
            "exact_boundary_precision": sum(r["exact_aligned_mentions"] for r in docs) / max(1, sum(r["predicted_mentions"] for r in docs)),
            "exact_boundary_recall": sum(r["exact_aligned_mentions"] for r in docs) / max(1, gold_mention_count),
            "unmatched_predicted_mentions": sum(r["predicted_mentions"] - r["exact_aligned_mentions"] for r in docs),
            "unmatched_gold_mentions": sum(r["gold_mentions"] - r["exact_aligned_mentions"] for r in docs),
            "identity_status_accuracy": status["correct"] / status["n"] if status["n"] else 0.0,
            "false_resolved_unresolved_mentions": status["false_resolved"], "missed_resolved_mentions": status["missed_resolved"],
            "pair_classifier": {"n": pc["n"], "accuracy": sum(pair_conf[i][i] for i in range(3)) / pc["n"] if pc["n"] else 0.0,
                                "confusion_gold_by_predicted": pair_conf, "class_metrics": class_prf(pair_conf),
                                "resolved_pair_directional_accuracy": pc["resolved_pair_margin_correct"] / pc["resolved_pair_margin_n"] if pc["resolved_pair_margin_n"] else 0.0,
                                "resolved_pair_count": pc["resolved_pair_margin_n"],
                                "unresolved_reference_pair_correct_rate": pc["unresolved_candidate_correct"] / pc["unresolved_candidate_pairs"] if pc["unresolved_candidate_pairs"] else None,
                                "unresolved_reference_pair_count": pc["unresolved_candidate_pairs"],
                                "unresolved_reference_class": {"precision": class_prf(pair_conf)["2"]["precision"],
                                    "recall": class_prf(pair_conf)["2"]["recall"], "f1": class_prf(pair_conf)["2"]["f1"],
                                    "support": class_prf(pair_conf)["2"]["support"]}},
            "partitions": {m: sum_pair(docs, m) for m in METHODS},
            "i4_components": {"exact": sum(r["i4_coverage"]["exact_components"] for r in docs),
                              "large_fallback": sum(r["i4_coverage"]["large_components_fallback"] for r in docs)},
            "by_family": {fam: {"documents": sum(r["family"] == fam for r in docs),
                                "identity_status_accuracy": sum(r["identity_status"]["correct"] for r in docs if r["family"] == fam) /
                                    max(1, sum(r["identity_status"]["n"] for r in docs if r["family"] == fam)),
                                "partitions": {m: sum_pair([r for r in docs if r["family"] == fam], m) for m in METHODS}}
                         for fam in sorted({r["family"] for r in docs})},
        }
    # Root-level paired comparator uncertainty: same roots are resampled across
    # every seed and method; the resulting intervals are developmental only.
    roots = sorted({r["root"] for docs in all_rows.values() for r in docs})
    for root in roots:
        result["root_rows"][root] = {}
        for seed, docs in all_rows.items():
            rr = [r for r in docs if r["root"] == root]
            result["root_rows"][root][seed] = {m: sum_pair(rr, m) for m in METHODS}
    rng = random.Random(4501)
    comparisons = [m for m in METHODS if m != "I0_NATIVE"]
    for method in comparisons:
        deltas = []
        for _ in range(5000):
            sampled = [roots[rng.randrange(len(roots))] for _ in roots]
            seed_deltas = []
            for seed in map(str, SEEDS):
                for_metric = {}
                for m in ("I0_NATIVE", method):
                    counts = Counter()
                    for root in sampled:
                        c = result["root_rows"][root][seed][m]["pairwise"]
                        counts.update({k: c[k] for k in ("tp", "fp", "fn", "tn")})
                    for_metric[m] = prf({k: int(counts[k]) for k in ("tp", "fp", "fn", "tn")})["f1"]
                seed_deltas.append(for_metric[method] - for_metric["I0_NATIVE"])
            deltas.append(sum(seed_deltas) / len(seed_deltas))
        deltas.sort()
        result["method_comparisons"][method] = {"paired_root_bootstrap_mean_delta_pairwise_f1_vs_I0": sum(deltas) / len(deltas),
                                                 "ci95_percentile": [deltas[124], deltas[4874]],
                                                 "resamples": 5000}
    result["exposure"] = {"dev_input_sha256": lock["source_files"][str(PILOT / "dataset-r13-unique-train-full-dev/dev/input.jsonl")],
                          "dev_source_map_sha256": lock["source_files"][str(PILOT / "dataset-r13-unique-train-full-dev/dev/source_map.jsonl")],
                          "dev_target_sha256": lock["target_sha256"], "target_read_after_prediction_commit": True}
    require(not OUTPUT.exists(), f"refusing to overwrite {OUTPUT}")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({"status": "scored", "output": str(OUTPUT), "output_sha256": sha(OUTPUT),
                      "per_seed": {s: {"identity_status_accuracy": v["identity_status_accuracy"],
                                       "pair_accuracy": v["pair_classifier"]["accuracy"],
                                       "pair_f1": v["pair_classifier"]["class_metrics"]["macro_f1"],
                                       "native_pairwise_f1": v["partitions"]["I0_NATIVE"]["pairwise"]["f1"]}
                                   for s, v in result["per_seed"].items()}}, sort_keys=True))


if __name__ == "__main__":
    run()
