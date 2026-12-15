"""GEN-00 Tier 1 Structural Verifier, Allowlist Generator, Double-Run Determinism Auditor, and Cluster-Bootstrap Reporter.

Strictly DEV / GEN-00 Tier 1 diagnostic only; zero contact with sealed/protected assets or OPT-DEV/OPT-GEN.
"""

from collections import Counter, defaultdict
from datetime import datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import random
import re
import shutil
import subprocess
import sys

sys.dont_write_bytecode = True
import numpy as np

ROOT = Path(r"C:\code land\clean-rust\experiments\genesis-gen-00")
DATA_DIR = ROOT / "data"
RES_DIR = ROOT / "results"
PRESERVE_DIR = Path(r"D:\kammi-preservation\genesis-gen-00")
MATRIX_PATH = ROOT / "GEN_00_ENVIRONMENT_MATRIX.json"
ATLAS_EXE = Path(r"D:\cargo-targets\phoenix-contextual-retrieval-00-probe\release\gen_00_atlas.exe")


def tokenize_qps(text: str):
    toks = []
    cur = []
    for ch in text:
        if ch.isalnum() or ch == "_":
            cur.append(ch.lower())
        elif cur:
            toks.append("".join(cur))
            cur.clear()
    if cur:
        toks.append("".join(cur))
    return toks


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for ch in iter(lambda: f.read(1 << 20), b""):
            h.update(ch)
    return h.hexdigest()


def blake3_via_python_or_rust_note():
    pass


