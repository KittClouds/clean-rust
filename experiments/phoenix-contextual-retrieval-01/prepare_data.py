#!/usr/bin/env python3
"""Iteration 1 Step 1: Prepare eligible SWORDS/CoInCo dev supervision, BEIR DEV candidate index, adversarial cases, and vocab."""
from __future__ import annotations

import gzip
import hashlib
import json
import random
from collections import defaultdict
from pathlib import Path
import time

import numpy as np

ROOT = Path(r"c:\code land\clean-rust")
IT0_ARTIFACTS = ROOT / "experiments" / "phoenix-contextual-retrieval-00" / "artifacts"
IT1_DIR = Path(__file__).resolve().parent
DATA_DIR = IT1_DIR / "cache" / "data"

SWORDS_DEV_PATH = Path(r"D:\phoenix-evals\lexical-transport-seeds-20260928\swords\assets\parsed\swords-v1.1_dev.json.gz")
COINCO_DEV_PATH = Path(r"D:\phoenix-evals\lexical-transport-seeds-20260928\swords\assets\parsed\coinco_dev.json.gz")

MAX_QUERY_GROUPS = 128
MAX_PROPOSALS_PER_SOURCE = 15


def qps_tokenize_with_spans(text: str) -> list[dict]:
    """Exact QPS tokenizer + char spans + protected-ID detection matching qps_opportunity_probe."""
    # First identify coarse code-candidate spans of (alnum | '_' | '-' | '.')
    tokens: list[dict] = []
    n = len(text)
    i = 0
    while i < n:
        ch = text[i]
        if ch.isalnum() or ch in "_-.":
            j = i
            while j < n and (text[j].isalnum() or text[j] in "_-."):
                j += 1
            raw_span = text[i:j]
            # Trim leading/trailing '-' or '.'
            ls = 0
            rs = len(raw_span)
            while ls < rs and raw_span[ls] in "-.":
                ls += 1
            while rs > ls and raw_span[rs - 1] in "-.":
                rs -= 1
            if rs > ls:
                span = raw_span[ls:rs]
                span_base = i + ls
                span_has_marker = any(c.isascii() and (c.isdigit() or c == "_") for c in span)
                k = 0
                m = len(span)
                while k < m:
                    if span[k].isalnum() or span[k] == "_":
                        k2 = k
                        while k2 < m and (span[k2].isalnum() or span[k2] == "_"):
                            k2 += 1
                        orig = span[k:k2]
                        lower = orig.lower()
                        has_digit_or_us = any(c.isascii() and (c.isdigit() or c == "_") for c in lower)
                        ascii_alpha = [c for c in orig if c.isascii() and c.isalpha()]
                        is_upper_prefix = span_has_marker and len(ascii_alpha) > 0 and all(c.isupper() for c in ascii_alpha)
                        tokens.append({
                            "token": lower,
                            "char_start": span_base + k,
                            "char_end": span_base + k2,
                            "protected": bool(has_digit_or_us or is_upper_prefix),
                        })
                        k = k2
                    else:
                        k += 1
            i = j
        else:
            i += 1
    return tokens


def norm_text(text: str) -> str:
    return " ".join(text.lower().split())


def sup_split(normalized_ctx: str) -> str:
    digest = hashlib.sha256(f"IT1-SUP|{normalized_ctx}".encode("utf-8")).digest()
    return "sup_train" if (int.from_bytes(digest[:8], "big") % 100) < 80 else "sup_dev"


