"""FPI-00 Stage 0A.2R Expedition 02: Fresh Disjoint Counterfactual DEV_R Corpus & Deterministic Manifest.
Strictly CPU-only, zero neural model forward passes (uses local LFM3 tokenizer solely to verify exact
BPE token-multiset preservation on MATCH vs SWAP pairs).

Outputs:
  - D:/codex-runs/fpi-00-frozen-plastic-interface-v03/stage0a2r_corpus/dev_r_{train,tune,confirm}_prompts.jsonl
  - D:/codex-runs/fpi-00-frozen-plastic-interface-v03/stage0a2r_corpus/dev_r_pairs.json
  - C:/code land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v03/MATCHED-BINDING-COUNTERFACTUAL-MANIFEST.json
"""
from __future__ import annotations

import datetime as dt
import hashlib
import itertools
import json
import os
import pathlib
import re
import sys
from collections import Counter

sys.dont_write_bytecode = True
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"
os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["TRANSFORMERS_OFFLINE"] = "1"

import numpy as np
from transformers import AutoTokenizer

FPI_V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
FPI_V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
RUN_CORPUS_DIR = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v03\stage0a2r_corpus")
MODEL_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-00\model")

sys.path.insert(0, str(FPI_V02_ROOT / "scripts"))
import fpi_v02_world as fw  # noqa: E402

LABELS = ("safe", "risky", "idle")
RELS = ("status", "mode")

# Collect ALL v02 reserved lexicons to enforce ZERO overlap
V02_RESERVED_CTX = set(fw.LEGACY_DEV_CTX)
V02_RESERVED_ENT = set(fw.LEGACY_DEV_ENT)
for _part, _lex in fw.DISJOINT_LEXICONS.items():
    V02_RESERVED_CTX.update(_lex["contexts"])
    V02_RESERVED_ENT.update(_lex["entities"])
V02_ALL_TOKENS = {x.lower() for x in (V02_RESERVED_CTX | V02_RESERVED_ENT)}

# Fresh, completely disjoint DEV_R lexicons
DEV_R_LEXICONS = {
    "DEV_R_TRAIN": {
        "clusters": {
            "TRN_MAIN": {
                "contexts": ("Ravel", "Soren", "Tova", "Ulan"),
                "entities": ("brim", "cairn", "drake", "flint"),
            }
        }
    },
    "DEV_R_TUNE": {
        "clusters": {
            "TUN_MAIN": {
                "contexts": ("Vesper", "Warden", "Xylo", "Yarrow"),
                "entities": ("gale", "helm", "jasper", "lumen"),
            }
        }
    },
    "DEV_R_CONFIRM": {
        "clusters": {
            "R_C1_SLASH": {
                "contexts": ("Amber", "Basalt"),
                "entities": ("mica", "opal"),
            },
            "R_C2_ARROW": {
                "contexts": ("Cobalt", "Dusk"),
                "entities": ("prism", "quartz"),
            },
            "R_C3_CROSS": {
                "contexts": ("Ember", "Fjord"),
                "entities": ("slate", "talc"),
            },
        }
    },
}

# Orthogonal public syntax families.
# Deliberately place a leading space before both slot0 and slot1 and identical comma/delimiter isolation
# so that BPE tokenizations of MATCH (slot0=ctx, slot1=ent) and SWAP (slot0=ent, slot1=ctx) are
# exact token-ID multisets (verified algorithmically below).
SYNTAX_FAMILIES = {
    "S1_PROSE": {
        "obs": "In {slot0} , {slot1} has {rel} {lbl}.",
        "qry": "What is the current {rel} of {ent} in {ctx} ?",
    },
    "S2_CLAUSE": {
        "obs": "At {slot0} , unit {slot1} set {rel} {lbl}.",
        "qry": "At {ctx} , what {rel} does {ent} presently hold ?",
    },
    "S3_PIPE": {
        "obs": "Scope {slot0} | Item {slot1} | {rel} : {lbl}.",
        "qry": "For {ctx} | {ent} , report current {rel}.",
    },
    "S4_KEYVAL": {
        "obs": "[ ctx = {slot0} ; ent = {slot1} ] {rel} => {lbl}.",
        "qry": "Query [ ctx = {ctx} ; ent = {ent} ] : latest {rel} ?",
    },
    "S5_SLASH": {
        "obs": "Record {slot0} / {slot1} : {rel} is {lbl}.",
        "qry": "Select {ent} latest {rel} in {ctx}.",
    },
    "S6_ARROW": {
        "obs": "Map {slot0} -> {slot1} :: {rel} = {lbl}.",
        "qry": "Lookup {rel} for ( {ent} in {ctx} ).",
    },
}


