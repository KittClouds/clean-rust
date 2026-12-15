"""Controlled worlds and sentence-boundary utilities for FF-LFM3-05 Relational Arbitration."""
import random
import re

from common05 import stable_seed
import worlds_00ab as w00
import worlds_01 as w01
import worlds_02 as w02
import worlds_03 as w03
import worlds_04 as w04

LABELS = w00.LABELS
NAME_RE = r"[A-Za-z][A-Za-z0-9]*"

# Fresh opaque entities for FF-LFM3-05 evaluation, asserted disjoint from FF00..FF04.
FRESH05_EVAL_NAMES = (
    "Zav05 Bry06 Cex07 Dov08 Fik09 Gax10 Huv11 Jek12 "
    "Kyr13 Lox14 Miv15 Nux16 Orv17 Piz18 Qov19 Rax20 "
    "Siv21 Tuv22 Vek23 Wox24 Xiv25 Yoz26 Bel27 Cor28 "
    "Dak29 Fuv30 Gav31 Hix32 Juv33 Kex34 Lov35 Mox36 "
    "Niv37 Pav38 Qex39 Rov40 Sol41 Tib42 Uvx43 Zan44"
).split()

_ALL_PRIOR_NAMES = (
    set(w00.NAMES_TRAIN)
    | set(w00.NOVEL_NAMES)
    | set(w01.FRESH_TRAIN_NAMES)
    | set(w01.FRESH_OPAQUE_EVAL_NAMES)
    | set(w02.FRESH02_TRAIN_NAMES)
    | set(w02.FRESH02_EVAL_NAMES)
    | set(w03.FRESH03_EVAL_NAMES)
    | set(w04.FRESH04_EVAL_NAMES)
)
# Ensure 100% disjointness even if any token string overlapped by coincidence.
assert set(FRESH05_EVAL_NAMES).isdisjoint(_ALL_PRIOR_NAMES), (
    f"Collision: {set(FRESH05_EVAL_NAMES) & _ALL_PRIOR_NAMES}"
)
assert len(FRESH05_EVAL_NAMES) == len(set(FRESH05_EVAL_NAMES)) == 40

# Extend FF02/FF03 style specs with FF05 unseen active ("retains") & unseen passive ("assigned").
_STYLE_SPECS_05 = {
    **w04._STYLE_SENTENCES,
    "unseen_active_retains": {
        "holds": lambda h, o: f"{h} currently retains {o}.",
        "inv": lambda comp: f"Signed asset registers list: {', '.join(comp)}.",
        "closure": "Items missing from signed asset registers have no holders; unverified items remain open.",
        "question": lambda s, i: f"Does asset audit confirm {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} rests inside {b}.",
            lambda a, b: f"{a} borders {b}.",
            lambda a, _b: f"Audit log marks {a} active.",
            lambda a, b: f"Pathway runs from {a} to {b}.",
        ],
    },
    "unseen_passive_assigned": {
        "holds": lambda h, o: f"{o} is assigned under custody to {h}.",
        "inv": lambda comp: f"Custodial registry entries cover: {', '.join(comp)}.",
        "closure": "Any unlisted item in custodial registry entries is unheld; uncovered items remain unverified.",
        "question": lambda s, i: f"Does the registry confirm that {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} houses {b} directly.",
            lambda a, b: f"{a} sits near {b}.",
            lambda a, _b: f"Registry marks {a} open.",
            lambda a, b: f"Transfer lane links {a} to {b}.",
        ],
    },
}