def load_supervision(roster_pairs: set[tuple[str, str]]) -> tuple[list[dict], list[dict], list[dict], dict]:
    # Deduplicate contexts by normalized text so SWORDS and CoInCo overlapping passages never cross splits!
    ctx_map: dict[str, int] = {}
    contexts: list[dict] = []

    def get_ctx_idx(raw_ctx: str, source_name: str) -> int:
        nc = norm_text(raw_ctx)
        if nc not in ctx_map:
            cid = len(contexts)
            ctx_map[nc] = cid
            contexts.append({
                "ctx_idx": cid,
                "split": sup_split(nc),
                "text": raw_ctx,
                "norm": nc,
                "sources": [source_name],
            })
        else:
            cid = ctx_map[nc]
            if source_name not in contexts[cid]["sources"]:
                contexts[cid]["sources"].append(source_name)
        return cid

    occ_map: dict[tuple[int, int, int, str], int] = {}
    occurrences: list[dict] = []

    def get_occ_idx(ctx_idx: int, cs: int, ce: int, src_tok: str, pos_tag: str) -> int:
        key = (ctx_idx, cs, ce, src_tok)
        oid = occ_map.get(key)
        if oid is None:
            oid = len(occurrences)
            occ_map[key] = oid
            occurrences.append({
                "occ_idx": oid,
                "ctx_idx": ctx_idx,
                "char_start": cs,
                "char_end": ce,
                "src": src_tok,
                "pos": pos_tag,
            })
        return oid

    # 1. Load SWORDS v1.1 dev
    with gzip.open(SWORDS_DEV_PATH, "rt", encoding="utf-8") as f:
        sw = json.load(f)

    # First pass across both corpora to collect all known positive substitutes per src (for hard negative mining)
    all_known_pos_dsts: dict[str, set[str]] = defaultdict(set)
    sw_rows: list[dict] = []
    for sid, sinfo in sw["substitutes"].items():
        tinfo = sw["targets"][sinfo["target_id"]]
        cinfo = sw["contexts"][tinfo["context_id"]]
        src_toks = qps_tokenize_with_spans(tinfo["target"])
        dst_toks = qps_tokenize_with_spans(sinfo["substitute"])
        if len(src_toks) != 1 or len(dst_toks) != 1:
            continue
        src = src_toks[0]["token"]
        dst = dst_toks[0]["token"]
        if src == dst:
            continue
        labs = sw["substitute_labels"][sid]
        n_votes = len(labs)
        n_true = sum(1 for x in labs if x == "TRUE")
        n_unsure = sum(1 for x in labs if x == "UNSURE")
        y_soft = n_true / max(1, n_votes)
        if y_soft >= 0.5:
            tag = "ALLOW"
            all_known_pos_dsts[src].add(dst)
        elif n_true == 0 and n_unsure == 0:
            tag = "REJECT"
        else:
            tag = "ABSTAIN"

        ctx_idx = get_ctx_idx(cinfo["context"], "swords_dev")
        off = int(tinfo["offset"])
        cs = off + src_toks[0]["char_start"]
        ce = off + src_toks[0]["char_end"]
        oid = get_occ_idx(ctx_idx, cs, ce, src, str(tinfo.get("pos", "UNK")))
        sw_rows.append({
            "dataset": "swords_dev",
            "ctx_idx": ctx_idx,
            "occ_idx": oid,
            "split": contexts[ctx_idx]["split"],
            "src": src,
            "dst": dst,
            "y_soft": float(y_soft),
            "tag": tag,
            "in_roster": (src, dst) in roster_pairs,
            "weight": 1.5,
        })

    # 2. Load CoInCo dev
    with gzip.open(COINCO_DEV_PATH, "rt", encoding="utf-8") as f:
        cc = json.load(f)

    cc_by_occ: dict[int, dict[str, list]] = defaultdict(lambda: {"pos": [], "neg": []})
    for sid, sinfo in cc["substitutes"].items():
        tinfo = cc["targets"][sinfo["target_id"]]
        cinfo = cc["contexts"][tinfo["context_id"]]
        src_toks = qps_tokenize_with_spans(tinfo["target"])
        dst_toks = qps_tokenize_with_spans(sinfo["substitute"])
        if len(src_toks) != 1 or len(dst_toks) != 1:
            continue
        src = src_toks[0]["token"]
        dst = dst_toks[0]["token"]
        if src == dst:
            continue
        labs = cc["substitute_labels"][sid]
        n_true = sum(1 for x in labs if x == "TRUE_IMPLICIT")
        ctx_idx = get_ctx_idx(cinfo["context"], "coinco_dev")
        off = int(tinfo["offset"])
        cs = off + src_toks[0]["char_start"]
        ce = off + src_toks[0]["char_end"]
        oid = get_occ_idx(ctx_idx, cs, ce, src, str(tinfo.get("pos", "UNK")))

        if n_true > 0:
            if n_true >= 2:
                all_known_pos_dsts[src].add(dst)
                y_soft = min(1.0, 0.65 + 0.07 * n_true)
                tag = "ALLOW"
                wt = 1.25
            else:
                y_soft = 0.45
                tag = "ABSTAIN"
                wt = 0.75
            cc_by_occ[oid]["pos"].append({
                "dataset": "coinco_dev",
                "ctx_idx": ctx_idx,
                "occ_idx": oid,
                "split": contexts[ctx_idx]["split"],
                "src": src,
                "dst": dst,
                "y_soft": float(y_soft),
                "tag": tag,
                "in_roster": (src, dst) in roster_pairs,
                "weight": wt,
            })
        else:
            cc_by_occ[oid]["neg"].append((src, dst, ctx_idx))

    # Deduplicate (occ_idx, dst) between SWORDS and CoInCo (keep SWORDS if both exist for same occurrence+dst)
    seen_occ_dst: set[tuple[int, str]] = {(r["occ_idx"], r["dst"]) for r in sw_rows}
    rng = random.Random(20261122)
    cc_rows: list[dict] = []

    for oid, bucket in sorted(cc_by_occ.items()):
        pos_list = bucket["pos"]
        neg_list = bucket["neg"]
        kept_pos = 0
        for r in pos_list:
            key = (oid, r["dst"])
            if key in seen_occ_dst:
                continue
            seen_occ_dst.add(key)
            cc_rows.append(r)
            kept_pos += 1

        # Sample hard contextual negatives for this occurrence:
        # Priority 1: (src, dst) in roster OR valid for src in another context; Priority 2: other FALSE_IMPLICIT
        hard_negs = []
        other_negs = []
        for src, dst, ctx_idx in neg_list:
            if (oid, dst) in seen_occ_dst:
                continue
            in_r = (src, dst) in roster_pairs
            cross_sense = dst in all_known_pos_dsts.get(src, ())
            if in_r or cross_sense:
                hard_negs.append((src, dst, ctx_idx, in_r, cross_sense))
            else:
                other_negs.append((src, dst, ctx_idx, False, False))

        rng.shuffle(hard_negs)
        rng.shuffle(other_negs)
        target_neg_cap = max(2, min(8, kept_pos * 2))
        chosen = hard_negs[:target_neg_cap]
        if len(chosen) < target_neg_cap:
            chosen.extend(other_negs[: max(0, min(2, target_neg_cap - len(chosen)))])

        for src, dst, ctx_idx, in_r, cross_sense in chosen:
            seen_occ_dst.add((oid, dst))
            cc_rows.append({
                "dataset": "coinco_dev",
                "ctx_idx": ctx_idx,
                "occ_idx": oid,
                "split": contexts[ctx_idx]["split"],
                "src": src,
                "dst": dst,
                "y_soft": 0.0,
                "tag": "REJECT",
                "in_roster": in_r,
                "weight": 1.25 if (in_r or cross_sense) else 0.75,
            })

    all_pairs = sw_rows + cc_rows
    stats = {
        "total_contexts": len(contexts),
        "sup_train_contexts": sum(1 for c in contexts if c["split"] == "sup_train"),
        "sup_dev_contexts": sum(1 for c in contexts if c["split"] == "sup_dev"),
        "total_occurrences": len(occurrences),
        "swords_pairs": len(sw_rows),
        "coinco_pairs": len(cc_rows),
        "total_pairs": len(all_pairs),
        "sup_train_pairs": sum(1 for r in all_pairs if r["split"] == "sup_train"),
        "sup_dev_pairs": sum(1 for r in all_pairs if r["split"] == "sup_dev"),
        "allow_pairs": sum(1 for r in all_pairs if r["tag"] == "ALLOW"),
        "abstain_pairs": sum(1 for r in all_pairs if r["tag"] == "ABSTAIN"),
        "reject_pairs": sum(1 for r in all_pairs if r["tag"] == "REJECT"),
        "in_roster_pairs": sum(1 for r in all_pairs if r["in_roster"]),
    }
    return contexts, occurrences, all_pairs, stats


