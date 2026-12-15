"""Fresh FF-LFM3-02 worlds: active/passive training symmetry, two held-out passive grammars, and symbolic baselines."""
import random
import re

from common02 import stable_seed
import worlds_00ab as w00
import worlds_01 as w01

LABELS = w00.LABELS

FRESH02_TRAIN_NAMES = (
    "Alden Brynna Calder Daria Eamon Freja Gannon Hattie Ivo Joslyn "
    "Kellan Liora Magnus Nola Oren Paloma Quinlan Rowan Sorenna Torben "
    "Ursa Vance Winslow Xanthe Yael Zephyra Ansel Britta Cedric Dahlia "
    "Elowen2 Fabian Greta Halvor Ines Jonas"
).split()

FRESH02_EVAL_NAMES = (
    "Zev11 Ryn22 Kex33 Buv44 Tam55 Wog66 Jib77 Paf88 Cud99 Hok12 "
    "Lym23 Nuv34 Qet45 Sib56 Vop67 Xar78 Yul89 Zib91 Dar14 Fep25 "
    "Gok36 Hup47 Jex58 Kiv69 Loz71 Mab82 Nec93 Pid15 Qor26 Ruv37 "
    "Sax48 Teb59 Vun61 Wep72 Xis83 Yod94"
).split()

_USED_NAMES = (
    set(w00.NAMES_TRAIN)
    | set(w00.NOVEL_NAMES)
    | set(w01.FRESH_TRAIN_NAMES)
    | set(w01.FRESH_OPAQUE_EVAL_NAMES)
)
assert set(FRESH02_TRAIN_NAMES).isdisjoint(_USED_NAMES)
assert set(FRESH02_EVAL_NAMES).isdisjoint(_USED_NAMES)
assert set(FRESH02_TRAIN_NAMES).isdisjoint(FRESH02_EVAL_NAMES)

NAME_RE = r"[A-Za-z][A-Za-z0-9]*"

# Question patterns across FF00, FF01, and FF02 (active_02, passive_02, unseen_custody, unseen_ledger).
_Q_PATTERNS = [
    (re.compile(rf"^Does ({NAME_RE}) (not )?hold ({NAME_RE})\?$"), lambda m: (m.group(1), m.group(3), bool(m.group(2)), "active")),
    (re.compile(rf"^Is the claim that ({NAME_RE}) holds ({NAME_RE}) (true|false)\?$"), lambda m: (m.group(1), m.group(2), m.group(3) == "false", "claim")),
    (re.compile(rf"^Does custody evidence show that ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"), lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "custody")),
    (re.compile(rf"^Is it recorded that ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"), lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "ledger")),
]