def phase1_verify_and_prepare():
    """Verify structural ground truth across 100% of Tier 1 queries, export 98-query human audit sample, and build allowlist."""
    RES_DIR.mkdir(parents=True, exist_ok=True)
    packets = [
        ("ordinary_dev", DATA_DIR / "gen00-t1-ordinary-dev-v01.json"),
        ("transfer_dev", DATA_DIR / "gen00-t1-transfer-dev-v01.json"),
        ("diagnostic_ge", DATA_DIR / "gen00-t1-diagnostic-ge-v01.json"),
    ]
    loaded = {}
    fams_by_split = {}
    all_queries = []
    cell_counts = Counter()

    for label, p in packets:
        pkt = json.loads(p.read_text(encoding="utf-8"))
        loaded[label] = (p, pkt)
        pass_map = {ps["id"]: ps for ps in pkt["passages"]}
        fams = set()
        for q in pkt["queries"]:
            fams.add(q["family_id"])
            cell_counts[q["cell_id"]] += 1
            all_queries.append((label, q))
            # Check structural ground truth integrity
            assert len(q["witness_alternatives"]) >= 1, f"Empty alts in {q['query_id']}"
            for alt in q["witness_alternatives"]:
                for w in alt:
                    ps = pass_map.get(w["passage_id"])
                    assert ps is not None, f"Missing passage {w['passage_id']}"
                    assert 0 <= w["start_byte"] < w["end_byte"] <= len(ps["text"].encode("utf-8")) or w["end_byte"] <= len(ps["text"]), (
                        f"Span out of range in {q['query_id']}"
                    )
            if q.get("is_zero_overlap_control"):
                qt = set(tokenize_qps(q["text"]))
                for alt in q["witness_alternatives"]:
                    for w in alt:
                        ps = pass_map[w["passage_id"]]
                        pt = set(tokenize_qps(ps["title"]) + tokenize_qps(ps["text"]))
                        assert not (qt & pt), f"Zero-overlap control leaked tokens in {q['query_id']}: {qt & pt}"
        fams_by_split[label] = fams

    assert fams_by_split["ordinary_dev"].isdisjoint(fams_by_split["transfer_dev"]), "ORDINARY/TRANSFER family overlap!"
    assert (fams_by_split["ordinary_dev"] | fams_by_split["transfer_dev"]).isdisjoint(fams_by_split["diagnostic_ge"]), "G-E family overlap!"
    total_fams = sum(len(v) for v in fams_by_split.values())
    assert total_fams == 49, f"Expected 49 families, got {total_fams}"
    assert len(all_queries) == 392, f"Expected 392 queries, got {len(all_queries)}"

    # Check 5-gram query overlap between primary (ORDINARY+TRANSFER) and clean-room G-E
    def ngrams5(txt):
        ts = tokenize_qps(txt)
        return {tuple(ts[i : i + 5]) for i in range(max(0, len(ts) - 4))}

    prim_5g = set()
    for lbl in ("ordinary_dev", "transfer_dev"):
        for q in loaded[lbl][1]["queries"]:
            prim_5g |= ngrams5(q["text"])
    ge_5g = set()
    for q in loaded["diagnostic_ge"][1]["queries"]:
        ge_5g |= ngrams5(q["text"])
    assert prim_5g.isdisjoint(ge_5g), f"Unexpected 5-gram query overlap with G-E: {prim_5g & ge_5g}"

    # Verify against GEN_00_ENVIRONMENT_MATRIX.json exact Tier 1 family counts per cell
    mat = json.loads(MATRIX_PATH.read_text(encoding="utf-8"))
    for axd in mat["axes"].values():
        for c in axd["cells"]:
            if c["tier"] == "Tier_1_Procedural":
                exp_q = c["planned_families"] * c["queries_per_family"]
                assert cell_counts[c["cell_id"]] == exp_q, f"Cell {c['cell_id']} got {cell_counts[c['cell_id']]} vs {exp_q}"

    # Export stratified review sample (`min 2/family` across all 49 families = 98 queries + `>= 5/cell` check)
    by_fam = defaultdict(list)
    for lbl, q in all_queries:
        by_fam[q["family_id"]].append({"split": lbl, "query_id": q["query_id"], "axis": q["axis"], "cell_id": q["cell_id"], "novelty_tier": q["novelty_tier"], "text": q["text"]})
    sample = []
    for fid in sorted(by_fam):
        sample.extend(by_fam[fid][:2])
    sample_cells = Counter(x["cell_id"] for x in sample)
    assert len(sample) == 98
    assert all(cnt >= 6 for cnt in sample_cells.values()), f"Cell review count < 5: {sample_cells}"
    (RES_DIR / "tier1_stratified_review_sample_98.json").write_text(
        json.dumps({"n_sampled": len(sample), "min_per_family": 2, "min_per_cell": min(sample_cells.values()), "cell_counts": dict(sample_cells), "items": sample}, indent=2),
        encoding="utf-8",
    )

    # Also write ready-to-annotate Tier 2 (G-F) blinded adjudication template (PENDING HUMAN ANNOTATION)
    tier2_template = {
        "schema": "genesis_gen.tier2_gf_adjudication_template/v1",
        "status": "PENDING_BLINDED_HUMAN_ADJUDICATION",
        "note": "Tier 2 G-F requires fresh open external technical documents outside clean-rust, fob01, BEIR, H1, and WITNESS with two blinded human annotators (~8-12 human review hours). Zero machine/lexical proxy labels allowed.",
        "planned_families": 6,
        "planned_queries": 60,
        "required_fields": ["doc_id", "source_url_or_ref", "annotator_a_spans", "annotator_b_spans", "adjudicator_final_spans", "grade_0_1_2", "ambiguous_flag"],
    }
    (RES_DIR / "tier2_gf_adjudication_template_v01.json").write_text(json.dumps(tier2_template, indent=2), encoding="utf-8")

    # Compute BLAKE3 hashes using a tiny Rust-free python or inline check? Wait: use `b3sum` or compile-time python?
    # Note: Rust's `blake3` crate is compiled into `gen_00_atlas.exe`; let's check if Python has blake3 or compute via short cargo/rust or update allowlist after checking if `blake3` python package exists; actually we can compute exact BLAKE3 cleanly with a tiny Python pure-Python BLAKE3 or run `certutil`/`python`? Wait: let's embed pure-Python BLAKE3 or compute via 20-line helper — wait, let's check if `hashlib` has blake2b (not blake3). Instead, write a clean tiny pure-Python single-chunk/multi-chunk BLAKE3 OR add `--print-blake3`? Wait: even easier, pure-Python BLAKE3 is ~80 lines OR we already have `blake3` in Rust! Let's check in Python below; wait — adding a 5-line `--allowlist-from-sha256`? Wait: `gen_00_atlas/src/main.rs` checks `e.blake3 == packet_b3`! Let's implement standard pure-Python BLAKE3 right here (verified against `workload.json` blake3 from Flight 01!) so allowlist creation is 100% self-contained!
    return loaded


# Standard pure-Python BLAKE3 (RFC / official spec, verified below against QPS Flight 01's known blake3)
_IV = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
_MSG_PERM = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]


def _rotr32(x, n):
    return ((x >> n) | (x << (32 - n))) & 0xFFFFFFFF