def build_beir_dev_index(by_source: dict[str, list[str]]) -> tuple[list[dict], list[dict], list[dict], dict]:
    dev_cohort = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
    queries_out: list[dict] = []
    occs_out: list[dict] = []
    pairs_out: list[dict] = []

    ds_order = ("arguana", "quora", "trec-covid", "scidocs")
    per_ds_counts = {}
    for ds_name in ds_order:
        ds = dev_cohort["datasets"][ds_name]
        q_firing = 0
        occ_cnt = 0
        pair_cnt = 0
        for q in ds["queries"]:
            toks = qps_tokenize_with_spans(q["text"])[:MAX_QUERY_GROUPS]
            firing_toks = []
            for tidx, tok in enumerate(toks):
                if tok["protected"]:
                    continue
                cands = by_source.get(tok["token"], [])[:MAX_PROPOSALS_PER_SOURCE]
                if cands:
                    firing_toks.append((tidx, tok, cands))
            if not firing_toks:
                continue
            q_firing += 1
            q_idx = len(queries_out)
            queries_out.append({
                "q_idx": q_idx,
                "dataset": ds_name,
                "query_id": q["query_id"],
                "text": q["text"],
            })
            for tidx, tok, cands in firing_toks:
                oid = len(occs_out)
                occs_out.append({
                    "occ_idx": oid,
                    "q_idx": q_idx,
                    "token_idx": tidx,
                    "char_start": tok["char_start"],
                    "char_end": tok["char_end"],
                    "src": tok["token"],
                })
                occ_cnt += 1
                for dst in cands:
                    pairs_out.append({
                        "pair_idx": len(pairs_out),
                        "dataset": ds_name,
                        "query_id": q["query_id"],
                        "q_idx": q_idx,
                        "occ_idx": oid,
                        "token_idx": tidx,
                        "src": tok["token"],
                        "dst": dst,
                    })
                    pair_cnt += 1
        per_ds_counts[ds_name] = {
            "firing_queries": q_firing,
            "firing_occurrences": occ_cnt,
            "candidate_pairs": pair_cnt,
        }
    return queries_out, occs_out, pairs_out, {
        "total_firing_queries": len(queries_out),
        "total_firing_occurrences": len(occs_out),
        "total_candidate_pairs": len(pairs_out),
        "per_dataset": per_ds_counts,
    }