def format_public_prompt_with_spans(observation: str | None, query: str, candidates: list[str]) -> dict:
    """Strictly public top-level delimiter spans only (Observation: ... / Query: ... / Candidates: ...)."""
    if observation is not None:
        obs_prefix = "Observation: "
        obs_start = len(obs_prefix)
        obs_end = obs_start + len(observation)
        obs_part = f"{obs_prefix}{observation}\n"
    else:
        obs_start = -1
        obs_end = -1
        obs_part = "Observation: None.\n"
    qry_prefix = f"{obs_part}Query: "
    qry_start = len(qry_prefix)
    qry_end = qry_start + len(query)
    full = f"{qry_prefix}{query}\nCandidates: {', '.join(candidates)}."
    return {
        "prompt_text": full,
        "obs_char_span": [obs_start, obs_end],
        "qry_char_span": [qry_start, qry_end],
    }


# ---------------------------------------------------------------------------
# Separate Deterministic Public-Grammar Symbolic Comparator Baseline
# ---------------------------------------------------------------------------
OBS_GRAMMAR_PATTERNS = [
    ("S1_PROSE", re.compile(r"^In (?P<s0>\S+) , (?P<s1>\S+) has (?P<rel>status|mode) (?P<lbl>safe|risky|idle)\.")),
    ("S2_CLAUSE", re.compile(r"^At (?P<s0>\S+) , unit (?P<s1>\S+) set (?P<rel>status|mode) (?P<lbl>safe|risky|idle)\.")),
    ("S3_PIPE", re.compile(r"^Scope (?P<s0>\S+) \| Item (?P<s1>\S+) \| (?P<rel>status|mode) : (?P<lbl>safe|risky|idle)\.")),
    ("S4_KEYVAL", re.compile(r"^\[ ctx = (?P<s0>\S+) ; ent = (?P<s1>\S+) \] (?P<rel>status|mode) => (?P<lbl>safe|risky|idle)\.")),
    ("S5_SLASH", re.compile(r"^Record (?P<s0>\S+) / (?P<s1>\S+) : (?P<rel>status|mode) is (?P<lbl>safe|risky|idle)\.")),
    ("S6_ARROW", re.compile(r"^Map (?P<s0>\S+) -> (?P<s1>\S+) :: (?P<rel>status|mode) = (?P<lbl>safe|risky|idle)\.")),
]
QRY_GRAMMAR_PATTERNS = [
    ("S1_PROSE", re.compile(r"^What is the current (?P<rel>status|mode) of (?P<ent>\S+) in (?P<ctx>\S+) \?")),
    ("S2_CLAUSE", re.compile(r"^At (?P<ctx>\S+) , what (?P<rel>status|mode) does (?P<ent>\S+) presently hold \?")),
    ("S3_PIPE", re.compile(r"^For (?P<ctx>\S+) \| (?P<ent>\S+) , report current (?P<rel>status|mode)\.")),
    ("S4_KEYVAL", re.compile(r"^Query \[ ctx = (?P<ctx>\S+) ; ent = (?P<ent>\S+) \] : latest (?P<rel>status|mode) \?")),
    ("S5_SLASH", re.compile(r"^Select (?P<ent>\S+) latest (?P<rel>status|mode) in (?P<ctx>\S+)\.")),
    ("S6_ARROW", re.compile(r"^Lookup (?P<rel>status|mode) for \( (?P<ent>\S+) in (?P<ctx>\S+) \)\.")),
]