_FACT_SPECS = [
    # HOLDS variants (active_02, passive_02, unseen_custody, unseen_ledger, plus FF00 paraphrase)
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is held by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) is in the possession of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) is currently held in custody by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) remains under the control of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    # Non-HOLDS distractors (stripped by UB-09)
    (re.compile(rf"^({NAME_RE}) is at ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is where ({NAME_RE}) is located\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) serves as the present location of ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is stationed inside ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is inside ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) contains ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) encloses ({NAME_RE}) directly\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) houses ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^A route leads from ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^A passage connects ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^A corridor links ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^A pathway runs from ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^The activation state of ({NAME_RE}) is (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^Current status tag for ({NAME_RE}) reads (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^Status log marks ({NAME_RE}) as (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
]

_NUISANCE_SENTENCES = {
    "The report was copied onto a gray clipboard.",
    "A heading on the page reads: routine inventory.",
    "Shift audit stamp: standard custody ledger format.",
    "Archive check note: page timestamp verified.",
}

_INVENTORY_PREFIXES = (
    "Location and possession records are complete for these items: ",
    "The complete location/holder inventories cover: ",
    "Records of holdings and locations are complete for: ",
    "Audited holder-and-location rosters cover: ",
    "Verified possession ledgers include: ",
)

_CLOSURE_PREFIXES = (
    "For a complete item record",
    "No unlisted location",
    "For items in complete records",
    "Items absent from audited rosters",
    "Unlisted holdings among verified ledger items",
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
    """UB-09 input-only filter keeping HOLDS statements mentioning queried participants plus closure."""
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


def normalize_roles(observation_text: str, question_text: str, strip_non_holds: bool = False) -> tuple[str, str]:
    """UB-12 input-only role-coordinate normalizer (optionally after UB-09 filtering)."""
    if strip_non_holds:
        observation_text = select_item_conditioned(observation_text, question_text)
    cq = compile_question(question_text)
    subj, item = cq["subject"], cq["item"]
    ordered_names = [subj]
    if item not in ordered_names:
        ordered_names.append(item)

    sentences = _split_sentences(observation_text)
    inv_indices = []
    for idx, sent in enumerate(sentences):
        matched_inv = False
        for prefix in _INVENTORY_PREFIXES:
            if sent.startswith(prefix):
                body = sent[len(prefix) : -1]
                items = [] if body == "none" else body.split(", ")
                for name in items:
                    assert re.fullmatch(NAME_RE, name), f"Bad inventory name: {name}"
                    if name not in ordered_names:
                        ordered_names.append(name)
                inv_indices.append((idx, prefix, items))
                matched_inv = True
                break
        if matched_inv or sent in _NUISANCE_SENTENCES or sent.startswith(_CLOSURE_PREFIXES):
            continue
        matched_fact = False
        for pat, _, args_fn in _FACT_SPECS:
            m = pat.fullmatch(sent)
            if m:
                for g in args_fn(m):
                    if g not in ordered_names:
                        ordered_names.append(g)
                matched_fact = True
                break
        if not matched_fact:
            raise ValueError(f"Unsupported sentence in normalize_roles: {sent!r}")

    assert not any(re.fullmatch(r"Entity\d+", n) for n in ordered_names)
    mapping = {name: f"Entity{i}" for i, name in enumerate(ordered_names)}
    token_pat = re.compile(
        r"(?<![A-Za-z0-9])(?:"
        + "|".join(re.escape(n) for n in sorted(ordered_names, key=len, reverse=True))
        + r")(?![A-Za-z0-9])"
    )

    def _sub(txt: str) -> str:
        return token_pat.sub(lambda m: mapping[m.group()], txt)

    new_sents = []
    inv_map = {idx: (prefix, items) for idx, prefix, items in inv_indices}
    for idx, sent in enumerate(sentences):
        if idx in inv_map:
            prefix, items = inv_map[idx]
            canon_items = sorted((mapping[x] for x in items), key=lambda s: int(s[len("Entity") :]))
            new_sents.append(prefix + (", ".join(canon_items) if canon_items else "none") + ".")
        else:
            new_sents.append(_sub(sent))
    return " ".join(new_sents), _sub(question_text)


def symbolic_parser_predict(observation_text: str, question_text: str, allowed_styles: str = "all") -> int:
    """Exact deterministic rule comparator; returns -1 on PARSE_FAILURE when restricted to TRAIN templates."""
    if allowed_styles == "active_only":
        if "custody evidence" in question_text or "Is it recorded" in question_text:
            return -1
        if not observation_text.startswith("") or any(
            k in observation_text
            for k in (
                "Records of holdings",
                "Audited holder-and-location",
                "Verified possession ledgers",
                "The complete location/holder",
            )
        ):
            return -1
    elif allowed_styles == "active_and_taught_passive":
        if "custody evidence" in question_text or "Is it recorded" in question_text:
            return -1
        if any(
            k in observation_text
            for k in ("Audited holder-and-location", "Verified possession ledgers", "The complete location/holder")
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


def _render_02_world(
    entities: list[str],
    state: int,
    seed: int,
    style: str = "active_02",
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
            _, h, obj = fact
            if style == "active_02":
                sent_list.append(f"{h} holds {obj}.")
            elif style == "passive_02":
                sent_list.append(f"{obj} is held by {h}.")
            elif style == "unseen_custody":
                sent_list.append(f"{obj} is currently held in custody by {h}.")
            elif style == "unseen_ledger":
                sent_list.append(f"{obj} remains under the control of {h}.")
            else:
                raise ValueError(style)
        elif kind == "AT":
            _, x, loc = fact
            if style == "active_02":
                sent_list.append(f"{x} is at {loc}.")
            elif style == "passive_02":
                sent_list.append(f"{loc} is where {x} is located.")
            elif style == "unseen_custody":
                sent_list.append(f"{loc} serves as the present location of {x}.")
            else:
                sent_list.append(f"{x} is stationed inside {loc}.")
        elif kind == "CONTAINS":
            _, box, inner = fact
            if style == "active_02":
                sent_list.append(f"{inner} is inside {box}.")
            elif style == "passive_02":
                sent_list.append(f"{box} contains {inner}.")
            elif style == "unseen_custody":
                sent_list.append(f"{box} encloses {inner} directly.")
            else:
                sent_list.append(f"{box} houses {inner}.")
        elif kind == "STATE":
            _, x, val = fact
            if style == "active_02":
                sent_list.append(f"{x} is {val}.")
            elif style == "passive_02":
                sent_list.append(f"The activation state of {x} is {val}.")
            elif style == "unseen_custody":
                sent_list.append(f"Current status tag for {x} reads {val}.")
            else:
                sent_list.append(f"Status log marks {x} as {val}.")
        elif kind == "ROUTE":
            _, a, b = fact
            if style == "active_02":
                sent_list.append(f"A route leads from {a} to {b}.")
            elif style == "passive_02":
                sent_list.append(f"A passage connects {a} to {b}.")
            elif style == "unseen_custody":
                sent_list.append(f"A corridor links {a} to {b}.")
            else:
                sent_list.append(f"A pathway runs from {a} to {b}.")

    if style == "active_02":
        sent_list.append("The report was copied onto a gray clipboard.")
    elif style == "passive_02":
        sent_list.append("A heading on the page reads: routine inventory.")
    elif style == "unseen_custody":
        sent_list.append("Shift audit stamp: standard custody ledger format.")
    else:
        sent_list.append("Archive check note: page timestamp verified.")
    rng.shuffle(sent_list)

    comp = sorted([subj, item, e2, e4]) if complete_both else sorted([e2, e4])
    if style == "active_02":
        inv = f"Location and possession records are complete for these items: {', '.join(comp)}."
        closure = "For a complete item record, an unlisted location or holder is ruled out."
    elif style == "passive_02":
        inv = f"Records of holdings and locations are complete for: {', '.join(comp)}."
        closure = "For items in complete records, any unlisted holder is excluded."
    elif style == "unseen_custody":
        inv = f"Audited holder-and-location rosters cover: {', '.join(comp)}."
        closure = "Items absent from audited rosters have no unlisted holders; unaudited items remain undetermined."
    else:
        inv = f"Verified possession ledgers include: {', '.join(comp)}."
        closure = "Unlisted holdings among verified ledger items are ruled out; others remain unknown."

    obs = " ".join([*sent_list, inv, closure])

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    if style == "unseen_custody":
        q = (
            f"Does custody evidence show that {q_subj} does not hold {q_item}?"
            if negated
            else f"Does custody evidence show that {q_subj} holds {q_item}?"
        )
    elif style == "unseen_ledger":
        q = (
            f"Is it recorded that {q_subj} does not hold {q_item}?"
            if negated
            else f"Is it recorded that {q_subj} holds {q_item}?"
        )
    else:
        q = f"Does {q_subj} not hold {q_item}?" if negated else f"Does {q_subj} hold {q_item}?"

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


def generate_02_dataset(n_train_families: int = 180, n_eval_families: int = 80):
    """Generate active-only TRAIN, balanced active/passive TRAIN (same 180 families), and 80 fresh EVAL families."""
    train_active = []
    train_balanced = []
    eval_rows = []

    def _pick(pool, split_tag, fam_idx):
        rng = random.Random(stable_seed("ff_lfm3_02_entities", split_tag, fam_idx))
        return rng.sample(pool, 6)

    for fam_idx in range(n_train_families):
        fam_id = f"FF02_TRAIN:F{fam_idx:03d}"
        ents = _pick(FRESH02_TRAIN_NAMES, "TRAIN", fam_idx)
        for state in range(3):
            seed = stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, state)
            if state == 0:
                seed = (seed & ~1) | (fam_idx % 2)
            rev_in_train = (state in (1, 2)) and (fam_idx % 2 == 0)

            row_act = _render_02_world(
                ents, state, seed, style="active_02", reversed_premise=rev_in_train
            )
            train_active.append(
                {
                    "split": "TRAIN_ACTIVE",
                    "view": "train_active",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:act:{state}",
                    "operator_id": "IDENTITY",
                    **row_act,
                }
            )

            # Orthogonal to fam_idx % 2 (which controls SUPPORTED completeness and rev_in_train).
            bal_style = "active_02" if ((fam_idx // 2) % 2 == 0) else "passive_02"
            row_bal = _render_02_world(
                ents, state, seed, style=bal_style, reversed_premise=rev_in_train
            )
            train_balanced.append(
                {
                    "split": "TRAIN_BALANCED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:bal:{state}",
                    "operator_id": "IDENTITY",
                    **row_bal,
                }
            )

    for fam_idx in range(n_eval_families):
        fam_id = f"FF02_EVAL:F{fam_idx:03d}"
        ents = _pick(FRESH02_EVAL_NAMES, "EVAL", fam_idx)
        for state in range(3):
            seed = stable_seed("ff_lfm3_02_state", "EVAL", fam_idx, state)
            if state == 0:
                seed = (seed & ~1) | (fam_idx % 2)

            for vname, style, neg in [
                ("eval_active_02", "active_02", False),
                ("eval_taught_passive_02", "passive_02", False),
                ("eval_unseen_passive_custody", "unseen_custody", False),
                ("eval_unseen_passive_ledger", "unseen_ledger", False),
                ("eval_unseen_passive_neg", "unseen_custody", True),
            ]:
                r = _render_02_world(ents, state, seed, style=style, negated=neg)
                eval_rows.append(
                    {
                        "split": "EVAL",
                        "view": vname,
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": state,
                        "case_id": f"{fam_id}:{vname}:{state}",
                        **r,
                    }
                )

            if state == 0:
                for vname, style, sq, rp in [
                    ("eval_active_swap_query", "active_02", True, False),
                    ("eval_active_rev_trap", "active_02", False, True),
                    ("eval_unseen_passive_rev_custody", "unseen_custody", False, True),
                    ("eval_unseen_passive_rev_ledger", "unseen_ledger", False, True),
                ]:
                    r = _render_02_world(
                        ents, state, seed, style=style, swap_query=sq, reversed_premise=rp
                    )
                    eval_rows.append(
                        {
                            "split": "EVAL",
                            "view": vname,
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": state,
                            "case_id": f"{fam_id}:{vname}:{state}",
                            **r,
                        }
                    )

    return train_active, train_balanced, eval_rows
