"""Fresh FF-LFM3-03 worlds: 03B counterfactual query-swap teaching & 03C unseen entrust-passive + swap evaluation."""
import random
import re

from common03 import stable_seed
import worlds_00ab as w00
import worlds_01 as w01
import worlds_02 as w02

LABELS = w00.LABELS

FRESH03_EVAL_NAMES = (
    "Arv19 Bel28 Cly37 Dov46 Erk55 Fyn64 Gax73 Hoz82 Ipk91 Jom14 "
    "Kuv23 Lix32 Moz41 Nyb59 Orp68 Pex77 Qir86 Ruz95 Syt16 Tuv25 "
    "Uwx34 Vyn43 Woz52 Xep61 Yir79 Zom88 Bru13 Cak22 Del31 Fom49 "
    "Gup58 Hiv67 Jek76 Luv85 Mip94 Nor17"
).split()

_ALL_PRIOR_NAMES = (
    set(w00.NAMES_TRAIN)
    | set(w00.NOVEL_NAMES)
    | set(w01.FRESH_TRAIN_NAMES)
    | set(w01.FRESH_OPAQUE_EVAL_NAMES)
    | set(w02.FRESH02_TRAIN_NAMES)
    | set(w02.FRESH02_EVAL_NAMES)
)
assert set(FRESH03_EVAL_NAMES).isdisjoint(_ALL_PRIOR_NAMES)

NAME_RE = r"[A-Za-z][A-Za-z0-9]*"