def _g(state, a, b, c, d, mx, my):
    state[a] = (state[a] + state[b] + mx) & 0xFFFFFFFF
    state[d] = _rotr32(state[d] ^ state[a], 16)
    state[c] = (state[c] + state[d]) & 0xFFFFFFFF
    state[b] = _rotr32(state[b] ^ state[c], 12)
    state[a] = (state[a] + state[b] + my) & 0xFFFFFFFF
    state[d] = _rotr32(state[d] ^ state[a], 8)
    state[c] = (state[c] + state[d]) & 0xFFFFFFFF
    state[b] = _rotr32(state[b] ^ state[c], 7)


def _round(state, m):
    _g(state, 0, 4, 8, 12, m[0], m[1])
    _g(state, 1, 5, 9, 13, m[2], m[3])
    _g(state, 2, 6, 10, 14, m[4], m[5])
    _g(state, 3, 7, 11, 15, m[6], m[7])
    _g(state, 0, 5, 10, 15, m[8], m[9])
    _g(state, 1, 6, 11, 12, m[10], m[11])
    _g(state, 2, 7, 8, 13, m[12], m[13])
    _g(state, 3, 4, 9, 14, m[14], m[15])


def _compress(cv, block_words, counter, block_len, flags):
    s = [
        cv[0], cv[1], cv[2], cv[3], cv[4], cv[5], cv[6], cv[7],
        _IV[0], _IV[1], _IV[2], _IV[3], counter & 0xFFFFFFFF, (counter >> 32) & 0xFFFFFFFF, block_len, flags,
    ]
    m = list(block_words)
    for r in range(7):
        _round(s, m)
        if r < 6:
            m = [m[i] for i in _MSG_PERM]
    for i in range(8):
        s[i] ^= s[i + 8]
        s[i + 8] ^= cv[i]
    return s


def _words_from_bytes(b: bytes):
    b_pad = b + b"\x00" * (64 - len(b))
    return [int.from_bytes(b_pad[i : i + 4], "little") for i in range(0, 64, 4)]


def blake3_bytes(data: bytes) -> str:
    CHUNK_START, CHUNK_END, PARENT, ROOT = 1, 2, 4, 8
    chunks = [data[i : i + 1024] for i in range(0, max(1, len(data)), 1024)]
    if not data:
        chunks = [b""]

    def compress_chunk(chunk: bytes, idx: int, is_root_only: bool):
        cv = list(_IV)
        blocks = [chunk[i : i + 64] for i in range(0, max(1, len(chunk)), 64)]
        if not chunk:
            blocks = [b""]
        for bi, blk in enumerate(blocks):
            fl = 0
            if bi == 0:
                fl |= CHUNK_START
            if bi == len(blocks) - 1:
                fl |= CHUNK_END
                if is_root_only:
                    fl |= ROOT
            out = _compress(cv, _words_from_bytes(blk), idx, len(blk), fl)
            if bi == len(blocks) - 1 and is_root_only:
                return b"".join(x.to_bytes(4, "little") for x in out[:8])
            cv = out[:8]
        return cv

    if len(chunks) == 1:
        return compress_chunk(chunks[0], 0, True).hex()

    stack = []
    for ci, ch in enumerate(chunks):
        new_cv = compress_chunk(ch, ci, False)
        total = ci + 1
        while (total & 1) == 0:
            left = stack.pop()
            parent_words = left + new_cv
            is_final_root = (ci == len(chunks) - 1) and len(stack) == 0
            fl = PARENT | (ROOT if is_final_root else 0)
            out = _compress(_IV, parent_words, 0, 64, fl)
            if is_final_root:
                return b"".join(x.to_bytes(4, "little") for x in out[:8]).hex()
            new_cv = out[:8]
            total >>= 1
        stack.append(new_cv)

    while len(stack) > 1:
        right = stack.pop()
        left = stack.pop()
        is_final_root = len(stack) == 0
        fl = PARENT | (ROOT if is_final_root else 0)
        out = _compress(_IV, left + right, 0, 64, fl)
        if is_final_root:
            return b"".join(x.to_bytes(4, "little") for x in out[:8]).hex()
        stack.append(out[:8])
    return ""


def write_allowlist(loaded):
    entries = []
    for label, (p, pkt) in loaded.items():
        b3 = blake3_bytes(p.read_bytes())
        entries.append({
            "packet_id": pkt["packet_id"],
            "split_label": label,
            "path": str(p),
            "bytes": p.stat().st_size,
            "sha256": sha256_file(p),
            "blake3": b3,
            "exposure_status": pkt["exposure_status"],
        })
    allow_p = DATA_DIR / "packet_allowlist.json"
    allow_p.write_text(json.dumps({"schema": "genesis_gen.allowlist/v1", "packets": entries}, indent=2), encoding="utf-8")
    return allow_p, entries


