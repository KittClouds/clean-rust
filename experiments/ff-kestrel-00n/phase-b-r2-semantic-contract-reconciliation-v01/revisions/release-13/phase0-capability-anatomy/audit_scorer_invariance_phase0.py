"""Phase 0 scorer invariance audit (R13).

Question: do the R13 scorers return identical metrics when cluster IDs are renamed without changing any
partition? A correct scorer must be invariant to identifier names.

Read-only with respect to all frozen artifacts. Writes only to phase0-capability-anatomy/receipts/.
Usage: python -I audit_scorer_invariance_phase0.py <scorer_module_path> <out_receipt_name>
"""
import collections, hashlib, importlib.util, json, random, sys, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REL = HERE.parent
PILOT = REL / "pilot"
DATA = PILOT / "dataset-r13-unique-train-full-dev" / "dev"
RECEIPTS = HERE / "receipts"


def load_scorer(path):
    spec = importlib.util.spec_from_file_location("scorer_under_test", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def rows(p):
    return [json.loads(x) for x in Path(p).read_text(encoding="utf-8").splitlines() if x]


def cluster_strings(o, out):
    """Collect every string that is a cluster identifier (keys containing 'cluster_id')."""
    if isinstance(o, dict):
        for k, v in o.items():
            if "cluster_id" in k:
                if isinstance(v, str):
                    out.add(v)
                elif isinstance(v, list):
                    out.update(x for x in v if isinstance(x, str))
            else:
                cluster_strings(v, out)
    elif isinstance(o, list):
        for v in o:
            cluster_strings(v, out)
    return out


def relabel(o, mapping):
    if isinstance(o, dict):
        new = {}
        for k, v in o.items():
            if "cluster_id" in k:
                if isinstance(v, str):
                    new[k] = mapping.get(v, v)
                elif isinstance(v, list):
                    new[k] = [mapping.get(x, x) if isinstance(x, str) else x for x in v]
                else:
                    new[k] = v
            else:
                new[k] = relabel(v, mapping)
        return new
    if isinstance(o, list):
        return [relabel(v, mapping) for v in o]
    return o


def permuted_names(doc, rng):
    ids = sorted(cluster_strings(doc, set()))
    labels = [f"R{i:03d}" for i in range(len(ids))]
    rng.shuffle(labels)
    return dict(zip(ids, labels))


def canon(m):
    return json.dumps(m, sort_keys=True, default=str)


def diff_paths(a, b, path=""):
    out = []
    if type(a) != type(b):
        return [path or "<root>"]
    if isinstance(a, dict):
        for k in sorted(set(a) | set(b)):
            if k not in a or k not in b:
                out.append(f"{path}.{k}(missing)")
            else:
                out += diff_paths(a[k], b[k], f"{path}.{k}")
    elif isinstance(a, list):
        if len(a) != len(b):
            return [path + "(len)"]
        for i, (x, y) in enumerate(zip(a, b)):
            out += diff_paths(x, y, f"{path}[{i}]")
    elif a != b:
        out.append(path)
    return out


def main():
    scorer_path = Path(sys.argv[1]).resolve()
    out_name = sys.argv[2]
    S = load_scorer(scorer_path)
    inputs = rows(DATA / "input.jsonl")
    targets = rows(DATA / "targets.jsonl")
    source = rows(DATA / "source_map.jsonl")
    rng = random.Random(20261130)

    # Predictions under test.
    k2 = rows(PILOT / "predictions" / "K2_PRETRAINED" / "seed-101" / "dev-predictions.jsonl")
    gu = {s: rows(PILOT / "predictions" / "K0_LEX" / f"seed-{s}" / "gold-upstream" / "gold-upstream-predictions.jsonl") for s in (101, 202)}

    t0 = time.time()
    T1 = collections.Counter()  # gold vs gold, and gold vs relabelled gold
    T1_examples = []
    for x, y in zip(inputs, targets):
        ident = S.metric_doc(x["text"], y, y)
        m = permuted_names(y, rng)
        rel_gold = relabel(y, m)
        renamed = S.metric_doc(x["text"], y, rel_gold)
        T1["docs"] += 1
        T1["identity_complete_document_exact"] += int(ident["complete_document_exact"])
        T1["relabelled_complete_document_exact"] += int(renamed["complete_document_exact"])
        T1["identity_mention_partition_exact"] += int(ident["mention_partition_exact"])
        T1["relabelled_mention_partition_exact"] += int(renamed["mention_partition_exact"])
        T1["identity_singleton_correct"] += ident["singleton_mentions"]["correct_singletons"]
        T1["relabelled_singleton_correct"] += renamed["singleton_mentions"]["correct_singletons"]
        T1["gold_singletons"] += ident["singleton_mentions"]["gold_singletons"]
        T1["identity_coref_pair_tp"] += ident["coreference_pairwise"]["tp"]
        T1["relabelled_coref_pair_tp"] += renamed["coreference_pairwise"]["tp"]
        T1["relabelled_coref_pair_fp"] += renamed["coreference_pairwise"]["fp"]
        T1["relabelled_coref_pair_fn"] += renamed["coreference_pairwise"]["fn"]
        if canon(ident) != canon(renamed) and len(T1_examples) < 3:
            T1_examples.append({"document_id": y["document_id"], "differing_metric_paths": diff_paths(ident, renamed)[:20]})
    T1_gold_seconds = round(time.time() - t0, 1)

    # T2: real K2 seed-101 predictions, original vs relabelled identifiers.
    t0 = time.time()
    T2 = collections.Counter()
    T2_path_counts = collections.Counter()
    T2_docs = 0
    for x, y, pr in zip(inputs, targets, k2):
        pred = pr["prediction"]
        m = permuted_names(pred, rng)
        orig = S.metric_doc(x["text"], y, pred)
        ren = S.metric_doc(x["text"], y, relabel(pred, m))
        paths = diff_paths(orig, ren)
        T2_docs += 1
        if paths:
            T2["docs_with_any_metric_change"] += 1
        for p in paths:
            T2_path_counts[p.split("[")[0]] += 1
        T2["orig_complete_document_exact"] += int(orig["complete_document_exact"])
        T2["relabelled_complete_document_exact"] += int(ren["complete_document_exact"])
        T2["orig_singleton_correct"] += orig["singleton_mentions"]["correct_singletons"]
        T2["relabelled_singleton_correct"] += ren["singleton_mentions"]["correct_singletons"]
        T2["gold_singletons"] += orig["singleton_mentions"]["gold_singletons"]
        T2["orig_mention_partition_exact"] += int(orig["mention_partition_exact"])
        T2["relabelled_mention_partition_exact"] += int(ren["mention_partition_exact"])
    T2_seconds = round(time.time() - t0, 1)

    # T2b: same K2 partitions, but predicted identifiers renamed to the GOLD identifiers of the block they overlap.
    # Partition unchanged; a name-invariant scorer must return identical metrics.
    def aligned_names(pred, gold):
        pc = S.cluster_members(pred)
        gc = S.cluster_members(gold)
        cand = []
        for pid, ps in pc.items():
            for gid, gs in gc.items():
                ov = len(set(ps) & set(gs))
                if ov:
                    cand.append((-ov, str(pid), str(gid)))
        cand.sort()
        mapping, used = {}, set()
        for _, pid, gid in cand:
            if pid in mapping or gid in used:
                continue
            mapping[pid] = gid
            used.add(gid)
        n = 0
        for pid in sorted(cluster_strings(pred, set())):
            if pid not in mapping:
                name = f"FRESH{n:03d}"
                n += 1
                mapping[pid] = name
        return mapping

    t0 = time.time()
    T2b = collections.Counter()
    T2b_changed_paths = collections.Counter()
    for x, y, pr in zip(inputs, targets, k2):
        pred = pr["prediction"]
        al = aligned_names(pred, y)
        orig = S.metric_doc(x["text"], y, pred)
        ali = S.metric_doc(x["text"], y, relabel(pred, al))
        paths = diff_paths(orig, ali)
        T2b["docs"] += 1
        T2b["docs_with_any_metric_change"] += int(bool(paths))
        for p in paths:
            T2b_changed_paths[p.split("[")[0]] += 1
        T2b["orig_complete_document_exact"] += int(orig["complete_document_exact"])
        T2b["aligned_complete_document_exact"] += int(ali["complete_document_exact"])
        T2b["orig_mention_partition_exact"] += int(orig["mention_partition_exact"])
        T2b["aligned_mention_partition_exact"] += int(ali["mention_partition_exact"])
        T2b["orig_singleton_correct"] += orig["singleton_mentions"]["correct_singletons"]
        T2b["aligned_singleton_correct"] += ali["singleton_mentions"]["correct_singletons"]
        T2b["gold_singletons"] += orig["singleton_mentions"]["gold_singletons"]
    T2b_seconds = round(time.time() - t0, 1)

    # T3: gold-upstream K0_LEX diagnostics (identity labels supplied by the upstream lane; no gold labels scored into them).
    T3 = {}
    for s, preds in gu.items():
        c = collections.Counter()
        for x, y, pr in zip(inputs, targets, preds):
            met = S.metric_doc(x["text"], y, pr["prediction"])
            c["docs"] += 1
            c["complete_document_exact"] += int(met["complete_document_exact"])
            c["mention_partition_exact"] += int(met["mention_partition_exact"])
            c["singleton_gold"] += met["singleton_mentions"]["gold_singletons"]
            c["singleton_correct"] += met["singleton_mentions"]["correct_singletons"]
            c["coref_pair_tp"] += met["coreference_pairwise"]["tp"]
            c["coref_pair_fp"] += met["coreference_pairwise"]["fp"]
            c["coref_pair_fn"] += met["coreference_pairwise"]["fn"]
            c["pred_cluster_ids_equal_gold_ids_docs"] += int(
                set(cluster_strings(pr["prediction"], set())) & set(cluster_strings(y, set())) != set())
        T3[str(s)] = dict(c)

    receipt = {
        "schema": "ff-kestrel-00n.r13-phase0-scorer-invariance-audit.v1",
        "scorer": {"path": str(scorer_path.relative_to(REL)).replace("\\", "/"), "sha256": hashlib.sha256(scorer_path.read_bytes()).hexdigest()},
        "development_only": True, "qual_access": False, "protected_access": False, "model_forward_executed": False,
        "test_T1_gold_identity_vs_relabelled": {"counts": dict(T1), "examples_differing": T1_examples, "seconds": T1_gold_seconds},
        "test_T2_k2_seed101_original_vs_relabelled": {"docs": T2_docs, "counts": dict(T2),
                                                       "metric_paths_changed_by_relabelling": dict(T2_path_counts.most_common(30)), "seconds": T2_seconds},
        "test_T2b_k2_seed101_aligned_to_gold_identifiers": {"docs": len(inputs), "counts": dict(T2b),
                                                             "metric_paths_changed_by_renaming": dict(T2b_changed_paths.most_common(30)), "seconds": T2b_seconds},
        "test_T3_gold_upstream_k0lex_as_locked": T3,
        "relabel_rule": "cluster identifiers renamed by a per-document random bijection; no partition, span, role, record or attribute changed",
    }
    RECEIPTS.mkdir(parents=True, exist_ok=True)
    out = RECEIPTS / out_name
    if out.exists():
        raise SystemExit(f"refusing to overwrite {out}")
    out.write_text(json.dumps(receipt, indent=1, sort_keys=True), encoding="utf-8")
    print(json.dumps({k: receipt[k] for k in ("test_T1_gold_identity_vs_relabelled", "test_T2_k2_seed101_original_vs_relabelled", "test_T3_gold_upstream_k0lex_as_locked")}, indent=1)[:6000])
    print("wrote", out)


if __name__ == "__main__":
    main()