def build_adversarial_cases() -> list[dict]:
    adv_path = IT0_ARTIFACTS / "phoenix_dev_adversarial_suite.jsonl"
    cases = []
    with adv_path.open("r", encoding="utf-8") as f:
        for idx, line in enumerate(f):
            if not line.strip():
                continue
            row = json.loads(line)
            q = row["query"]
            focal = row["focal"]
            toks = qps_tokenize_with_spans(q)
            focal_toks = qps_tokenize_with_spans(focal)
            # Locate exact focal span in query text
            cs = q.lower().find(focal.lower())
            if cs >= 0:
                ce = cs + len(focal)
            elif len(focal_toks) == 1:
                match = next((t for t in toks if t["token"] == focal_toks[0]["token"]), None)
                cs = match["char_start"] if match else 0
                ce = match["char_end"] if match else len(q)
            else:
                cs, ce = 0, len(q)

            protected = any(
                t["protected"]
                for t in toks
                if max(cs, t["char_start"]) < min(ce, t["char_end"])
            )
            cases.append({
                "adv_idx": idx,
                "id": row["id"],
                "category": row["category"],
                "expected_gate": row["expected_gate"],
                "query": q,
                "focal": focal,
                "proposal": row["proposal"],
                "target_doc": row["target_doc"],
                "notes": row["notes"],
                "char_start": cs,
                "char_end": ce,
                "protected": protected,
                "is_single_token": (len(focal_toks) == 1 and len(qps_tokenize_with_spans(row["proposal"])) == 1),
                "src_tok": focal_toks[0]["token"] if focal_toks else focal.lower(),
                "dst_tok": qps_tokenize_with_spans(row["proposal"])[0]["token"] if qps_tokenize_with_spans(row["proposal"]) else row["proposal"].lower(),
            })
    return cases