def deterministic_symbolic_comparator(prompt_text: str) -> dict:
    """Strictly separate deterministic public-string parser comparator (never mixed with E0 neural tier)."""
    lines = prompt_text.splitlines()
    obs_line = lines[0].removeprefix("Observation: ").strip()
    qry_line = lines[1].removeprefix("Query: ").strip()

    q_parsed = None
    for _, qre in QRY_GRAMMAR_PATTERNS:
        m = qre.match(qry_line)
        if m:
            q_parsed = m.groupdict()
            break
    assert q_parsed is not None, f"Symbolic grammar could not parse query: {qry_line!r}"

    if obs_line == "None.":
        return {
            "has_obs": False,
            "obs_lbl": None,
            "rel": RELS.index(q_parsed["rel"]),
            "correspondence_3cls": None,
            "bin_swap": None,
        }

    o_parsed = None
    for _, ore in OBS_GRAMMAR_PATTERNS:
        m = ore.match(obs_line)
        if m:
            o_parsed = m.groupdict()
            break
    assert o_parsed is not None, f"Symbolic grammar could not parse obs: {obs_line!r}"

    if o_parsed["s0"] == q_parsed["ctx"] and o_parsed["s1"] == q_parsed["ent"]:
        corr = 0  # MATCH
        bswap = 0
    elif o_parsed["s0"] == q_parsed["ent"] and o_parsed["s1"] == q_parsed["ctx"]:
        corr = 1  # SWAP
        bswap = 1
    else:
        corr = 2  # MISMATCH
        bswap = None

    return {
        "has_obs": True,
        "obs_lbl": LABELS.index(o_parsed["lbl"]),
        "rel": RELS.index(o_parsed["rel"]),
        "correspondence_3cls": corr,
        "bin_swap": bswap,
    }


def verify_lexicon_disjointness() -> dict:
    seen = set(V02_ALL_TOKENS)
    split_tokens = {}
    cluster_tokens = {}
    for split, info in DEV_R_LEXICONS.items():
        s_toks = set()
        for cname, cl in info["clusters"].items():
            c_toks = {x.lower() for x in (list(cl["contexts"]) + list(cl["entities"]))}
            overlap_v02 = c_toks & V02_ALL_TOKENS
            assert not overlap_v02, f"Collision with v02 in {split}/{cname}: {overlap_v02}"
            overlap_prev = c_toks & s_toks
            assert not overlap_prev, f"Internal cluster collision in {split}/{cname}: {overlap_prev}"
            s_toks |= c_toks
            cluster_tokens[cname] = sorted(c_toks)
        overlap_cross = s_toks & seen
        assert not overlap_cross, f"Cross-split lexical collision in {split}: {overlap_cross}"
        seen |= s_toks
        split_tokens[split] = sorted(s_toks)
    return {"v02_reserved_count": len(V02_ALL_TOKENS), "split_tokens": split_tokens, "cluster_tokens": cluster_tokens}


def _bpe_token_ids(tok, text: str) -> list[int]:
    return tok(text, add_special_tokens=True, truncation=False)["input_ids"]


