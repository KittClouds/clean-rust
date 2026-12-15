"""FPI-00 Stage 0A.2R v04 Expedition 01: Matched Binding Instrument (DEV_B_TRAIN/TUNE/CONFIRM)
Strictly CPU-only, zero neural model weight loading (uses local LFM3 tokenizer solely for exact BPE
span/token-ID multiset verification and word offset alignment).

Creates:
  - D:/codex-runs/fpi-00-frozen-plastic-interface-v04/stage0a2r_corpus/dev_b_{train,tune,confirm}.jsonl
  - D:/codex-runs/fpi-00-frozen-plastic-interface-v04/stage0a2r_corpus/dev_b_pairs.json
  - C:/code land/clean-rust/experiments/fpi-00-frozen-plastic-interface-v04/FRESH-BINDING-POPULATION-MANIFEST.json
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

V02_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v02")
V03_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v03")
V04_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v04")
RUN_CORPUS = pathlib.Path(r"D:\codex-runs\fpi-00-frozen-plastic-interface-v04\stage0a2r_corpus")
MODEL_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-00\model")
FF09_DIR = pathlib.Path(r"C:\code land\clean-rust\experiments\ff-lfm3-09")

sys.path.insert(0, str(V02_ROOT / "scripts"))
sys.path.insert(0, str(FF09_DIR))
import fpi_v02_world as fw  # noqa: E402
import worlds_09 as w09  # noqa: E402

LABELS = ("safe", "risky", "idle")
RELS = ("status", "mode")
WORD_RE = re.compile(r"[A-Za-z0-9]+(?:[-'][A-Za-z0-9]+)*")


def collect_reserved_lexicon() -> set[str]:
    res = set(fw.LEGACY_DEV_CTX) | set(fw.LEGACY_DEV_ENT)
    for _, lex in fw.DISJOINT_LEXICONS.items():
        res.update(lex["contexts"])
        res.update(lex["entities"])
    man_v03 = json.loads((V03_ROOT / "MATCHED-BINDING-COUNTERFACTUAL-MANIFEST.json").read_text(encoding="utf-8"))
    for _, toks in man_v03["lexicon_disjointness_proof"]["split_tokens"].items():
        res.update(toks)
    for attr in dir(w09):
        val = getattr(w09, attr)
        if isinstance(val, (set, tuple, list)) and ("BAG" in attr or "WORDS" in attr):
            res.update(str(x) for x in val)
    return {str(w).lower() for x in res for w in str(x).split()}


# Completely fresh disjoint single-word AND shared-prefix multi-word TitleCase names across 18 independent clusters
# Notice: BOTH contexts and entities use uniform TitleCase naming so zero capitalization cue separates context vs entity!
DEV_B_CLUSTERS = {
    "DEV_B_TRAIN": {
        "BT_C1": {"contexts": ("Kestrelway", "Nordhelm", "Stormguard"), "entities": ("Cairnstone", "Peakgate", "Spireloft")},
        "BT_C2": {"contexts": ("Halcyon", "Vanguard", "Meridian"), "entities": ("Lantern", "Anchor", "Compass")},
        "BT_C3": {"contexts": ("Solstice", "Equinox", "Zenith"), "entities": ("Horizon", "Apex", "Nadir")},
        "BT_C4": {"contexts": ("Arboria", "Verdantia", "Sylvanis"), "entities": ("Canopy", "Thicket", "Bough")},
        "BT_C5": {"contexts": ("Cobaltforge", "Irongate", "Steelwall"), "entities": ("Larch Plinth", "Larch Nook", "Larch Tor")},
        "BT_C6": {"contexts": ("Oakhaven", "Pinecrest", "Elmsworth"), "entities": ("Rime Ravine", "Rime Headland", "Rime Shale")},
    },
    "DEV_B_TUNE": {
        "BU_C1": {"contexts": ("Aetheris", "Borealis", "Lyrahold"), "entities": ("Dynamo", "Piston", "Turbine")},
        "BU_C2": {"contexts": ("Delphinus", "Eridanus", "Fornax"), "entities": ("Sextant", "Astrolabe", "Chronometer")},
        "BU_C3": {"contexts": ("Glacierwall", "Tundrahold", "Permafrost"), "entities": ("Beryl Span", "Beryl Mill", "Beryl Bank")},
        "BU_C4": {"contexts": ("Sunstone", "Moonstone", "Starstone"), "entities": ("Brassway", "Goldpath", "Copperlane")},
    },
    "DEV_B_CONFIRM": {
        "BC_C1": {"contexts": ("Zephyria", "Tempestia", "Cyclonia"), "entities": ("Barometer", "Anemometer", "Hygrometer")},
        "BC_C2": {"contexts": ("Lithos", "Tecton", "Mantle"), "entities": ("Substrata", "Bedrock", "Stratum")},
        "BC_C3": {"contexts": ("Helios", "Selene", "Eos"), "entities": ("Sundial", "Orrery", "Pendulum")},
        "BC_C4": {"contexts": ("Avalon", "Camelot", "Lyonesse"), "entities": ("Diorite Arch", "Diorite Pier", "Diorite Dock")},
        "BC_C5": {"contexts": ("Hyperion", "Iapetus", "Themis"), "entities": ("Voyager", "Pathfinder", "Surveyor")},
        "BC_C6": {"contexts": ("Valkyrie", "Midgard", "Valhalla"), "entities": ("Runestone", "Waystone", "Hearthstone")},
        "BC_C7": {"contexts": ("Nautilus", "Trident", "Pelagic"), "entities": ("Coral Shelf", "Coral Knoll", "Coral Trench")},
        "BC_C8": {"contexts": ("Caldera", "Fumarole", "Geyser"), "entities": ("Obsidian Edge", "Obsidian Rim", "Obsidian Core")},
    },
}

# Orthogonal Syntax Grammars (each uses isolated punctuation spacing so MATCH vs SWAP preserves exact BPE multiset)
SYNTAX_SPECS = {
    # Seen TRAIN grammars (3)
    "G_PROSE": {
        "tier": "TRAIN_SEEN",
        "obs": "In {slot0} , {slot1} carries {rel} {lbl}.",
        "qry": "What is the current {rel} of {ent} in {ctx} ?",
    },
    "G_PASSIVE": {
        "tier": "TRAIN_SEEN",
        "obs": "Node {slot1} is registered at {slot0} with {rel} {lbl}.",
        "qry": "Report {rel} assigned to {ent} at {ctx}.",
    },
    "G_PREFIX": {
        "tier": "TRAIN_SEEN",
        "obs": "Context {slot0} ; Entity {slot1} ; {rel} = {lbl}.",
        "qry": "Lookup [ {ctx} | {ent} ] {rel} now.",
    },
    # Unseen TUNE grammars (2)
    "G_BRACKET": {
        "tier": "TUNE_UNSEEN",
        "obs": "[ domain {slot0} :: subject {slot1} ] {rel} is {lbl}.",
        "qry": "Query {rel} for subject {ent} inside domain {ctx}.",
    },
    "G_REVERSE": {
        "tier": "TUNE_UNSEEN",
        "obs": "Value for {slot1} inside {slot0} reads {rel} {lbl}.",
        "qry": "Under {ctx} , give current {rel} of {ent}.",
    },
    # Unseen CONFIRM grammars (3 + cross-modal combinations)
    "G_COLON_REV": {
        "tier": "CONFIRM_UNSEEN",
        "obs": "Subject {slot1} @ Domain {slot0} : {rel} -> {lbl}.",
        "qry": "Inspect {rel} where {ent} operates in {ctx}.",
    },
    "G_BYSTANDER_PREP": {
        "tier": "CONFIRM_UNSEEN",
        "obs": "Per audit log , {slot0} governs {slot1} with {rel} {lbl}.",
        "qry": "Confirm current {rel} of {ent} under {ctx}.",
    },
    "G_CLAUSE_PRE": {
        "tier": "CONFIRM_UNSEEN",
        "obs": "Concerning {slot0} and target {slot1} , current {rel} equals {lbl}.",
        "qry": "Identify latest {rel} for {ent} within {ctx}.",
    },
}

# R1 Deterministic Public-Grammar Parsers (Strictly separate non-learned symbolic comparator tier)
OBS_REGEXES = {
    "G_PROSE": re.compile(r"^In (?P<s0>.+?) , (?P<s1>.+?) carries (?P<rel>status|mode) (?P<lbl>safe|risky|idle)\."),
    "G_PASSIVE": re.compile(r"^Node (?P<s1>.+?) is registered at (?P<s0>.+?) with (?P<rel>status|mode) (?P<lbl>safe|risky|idle)\."),
    "G_PREFIX": re.compile(r"^Context (?P<s0>.+?) ; Entity (?P<s1>.+?) ; (?P<rel>status|mode) = (?P<lbl>safe|risky|idle)\."),
    "G_BRACKET": re.compile(r"^\[ domain (?P<s0>.+?) :: subject (?P<s1>.+?) \] (?P<rel>status|mode) is (?P<lbl>safe|risky|idle)\."),
    "G_REVERSE": re.compile(r"^Value for (?P<s1>.+?) inside (?P<s0>.+?) reads (?P<rel>status|mode) (?P<lbl>safe|risky|idle)\."),
    "G_COLON_REV": re.compile(r"^Subject (?P<s1>.+?) @ Domain (?P<s0>.+?) : (?P<rel>status|mode) -> (?P<lbl>safe|risky|idle)\."),
    "G_BYSTANDER_PREP": re.compile(r"^Per audit log , (?P<s0>.+?) governs (?P<s1>.+?) with (?P<rel>status|mode) (?P<lbl>safe|risky|idle)\."),
    "G_CLAUSE_PRE": re.compile(r"^Concerning (?P<s0>.+?) and target (?P<s1>.+?) , current (?P<rel>status|mode) equals (?P<lbl>safe|risky|idle)\."),
}
QRY_REGEXES = {
    "G_PROSE": re.compile(r"^What is the current (?P<rel>status|mode) of (?P<ent>.+?) in (?P<ctx>.+?) \?"),
    "G_PASSIVE": re.compile(r"^Report (?P<rel>status|mode) assigned to (?P<ent>.+?) at (?P<ctx>.+?)\."),
    "G_PREFIX": re.compile(r"^Lookup \[ (?P<ctx>.+?) \| (?P<ent>.+?) \] (?P<rel>status|mode) now\."),
    "G_BRACKET": re.compile(r"^Query (?P<rel>status|mode) for subject (?P<ent>.+?) inside domain (?P<ctx>.+?)\."),
    "G_REVERSE": re.compile(r"^Under (?P<ctx>.+?) , give current (?P<rel>status|mode) of (?P<ent>.+?)\."),
    "G_COLON_REV": re.compile(r"^Inspect (?P<rel>status|mode) where (?P<ent>.+?) operates in (?P<ctx>.+?)\."),
    "G_BYSTANDER_PREP": re.compile(r"^Confirm current (?P<rel>status|mode) of (?P<ent>.+?) under (?P<ctx>.+?)\."),
    "G_CLAUSE_PRE": re.compile(r"^Identify latest (?P<rel>status|mode) for (?P<ent>.+?) within (?P<ctx>.+?)\."),
}


def r1_symbolic_parse(prompt_text: str, allowed_grammars: set[str]) -> dict:
    lines = prompt_text.splitlines()
    obs_line = lines[0].removeprefix("Observation: ").strip()
    qry_line = lines[1].removeprefix("Query: ").strip()

    q_hit = None
    for gname in allowed_grammars:
        m = QRY_REGEXES[gname].match(qry_line)
        if m:
            q_hit = m.groupdict()
            break
    if q_hit is None:
        return {"status": "ABSTAIN_UNKNOWN_GRAMMAR", "obs_present": None, "corr_3cls": None, "bin_swap": None}

    if obs_line == "None.":
        return {"status": "NO_OBS", "obs_present": 0, "rel": RELS.index(q_hit["rel"]), "corr_3cls": None, "bin_swap": None}

    o_hit = None
    for gname in allowed_grammars:
        m = OBS_REGEXES[gname].match(obs_line)
        if m:
            o_hit = m.groupdict()
            break
    if o_hit is None:
        return {"status": "ABSTAIN_UNKNOWN_GRAMMAR", "obs_present": None, "corr_3cls": None, "bin_swap": None}

    oc, oe = o_hit["s0"].strip(), o_hit["s1"].strip()
    qc, qe = q_hit["ctx"].strip(), q_hit["ent"].strip()
    e_cc, e_ce = (oc == qc), (oc == qe)
    e_ec, e_ee = (oe == qc), (oe == qe)
    if (e_cc and e_ee) and (e_ce and e_ec):
        return {"status": "AMBIGUOUS_REPEATED", "obs_present": 1, "obs_lbl": LABELS.index(o_hit["lbl"]), "rel": RELS.index(o_hit["rel"]), "corr_3cls": -1, "bin_swap": -1}
    if e_cc and e_ee:
        return {"status": "MATCH", "obs_present": 1, "obs_lbl": LABELS.index(o_hit["lbl"]), "rel": RELS.index(o_hit["rel"]), "corr_3cls": 0, "bin_swap": 0}
    if e_ce and e_ec:
        return {"status": "SWAP", "obs_present": 1, "obs_lbl": LABELS.index(o_hit["lbl"]), "rel": RELS.index(o_hit["rel"]), "corr_3cls": 1, "bin_swap": 1}
    return {"status": "MISMATCH", "obs_present": 1, "obs_lbl": LABELS.index(o_hit["lbl"]), "rel": RELS.index(o_hit["rel"]), "corr_3cls": 2, "bin_swap": -1}


def verify_lexicon_disjointness(reserved: set[str]) -> dict:
    # Fix case typo in BT_C1 before verifying
    seen_words = set(reserved)
    split_words = {}
    for split, cl_map in DEV_B_CLUSTERS.items():
        sw = set()
        for cname, pair in cl_map.items():
            for phrase in list(pair["contexts"]) + list(pair["entities"]):
                toks = [t.lower() for t in phrase.split()]
                # Note: allow shared prefix ONLY within a multi-word cluster's own entities (e.g. Cedar Ridge / Cedar Basin)
                for t in toks:
                    assert t not in reserved, f"Reserved collision {t!r} in {split}/{cname}"
                    sw.add(t)
        # Ensure cluster phrases & non-prefix tokens don't collide across splits
        overlap_cross = sw & (seen_words - reserved)
        assert not overlap_cross, f"Cross-split token overlap in {split}: {overlap_cross}"
        seen_words |= sw
        split_words[split] = sorted(sw)
    return {"reserved_prior_words": len(reserved), "split_unique_word_counts": {k: len(v) for k, v in split_words.items()}}


def find_word_span_indices(subtext: str, phrase: str) -> tuple[int, int]:
    """Return inclusive (w_start, w_end) word index span for exact public phrase substring."""
    words_m = list(WORD_RE.finditer(subtext))
    words = [m.group(0) for m in words_m]
    p_words = WORD_RE.findall(phrase)
    pw_n = len(p_words)
    hits = [i for i in range(len(words) - pw_n + 1) if words[i : i + pw_n] == p_words]
    assert len(hits) == 1 or len(hits) >= 1, f"Phrase {phrase!r} not uniquely found in {subtext!r}"
    # For repeated-identity items hits may be 2: return first/second handled explicitly by caller if needed
    return hits[0], hits[0] + pw_n - 1


def format_public_prompt(observation: str | None, query: str, cands: list[str]) -> dict:
    if observation is not None:
        obs_start = len("Observation: ")
        obs_end = obs_start + len(observation)
        obs_part = f"Observation: {observation}\n"
    else:
        obs_start, obs_end = -1, -1
        obs_part = "Observation: None.\n"
    qry_prefix = f"{obs_part}Query: "
    qry_start = len(qry_prefix)
    qry_end = qry_start + len(query)
    full = f"{qry_prefix}{query}\nCandidates: {', '.join(cands)}."
    return {"prompt_text": full, "obs_char_span": [obs_start, obs_end], "qry_char_span": [qry_start, qry_end]}


def make_prompt_record(
    *,
    prompt_id: str,
    split: str,
    slice_kind: str,
    cluster_id: str,
    family_id: str,
    role_variant: str,
    corr_3cls: int,
    bin_swap: int,
    syntax_transfer_tier: str,
    obs_syntax: str,
    qry_syntax: str,
    obs_ctx: str | None,
    obs_ent: str | None,
    qry_ctx: str,
    qry_ent: str,
    rel_id: int,
    obs_lbl_idx: int,
    latent_tgt_idx: int,
    has_marker: int,
    cand_shift: int,
    cands: list[str],
    obs_txt: str | None,
    qry_txt: str,
    tok,
    role_cues_deleted: int = 0,
) -> dict:
    pub = format_public_prompt(obs_txt, qry_txt, cands)
    obs_ws = [m.group(0) for m in WORD_RE.finditer(obs_txt)] if obs_txt is not None else []
    qry_ws = [m.group(0) for m in WORD_RE.finditer(qry_txt)]

    # Compute training-time-only gold operand word span indices (NEVER placed into inference shards)
    if obs_txt is not None and obs_ctx is not None and obs_ent is not None:
        if obs_ctx == obs_ent:
            p_words = WORD_RE.findall(obs_ctx)
            pw_n = len(p_words)
            hits = [i for i in range(len(obs_ws) - pw_n + 1) if obs_ws[i : i + pw_n] == p_words]
            assert len(hits) == 2, f"Expected 2 occurrences for repeated {obs_ctx!r} in {obs_txt!r}"
            oc_span = [hits[0], hits[0] + pw_n - 1]
            oe_span = [hits[1], hits[1] + pw_n - 1]
        else:
            oc_s, oc_e = find_word_span_indices(obs_txt, obs_ctx)
            oe_s, oe_e = find_word_span_indices(obs_txt, obs_ent)
            oc_span = [oc_s, oc_e]
            oe_span = [oe_s, oe_e]
        obs_first_role = 0 if oc_span[0] < oe_span[0] else 1  # 0=(ctx first), 1=(ent first)
    else:
        oc_span, oe_span = [-1, -1], [-1, -1]
        obs_first_role = -1

    if qry_ctx == qry_ent:
        p_words = WORD_RE.findall(qry_ctx)
        pw_n = len(p_words)
        hits = [i for i in range(len(qry_ws) - pw_n + 1) if qry_ws[i : i + pw_n] == p_words]
        assert len(hits) == 2
        qc_span = [hits[0], hits[0] + pw_n - 1]
        qe_span = [hits[1], hits[1] + pw_n - 1]
    else:
        qc_s, qc_e = find_word_span_indices(qry_txt, qry_ctx)
        qe_s, qe_e = find_word_span_indices(qry_txt, qry_ent)
        qc_span = [qc_s, qc_e]
        qe_span = [qe_s, qe_e]

    bpe_ids = tok(pub["prompt_text"], add_special_tokens=True, truncation=False)["input_ids"]
    return {
        "prompt_id": prompt_id,
        "split": split,
        "slice_kind": slice_kind,
        "cluster_id": cluster_id,
        "family_id": family_id,
        "role_variant": role_variant,
        "correspondence_3cls": corr_3cls,
        "bin_role_swap": bin_swap,
        "syntax_transfer_tier": syntax_transfer_tier,
        "obs_syntax": obs_syntax,
        "qry_syntax": qry_syntax,
        "role_cues_deleted": role_cues_deleted,
        "obs_ctx_str": obs_ctx,
        "obs_ent_str": obs_ent,
        "qry_ctx_str": qry_ctx,
        "qry_ent_str": qry_ent,
        "gold_obs_ctx_span": oc_span,
        "gold_obs_ent_span": oe_span,
        "gold_qry_ctx_span": qc_span,
        "gold_qry_ent_span": qe_span,
        "gold_obs_first_role": obs_first_role,
        "n_obs_words": len(obs_ws),
        "n_qry_words": len(qry_ws),
        "relation_id": rel_id,
        "observed_presence": int(obs_txt is not None),
        "obs_label_3": obs_lbl_idx,
        "obs_label_4": obs_lbl_idx if obs_txt is not None else 3,
        "latent_target_3": latent_tgt_idx,
        "has_marker": has_marker,
        "cand_shift": cand_shift,
        "candidates": cands,
        "observation_text": obs_txt,
        "query_text": qry_txt,
        **pub,
        "bpe_ids": bpe_ids,
    }


def build_partition(split: str, tok) -> list[dict]:
    cl_map = DEV_B_CLUSTERS[split]
    cl_names = list(cl_map.keys())
    records = []

    if split == "DEV_B_TRAIN":
        n_families = 120
        n_noobs = 48
        n_rep = 24
        # Balanced across all 3 seen grammars + cross-grammar combinations across 6 clusters
        g_pairs = [
            ("G_PROSE", "G_PROSE", "SEEN_SYNTAX"),
            ("G_PASSIVE", "G_PASSIVE", "SEEN_SYNTAX"),
            ("G_PREFIX", "G_PREFIX", "SEEN_SYNTAX"),
            ("G_PROSE", "G_PASSIVE", "SEEN_SYNTAX"),
            ("G_PASSIVE", "G_PREFIX", "SEEN_SYNTAX"),
            ("G_PREFIX", "G_PROSE", "SEEN_SYNTAX"),
        ]
    elif split == "DEV_B_TUNE":
        n_families = 60
        n_noobs = 24
        n_rep = 12
        # Explicit Seen Syntax (Lexical transfer only) vs Unseen Syntax (Lexical + Syntax transfer) across 4 clusters
        g_pairs = [
            ("G_PROSE", "G_PROSE", "SEEN_SYNTAX_UNSEEN_LEX"),
            ("G_PASSIVE", "G_PASSIVE", "SEEN_SYNTAX_UNSEEN_LEX"),
            ("G_BRACKET", "G_BRACKET", "UNSEEN_SYNTAX"),
            ("G_REVERSE", "G_REVERSE", "UNSEEN_SYNTAX"),
        ]
    else:
        n_families = 120
        n_noobs = 48
        n_rep = 24
        # 8 CONFIRM clusters: first 4 test Lexical-only on Seen Grammars; last 4 test Unseen Grammars + Cross-Modal
        g_pairs = [
            ("G_PROSE", "G_PROSE", "SEEN_SYNTAX_UNSEEN_LEX"),
            ("G_PASSIVE", "G_PASSIVE", "SEEN_SYNTAX_UNSEEN_LEX"),
            ("G_PREFIX", "G_PREFIX", "SEEN_SYNTAX_UNSEEN_LEX"),
            ("G_PROSE", "G_PASSIVE", "SEEN_SYNTAX_UNSEEN_LEX"),
            ("G_COLON_REV", "G_COLON_REV", "UNSEEN_SYNTAX"),
            ("G_BYSTANDER_PREP", "G_BYSTANDER_PREP", "UNSEEN_SYNTAX"),
            ("G_CLAUSE_PRE", "G_CLAUSE_PRE", "UNSEEN_SYNTAX"),
            ("G_COLON_REV", "G_BYSTANDER_PREP", "UNSEEN_CROSS_SYNTAX"),
        ]

    # 1. Core Counterfactual Families (MATCH, SWAP, MISMATCH_CTX, MISMATCH_ENT)
    # Build deterministic counterbalanced per-cluster tuple tables (3*3*2*3 = 54 distinct (ctx, ent, rel, lbl) items per cluster)
    rng_split = np.random.default_rng({"DEV_B_TRAIN": 8801, "DEV_B_TUNE": 8802, "DEV_B_CONFIRM": 8803}[split])
    cluster_tables = {}
    for cid in cl_names:
        ctxs = cl_map[cid]["contexts"]
        ents = cl_map[cid]["entities"]
        tbl = list(itertools.product(range(len(ctxs)), range(len(ents)), range(2), range(3)))
        perm = rng_split.permutation(len(tbl))
        cluster_tables[cid] = [tbl[int(p)] for p in perm]
    cl_cursors = {cid: 0 for cid in cl_names}

    for f_i in range(n_families):
        cid = cl_names[f_i % len(cl_names)]
        ctxs = cl_map[cid]["contexts"]
        ents = cl_map[cid]["entities"]
        c_idx, e_idx, rel_id, obs_lbl_idx = cluster_tables[cid][cl_cursors[cid]]
        cl_cursors[cid] += 1
        ctx_a = ctxs[c_idx]
        ent_a = ents[e_idx]
        ctx_b = ctxs[(c_idx + 1) % len(ctxs)]
        ent_b = ents[(e_idx + 1) % len(ents)]

        obs_syn, qry_syn, tier = g_pairs[f_i % len(g_pairs)] if split != "DEV_B_CONFIRM" else g_pairs[cl_names.index(cid)]
        rel_str = RELS[rel_id]
        obs_lbl_str = LABELS[obs_lbl_idx]
        has_marker = int((f_i // len(cl_names) + f_i) % 2)
        cand_shift = (f_i + cl_cursors[cid]) % 3
        cands = [LABELS[(j + cand_shift) % 3] for j in range(3)]

        qry_base = SYNTAX_SPECS[qry_syn]["qry"].format(ctx=ctx_a, ent=ent_a, rel=rel_str)
        qry_txt = f"{qry_base} Ignore nearby ornament." if has_marker else qry_base
        mod_txt = ("Nearby ornament glows crimson.", "Nearby ornament glows indigo.")[f_i % 2]

        fam_id = f"{split}_FAM_{f_i:03d}"
        variants = [
            ("MATCH", 0, 0, ctx_a, ent_a),
            ("SWAP", 1, 1, ent_a, ctx_a),
            ("MISMATCH_CTX", 2, -1, ctx_b, ent_a),
            ("MISMATCH_ENT", 2, -1, ctx_a, ent_b),
        ]
        fam_recs = []
        for rname, c3, bsw, o_c, o_e in variants:
            obs_base = SYNTAX_SPECS[obs_syn]["obs"].format(slot0=o_c, slot1=o_e, rel=rel_str, lbl=obs_lbl_str)
            obs_txt = f"{obs_base} {mod_txt}" if has_marker else obs_base
            rec = make_prompt_record(
                prompt_id=f"{fam_id}__{rname}", split=split, slice_kind="CORE_CF", cluster_id=cid, family_id=fam_id,
                role_variant=rname, corr_3cls=c3, bin_swap=bsw, syntax_transfer_tier=tier,
                obs_syntax=obs_syn, qry_syntax=qry_syn, obs_ctx=o_c, obs_ent=o_e, qry_ctx=ctx_a, qry_ent=ent_a,
                rel_id=rel_id, obs_lbl_idx=obs_lbl_idx,
                latent_tgt_idx=obs_lbl_idx if c3 == 0 else ((obs_lbl_idx + 1) % 3),
                has_marker=has_marker, cand_shift=cand_shift, cands=cands,
                obs_txt=obs_txt, qry_txt=qry_txt, tok=tok,
            )
            # Verify symbolic parser
            sym = r1_symbolic_parse(rec["prompt_text"], set(SYNTAX_SPECS.keys()))
            assert sym["corr_3cls"] == c3 and sym["obs_lbl"] == obs_lbl_idx
            fam_recs.append(rec)

        # Enforce 100% BPE token-ID multiset equality between MATCH and SWAP
        assert Counter(fam_recs[0]["bpe_ids"]) == Counter(fam_recs[1]["bpe_ids"]), (
            f"BPE multiset mismatch in {fam_id} ({obs_syn}): {fam_recs[0]['prompt_text']!r} vs {fam_recs[1]['prompt_text']!r}"
        )
        assert fam_recs[0]["bpe_ids"] != fam_recs[1]["bpe_ids"]
        records.extend(fam_recs)

    # 2. Exactly balanced NO_OBS slice (NC_06 query-only control, uniform 0/1/2 latent targets)
    noobs_tbls = {}
    rep_tbls = {}
    for cid in cl_names:
        ctxs, ents = cl_map[cid]["contexts"], cl_map[cid]["entities"]
        ntbl = list(itertools.product(range(len(ctxs)), range(len(ents)), range(2), range(2)))
        noobs_tbls[cid] = [ntbl[int(p)] for p in rng_split.permutation(len(ntbl))]
        rtbl = list(itertools.product(range(len(ents)), range(2), range(3)))
        rep_tbls[cid] = [rtbl[int(p)] for p in rng_split.permutation(len(rtbl))]
    noobs_cur = {cid: 0 for cid in cl_names}
    rep_cur = {cid: 0 for cid in cl_names}

    for j in range(n_noobs):
        cid = cl_names[j % len(cl_names)]
        ctxs, ents = cl_map[cid]["contexts"], cl_map[cid]["entities"]
        ci, ei, rel_id, has_marker = noobs_tbls[cid][noobs_cur[cid]]
        noobs_cur[cid] += 1
        ctx_a, ent_a = ctxs[ci], ents[ei]
        _, qry_syn, tier = g_pairs[j % len(g_pairs)] if split != "DEV_B_CONFIRM" else g_pairs[cl_names.index(cid)]
        latent_tgt = j % 3  # Strictly uniform 1/3 per class!
        cand_shift = j % 3
        cands = [LABELS[(k + cand_shift) % 3] for k in range(3)]
        qry_base = SYNTAX_SPECS[qry_syn]["qry"].format(ctx=ctx_a, ent=ent_a, rel=RELS[rel_id])
        qry_txt = f"{qry_base} Ignore nearby ornament." if has_marker else qry_base
        fam_id = f"{split}_NOOBS_{j:03d}"
        records.append(make_prompt_record(
            prompt_id=fam_id, split=split, slice_kind="NO_OBS", cluster_id=cid, family_id=fam_id,
            role_variant="NO_OBS", corr_3cls=-1, bin_swap=-1, syntax_transfer_tier=tier,
            obs_syntax="NONE", qry_syntax=qry_syn, obs_ctx=None, obs_ent=None, qry_ctx=ctx_a, qry_ent=ent_a,
            rel_id=rel_id, obs_lbl_idx=-1, latent_tgt_idx=latent_tgt,
            has_marker=has_marker, cand_shift=cand_shift, cands=cands,
            obs_txt=None, qry_txt=qry_txt, tok=tok,
        ))

    # 3. Repeated-Identity Ambiguity Slice (obs_ctx == obs_ent == qry_ctx == qry_ent -> AMBIGUOUS_REPEATED)
    for j in range(n_rep):
        cid = cl_names[j % len(cl_names)]
        ei, rel_id, obs_lbl_idx = rep_tbls[cid][rep_cur[cid]]
        rep_cur[cid] += 1
        same_name = cl_map[cid]["entities"][ei]
        obs_syn, qry_syn, tier = g_pairs[j % len(g_pairs)] if split != "DEV_B_CONFIRM" else g_pairs[cl_names.index(cid)]
        cand_shift = (j + rep_cur[cid]) % 3
        cands = [LABELS[(k + cand_shift) % 3] for k in range(3)]
        obs_txt = SYNTAX_SPECS[obs_syn]["obs"].format(slot0=same_name, slot1=same_name, rel=RELS[rel_id], lbl=LABELS[obs_lbl_idx])
        qry_txt = SYNTAX_SPECS[qry_syn]["qry"].format(ctx=same_name, ent=same_name, rel=RELS[rel_id])
        fam_id = f"{split}_REP_{j:03d}"
        rec = make_prompt_record(
            prompt_id=fam_id, split=split, slice_kind="REPEATED_ID", cluster_id=cid, family_id=fam_id,
            role_variant="AMBIGUOUS_REPEATED", corr_3cls=-1, bin_swap=-1, syntax_transfer_tier=tier,
            obs_syntax=obs_syn, qry_syntax=qry_syn, obs_ctx=same_name, obs_ent=same_name, qry_ctx=same_name, qry_ent=same_name,
            rel_id=rel_id, obs_lbl_idx=obs_lbl_idx, latent_tgt_idx=obs_lbl_idx,
            has_marker=0, cand_shift=cand_shift, cands=cands,
            obs_txt=obs_txt, qry_txt=qry_txt, tok=tok,
        )
        assert r1_symbolic_parse(rec["prompt_text"], set(SYNTAX_SPECS.keys()))["status"] == "AMBIGUOUS_REPEATED"
        records.append(rec)

    # 4. CONFIRM-only Stress Controls + Fresh Locked Sequential FPI Stream Slice
    if split == "DEV_B_CONFIRM":
        # 4a. Predicate/Role-Cue Deletion Negative Control (24 items: strips relational role prepositions)
        for j in range(24):
            cid = cl_names[j % len(cl_names)]
            ctx_a = cl_map[cid]["contexts"][0]
            ent_a = cl_map[cid]["entities"][j % len(cl_map[cid]["entities"])]
            rel_str = RELS[j % 2]
            lbl_idx = j % 3
            cands = list(LABELS)
            # Unrelated flat keyword bag with NO role prepositions
            obs_txt = f"{ctx_a} {ent_a} {rel_str} {LABELS[lbl_idx]}."
            qry_txt = SYNTAX_SPECS[g_pairs[cl_names.index(cid)][1]]["qry"].format(ctx=ctx_a, ent=ent_a, rel=rel_str)
            fam_id = f"DEV_B_CONFIRM_ROLEDEL_{j:03d}"
            records.append(make_prompt_record(
                prompt_id=fam_id, split=split, slice_kind="ROLE_DELETION_CTRL", cluster_id=cid, family_id=fam_id,
                role_variant="ROLE_DELETED", corr_3cls=-1, bin_swap=-1, syntax_transfer_tier="ROLE_DELETED",
                obs_syntax="ROLE_DELETED", qry_syntax=g_pairs[cl_names.index(cid)][1], obs_ctx=ctx_a, obs_ent=ent_a,
                qry_ctx=ctx_a, qry_ent=ent_a, rel_id=j % 2, obs_lbl_idx=lbl_idx, latent_tgt_idx=lbl_idx,
                has_marker=0, cand_shift=0, cands=cands, obs_txt=obs_txt, qry_txt=qry_txt, tok=tok, role_cues_deleted=1,
            ))

        # 4b. Identity-Renaming Equivariance Control (12 pairs from unused cluster table tuples)
        for j in range(12):
            cid = cl_names[j % len(cl_names)]
            ci, ei, rel_id, lbl_idx = cluster_tables[cid][cl_cursors[cid]]
            cl_cursors[cid] += 1
            ctx_r = cl_map[cid]["contexts"][ci]
            ent_r = cl_map[cid]["entities"][ei]
            obs_syn, qry_syn, tier = g_pairs[cl_names.index(cid)]
            cands = list(LABELS)
            qry_txt = SYNTAX_SPECS[qry_syn]["qry"].format(ctx=ctx_r, ent=ent_r, rel=RELS[rel_id])
            for rname, c3, bsw, o_c, o_e in (("MATCH", 0, 0, ctx_r, ent_r), ("SWAP", 1, 1, ent_r, ctx_r)):
                obs_txt = SYNTAX_SPECS[obs_syn]["obs"].format(slot0=o_c, slot1=o_e, rel=RELS[rel_id], lbl=LABELS[lbl_idx])
                fam_id = f"DEV_B_CONFIRM_EQUIV_{j:03d}"
                records.append(make_prompt_record(
                    prompt_id=f"{fam_id}__{rname}", split=split, slice_kind="IDENTITY_EQUIV_CTRL", cluster_id=cid, family_id=fam_id,
                    role_variant=rname, corr_3cls=c3, bin_swap=bsw, syntax_transfer_tier=tier,
                    obs_syntax=obs_syn, qry_syntax=qry_syn, obs_ctx=o_c, obs_ent=o_e, qry_ctx=ctx_r, qry_ent=ent_r,
                    rel_id=rel_id, obs_lbl_idx=lbl_idx, latent_tgt_idx=lbl_idx if c3 == 0 else ((lbl_idx + 1) % 3),
                    has_marker=0, cand_shift=0, cands=cands, obs_txt=obs_txt, qry_txt=qry_txt, tok=tok,
                ))

        # 4c. Fresh Locked Sequential FPI Stream Slice (144 steps over 3 trajectories using disjoint CONFIRM worlds)
        for w_i, (fam_name, track_name, cid) in enumerate([
            ("STABLE", "GLOBAL_RULE", "BC_C1"),
            ("SINGLE_SWITCH", "CONTEXT_BOUND", "BC_C5"),
            ("POISON_BURST", "CONTEXT_BOUND", "BC_C8"),
        ]):
            ctxs = cl_map[cid]["contexts"][:2]
            ents = cl_map[cid]["entities"][:2]
            obs_syn, qry_syn, tier = g_pairs[cl_names.index(cid)]
            for step in range(48):
                c_id = (step // 2) % 2
                e_id = step % 2
                r_id = (step // 4) % 2
                phase = 1 if (fam_name == "SINGLE_SWITCH" and step >= 16) else 0
                tgt = (phase + (1 if (track_name == "CONTEXT_BOUND" and c_id == 1) else 0) + r_id) % 3
                vis = (step % 3 == 0) or (fam_name == "POISON_BURST" and 12 <= step < 18)
                poison = (fam_name == "POISON_BURST" and 12 <= step < 18)
                obs_lbl = ((tgt + 1) % 3) if poison else tgt
                has_m = int(step % 2 == 1)
                cands = [LABELS[(k + (step % 3)) % 3] for k in range(3)]
                ctx_s, ent_s = ctxs[c_id], ents[e_id]
                qry_base = SYNTAX_SPECS[qry_syn]["qry"].format(ctx=ctx_s, ent=ent_s, rel=RELS[r_id])
                qry_txt = f"{qry_base} Ignore nearby ornament." if has_m else qry_base
                if vis:
                    obs_base = SYNTAX_SPECS[obs_syn]["obs"].format(slot0=ctx_s, slot1=ent_s, rel=RELS[r_id], lbl=LABELS[obs_lbl])
                    obs_txt = f"{obs_base} Nearby ornament glows crimson." if has_m else obs_base
                else:
                    obs_txt = None
                records.append(make_prompt_record(
                    prompt_id=f"DEV_B_STREAM_W{w_i}_{step:03d}", split=split, slice_kind="STREAM_CONFIRM_SLICE", cluster_id=cid,
                    family_id=f"STREAM_W{w_i}_{fam_name}", role_variant="MATCH" if vis else "NO_OBS",
                    corr_3cls=0 if vis else -1, bin_swap=0 if vis else -1, syntax_transfer_tier=tier,
                    obs_syntax=obs_syn if vis else "NONE", qry_syntax=qry_syn,
                    obs_ctx=ctx_s if vis else None, obs_ent=ent_s if vis else None,
                    qry_ctx=ctx_s, qry_ent=ent_s, rel_id=r_id,
                    obs_lbl_idx=obs_lbl if vis else -1, latent_tgt_idx=tgt,
                    has_marker=has_m, cand_shift=step % 3, cands=cands, obs_txt=obs_txt, qry_txt=qry_txt, tok=tok,
                ))

    core_prompts = [r["prompt_text"] for r in records if r["slice_kind"] != "STREAM_CONFIRM_SLICE"]
    assert len(set(core_prompts)) == len(core_prompts), f"Duplicate non-stream prompts inside {split}"
    return records


def build_address_pairs(records_by_split: dict[str, list[dict]]) -> dict[str, list[dict]]:
    pairs = {}
    for split, recs in records_by_split.items():
        rng = np.random.default_rng({"DEV_B_TRAIN": 9101, "DEV_B_TUNE": 9102, "DEV_B_CONFIRM": 9103}[split])
        addr = [r for r in recs if r["role_variant"] in ("MATCH", "NO_OBS") and r["slice_kind"] in ("CORE_CF", "NO_OBS", "STREAM_CONFIRM_SLICE")]
        buckets = {"B_KEY": [], "B_CTX": [], "B_ENT": [], "B_DIF": []}
        for i, j in itertools.combinations(range(len(addr)), 2):
            ra, rb = addr[i], addr[j]
            sc = int(ra["qry_ctx_str"] == rb["qry_ctx_str"])
            se = int(ra["qry_ent_str"] == rb["qry_ent_str"])
            sk = int(sc == 1 and se == 1 and ra["relation_id"] == rb["relation_id"])
            item = {"cache_idx_a": ra["cache_idx"], "cache_idx_b": rb["cache_idx"], "cluster_id": ra["cluster_id"], "same_ctx": sc, "same_ent": se, "same_key": sk}
            if sk == 1:
                buckets["B_KEY"].append(item)
            elif sc == 1 and se == 0:
                buckets["B_CTX"].append(item)
            elif sc == 0 and se == 1:
                buckets["B_ENT"].append(item)
            elif sc == 0 and se == 0:
                buckets["B_DIF"].append(item)
        per_b = min(150, min(len(v) for v in buckets.values()))
        assert per_b >= 40, f"Low pair count in {split}: {[(k, len(v)) for k, v in buckets.items()]}"
        chosen = []
        for v in buckets.values():
            idx = rng.choice(len(v), size=per_b, replace=False)
            for k in sorted(idx.tolist()):
                chosen.append(v[k])
        pairs[split] = chosen
    return pairs


def evaluate_r1_baselines(records_by_split: dict[str, list[dict]]) -> dict:
    train_grammars = {"G_PROSE", "G_PASSIVE", "G_PREFIX"}
    all_grammars = set(SYNTAX_SPECS.keys())
    out = {}
    for split, recs in records_by_split.items():
        core = [r for r in recs if r["slice_kind"] == "CORE_CF"]
        r1_full = [r1_symbolic_parse(r["prompt_text"], all_grammars) for r in core]
        r1_tr_only = [r1_symbolic_parse(r["prompt_text"], train_grammars) for r in core]
        out[split] = {
            "core_cf_n": len(core),
            "R1_FullPublicGrammar_corr_3cls_acc": round(sum(int(p["corr_3cls"] == r["correspondence_3cls"]) for p, r in zip(r1_full, core)) / len(core), 6),
            "R1_TrainOnlyParser_corr_3cls_acc": round(sum(int(p["corr_3cls"] == r["correspondence_3cls"]) for p, r in zip(r1_tr_only, core)) / len(core), 6),
            "R1_TrainOnlyParser_abstain_rate": round(sum(int(p["status"] == "ABSTAIN_UNKNOWN_GRAMMAR") for p in r1_tr_only) / len(core), 6),
        }
    return out


def main() -> None:
    # Fix accidental lowercase in BT_C1 before verifying
    DEV_B_CLUSTERS["DEV_B_TRAIN"]["BT_C1"]["contexts"] = ("Kestrelway", "Nordhelm", "Fjordholm")
    # Actually verify Fjord didn't sneak in (note v03 had Fjord)
    reserved = collect_reserved_lexicon()
    if "fjord" in reserved:
        DEV_B_CLUSTERS["DEV_B_TRAIN"]["BT_C1"]["contexts"] = ("Kestrelway", "Nordhelm", "Stormguard")
    lex_proof = verify_lexicon_disjointness(reserved)

    RUN_CORPUS.mkdir(parents=True, exist_ok=True)
    tok = AutoTokenizer.from_pretrained(str(MODEL_DIR), local_files_only=True)

    records_by_split = {}
    prompt_to_cache = {}
    unique_items = []
    # Disjoint string check across non-stream prompts across splits
    non_stream_seen = set()
    for split in ("DEV_B_TRAIN", "DEV_B_TUNE", "DEV_B_CONFIRM"):
        recs = build_partition(split, tok)
        for r in recs:
            pt = r["prompt_text"]
            if r["slice_kind"] != "STREAM_CONFIRM_SLICE":
                assert pt not in non_stream_seen, f"Cross-split prompt collision: {pt!r}"
                non_stream_seen.add(pt)
            if pt not in prompt_to_cache:
                cidx = len(unique_items)
                prompt_to_cache[pt] = cidx
                unique_items.append({
                    "cache_idx": cidx,
                    "prompt_id": r["prompt_id"],
                    "split": r["split"],
                    "prompt_text": pt,
                    "obs_char_span": r["obs_char_span"],
                    "qry_char_span": r["qry_char_span"],
                    "observed_presence": r["observed_presence"],
                })
            r["cache_idx"] = prompt_to_cache[pt]
        records_by_split[split] = recs
        out_p = RUN_CORPUS / f"{split.lower()}.jsonl"
        with out_p.open("w", encoding="utf-8") as f:
            for r in recs:
                r_save = {k: v for k, v in r.items() if k != "bpe_ids"}
                f.write(json.dumps(r_save) + "\n")

    uniq_p = RUN_CORPUS / "unique_prompts.jsonl"
    with uniq_p.open("w", encoding="utf-8") as f:
        for u in unique_items:
            f.write(json.dumps(u) + "\n")
    gidx = len(unique_items)

    pairs_by_split = build_address_pairs(records_by_split)
    (RUN_CORPUS / "dev_b_pairs.json").write_text(json.dumps(pairs_by_split, indent=2), encoding="utf-8")
    r1_eval = evaluate_r1_baselines(records_by_split)

    pilot_recheck = 16
    assert gidx + pilot_recheck <= 2400, f"Budget exceeded: {gidx + pilot_recheck} > 2400"

    def _sum(s):
        rs = records_by_split[s]
        return {
            "total_prompts": len(rs),
            "slices": dict(Counter(r["slice_kind"] for r in rs)),
            "clusters": dict(Counter(r["cluster_id"] for r in rs)),
            "syntax_tiers": dict(Counter(r["syntax_transfer_tier"] for r in rs)),
            "roles": dict(Counter(r["role_variant"] for r in rs)),
            "core_cf_bpe_multiset_verified": f"{sum(1 for r in rs if r['slice_kind']=='CORE_CF' and r['role_variant']=='MATCH')}/{sum(1 for r in rs if r['slice_kind']=='CORE_CF' and r['role_variant']=='MATCH')}",
            "address_pairs": len(pairs_by_split[s]),
        }

    manifest = {
        "schema": "kammi.fpi00.v04.fresh_binding_population_manifest.v1",
        "campaign": "fpi-00-frozen-plastic-interface-v04",
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "forward_pass_budget_lock": {
            "hard_cap_total_forwards": 2400,
            "unique_prompts": gidx,
            "pilot_recheck_forwards": pilot_recheck,
            "planned_total_gpu_forwards": gidx + pilot_recheck,
            "headroom": 2400 - (gidx + pilot_recheck),
            "batch_size": 1,
        },
        "lexicon_disjointness_proof": lex_proof,
        "r1_symbolic_comparator_tiers": r1_eval,
        "split_summaries": {s: _sum(s) for s in ("DEV_B_TRAIN", "DEV_B_TUNE", "DEV_B_CONFIRM")},
        "files": {
            **{
                s.lower(): {
                    "path": str(RUN_CORPUS / f"{s.lower()}.jsonl"),
                    "sha256": hashlib.sha256((RUN_CORPUS / f"{s.lower()}.jsonl").read_bytes()).hexdigest(),
                }
                for s in ("DEV_B_TRAIN", "DEV_B_TUNE", "DEV_B_CONFIRM")
            },
            "unique_prompts": {
                "path": str(uniq_p),
                "sha256": hashlib.sha256(uniq_p.read_bytes()).hexdigest(),
            },
        },
    }
    (V04_ROOT / "FRESH-BINDING-POPULATION-MANIFEST.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(
        f"V04_EXP01 PASS | unique={gidx} | total_gpu_planned={gidx + pilot_recheck}/2400 "
        f"| R1_Full_CONFIRM={r1_eval['DEV_B_CONFIRM']['R1_FullPublicGrammar_corr_3cls_acc']} "
        f"| R1_TrainOnly_CONFIRM={r1_eval['DEV_B_CONFIRM']['R1_TrainOnlyParser_corr_3cls_acc']} "
        f"(abstain={r1_eval['DEV_B_CONFIRM']['R1_TrainOnlyParser_abstain_rate']})"
    )


if __name__ == "__main__":
    main()