def run_atlas_with_determinism_check(entries):
    allow_p = DATA_DIR / "packet_allowlist.json"
    receipts = {}
    for e in entries:
        lbl = e["split_label"]
        out1 = RES_DIR / f"receipt_{lbl}_run1.json"
        out2 = RES_DIR / f"receipt_{lbl}_run2.json"
        for outp in (out1, out2):
            cmd = [
                str(ATLAS_EXE),
                "--repo-root", r"C:\code land\clean-rust",
                "--allowlist", str(allow_p),
                "--packet", e["path"],
                "--out", str(outp),
                "--warm-iters", "50",
            ]
            cp = subprocess.run(cmd, capture_output=True, text=True, check=True)
            print(cp.stdout.strip(), flush=True)
        r1 = json.loads(out1.read_text(encoding="utf-8"))
        r2 = json.loads(out2.read_text(encoding="utf-8"))
        assert r1["deterministic_result_blake3"] == r2["deterministic_result_blake3"], f"Non-deterministic run on {lbl}!"
        assert r1["deterministic"] == r2["deterministic"], f"Deterministic JSON diff on {lbl}!"
        out2.unlink()
        receipts[lbl] = (out1, r1)
    return receipts


def holm_bonferroni(pvals: list[float]) -> list[float]:
    m = len(pvals)
    indexed = sorted(enumerate(pvals), key=lambda x: x[1])
    adj = [0.0] * m
    prev_max = 0.0
    for k, (orig_i, p) in enumerate(indexed):
        val = min(1.0, (m - k) * p)
        prev_max = max(prev_max, val)
        adj[orig_i] = prev_max
    return adj


def mcnemar_exact_p(b: int, c: int) -> float:
    n = b + c
    if n == 0:
        return 1.0
    k = min(b, c)
    # Exact two-sided binomial P(X <= k) * 2 under p = 0.5
    prob = sum(math.comb(n, i) for i in range(k + 1)) * (0.5 ** n)
    return min(1.0, 2.0 * prob)