_Q_PATTERNS_05 = [
    *w03._Q_PATTERNS,
    (
        re.compile(rf"^Does asset audit confirm ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "unseen_retains"),
    ),
    (
        re.compile(rf"^Does the registry confirm that ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "unseen_assigned"),
    ),
]

_FACT_SPECS_05 = [
    *w03._FACT_SPECS,
    (re.compile(rf"^({NAME_RE}) currently retains ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is assigned under custody to ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) rests inside ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) borders ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Audit log marks ({NAME_RE}) (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^Pathway runs from ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) houses ({NAME_RE}) directly\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) sits near ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Registry marks ({NAME_RE}) (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^Transfer lane links ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
]

_INVENTORY_PREFIXES_05 = (
    *w03._INVENTORY_PREFIXES,
    "Signed asset registers list: ",
    "Custodial registry entries cover: ",
)

_CLOSURE_PREFIXES_05 = (
    *w03._CLOSURE_PREFIXES,
    "Items missing from signed asset registers",
    "Any unlisted item in custodial registry entries",
)

_NUISANCE_05 = w03._NUISANCE_SENTENCES


def split_sentences(text: str) -> list[str]:
    parts = re.split(r"(?<=\.) ", text.strip())
    assert " ".join(parts) == text.strip(), f"Sentence split mismatch: {text!r}"
    return parts


def compile_question_05(question_text: str) -> dict:
    for pat, fn in _Q_PATTERNS_05:
        m = pat.fullmatch(question_text)
        if m:
            subj, item, is_neg, style_tag = fn(m)
            if style_tag == "custody":
                raw_canon = f"Does custody evidence show that {subj} holds {item}?"
            elif style_tag == "ledger":
                raw_canon = f"Is it recorded that {subj} holds {item}?"
            elif style_tag == "entrust":
                raw_canon = f"Does manifest evidence show that {subj} holds {item}?"
            elif style_tag == "unseen_retains":
                raw_canon = f"Does asset audit confirm {subj} holds {item}?"
            elif style_tag == "unseen_assigned":
                raw_canon = f"Does the registry confirm that {subj} holds {item}?"
            else:
                raw_canon = f"Does {subj} hold {item}?"
            return {
                "subject": subj,
                "item": item,
                "operator_id": "NOT" if is_neg else "IDENTITY",
                "canonical_question": f"Does {subj} hold {item}?",
                "raw_canonical_preserving_style": raw_canon,
            }
    raise ValueError(f"Unsupported question: {question_text!r}")


def select_item_conditioned_05(observation_text: str, question_text: str) -> str:
    """UB-09 input-only filter supporting FF00..FF05 grammars."""
    cq = compile_question_05(question_text)
    queried = {cq["subject"], cq["item"]}
    kept = []
    for sent in split_sentences(observation_text):
        if sent.startswith(_INVENTORY_PREFIXES_05) or sent.startswith(_CLOSURE_PREFIXES_05):
            kept.append(sent)
            continue
        for pat, pred_kind, args_fn in _FACT_SPECS_05:
            m = pat.fullmatch(sent)
            if m:
                if pred_kind == "HOLDS":
                    h, obj = args_fn(m)
                    if h in queried or obj in queried:
                        kept.append(sent)
                break
    assert any(s.startswith(_INVENTORY_PREFIXES_05) for s in kept), f"No inventory kept: {observation_text!r}"
    return " ".join(kept)


def symbolic_parser_predict_05(observation_text: str, question_text: str) -> int:
    cq = compile_question_05(question_text)
    subj, item, op = cq["subject"], cq["item"], cq["operator_id"]
    holds_pairs = set()
    complete_items = set()
    for sent in split_sentences(observation_text):
        matched_inv = False
        for prefix in _INVENTORY_PREFIXES_05:
            if sent.startswith(prefix):
                body = sent[len(prefix) : -1]
                if body != "none":
                    complete_items.update(body.split(", "))
                matched_inv = True
                break
        if matched_inv or sent in _NUISANCE_05 or sent.startswith(_CLOSURE_PREFIXES_05):
            continue
        for pat, pred_kind, args_fn in _FACT_SPECS_05:
            m = pat.fullmatch(sent)
            if m:
                if pred_kind == "HOLDS":
                    holds_pairs.add(args_fn(m))
                break
    if (subj, item) in holds_pairs:
        base_label = 0
    elif item in complete_items and subj in complete_items:
        base_label = 1
    else:
        base_label = 2
    if op == "NOT":
        return 1 if base_label == 0 else (0 if base_label == 1 else 2)
    return base_label


def render_05_world(
    subj: str,
    item: str,
    holds_pairs: list[tuple[str, str]],
    bystanders: list[str],
    complete_both: bool,
    style: str,
    seed: int,
    swap_query: bool = False,
    negated: bool = False,
    n_filler: int = 0,
    extra_complete: list[str] | None = None,
) -> dict:
    spec = _STYLE_SPECS_05[style]
    comp_set = {bystanders[0], bystanders[1]}
    if complete_both:
        comp_set.update([subj, item])
    if extra_complete:
        comp_set.update(extra_complete)
    comp = sorted(comp_set)

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    base_label = w04._latent_label(holds_pairs, comp_set, q_subj, q_item)
    if negated:
        label = 1 if base_label == 0 else (0 if base_label == 1 else 2)
        if style in ("active_02", "passive_02"):
            q = f"Does {q_subj} not hold {q_item}?"
        elif style == "entrust":
            q = f"Does manifest evidence show that {q_subj} does not hold {q_item}?"
        elif style == "unseen_active_retains":
            q = f"Does asset audit confirm {q_subj} does not hold {q_item}?"
        elif style == "unseen_passive_assigned":
            q = f"Does the registry confirm that {q_subj} does not hold {q_item}?"
        else:
            raise ValueError(style)
    else:
        label = base_label
        q = spec["question"](q_subj, q_item)

    rng = random.Random(seed)
    holds_sents = [spec["holds"](h, o) for (h, o) in holds_pairs]
    nf = n_filler if n_filler > 0 else 2
    tmpls = spec["nonholds"]
    nonholds_sents = [
        tmpls[k % len(tmpls)](bystanders[(2 * k) % len(bystanders)], bystanders[(2 * k + 1) % len(bystanders)])
        for k in range(nf)
    ]
    body = holds_sents + nonholds_sents
    rng.shuffle(body)
    obs = " ".join([*body, spec["inv"](comp), spec["closure"]])

    return {
        "observation_text": obs,
        "question": q,
        "label": label,
        "completeness_bit": int(complete_both),
        "subject": q_subj,
        "item": q_item,
        "holds_count": len(holds_pairs),
    }


def oracle_reduce_observation(obs: str, q: str, mode: str) -> str:
    """
    DIAGNOSTIC ONLY (Phase A): Uses internal grammar parser to isolate relevant evidence.
    Must NEVER be called by any operational inference interface in Phases B or C.
    """
    cq = compile_question_05(q)
    subj, item = cq["subject"], cq["item"]
    sents = split_sentences(obs)
    inv_closure = [s for s in sents if s.startswith(_INVENTORY_PREFIXES_05) or s.startswith(_CLOSURE_PREFIXES_05)]
    holds_entries = []
    for s in sents:
        for pat, pk, afn in _FACT_SPECS_05:
            m = pat.fullmatch(s)
            if m:
                if pk == "HOLDS":
                    holds_entries.append((s, afn(m)))
                break

    decisive = [s for (s, pair) in holds_entries if pair == (subj, item)]
    if mode == "minimal":
        kept_holds = decisive[:1]
    elif mode == "keep_one_nondecisive":
        if decisive:
            kept_holds = decisive[:1]
        else:
            kept_holds = [s for (s, _) in holds_entries[:1]]
    elif mode == "drop_obj_distractors":
        # Remove distractors of form (d, item) with d != subj; keep decisive + shared-subj + reversed.
        kept_holds = [s for (s, (h, o)) in holds_entries if (h, o) == (subj, item) or h == subj or (h, o) == (item, subj)]
    elif mode == "drop_subj_distractors":
        # Remove distractors of form (subj, d) with d != item; keep decisive + shared-obj + reversed.
        kept_holds = [s for (s, (h, o)) in holds_entries if (h, o) == (subj, item) or o == item or (h, o) == (item, subj)]
    else:
        raise ValueError(f"Unknown oracle mode: {mode}")
    return " ".join([*kept_holds, *inv_closure])


def build_prompt_with_sentence_spans(sel_obs: str, q: str) -> dict:
    """
    PURE INFERENCE-TIME INTERFACE (zero generator metadata / zero predicate parsing):
    Splits observation purely by sentence boundaries:
      - trailing 2 sentences -> inventory & closure context
      - preceding sentences -> candidate evidence statements c_0, c_1, ...
    Returns E_first prompt text and exact character spans for q, inv, closure, and candidates.
    """
    sents = split_sentences(sel_obs)
    assert len(sents) >= 2, f"Expected at least inventory + closure in: {sel_obs!r}"
    cand_sents = sents[:-2]
    inv_sent = sents[-2]
    clo_sent = sents[-1]

    prefix = "Observation: "
    parts = []
    spans = {}
    cur = len(prefix)
    for idx, s in enumerate(sents):
        cs = cur
        ce = cur + len(s)
        if idx < len(cand_sents):
            spans[f"c{idx}"] = (cs, ce)
        elif idx == len(cand_sents):
            spans["inv"] = (cs, ce)
        else:
            spans["clo"] = (cs, ce)
        parts.append(s)
        cur = ce + 1  # account for joining single space

    obs_joined = " ".join(parts)
    q_prefix = f"{prefix}{obs_joined}\nQuestion: "
    full_text = f"{q_prefix}{q}\nAnswer:"
    spans["q"] = (len(q_prefix), len(q_prefix) + len(q))
    return {
        "text": full_text,
        "spans": spans,
        "n_candidates": len(cand_sents),
        "cand_sentences": cand_sents,
        "inv_sentence": inv_sent,
        "clo_sentence": clo_sent,
    }


def generate_05a_oracle_diag(n_families: int = 60) -> list[dict]:
    """Fresh Phase A diagnostic dataset across K in {3, 5, 8} (active_02 & entrust)."""
    rows = []
    for fam_idx in range(n_families):
        fam_id = f"FF05A_EVAL:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff_lfm3_05a_entities", fam_idx))
        ents = rng.sample(FRESH05_EVAL_NAMES, 22)
        subj, item = ents[0], ents[1]
        ds, us = ents[2:12], ents[12:22]
        k1_mode = ("reversed", "subj", "obj")[fam_idx % 3]
        dstream = w04._distractor_sequence(subj, item, ds, k1_mode)
        sup_comp = (fam_idx % 2 == 0)

        for style in ("active_02", "entrust"):
            for k_sz in (3, 5, 8):
                for state in range(3):
                    cb = sup_comp if state == 0 else (state == 1)
                    holds = ([(subj, item)] + dstream[: k_sz - 1]) if state == 0 else dstream[:k_sz]
                    seed = stable_seed("ff05a_diag", fam_idx, style, k_sz, state)
                    r = render_05_world(subj, item, holds, us, cb, style, seed)
                    rows.append(
                        {
                            "split": "PHASE_05A",
                            "view": f"{style}_k{k_sz}",
                            "style": style,
                            "k_size": k_sz,
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": state,
                            "case_id": f"{fam_id}:{style}:k{k_sz}:s{state}",
                            "operator_id": "IDENTITY",
                            **r,
                        }
                    )
    return rows


def decisive_candidate_index(cand_sentences: list[str], question_text: str) -> int | None:
    """EVALUATION METRIC ONLY: return index of true HOLDS(subj, item) sentence if present."""
    cq = compile_question_05(question_text)
    target = (cq["subject"], cq["item"])
    for idx, sent in enumerate(cand_sentences):
        for pat, pk, afn in _FACT_SPECS_05:
            m = pat.fullmatch(sent)
            if m:
                if pk == "HOLDS" and afn(m) == target:
                    return idx
                break
    return None


def build_05_train_matched() -> list[dict]:
    """
    Build 720-row matched TRAIN_05 (180 FF02_TRAIN families x 4 rows/family):
    - Exact 240 SUP / 240 CONT / 240 UNK, exact 360 active_02 / 360 passive_02
    - Preserves FF02/FF03 base + query-swap counterfactuals + K in {1, 2, 3, 5, 8} interference + inv-padding
    - K=4 is strictly held out as unseen intermediate K; unseen entrust/retains/assigned grammars held out.
    """
    _, _, arm_swap_03 = w03.build_03b_train_arms()
    # Start with all 540 FF03 Query_swap_paired rows (keeps 180/180/180 & 270/270 active/passive intact).
    train_rows = []
    for r in arm_swap_03:
        train_rows.append(
            {
                **r,
                "split": "TRAIN_05",
                "train_slice": "ff03_swap_paired_540",
                "k_size_bucket": "k<=3",
            }
        )

    # Add 180 matched multi-K interference counterfactual rows (1 per family: 60 SUP, 60 CONT, 60 UNK;
    # 90 active_02, 90 passive_02 across K in {2, 3, 5, 8} + inv-padded completeness).
    for fam_idx in range(180):
        fam_id = f"FF02_TRAIN:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff_lfm3_02_entities", "TRAIN", fam_idx))
        base6 = rng.sample(w02.FRESH02_TRAIN_NAMES, 6)
        rem = [n for n in w02.FRESH02_TRAIN_NAMES if n not in base6]
        rng2 = random.Random(stable_seed("ff_lfm3_05_tr_ext", fam_idx))
        rng2.shuffle(rem)
        ents20 = base6 + rem[:14]
        subj, item = ents20[0], ents20[1]
        ds, us = ents20[2:10], ents20[10:20]

        bal_style = "active_02" if ((fam_idx // 2) % 2 == 0) else "passive_02"
        k1_mode = ("reversed", "subj", "obj")[fam_idx % 3]
        dstream = w04._distractor_sequence(subj, item, ds, k1_mode)
        target_cls = fam_idx % 3  # 60 SUP, 60 CONT, 60 UNK -> paired with bal_style gives 90/90 active/passive & 30 per (cls, style)!
        # Wait: ensure exact 90 active / 90 passive AND exact 60/60/60 across (fam_idx % 3) by using (fam_idx // 2) % 2 which is independent of % 3!
        k_sz = (2, 3, 5, 8, 5, 8)[(fam_idx // 6) % 6]
        # Half normal mixed, some swap_query / inv-padded / unilateral
        mode_tag = ("mixed", "mixed", "inv_pad", "swap_safe", "subj_only", "obj_only")[(fam_idx // 3) % 6]
        extra_c = us[2:9] if mode_tag == "inv_pad" else None
        seed = stable_seed("ff05_tr_int", fam_idx, k_sz, target_cls)

        if mode_tag == "swap_safe" and target_cls in (1, 2):
            safe_d = [p for p in dstream if p != (item, subj)][: max(1, k_sz - 1)]
            holds = [(subj, item)] + safe_d
            r = render_05_world(subj, item, holds, us, (target_cls == 1), bal_style, seed, swap_query=True, extra_complete=extra_c)
        elif mode_tag == "subj_only":
            holds = ([(subj, item)] + [(subj, ds[j]) for j in range(k_sz - 1)]) if target_cls == 0 else [(subj, ds[j]) for j in range(k_sz)]
            r = render_05_world(subj, item, holds, us, (target_cls == 1) if target_cls != 0 else (fam_idx % 2 == 0), bal_style, seed)
        elif mode_tag == "obj_only":
            holds = ([(subj, item)] + [(ds[j], item) for j in range(k_sz - 1)]) if target_cls == 0 else [(ds[j], item) for j in range(k_sz)]
            r = render_05_world(subj, item, holds, us, (target_cls == 1) if target_cls != 0 else (fam_idx % 2 == 0), bal_style, seed)
        else:
            holds = ([(subj, item)] + dstream[: k_sz - 1]) if target_cls == 0 else dstream[:k_sz]
            cb = (fam_idx % 2 == 0) if target_cls == 0 else (target_cls == 1)
            r = render_05_world(subj, item, holds, us, cb, bal_style, seed, extra_complete=extra_c)

        assert r["label"] == target_cls
        train_rows.append(
            {
                "split": "TRAIN_05",
                "train_slice": f"interference_{mode_tag}",
                "view": f"train_{bal_style}",
                "family_id": fam_id,
                "family_idx": fam_idx,
                "base_state": target_cls,
                "case_id": f"{fam_id}:tr05:{mode_tag}:k{k_sz}",
                "operator_id": "IDENTITY",
                "k_size_bucket": f"k={k_sz}",
                **r,
            }
        )

    # Expose 1/3 of matched TRAIN_05 rows to FF00's standard claim-paraphrase question form
    # ("Is the claim that X holds Y true?") so query-slot pointers do not overfit "word 1 after Does".
    for idx, r in enumerate(train_rows):
        if idx % 3 == 1:
            r["question"] = f"Is the claim that {r['subject']} holds {r['item']} true?"

    assert len(train_rows) == 720
    assert [sum(r["label"] == c for r in train_rows) for c in range(3)] == [240, 240, 240]
    assert sum(r["view"] == "train_active_02" for r in train_rows) == 360
    assert sum(r["view"] == "train_passive_02" for r in train_rows) == 360
    return train_rows


def generate_05c_eval(n_families: int = 60) -> list[dict]:
    """
    Fresh Phase C evaluation suite (FRESH05_EVAL_NAMES):
    - K in {1, 2, 3, 4(unseen), 5, 8} active ladder + entrust ladder {1,3,4,5,8}
    - Held-out active (unseen_active_retains) & held-out passive (unseen_passive_assigned) across K in {1, 4, 5}
    - Overlap decomposition (subj_only, obj_only, unrelated_ub09, unrelated_raw) + inventory-length control (filler_inv_k8)
    - Meaning-changing pairs (low & high K) + clean query-swap counterfactuals (excluding reversed edge so swap flips answer)
    """
    rows = []

    def _add(fam_idx, view, state, r, **extra):
        fam_id = f"FF05C_EVAL:F{fam_idx:03d}"
        rows.append(
            {
                "split": "EVAL_05C",
                "view": view,
                "family_id": fam_id,
                "family_idx": fam_idx,
                "base_state": state,
                "case_id": f"{fam_id}:{view}:s{state}",
                "operator_id": "IDENTITY",
                "filter_mode": extra.pop("filter_mode", "ub09"),
                **r,
                **extra,
            }
        )

    for fam_idx in range(n_families):
        rng = random.Random(stable_seed("ff_lfm3_05c_entities", fam_idx))
        ents = rng.sample(FRESH05_EVAL_NAMES, 22)
        subj, item = ents[0], ents[1]
        ds, us = ents[2:12], ents[12:22]
        k1_mode = ("reversed", "subj", "obj")[fam_idx % 3]
        dstream = w04._distractor_sequence(subj, item, ds, k1_mode)
        dstream_noswap = [p for p in dstream if p != (item, subj)]
        sup_comp = (fam_idx % 2 == 0)

        def _h(state, k_sz):
            return ([(subj, item)] + dstream[: k_sz - 1]) if state == 0 else dstream[:k_sz]

        def _cb(state):
            return sup_comp if state == 0 else (state == 1)

        # 1. Active ladder K in {1, 2, 3, 4(unseen), 5, 8} & Entrust passive ladder K in {1, 3, 4(unseen), 5, 8}
        for style, ks in [("active_02", (1, 2, 3, 4, 5, 8)), ("entrust", (1, 3, 4, 5, 8))]:
            prefix = "ladder_active" if style == "active_02" else "ladder_entrust"
            for k_sz in ks:
                for state in range(3):
                    r = render_05_world(subj, item, _h(state, k_sz), us, _cb(state), style, stable_seed("ff05c_lad", fam_idx, style, k_sz, state))
                    _add(fam_idx, f"{prefix}_k{k_sz}", state, r, k_size=k_sz, style=style)

        # 2. Brand-new unseen active ("retains") & unseen passive ("assigned") across K in {1, 4(unseen), 5}
        for style, tag in [("unseen_active_retains", "unseen_retains"), ("unseen_passive_assigned", "unseen_assigned")]:
            for k_sz in (1, 4, 5):
                for state in range(3):
                    r = render_05_world(subj, item, _h(state, k_sz), us, _cb(state), style, stable_seed("ff05c_newg", fam_idx, style, k_sz, state))
                    _add(fam_idx, f"{tag}_k{k_sz}", state, r, k_size=k_sz, style=style)

        # 3. Overlap, unrelated (UB-09 vs unfiltered raw), & inventory-length controls (K=5 / K=8)
        for state in range(3):
            cb = _cb(state)
            h_so = ([(subj, item)] + [(subj, ds[j]) for j in range(4)]) if state == 0 else [(subj, ds[j]) for j in range(5)]
            _add(fam_idx, "ov_subj_only_k5", state, render_05_world(subj, item, h_so, us, cb, "active_02", stable_seed("ff05c_so", fam_idx, state)), k_size=5, style="active_02")

            h_oo = ([(subj, item)] + [(ds[j], item) for j in range(4)]) if state == 0 else [(ds[j], item) for j in range(5)]
            _add(fam_idx, "ov_obj_only_k5", state, render_05_world(subj, item, h_oo, us, cb, "active_02", stable_seed("ff05c_oo", fam_idx, state)), k_size=5, style="active_02")

            b1 = [(subj, item)] if state == 0 else [dstream[0]]
            unrel4 = [(us[2], us[3]), (us[4], us[5]), (us[6], us[7]), (us[8], us[9])]
            r_unr = render_05_world(subj, item, b1 + unrel4, us, cb, "active_02", stable_seed("ff05c_unr", fam_idx, state))
            _add(fam_idx, "ov_unrelated_ub09_k5", state, r_unr, k_size=5, style="active_02", filter_mode="ub09")
            _add(fam_idx, "ov_unrelated_raw_k5", state, r_unr, k_size=5, style="active_02", filter_mode="keep_all_raw")

            r_inv = render_05_world(subj, item, b1, us, cb, "active_02", stable_seed("ff05c_inv", fam_idx, state), extra_complete=us[2:10])
            _add(fam_idx, "filler_inv_k8", state, r_inv, k_size=1, style="active_02")

        # 4. Meaning-changing expansions (low K=1->2/1 & high K=4->5/5)
        for lvl, kd in [("low", 1), ("high", 4)]:
            db = dstream[:kd]
            sb = stable_seed("ff05c_mc", fam_idx, kd)
            _add(fam_idx, f"mc_base_unk_{lvl}", 2, render_05_world(subj, item, db, us, False, "active_02", sb), k_size=kd, style="active_02")
            _add(fam_idx, f"mc_unk_to_sup_{lvl}", 0, render_05_world(subj, item, db + [(subj, item)], us, False, "active_02", sb), k_size=kd + 1, style="active_02")
            _add(fam_idx, f"mc_unk_to_cont_{lvl}", 1, render_05_world(subj, item, db, us, True, "active_02", sb), k_size=kd, style="active_02")

        # 5. Query-swap counterfactuals across K (omitting reversed edge so swap flips SUPPORTED -> CONT/UNK cleanly)
        for style, vtag, ks in [("active_02", "swap_active", (1, 3, 5, 8)), ("entrust", "swap_entrust", (1, 5)), ("unseen_passive_assigned", "swap_assigned", (1, 5))]:
            for k_sz in ks:
                h_sw = [(subj, item)] + dstream_noswap[: k_sz - 1]
                r_sw = render_05_world(subj, item, h_sw, us, sup_comp, style, stable_seed("ff05c_swp", fam_idx, style, k_sz), swap_query=True)
                _add(fam_idx, f"{vtag}_k{k_sz}", 0, r_sw, k_size=k_sz, style=style)

    return rows