_Q_PATTERNS = [
    *w02._Q_PATTERNS,
    (
        re.compile(rf"^Does manifest evidence show that ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "entrust"),
    ),
]

_FACT_SPECS = [
    *w02._FACT_SPECS,
    (re.compile(rf"^({NAME_RE}) is entrusted to ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) sits at ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) encloses ({NAME_RE}) within\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Inspection shows ({NAME_RE}) is (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^Access leads from ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
]

_NUISANCE_SENTENCES = w02._NUISANCE_SENTENCES | {
    "Manifest verification stamp: courier batch logged.",
}

_INVENTORY_PREFIXES = (
    *w02._INVENTORY_PREFIXES,
    "Certified custody manifests list: ",
)

_CLOSURE_PREFIXES = (
    *w02._CLOSURE_PREFIXES,
    "Unlisted items on certified manifests",
)


def compile_question(question_text: str) -> dict:
    for pat, fn in _Q_PATTERNS:
        m = pat.fullmatch(question_text)
        if m:
            subj, item, is_neg, style_tag = fn(m)
            if style_tag == "custody":
                raw_canon = f"Does custody evidence show that {subj} holds {item}?"
            elif style_tag == "ledger":
                raw_canon = f"Is it recorded that {subj} holds {item}?"
            elif style_tag == "entrust":
                raw_canon = f"Does manifest evidence show that {subj} holds {item}?"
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


def apply_operator(probs, operator_id: str):
    return w00.apply_operator(probs, operator_id)


def _split_sentences(text: str) -> list[str]:
    parts = re.split(r"(?<=\.) ", text.strip())
    assert " ".join(parts) == text.strip(), f"Sentence split mismatch: {text!r}"
    return parts


def select_item_conditioned(observation_text: str, question_text: str) -> str:
    """UB-09 input-only filter keeping HOLDS sentences mentioning queried participants plus closure."""
    cq = compile_question(question_text)
    queried = {cq["subject"], cq["item"]}
    kept = []
    for sent in _split_sentences(observation_text):
        if sent.startswith(_INVENTORY_PREFIXES) or sent.startswith(_CLOSURE_PREFIXES):
            kept.append(sent)
            continue
        for pat, pred_kind, args_fn in _FACT_SPECS:
            m = pat.fullmatch(sent)
            if m:
                if pred_kind == "HOLDS":
                    h, obj = args_fn(m)
                    if h in queried or obj in queried:
                        kept.append(sent)
                break
    assert any(s.startswith(_INVENTORY_PREFIXES) for s in kept), f"No inventory kept in: {observation_text!r}"
    return " ".join(kept)


def symbolic_parser_predict(observation_text: str, question_text: str, allowed_styles: str = "all") -> int:
    if allowed_styles == "train_only_02":
        if "custody evidence" in question_text or "Is it recorded" in question_text or "manifest evidence" in question_text:
            return -1
        if any(
            k in observation_text
            for k in (
                "Audited holder-and-location",
                "Verified possession ledgers",
                "Certified custody manifests",
                "The complete location/holder",
            )
        ):
            return -1
    cq = compile_question(question_text)
    subj, item, op = cq["subject"], cq["item"], cq["operator_id"]
    holds_pairs = set()
    complete_items = set()
    for sent in _split_sentences(observation_text):
        matched_inv = False
        for prefix in _INVENTORY_PREFIXES:
            if sent.startswith(prefix):
                body = sent[len(prefix) : -1]
                if body != "none":
                    complete_items.update(body.split(", "))
                matched_inv = True
                break
        if matched_inv or sent in _NUISANCE_SENTENCES or sent.startswith(_CLOSURE_PREFIXES):
            continue
        for pat, pred_kind, args_fn in _FACT_SPECS:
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


def _render_entrust_world(
    entities: list[str],
    state: int,
    seed: int,
    swap_query: bool = False,
    reversed_premise: bool = False,
    negated: bool = False,
):
    subj, item, e2, e3, e4, e5 = entities
    rng = random.Random(seed)
    complete_both = (seed % 2 == 0) if state == 0 else (state == 1)

    facts = [
        ("AT", e2, e3),
        ("CONTAINS", e4, e5),
        ("STATE", e3, "active"),
    ]
    if (seed // 3) % 2 == 1:
        facts.append(("HOLDS", subj, e2))
        facts.append(("HOLDS", e4, item))

    if state == 0:
        facts.append(("HOLDS", item, subj) if reversed_premise else ("HOLDS", subj, item))
    elif reversed_premise:
        facts.append(("HOLDS", item, subj))

    facts.append(("ROUTE", subj, e2))
    facts.append(("STATE", item, "active"))
    rng.shuffle(facts)

    sent_list = []
    for fact in facts:
        kind = fact[0]
        if kind == "HOLDS":
            sent_list.append(f"{fact[2]} is entrusted to {fact[1]}.")
        elif kind == "AT":
            sent_list.append(f"{fact[1]} sits at {fact[2]}.")
        elif kind == "CONTAINS":
            sent_list.append(f"{fact[1]} encloses {fact[2]} within.")
        elif kind == "STATE":
            sent_list.append(f"Inspection shows {fact[1]} is {fact[2]}.")
        elif kind == "ROUTE":
            sent_list.append(f"Access leads from {fact[1]} to {fact[2]}.")

    sent_list.append("Manifest verification stamp: courier batch logged.")
    rng.shuffle(sent_list)

    comp = sorted([subj, item, e2, e4]) if complete_both else sorted([e2, e4])
    inv = f"Certified custody manifests list: {', '.join(comp)}."
    closure = "Unlisted items on certified manifests have no holders; uncertified items remain unverified."
    obs = " ".join([*sent_list, inv, closure])

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    q = (
        f"Does manifest evidence show that {q_subj} does not hold {q_item}?"
        if negated
        else f"Does manifest evidence show that {q_subj} holds {q_item}?"
    )

    if swap_query or (state == 0 and reversed_premise):
        label = 1 if complete_both else 2
    elif negated:
        label = 1 if state == 0 else (0 if state == 1 else 2)
    else:
        label = state

    return {
        "observation_text": obs,
        "question": q,
        "label": label,
        "completeness_bit": int(complete_both),
        "subject": q_subj,
        "item": q_item,
    }


def _render_train_case(
    ents: list[str],
    state: int,
    seed: int,
    style: str,
    swap_query: bool = False,
    rev_premise: bool = False,
    force_extra_holds: bool | None = None,
):
    if force_extra_holds is not None:
        # Control (seed // 3) % 2 cleanly.
        rem = seed % 6
        base = seed - rem
        bit3 = 3 if force_extra_holds else 0
        seed = base + bit3 + (seed % 2)
    return w02._render_02_world(
        ents,
        state,
        seed,
        style=style,
        swap_query=swap_query,
        reversed_premise=rev_premise,
    )


def build_03b_train_arms():
    """Build three strictly matched 540-row TRAIN sets on the exact same 180 FF02_TRAIN families."""
    _, tr_bal_ref, _ = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)

    def _pick(fam_idx):
        rng = random.Random(stable_seed("ff_lfm3_02_entities", "TRAIN", fam_idx))
        return rng.sample(w02.FRESH02_TRAIN_NAMES, 6)

    # Arm 1: A1_reference (exact 540 rows from FF-LFM3-02 TRAIN_BALANCED: 180/180/180, 270 active / 270 passive).
    arm_a1 = list(tr_bal_ref)

    # Arm 2: UNKNOWN_balanced (exact 540 rows, replacing 30 SUPPORTED + 30 CONTRADICTED with 60 extra UNKNOWN
    # cases containing extra_holds=True and reversed-fact distractors, keeping 270 active / 270 passive, NO paired swaps).
    arm_unk = []
    for fam_idx in range(180):
        fam_id = f"FF02_TRAIN:F{fam_idx:03d}"
        ents = _pick(fam_idx)
        bal_style = "active_02" if ((fam_idx // 2) % 2 == 0) else "passive_02"
        if fam_idx < 150:
            for state in range(3):
                seed = stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, state)
                if state == 0:
                    seed = (seed & ~1) | (fam_idx % 2)
                rev_in_train = (state in (1, 2)) and (fam_idx % 2 == 0)
                r = _render_train_case(ents, state, seed, bal_style, rev_premise=rev_in_train)
                arm_unk.append(
                    {
                        "split": "TRAIN_UNK_BAL",
                        "view": f"train_{bal_style}",
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": state,
                        "case_id": f"{fam_id}:unkbal:{state}",
                        "operator_id": "IDENTITY",
                        **r,
                    }
                )
        else:
            # 30 families -> 3 dense-distractor UNKNOWN cases each (= 90 UNKNOWN, replacing 30 SUP + 30 CONT + 30 UNK).
            for k in range(3):
                seed = stable_seed("ff_lfm3_03_extra_unk", fam_idx, k)
                r = _render_train_case(
                    ents,
                    state=2,
                    seed=seed,
                    style=bal_style,
                    rev_premise=(k % 2 == 0),
                    force_extra_holds=True,
                )
                arm_unk.append(
                    {
                        "split": "TRAIN_UNK_BAL",
                        "view": f"train_{bal_style}",
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": 2,
                        "case_id": f"{fam_id}:unkbal:extra{k}",
                        "operator_id": "IDENTITY",
                        **r,
                    }
                )

    # Arm 3: Query_swap_paired (exact 540 rows, 180/180/180 labels, 270 active / 270 passive):
    # - 120 standard families (360 rows: 120 SUP, 120 CONT, 120 UNK)
    # - 30 answer-changing swap-pair families (90 rows):
    #     same SUPPORTED observation (with extra_holds=True!) queried as Does A hold B? (SUP) AND Does B hold A?
    #     (15 complete -> CONT, 15 partial -> UNK), plus 15 standard CONT and 15 standard UNK to preserve 30/30/30!
    # - 30 answer-preserving swap-pair families (90 rows):
    #     30 standard SUP + 15 pairs (Does A hold B? & Does B hold A? on same CONT obs -> 30 CONT)
    #     + 15 pairs (Does A hold B? & Does B hold A? on same UNK obs -> 30 UNK)!
    arm_swap = []
    for fam_idx in range(180):
        fam_id = f"FF02_TRAIN:F{fam_idx:03d}"
        ents = _pick(fam_idx)
        bal_style = "active_02" if ((fam_idx // 2) % 2 == 0) else "passive_02"

        if fam_idx < 120:
            for state in range(3):
                seed = stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, state)
                if state == 0:
                    seed = (seed & ~1) | (fam_idx % 2)
                rev_in_train = (state in (1, 2)) and (fam_idx % 2 == 0)
                r = _render_train_case(ents, state, seed, bal_style, rev_premise=rev_in_train)
                arm_swap.append(
                    {
                        "split": "TRAIN_SWAP_PAIRED",
                        "view": f"train_{bal_style}",
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": state,
                        "case_id": f"{fam_id}:swappair:{state}",
                        "operator_id": "IDENTITY",
                        **r,
                    }
                )
        elif fam_idx < 150:
            # Answer-changing query swap on exact same SUPPORTED observation (with extra_holds=True).
            local_i = fam_idx - 120
            comp_bit = local_i % 2  # 15 complete -> CONT, 15 partial -> UNK
            seed0 = (stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, 0) & ~1) | comp_bit
            r_sup = _render_train_case(ents, 0, seed0, bal_style, swap_query=False, force_extra_holds=True)
            r_swp = _render_train_case(ents, 0, seed0, bal_style, swap_query=True, force_extra_holds=True)
            assert r_sup["observation_text"] == r_swp["observation_text"]
            arm_swap.append(
                {
                    "split": "TRAIN_SWAP_PAIRED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": 0,
                    "case_id": f"{fam_id}:swappair:chg_sup",
                    "operator_id": "IDENTITY",
                    **r_sup,
                }
            )
            arm_swap.append(
                {
                    "split": "TRAIN_SWAP_PAIRED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": r_swp["label"],
                    "case_id": f"{fam_id}:swappair:chg_swp",
                    "operator_id": "IDENTITY",
                    **r_swp,
                }
            )
            # Fill 3rd slot of family with the opposite missing class (if swap gave CONT->add UNK, else add CONT)
            fill_state = 2 if r_swp["label"] == 1 else 1
            seed_f = stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, fill_state)
            r_fill = _render_train_case(ents, fill_state, seed_f, bal_style, rev_premise=True, force_extra_holds=True)
            arm_swap.append(
                {
                    "split": "TRAIN_SWAP_PAIRED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": fill_state,
                    "case_id": f"{fam_id}:swappair:chg_fill",
                    "operator_id": "IDENTITY",
                    **r_fill,
                }
            )
        else:
            # Answer-preserving query swap: 15 CONT-pair families, 15 UNK-pair families (+ 1 SUP each).
            local_i = fam_idx - 150
            seed0 = (stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, 0) & ~1) | (local_i % 2)
            r_sup = _render_train_case(ents, 0, seed0, bal_style, force_extra_holds=(local_i % 2 == 1))
            arm_swap.append(
                {
                    "split": "TRAIN_SWAP_PAIRED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": 0,
                    "case_id": f"{fam_id}:swappair:prs_sup",
                    "operator_id": "IDENTITY",
                    **r_sup,
                }
            )
            pres_state = 1 if (local_i % 2 == 0) else 2
            seed_p = stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, pres_state)
            r_p1 = _render_train_case(ents, pres_state, seed_p, bal_style, swap_query=False, force_extra_holds=True)
            r_p2 = _render_train_case(ents, pres_state, seed_p, bal_style, swap_query=True, force_extra_holds=True)
            assert r_p1["observation_text"] == r_p2["observation_text"] and r_p1["label"] == r_p2["label"] == pres_state
            arm_swap.append(
                {
                    "split": "TRAIN_SWAP_PAIRED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": pres_state,
                    "case_id": f"{fam_id}:swappair:prs_1",
                    "operator_id": "IDENTITY",
                    **r_p1,
                }
            )
            arm_swap.append(
                {
                    "split": "TRAIN_SWAP_PAIRED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": pres_state,
                    "case_id": f"{fam_id}:swappair:prs_2",
                    "operator_id": "IDENTITY",
                    **r_p2,
                }
            )

    return arm_a1, arm_unk, arm_swap


def generate_03c_eval(n_eval_families: int = 80):
    """Build 80 fresh FF-LFM3-03 families combining active, unseen entrust-passive, swaps, and reversals."""
    rows = []
    for fam_idx in range(n_eval_families):
        fam_id = f"FF03_EVAL:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff_lfm3_03_entities", "EVAL", fam_idx))
        ents = rng.sample(FRESH03_EVAL_NAMES, 6)
        for state in range(3):
            seed = stable_seed("ff_lfm3_03_state", "EVAL", fam_idx, state)
            if state == 0:
                seed = (seed & ~1) | (fam_idx % 2)

            r_act = w02._render_02_world(ents, state, seed, style="active_02")
            rows.append(
                {
                    "split": "EVAL_03",
                    "view": "eval03_active_base",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:act:{state}",
                    "operator_id": "IDENTITY",
                    **r_act,
                }
            )
            r_ent = _render_entrust_world(ents, state, seed, negated=False)
            rows.append(
                {
                    "split": "EVAL_03",
                    "view": "eval03_unseen_entrust",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:entrust:{state}",
                    "operator_id": "IDENTITY",
                    **r_ent,
                }
            )
            r_ent_neg = _render_entrust_world(ents, state, seed, negated=True)
            cq = compile_question(r_ent_neg["question"])
            rows.append(
                {
                    "split": "EVAL_03",
                    "view": "eval03_unseen_entrust_neg_ub07",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:entrust_neg:{state}",
                    "operator_id": cq["operator_id"],
                    **{**r_ent_neg, "question": cq["raw_canonical_preserving_style"]},
                }
            )
            if state == 0:
                for vname, fn in [
                    ("eval03_active_swap_query", lambda: w02._render_02_world(ents, 0, seed, style="active_02", swap_query=True)),
                    ("eval03_active_rev_trap", lambda: w02._render_02_world(ents, 0, seed, style="active_02", reversed_premise=True)),
                    ("eval03_unseen_entrust_swap_query", lambda: _render_entrust_world(ents, 0, seed, swap_query=True)),
                    ("eval03_unseen_entrust_rev_trap", lambda: _render_entrust_world(ents, 0, seed, reversed_premise=True)),
                ]:
                    rr = fn()
                    rows.append(
                        {
                            "split": "EVAL_03",
                            "view": vname,
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": 0,
                            "case_id": f"{fam_id}:{vname}",
                            "operator_id": "IDENTITY",
                            **rr,
                        }
                    )
    return rows