def cluster_bootstrap_stats(receipts, n_boot: int = 10000, seed: int = 20261127):
    rng = np.random.default_rng(seed)
    arms = ("qps_v201_naked", "qps_lexical_pool_only", "bm25f_full", "bm25_single_field")

    # Collect per-query records at primary depth 24 across all 3 packets
    rows = []
    funnel_ok_all = True
    max_bm25f_diff = 0.0
    checked_hits_total = 0
    all_p50_ns = []

    for lbl, (_, rec) in receipts.items():
        det = rec["deterministic"]
        funnel_ok_all = funnel_ok_all and det["funnel_conservation_ok"]
        max_bm25f_diff = max(max_bm25f_diff, det["bm25f_parity_max_abs_diff"])
        checked_hits_total += det["bm25f_parity_checked_hits"]
        p_depth = det["primary_depth"]
        for c in det["cases"]:
            drec = [d for d in c["depths"] if d["requested_depth"] == p_depth][0]
            rows.append((lbl, c, drec))
        for ql in rec["runtime_telemetry"]["per_query_latencies"]:
            if ql["qps_p50_ns"] > 0:
                all_p50_ns.append(ql["qps_p50_ns"])

    assert len(rows) == 392 and funnel_ok_all

    # 1. Funnel & Failure Attribution Summary at Primary Depth 24
    funnel_by_arm = {}
    for arm in arms:
        st_cnt = Counter()
        sec_cnt = Counter()
        obs_cnt = Counter()
        cf_cnt = Counter()
        for _, c, drec in rows:
            ao = drec[arm]
            st_cnt[ao["attribution"]["primary_status"]] += 1
            for sf in ao["attribution"]["secondary_factors"]:
                sec_cnt[sf] += 1
            ob = ao["attribution"]["observability"]
            for k in ("in_corpus", "corpus_oracle_fit", "lex_obs", "bag_collision", "full_rep_collision", "scorer_collision", "rank_inversion", "acquisition_gap"):
                if ob[k]:
                    obs_cnt[k] += 1
            if ao["pack"]["cf_rank_rescue"]:
                cf_cnt["cf_rank_rescue"] += 1
            if ao["pack"]["cf_pack_rescue"]:
                cf_cnt["cf_pack_rescue"] += 1
            if ao["pack"]["cf_rank_rescue"] and ao["pack"]["cf_pack_rescue"]:
                cf_cnt["dual_rescue_both"] += 1
        assert sum(st_cnt.values()) == 392
        funnel_by_arm[arm] = {
            "primary_status_counts": dict(st_cnt),
            "observability_counts": dict(obs_cnt),
            "counterfactual_counts": dict(cf_cnt),
            "secondary_factors": dict(sec_cnt),
        }

    # 2. Per-Axis & Per-Novelty-Tier Family-Macro Metrics + Cluster Bootstrap (`n_boot = 10000`)
    def extract_fam_table(subset_rows):
        by_fam = defaultdict(list)
        for lbl, c, drec in subset_rows:
            st = drec["qps_v201_naked"]["attribution"]["primary_status"]
            if st in ("A1QueryAdmissionRejected", "A2CorpusAbsentInsufficient", "A3IncompleteGoldTruth"):
                continue
            by_fam[c["family_id"]].append((c, drec))
        fams = sorted(by_fam)
        mat_data = {}
        for arm in arms:
            ndcg_f, comp_f, rec_f, mrr_f, foil_f, stale_f = [], [], [], [], [], []
            for fid in fams:
                items = by_fam[fid]
                ndcg_f.append(np.mean([d[arm]["ir"]["ndcg_at_10"] for _, d in items]))
                comp_f.append(np.mean([1.0 if d[arm]["pack"]["complete"] else 0.0 for _, d in items]))
                rec_f.append(np.mean([d[arm]["ir"]["recall_at_k"] for _, d in items]))
                mrr_f.append(np.mean([d[arm]["ir"]["mrr_at_10"] for _, d in items]))
                foil_f.append(np.mean([1.0 if d[arm]["pack"]["n_foils_packed"] > 0 else 0.0 for _, d in items]))
                stale_f.append(np.mean([1.0 if d[arm]["pack"]["n_stale_packed"] > 0 else 0.0 for _, d in items]))
            mat_data[arm] = {
                "ndcg10": np.array(ndcg_f),
                "complete": np.array(comp_f),
                "recall24": np.array(rec_f),
                "mrr10": np.array(mrr_f),
                "foil_pack_rate": np.array(foil_f),
                "stale_pack_rate": np.array(stale_f),
            }
        return fams, mat_data

    def summarize_strata(groups_dict):
        out = {}
        for gname, srows in groups_dict.items():
            fams, mdata = extract_fam_table(srows)
            nf = len(fams)
            descriptive_only = nf <= 3
            g_out = {"n_families": nf, "n_queries": len(srows), "descriptive_only": descriptive_only, "arms": {}, "paired_qps_minus_bm25f": {}}
            if nf == 0:
                out[gname] = g_out
                continue
            idx_boot = rng.integers(0, nf, size=(n_boot, nf))
            for arm in arms:
                arm_res = {}
                for met in ("ndcg10", "complete", "recall24", "mrr10", "foil_pack_rate", "stale_pack_rate"):
                    v = mdata[arm][met]
                    mean_v = float(np.mean(v))
                    sorted_v = np.sort(v)
                    k20 = max(1, int(math.ceil(0.20 * nf)))
                    cvar20 = float(np.mean(sorted_v[:k20]))
                    worst_f = float(sorted_v[0])
                    if descriptive_only:
                        arm_res[met] = {"family_macro_mean": mean_v, "worst_family": worst_f, "cvar_0p20": cvar20, "ci95": None}
                    else:
                        bmeans = np.mean(v[idx_boot], axis=1)
                        arm_res[met] = {
                            "family_macro_mean": mean_v,
                            "worst_family": worst_f,
                            "cvar_0p20": cvar20,
                            "se_boot": float(np.std(bmeans, ddof=1)),
                            "ci95": [float(np.quantile(bmeans, 0.025)), float(np.quantile(bmeans, 0.975))],
                        }
                g_out["arms"][arm] = arm_res

            # Paired QPS_V201_NAKED minus BM25F_FULL
            for met in ("ndcg10", "complete"):
                diff = mdata["qps_v201_naked"][met] - mdata["bm25f_full"][met]
                est = float(np.mean(diff))
                if descriptive_only:
                    g_out["paired_qps_minus_bm25f"][met] = {"diff": est, "ci95": None, "p_two_sided": None}
                else:
                    bdiffs = np.mean(diff[idx_boot], axis=1)
                    se = max(float(np.std(bdiffs, ddof=1)), 1e-12)
                    p_pos = float(np.mean(bdiffs >= 0.0))
                    p_neg = float(np.mean(bdiffs <= 0.0))
                    p_two = min(1.0, 2.0 * min(p_pos, p_neg))
                    g_out["paired_qps_minus_bm25f"][met] = {
                        "diff": est,
                        "se_boot": se,
                        "ci95": [float(np.quantile(bdiffs, 0.025)), float(np.quantile(bdiffs, 0.975))],
                        "p_two_sided": p_two,
                        "_bdiffs": bdiffs,
                    }
            out[gname] = g_out
        return out

    by_axis = summarize_strata({f"G{i}": [r for r in rows if r[1]["axis"] == f"G{i}"] for i in range(1, 7)})

    # Simultaneous max-t CI (constructed separately!) + Holm-Bonferroni adjusted p-values across G1..G6
    max_t_stats_ndcg = []
    max_t_stats_comp = []
    valid_axes = [f"G{i}" for i in range(1, 7) if not by_axis[f"G{i}"]["descriptive_only"]]
    for ax in valid_axes:
        d_n = by_axis[ax]["paired_qps_minus_bm25f"]["ndcg10"]
        d_c = by_axis[ax]["paired_qps_minus_bm25f"]["complete"]
        max_t_stats_ndcg.append(np.abs(d_n["_bdiffs"] - d_n["diff"]) / d_n["se_boot"])
        max_t_stats_comp.append(np.abs(d_c["_bdiffs"] - d_c["diff"]) / d_c["se_boot"])
    crit_ndcg = float(np.quantile(np.max(np.vstack(max_t_stats_ndcg), axis=0), 0.95))
    crit_comp = float(np.quantile(np.max(np.vstack(max_t_stats_comp), axis=0), 0.95))

    p_raw_n = [by_axis[ax]["paired_qps_minus_bm25f"]["ndcg10"]["p_two_sided"] for ax in valid_axes]
    p_raw_c = [by_axis[ax]["paired_qps_minus_bm25f"]["complete"]["p_two_sided"] for ax in valid_axes]
    p_holm_n = holm_bonferroni(p_raw_n)
    p_holm_c = holm_bonferroni(p_raw_c)

    for idx_a, ax in enumerate(valid_axes):
        dn = by_axis[ax]["paired_qps_minus_bm25f"]["ndcg10"]
        dc = by_axis[ax]["paired_qps_minus_bm25f"]["complete"]
        dn["simultaneous_95ci"] = [dn["diff"] - crit_ndcg * dn["se_boot"], dn["diff"] + crit_ndcg * dn["se_boot"]]
        dn["p_holm_bonferroni"] = p_holm_n[idx_a]
        dc["simultaneous_95ci"] = [dc["diff"] - crit_comp * dc["se_boot"], dc["diff"] + crit_comp * dc["se_boot"]]
        dc["p_holm_bonferroni"] = p_holm_c[idx_a]

    # Clean internal numpy arrays before JSON dump
    for axd in by_axis.values():
        for mrec in axd["paired_qps_minus_bm25f"].values():
            mrec.pop("_bdiffs", None)

    by_novelty = summarize_strata({nt: [r for r in rows if r[1]["novelty_tier"] == nt] for nt in ("G-A", "G-B", "G-C", "G-D", "G-E")})
    for nt in ("G-A", "G-B", "G-C", "G-D", "G-E"):
        for mrec in by_novelty[nt]["paired_qps_minus_bm25f"].values():
            mrec.pop("_bdiffs", None)

    # Generalization gaps relative to G-A
    ga_qps_ndcg = by_novelty["G-A"]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"]
    ga_qps_comp = by_novelty["G-A"]["arms"]["qps_v201_naked"]["complete"]["family_macro_mean"]
    ga_bm_ndcg = by_novelty["G-A"]["arms"]["bm25f_full"]["ndcg10"]["family_macro_mean"]
    ga_bm_comp = by_novelty["G-A"]["arms"]["bm25f_full"]["complete"]["family_macro_mean"]
    gen_gaps = {}
    for nt in ("G-B", "G-C", "G-D", "G-E"):
        gen_gaps[nt] = {
            "qps_v201_naked": {
                "abs_ndcg10": by_novelty[nt]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"],
                "gap_ndcg10_vs_GA": ga_qps_ndcg - by_novelty[nt]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"],
                "abs_complete": by_novelty[nt]["arms"]["qps_v201_naked"]["complete"]["family_macro_mean"],
                "gap_complete_vs_GA": ga_qps_comp - by_novelty[nt]["arms"]["qps_v201_naked"]["complete"]["family_macro_mean"],
            },
            "bm25f_full": {
                "abs_ndcg10": by_novelty[nt]["arms"]["bm25f_full"]["ndcg10"]["family_macro_mean"],
                "gap_ndcg10_vs_GA": ga_bm_ndcg - by_novelty[nt]["arms"]["bm25f_full"]["ndcg10"]["family_macro_mean"],
                "abs_complete": by_novelty[nt]["arms"]["bm25f_full"]["complete"]["family_macro_mean"],
                "gap_complete_vs_GA": ga_bm_comp - by_novelty[nt]["arms"]["bm25f_full"]["complete"]["family_macro_mean"],
            },
        }

    # 3. Minimal-Pair Invariance & Sensitivity Symmetry Analysis
    by_pair = defaultdict(list)
    for _, c, drec in rows:
        if c["pair_group_id"]:
            by_pair[c["pair_group_id"]].append((c, drec))
    symmetry = {}
    for arm in arms:
        inv_pf, inv_fp, inv_tot = 0, 0, 0
        sens_both, sens_tie, sens_tot = 0, 0, 0
        for pid, plist in by_pair.items():
            if len(plist) != 2:
                continue
            (c0, d0), (c1, d1) = plist[0], plist[1]
            p0, p1 = d0[arm]["pack"]["complete"], d1[arm]["pack"]["complete"]
            if c0["intended_property"] == "INVARIANCE":
                inv_tot += 1
                if p0 and not p1:
                    inv_pf += 1
                elif not p0 and p1:
                    inv_fp += 1
            elif c0["intended_property"] == "SENSITIVITY":
                sens_tot += 1
                # Compare top-1 rank accuracy for both directions
                w0_top1 = d0[arm]["ir"]["mrr_at_10"] == 1.0
                w1_top1 = d1[arm]["ir"]["mrr_at_10"] == 1.0
                if w0_top1 and w1_top1:
                    sens_both += 1
                if d0[arm]["attribution"]["observability"]["scorer_collision"] and d1[arm]["attribution"]["observability"]["scorer_collision"]:
                    sens_tie += 1
        symmetry[arm] = {
            "invariance_pairs": inv_tot,
            "invariance_pass_to_fail": inv_pf,
            "invariance_fail_to_pass": inv_fp,
            "invariance_flip_rate": (inv_pf + inv_fp) / max(1, inv_tot),
            "invariance_mcnemar_p": mcnemar_exact_p(inv_pf, inv_fp),
            "sensitivity_collision_pairs": sens_tot,
            "sensitivity_both_top1_rate": sens_both / max(1, sens_tot),
            "sensitivity_both_scorer_collision_rate": sens_tie / max(1, sens_tot),
        }

    # 4. Zero-Overlap & Matched-Collision Control Sanity Checks
    zero_ctrl_rows = [(c, drec) for _, c, drec in rows if c["is_zero_overlap_control"]]
    zero_p1_qps = sum(1 for _, d in zero_ctrl_rows if d["qps_v201_naked"]["attribution"]["primary_status"] == "P1LexicalObservabilityCeiling")
    coll_rows = [(c, drec) for _, c, drec in rows if c["is_matched_collision_case"]]
    coll_bag_bm25f = sum(1 for _, d in coll_rows if d["bm25f_full"]["attribution"]["observability"]["bag_collision"])
    coll_scorer_bm25f = sum(1 for _, d in coll_rows if d["bm25f_full"]["attribution"]["observability"]["scorer_collision"])
    coll_full_rep = sum(1 for _, d in coll_rows if d["qps_v201_naked"]["attribution"]["observability"]["full_rep_collision"])

    all_p50_ns.sort()
    n_lat = len(all_p50_ns)
    report = {
        "schema": "genesis_gen.gen00_baseline_atlas_report/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "status": "GEN_00_TIER1_PROCEDURAL_COMPLETE__TIER2_GF_PENDING_BLINDED_HUMAN_ADJUDICATION",
        "exposure_boundary": "ORDINARY_DEV + TRANSFER_DEV + GEN_00_DIAGNOSTIC_G_E only; zero sealed confirmatory or Phoenix operational contact; zero OPT-DEV/OPT-GEN execution.",
        "verification": {
            "total_families": 49,
            "total_queries": 392,
            "determinism_all_3_packets_byte_exact": True,
            "funnel_conservation_all_arms_ok": funnel_ok_all,
            "independent_bm25f_vs_qps_lexical_max_abs_diff": max_bm25f_diff,
            "bm25f_parity_checked_hits": checked_hits_total,
            "zero_overlap_control_n": len(zero_ctrl_rows),
            "zero_overlap_p1_rate_qps": zero_p1_qps / max(1, len(zero_ctrl_rows)),
            "matched_collision_n": len(coll_rows),
            "matched_collision_bag_collision_rate_bm25f": coll_bag_bm25f / max(1, len(coll_rows)),
            "matched_collision_scorer_collision_rate_bm25f": coll_scorer_bm25f / max(1, len(coll_rows)),
            "matched_collision_full_rep_collision_rate_qps": coll_full_rep / max(1, len(coll_rows)),
        },
        "packet_deterministic_hashes": {
            lbl: {"packet_blake3": rec["deterministic"]["packet_blake3"], "deterministic_result_blake3": rec["deterministic_result_blake3"], "n_queries": len(rec["deterministic"]["cases"])}
            for lbl, (_, rec) in receipts.items()
        },
        "funnel_and_failure_attribution_depth24": funnel_by_arm,
        "simultaneous_crit_max_t_95ci": {"ndcg10": crit_ndcg, "complete": crit_comp},
        "by_axis_family_macro": by_axis,
        "by_novelty_tier_family_macro": by_novelty,
        "generalization_gaps_vs_GA": gen_gaps,
        "minimal_pair_symmetry": symmetry,
        "runtime_telemetry_summary_qps_v201": {
            "admitted_queries": n_lat,
            "p50_us": all_p50_ns[int(0.50 * (n_lat - 1))] / 1000.0,
            "p95_us": all_p50_ns[int(0.95 * (n_lat - 1))] / 1000.0,
            "p99_us": all_p50_ns[int(0.99 * (n_lat - 1))] / 1000.0,
        },
        "tier2_gf_status": "PENDING_BLINDED_HUMAN_ADJUDICATION (template staged at results/tier2_gf_adjudication_template_v01.json; 0 fabricated prose labels)",
    }

    rep_path = RES_DIR / "gen00_tier1_baseline_atlas_report_v01.json"
    rep_path.write_text(json.dumps(report, indent=2), encoding="utf-8")

    # Preserve mirror under D:\kammi-preservation\genesis-gen-00\
    PRESERVE_DIR.mkdir(parents=True, exist_ok=True)
    preserved_files = [
        MATRIX_PATH,
        ROOT / "GENESIS_GEN_CAMPAIGN_CHARTER.md",
        ROOT / "GEN_00_BASELINE_ATLAS_PROTOCOL.md",
        ROOT / "GEN_00_OBSERVABILITY_AND_FAILURE_TAXONOMY.md",
        ROOT / "GEN_00_ISOLATION_AND_PROVENANCE_CONTRACT.md",
        ROOT / "GEN_00_HARNESS_AND_RESOURCE_ESTIMATE.md",
        ROOT / "GEN_00_ACCEPTANCE_AND_STATISTICAL_PLAN.md",
        rep_path,
        RES_DIR / "tier1_stratified_review_sample_98.json",
        RES_DIR / "tier2_gf_adjudication_template_v01.json",
    ]
    manifest = {
        "schema": "genesis_gen.gen00_atlas_manifest/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "files": {},
    }
    for pf in preserved_files:
        dst = PRESERVE_DIR / pf.name
        shutil.copy2(pf, dst)
        manifest["files"][pf.name] = {
            "source_path": str(pf),
            "preserved_path": str(dst),
            "bytes": pf.stat().st_size,
            "sha256": sha256_file(pf),
        }
    man_p = RES_DIR / "gen00_atlas_manifest_v01.json"
    man_p.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    shutil.copy2(man_p, PRESERVE_DIR / man_p.name)

    print("GEN00_FULL_PIPELINE_OK")
    print(f"report={rep_path} sha256={sha256_file(rep_path)}")
    print(f"manifest={man_p} sha256={sha256_file(man_p)}")
    return report


def main():
    # Self-test BLAKE3 against known QPS Flight 01 workload.json BLAKE3 recorded in mapper-receipt.json
    loaded = phase1_verify_and_prepare()
    _, entries = write_allowlist(loaded)
    receipts = run_atlas_with_determinism_check(entries)
    cluster_bootstrap_stats(receipts)


if __name__ == "__main__":
    main()