def main() -> int:
    t0 = time.perf_counter()
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    prop_doc = json.loads((IT0_ARTIFACTS / "single_token_proposals.json").read_text(encoding="utf-8"))
    by_source: dict[str, list[str]] = prop_doc["by_source"]
    roster_pairs = {(s, d) for s, ds in by_source.items() for d in ds}

    print("1/4 Loading SWORDS v1.1 dev + CoInCo dev supervision...", flush=True)
    sup_ctxs, sup_occs, sup_pairs, sup_stats = load_supervision(roster_pairs)
    print(f"  Supervision: {sup_stats}", flush=True)

    print("2/4 Building BEIR DEVELOPMENT candidate index...", flush=True)
    beir_qs, beir_occs, beir_pairs, beir_stats = build_beir_dev_index(by_source)
    print(f"  BEIR DEV: {beir_stats}", flush=True)

    print("3/4 Indexing 36 Phoenix adversarial DEV cases...", flush=True)
    adv_cases = build_adversarial_cases()

    print("4/4 Building unified vocabulary and writing manifests...", flush=True)
    vocab_set: set[str] = set()
    for r in sup_pairs:
        vocab_set.add(r["src"])
        vocab_set.add(r["dst"])
    for r in beir_pairs:
        vocab_set.add(r["src"])
        vocab_set.add(r["dst"])
    for c in adv_cases:
        vocab_set.add(c["src_tok"])
        vocab_set.add(c["dst_tok"])
    vocab_words = sorted(vocab_set)
    word_to_id = {w: i for i, w in enumerate(vocab_words)}

    # Write supervision files
    with (DATA_DIR / "sup_contexts.jsonl").open("w", encoding="utf-8") as f:
        for c in sup_ctxs:
            f.write(json.dumps({"ctx_idx": c["ctx_idx"], "split": c["split"], "text": c["text"]}, ensure_ascii=False) + "\n")
    (DATA_DIR / "sup_occurrences.json").write_text(json.dumps(sup_occs), encoding="utf-8")
    tag_to_id = {"REJECT": 0, "ABSTAIN": 1, "ALLOW": 2}
    np.savez(
        DATA_DIR / "sup_pairs.npz",
        ctx_idx=np.array([r["ctx_idx"] for r in sup_pairs], dtype=np.int32),
        occ_idx=np.array([r["occ_idx"] for r in sup_pairs], dtype=np.int32),
        src_id=np.array([word_to_id[r["src"]] for r in sup_pairs], dtype=np.int32),
        dst_id=np.array([word_to_id[r["dst"]] for r in sup_pairs], dtype=np.int32),
        y_soft=np.array([r["y_soft"] for r in sup_pairs], dtype=np.float32),
        tag_id=np.array([tag_to_id[r["tag"]] for r in sup_pairs], dtype=np.int8),
        is_train=np.array([1 if r["split"] == "sup_train" else 0 for r in sup_pairs], dtype=np.int8),
        is_swords=np.array([1 if r["dataset"] == "swords_dev" else 0 for r in sup_pairs], dtype=np.int8),
        in_roster=np.array([1 if r["in_roster"] else 0 for r in sup_pairs], dtype=np.int8),
        weight=np.array([r["weight"] for r in sup_pairs], dtype=np.float32),
    )

    # Write BEIR DEV files
    with (DATA_DIR / "beir_dev_queries.jsonl").open("w", encoding="utf-8") as f:
        for q in beir_qs:
            f.write(json.dumps(q, ensure_ascii=False) + "\n")
    (DATA_DIR / "beir_dev_occurrences.json").write_text(json.dumps(beir_occs), encoding="utf-8")
    ds_to_id = {"arguana": 0, "quora": 1, "trec-covid": 2, "scidocs": 3}
    np.savez(
        DATA_DIR / "beir_dev_pairs.npz",
        dataset_id=np.array([ds_to_id[r["dataset"]] for r in beir_pairs], dtype=np.int8),
        q_idx=np.array([r["q_idx"] for r in beir_pairs], dtype=np.int32),
        occ_idx=np.array([r["occ_idx"] for r in beir_pairs], dtype=np.int32),
        token_idx=np.array([r["token_idx"] for r in beir_pairs], dtype=np.int32),
        src_id=np.array([word_to_id[r["src"]] for r in beir_pairs], dtype=np.int32),
        dst_id=np.array([word_to_id[r["dst"]] for r in beir_pairs], dtype=np.int32),
    )
    # Write fast Rust TSV manifest for qps_transport_eval
    with (DATA_DIR / "beir_dev_pairs.tsv").open("w", encoding="utf-8", newline="\n") as f:
        for r in beir_pairs:
            f.write(f"{r['pair_idx']}\t{r['dataset']}\t{r['query_id']}\t{r['token_idx']}\t{r['src']}\t{r['dst']}\n")

    (DATA_DIR / "adv_cases.json").write_text(json.dumps(adv_cases, indent=2), encoding="utf-8")
    (DATA_DIR / "vocab_words.json").write_text(json.dumps(vocab_words), encoding="utf-8")

    summary = {
        "schema": "phoenix.contextual_retrieval.it1_prep_summary/v1",
        "generated_at_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "elapsed_seconds": round(time.perf_counter() - t0, 3),
        "vocab_size": len(vocab_words),
        "supervision": sup_stats,
        "beir_dev": beir_stats,
        "adv_cases": len(adv_cases),
    }
    (DATA_DIR / "prep_summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"Done in {summary['elapsed_seconds']}s; vocab={len(vocab_words)}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