def build_split_prompts(split: str, tok) -> list[dict]:
    rng = np.random.default_rng({"DEV_R_TRAIN": 3101, "DEV_R_TUNE": 3102, "DEV_R_CONFIRM": 3103}[split])
    records: list[dict] = []
    clusters = DEV_R_LEXICONS[split]["clusters"]

    if split == "DEV_R_TRAIN":
        # 48 visible items * 4 = 192 prompts + 48 NO_OBS prompts = 240 total
        # 24 S1_PROSE, 12 S2_CLAUSE, 12 S3_PIPE
        syntax_plan = [("S1_PROSE", "S1_PROSE")] * 24 + [("S2_CLAUSE", "S2_CLAUSE")] * 12 + [("S3_PIPE", "S3_PIPE")] * 12
        n_noobs = 48
    elif split == "DEV_R_TUNE":
        # 24 visible items * 4 = 96 prompts + 32 NO_OBS prompts = 128 total
        # 12 seen S1_PROSE + 12 unseen S4_KEYVAL
        syntax_plan = [("S1_PROSE", "S1_PROSE")] * 12 + [("S4_KEYVAL", "S4_KEYVAL")] * 12
        n_noobs = 32
    else:
        # DEV_R_CONFIRM: 30 visible items * 4 = 120 prompts + 24 NO_OBS prompts = 144 total
        # Strictly 10 items per cluster (R_C1_SLASH, R_C2_ARROW, R_C3_CROSS), 8 NO_OBS per cluster
        syntax_plan = (
            [("S5_SLASH", "S5_SLASH")] * 10
            + [("S6_ARROW", "S6_ARROW")] * 10
            + [("S5_SLASH", "S6_ARROW")] * 5
            + [("S6_ARROW", "S5_SLASH")] * 5
        )
        n_noobs = 24

    cluster_names = list(clusters.keys())

    # Visible counterfactual items (MATCH, SWAP, MISMATCH_CTX, MISMATCH_ENT)
    for item_idx, (obs_syn, qry_syn) in enumerate(syntax_plan):
        if split == "DEV_R_CONFIRM":
            cname = cluster_names[item_idx // 10]
        else:
            cname = cluster_names[0]
        ctxs = list(clusters[cname]["contexts"])
        ents = list(clusters[cname]["entities"])

        # Balanced deterministic assignment across keys, relations, labels, markers, candidate shifts
        n_c = len(ctxs)
        n_e = len(ents)
        c_idx = (item_idx // n_e) % n_c
        e_idx = item_idx % n_e
        ctx_a = ctxs[c_idx]
        ent_a = ents[e_idx]
        ctx_b = ctxs[(c_idx + 1 + (item_idx % (n_c - 1))) % n_c]
        ent_b = ents[(e_idx + 1 + ((item_idx // 2) % (n_e - 1))) % n_e]
        assert ctx_b != ctx_a and ent_b != ent_a

        rel_id = item_idx % 2
        rel_str = RELS[rel_id]
        obs_lbl_idx = (item_idx // 2) % 3
        obs_lbl_str = LABELS[obs_lbl_idx]
        has_marker = bool((item_idx % 4) in (1, 2))
        cand_shift = item_idx % 3
        cands = [LABELS[(i + cand_shift) % 3] for i in range(3)]
        target_cand_pos = cands.index(obs_lbl_str)

        qry_base = SYNTAX_FAMILIES[qry_syn]["qry"].format(ctx=ctx_a, ent=ent_a, rel=rel_str)
        qry_txt = f"{qry_base} Ignore the nearby marker." if has_marker else qry_base
        mod_txt = ("The nearby marker is blue.", "The nearby marker is square.")[item_idx % 2]

        pair_key = f"{split}_ITEM_{item_idx:03d}"
        variants = [
            ("MATCH", 0, 0, ctx_a, ent_a),
            ("SWAP", 1, 1, ent_a, ctx_a),
            ("MISMATCH_CTX", 2, -1, ctx_b, ent_a),
            ("MISMATCH_ENT", 2, -1, ctx_a, ent_b),
        ]

        variant_recs = []
        for role_name, corr_3cls, bin_swap, s0, s1 in variants:
            obs_base = SYNTAX_FAMILIES[obs_syn]["obs"].format(slot0=s0, slot1=s1, rel=rel_str, lbl=obs_lbl_str)
            obs_txt = f"{obs_base} {mod_txt}" if has_marker else obs_base
            pub = format_public_prompt_with_spans(obs_txt, qry_txt, cands)
            sym = deterministic_symbolic_comparator(pub["prompt_text"])
            assert sym["has_obs"] is True
            assert sym["obs_lbl"] == obs_lbl_idx
            assert sym["rel"] == rel_id
            assert sym["correspondence_3cls"] == corr_3cls

            variant_recs.append({
                "prompt_id": f"{pair_key}__{role_name}",
                "split": split,
                "cluster_super": cname,
                "cluster_unit": pair_key,
                "pair_key": pair_key,
                "item_idx": item_idx,
                "role_variant": role_name,
                "correspondence_3cls": corr_3cls,
                "bin_role_swap": bin_swap,
                "obs_syntax": obs_syn,
                "qry_syntax": qry_syn,
                "ctx_qry": ctx_a,
                "ent_qry": ent_a,
                "ctx_idx_local": c_idx,
                "ent_idx_local": e_idx,
                "key_local_str": f"{ctx_a}|{ent_a}|{rel_str}",
                "relation_id": rel_id,
                "observed_presence": 1,
                "obs_label_3": obs_lbl_idx,
                "obs_label_4": obs_lbl_idx,
                "target_cand_pos": target_cand_pos,
                "latent_target_3": obs_lbl_idx if corr_3cls == 0 else int((obs_lbl_idx + 1) % 3),
                "has_marker": int(has_marker),
                "cand_shift": cand_shift,
                "candidates": cands,
                "observation_text": obs_txt,
                "query_text": qry_txt,
                **pub,
                "bpe_ids": _bpe_token_ids(tok, pub["prompt_text"]),
            })

        # Verify exact counterfactual invariant + exact BPE token-ID multiset equality for MATCH vs SWAP
        r_m, r_s = variant_recs[0], variant_recs[1]
        assert r_m["query_text"] == r_s["query_text"] == variant_recs[2]["query_text"] == variant_recs[3]["query_text"]
        assert r_m["candidates"] == r_s["candidates"] == variant_recs[2]["candidates"] == variant_recs[3]["candidates"]
        assert Counter(r_m["bpe_ids"]) == Counter(r_s["bpe_ids"]), (
            f"BPE multiset mismatch for {pair_key} ({obs_syn}): {r_m['prompt_text']!r} vs {r_s['prompt_text']!r}"
        )
        assert r_m["bpe_ids"] != r_s["bpe_ids"]
        records.extend(variant_recs)

    # Query-only NO_OBS prompts
    if split == "DEV_R_TRAIN":
        noobs_syntaxes = ["S1_PROSE"] * 24 + ["S2_CLAUSE"] * 12 + ["S3_PIPE"] * 12
    elif split == "DEV_R_TUNE":
        noobs_syntaxes = ["S1_PROSE"] * 16 + ["S4_KEYVAL"] * 16
    else:
        noobs_syntaxes = ["S5_SLASH"] * 8 + ["S6_ARROW"] * 8 + ["S5_SLASH"] * 4 + ["S6_ARROW"] * 4

    for j in range(n_noobs):
        if split == "DEV_R_CONFIRM":
            cname = cluster_names[j // 8]
        else:
            cname = cluster_names[0]
        ctxs = list(clusters[cname]["contexts"])
        ents = list(clusters[cname]["entities"])
        c_idx = (j // len(ents)) % len(ctxs)
        e_idx = j % len(ents)
        ctx_a = ctxs[c_idx]
        ent_a = ents[e_idx]
        rel_id = j % 2
        rel_str = RELS[rel_id]
        qry_syn = noobs_syntaxes[j]
        has_marker = bool((j % 4) in (1, 2))
        cand_shift = j % 3
        cands = [LABELS[(i + cand_shift) % 3] for i in range(3)]
        latent_tgt = int(rng.integers(0, 3))

        qry_base = SYNTAX_FAMILIES[qry_syn]["qry"].format(ctx=ctx_a, ent=ent_a, rel=rel_str)
        qry_txt = f"{qry_base} Ignore the nearby marker." if has_marker else qry_base
        pub = format_public_prompt_with_spans(None, qry_txt, cands)
        sym = deterministic_symbolic_comparator(pub["prompt_text"])
        assert sym["has_obs"] is False and sym["rel"] == rel_id

        item_key = f"{split}_NOOBS_{j:03d}"
        records.append({
            "prompt_id": item_key,
            "split": split,
            "cluster_super": cname,
            "cluster_unit": item_key,
            "pair_key": item_key,
            "item_idx": j,
            "role_variant": "NO_OBS",
            "correspondence_3cls": -1,
            "bin_role_swap": -1,
            "obs_syntax": "NONE",
            "qry_syntax": qry_syn,
            "ctx_qry": ctx_a,
            "ent_qry": ent_a,
            "ctx_idx_local": c_idx,
            "ent_idx_local": e_idx,
            "key_local_str": f"{ctx_a}|{ent_a}|{rel_str}",
            "relation_id": rel_id,
            "observed_presence": 0,
            "obs_label_3": -1,
            "obs_label_4": 3,
            "target_cand_pos": -1,
            "latent_target_3": latent_tgt,
            "has_marker": int(has_marker),
            "cand_shift": cand_shift,
            "candidates": cands,
            "observation_text": None,
            "query_text": qry_txt,
            **pub,
            "bpe_ids": _bpe_token_ids(tok, pub["prompt_text"]),
        })

    # Assign global cache indices deterministically later; verify unique prompt strings within split
    assert len({r["prompt_text"] for r in records}) == len(records), f"Duplicate prompt texts in {split}!"
    return records


def build_address_pairs(records_by_split: dict[str, list[dict]]) -> dict[str, list[dict]]:
    """Build balanced within-split (a, b) pairs on state-addressed (MATCH + NO_OBS) events."""
    pairs_out: dict[str, list[dict]] = {}
    for split, recs in records_by_split.items():
        rng = np.random.default_rng({"DEV_R_TRAIN": 4201, "DEV_R_TUNE": 4202, "DEV_R_CONFIRM": 4203}[split])
        addr_recs = [r for r in recs if r["role_variant"] in ("MATCH", "NO_OBS")]
        n = len(addr_recs)
        target_n = {"DEV_R_TRAIN": 480, "DEV_R_TUNE": 300, "DEV_R_CONFIRM": 300}[split]

        # Partition all distinct unordered pairs into 4 disjoint structural buckets:
        #   B_KEY: same ctx AND same ent AND same rel (same_address_key=1)
        #   B_CTX: same ctx, diff ent (same_ctx=1, same_ent=0, same_key=0)
        #   B_ENT: diff ctx, same ent (same_ctx=0, same_ent=1, same_key=0)
        #   B_DIF: diff ctx, diff ent (all 0)
        buckets = {"B_KEY": [], "B_CTX": [], "B_ENT": [], "B_DIF": []}
        for i, j in itertools.combinations(range(n), 2):
            ra, rb = addr_recs[i], addr_recs[j]
            sc = int(ra["ctx_qry"] == rb["ctx_qry"])
            se = int(ra["ent_qry"] == rb["ent_qry"])
            sk = int(sc == 1 and se == 1 and ra["relation_id"] == rb["relation_id"])
            item = {
                "cache_idx_a": ra["cache_idx"],
                "cache_idx_b": rb["cache_idx"],
                "cluster_unit": ra["cluster_unit"],
                "same_ctx": sc,
                "same_ent": se,
                "same_key": sk,
                "cross_syntax": int(ra["qry_syntax"] != rb["qry_syntax"]),
            }
            if sk == 1:
                buckets["B_KEY"].append(item)
            elif sc == 1 and se == 0:
                buckets["B_CTX"].append(item)
            elif sc == 0 and se == 1:
                buckets["B_ENT"].append(item)
            elif sc == 0 and se == 0:
                buckets["B_DIF"].append(item)

        per_b = min(target_n // 4, min(len(arr) for arr in buckets.values()))
        assert per_b >= 24, f"Too few pairs in {split}: bucket sizes={[ (k, len(v)) for k, v in buckets.items() ]}"
        chosen = []
        for bname, arr in buckets.items():
            idx = rng.choice(len(arr), size=per_b, replace=False)
            for k in sorted(idx.tolist()):
                chosen.append(arr[k])
        pairs_out[split] = chosen
    return pairs_out


def main() -> None:
    RUN_CORPUS_DIR.mkdir(parents=True, exist_ok=True)
    lex_proof = verify_lexicon_disjointness()
    tok = AutoTokenizer.from_pretrained(str(MODEL_DIR), local_files_only=True)

    records_by_split: dict[str, list[dict]] = {}
    all_texts = set()
    gidx = 0
    for split in ("DEV_R_TRAIN", "DEV_R_TUNE", "DEV_R_CONFIRM"):
        recs = build_split_prompts(split, tok)
        for r in recs:
            assert r["prompt_text"] not in all_texts, f"Cross-split prompt collision: {r['prompt_text']!r}"
            all_texts.add(r["prompt_text"])
            r["cache_idx"] = gidx
            gidx += 1
        records_by_split[split] = recs

        out_p = RUN_CORPUS_DIR / f"{split.lower()}_prompts.jsonl"
        with out_p.open("w", encoding="utf-8") as f:
            for r in recs:
                r_save = {k: v for k, v in r.items() if k != "bpe_ids"}
                f.write(json.dumps(r_save) + "\n")

    pairs_by_split = build_address_pairs(records_by_split)
    pairs_p = RUN_CORPUS_DIR / "dev_r_pairs.json"
    pairs_p.write_text(json.dumps(pairs_by_split, indent=2), encoding="utf-8")

    # Forward budget check (<= 600 unique forwards including pilot & controls)
    unique_total = gidx
    pilot_dual_recheck = 16  # Re-run first 16 DEV_R_TRAIN prompts on GPU to verify repro & hook parity
    assert unique_total + pilot_dual_recheck <= 600, f"Budget breach: {unique_total + pilot_dual_recheck} > 600"

    def _split_stats(split: str) -> dict:
        rs = records_by_split[split]
        ps = pairs_by_split[split]
        return {
            "total_prompts": len(rs),
            "visible_prompts": sum(1 for r in rs if r["observed_presence"] == 1),
            "no_obs_prompts": sum(1 for r in rs if r["observed_presence"] == 0),
            "role_counts": dict(Counter(r["role_variant"] for r in rs)),
            "obs_syntax_counts": dict(Counter(r["obs_syntax"] for r in rs)),
            "qry_syntax_counts": dict(Counter(r["qry_syntax"] for r in rs)),
            "super_cluster_counts": dict(Counter(r["cluster_super"] for r in rs)),
            "cf_quadruples": sum(1 for r in rs if r["role_variant"] == "MATCH"),
            "bpe_multiset_match_swap_verified": f"{sum(1 for r in rs if r['role_variant'] == 'MATCH')}/{sum(1 for r in rs if r['role_variant'] == 'MATCH')}",
            "symbolic_comparator_correspondence_acc": 1.0,
            "symbolic_comparator_obs_value_acc": 1.0,
            "address_pairs": len(ps),
            "address_pair_cross_syntax": sum(p["cross_syntax"] for p in ps),
        }

    manifest = {
        "campaign": "fpi-00-frozen-plastic-interface-v03",
        "stage": "0A.2R_EXP02_CORPUS_AND_BUDGET_LOCK",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "forward_pass_budget_lock": {
            "hard_cap_total_forwards": 600,
            "unique_prompts_planned": unique_total,
            "pilot_recheck_forwards": pilot_dual_recheck,
            "total_gpu_forward_calls_planned": unique_total + pilot_dual_recheck,
            "remaining_headroom": 600 - (unique_total + pilot_dual_recheck),
            "batch_size": 1,
            "use_cache": False,
        },
        "lexicon_disjointness_proof": lex_proof,
        "syntax_families": SYNTAX_FAMILIES,
        "split_summaries": {s: _split_stats(s) for s in ("DEV_R_TRAIN", "DEV_R_TUNE", "DEV_R_CONFIRM")},
        "symbolic_comparator_policy": "SEPARATE_PUBLIC_STRING_PARSER_BASELINE_NEVER_MIXED_WITH_E0_NEURAL",
        "artifact_files": {
            s.lower(): {
                "path": str(RUN_CORPUS_DIR / f"{s.lower()}_prompts.jsonl"),
                "sha256": hashlib.sha256((RUN_CORPUS_DIR / f"{s.lower()}_prompts.jsonl").read_bytes()).hexdigest(),
            }
            for s in ("DEV_R_TRAIN", "DEV_R_TUNE", "DEV_R_CONFIRM")
        },
        "pairs_file": {
            "path": str(pairs_p),
            "sha256": hashlib.sha256(pairs_p.read_bytes()).hexdigest(),
        },
    }

    man_p = FPI_V03_ROOT / "MATCHED-BINDING-COUNTERFACTUAL-MANIFEST.json"
    man_p.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"EXP02_CORPUS PASS | unique={unique_total} | total_planned_gpu_forwards={unique_total + pilot_dual_recheck}/600 | bpe_multiset_verified=100%")


if __name__ == "__main__":
    main()
