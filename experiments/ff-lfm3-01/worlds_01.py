"""Fresh family-disjoint FF-LFM3-01 worlds, unseen custody grammar, UB-07/09/12, and symbolic baselines."""
import random
import re

from common01 import stable_seed
import worlds_00ab as w00

LABELS = w00.LABELS

# Completely disjoint from FF-LFM3-00 NAMES_TRAIN and NOVEL_NAMES.
FRESH_TRAIN_NAMES = (
    "Alaric Brenna Caelia Darian Elwin Freya Garrick Helena Ivor Jessamine "
    "Kieran Leona Malcom Nadia Osric Petra Quentin Rosamund Stellan Tamsin "
    "Ulric Vesper Weylin Xander Yvette Zephyr Aldous Beatrix Cassian Delia "
    "Emrys Fiona Gideon Harriet Isidore Jovian"
).split()

FRESH_OPAQUE_EVAL_NAMES = (
    "Vex7 Kora9 Tal4 Bram2 Qen8 Ziv3 Dran5 Lox6 Pel1 Miv9 Ror2 Sef4 "
    "Wun7 Yag8 Cex3 Hiv5 Juk2 Nop6 Qal9 Rud4 Siv7 Tov1 Wek8 Xal5 "
    "Yim3 Zop4 Bax6 Cun9 Daf2 Feg8 Gip1 Hoj3 Kul5 Lom7 Mun2 Paz4"
).split()

_ALL_00_NAMES = set(w00.NAMES_TRAIN) | set(w00.NOVEL_NAMES)
assert set(FRESH_TRAIN_NAMES).isdisjoint(_ALL_00_NAMES)
assert set(FRESH_OPAQUE_EVAL_NAMES).isdisjoint(_ALL_00_NAMES)
assert set(FRESH_TRAIN_NAMES).isdisjoint(FRESH_OPAQUE_EVAL_NAMES)

NAME_RE = r"[A-Za-z][A-Za-z0-9]*"

# Question grammar covering FF-LFM3-00 and FF-LFM3-01 (Style 0 + Style 1).
_Q_PATTERNS = [
    (re.compile(rf"^Does ({NAME_RE}) (not )?hold ({NAME_RE})\?$"), lambda m: (m.group(1), m.group(3), bool(m.group(2)))),
    (re.compile(rf"^Is the claim that ({NAME_RE}) holds ({NAME_RE}) (true|false)\?$"), lambda m: (m.group(1), m.group(2), m.group(3) == "false")),
    (re.compile(rf"^Does custody evidence show that ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"), lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold")),
]

# Fact grammar covering FF-LFM3-00 + FF-LFM3-01 Style 1.
# Each entry: (compiled regex, predicate_type, args_order_fn)
_FACT_SPECS = [
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is in the possession of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) is currently held in custody by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) is at ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is where ({NAME_RE}) is located\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) serves as the present location of ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is inside ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) contains ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) encloses ({NAME_RE}) directly\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^A route leads from ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^A corridor links ({NAME_RE}) to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^The activation state of ({NAME_RE}) is (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^Current status tag for ({NAME_RE}) reads (?:active|inactive|open|closed)\.$"), "OTHER", lambda m: (m.group(1),)),
]

_NUISANCE_SENTENCES = {
    "The report was copied onto a gray clipboard.",
    "A heading on the page reads: routine inventory.",
    "Shift audit stamp: standard custody ledger format.",
}

_INVENTORY_PREFIXES = (
    "Location and possession records are complete for these items: ",
    "The complete location/holder inventories cover: ",
    "Audited holder-and-location rosters cover: ",
)

_CLOSURE_PREFIXES = (
    "For a complete item record",
    "No unlisted location",
    "Items absent from audited rosters",
)


def compile_question(question_text: str) -> dict:
    """UB-07 input-only question compiler across Style 0, FF-00 paraphrase, and Style 1 custody wording."""
    if not isinstance(question_text, str):
        raise ValueError("question_text must be str")
    for pat, fn in _Q_PATTERNS:
        m = pat.fullmatch(question_text)
        if m:
            subj, item, is_neg = fn(m)
            return {
                "subject": subj,
                "item": item,
                "operator_id": "NOT" if is_neg else "IDENTITY",
                "canonical_question": f"Does {subj} hold {item}?",
                "raw_canonical_preserving_style": (
                    f"Does custody evidence show that {subj} holds {item}?"
                    if question_text.startswith("Does custody evidence")
                    else f"Does {subj} hold {item}?"
                ),
            }
    raise ValueError(f"Unsupported question: {question_text!r}")


def apply_operator(probs, operator_id: str):
    return w00.apply_operator(probs, operator_id)


def _split_sentences(text: str) -> list[str]:
    parts = re.split(r"(?<=\.) ", text.strip())
    assert " ".join(parts) == text.strip(), f"Sentence split mismatch: {text!r}"
    return parts


def select_item_conditioned(observation_text: str, question_text: str) -> str:
    """UB-09 input-only filter retaining HOLDS sentences mentioning queried entities plus closure."""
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
    """UB-12 input-only role normalizer (optionally composed with UB-09 filtering first)."""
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

    assert not any(re.fullmatch(r"Entity\d+", n) for n in ordered_names), "Reserved Entity token in source"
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


def symbolic_parser_predict(observation_text: str, question_text: str, train_grammar_only: bool = False):
    """Exact deterministic rule comparator (returns -1 on PARSE_FAILURE when restricted to TRAIN grammar)."""
    if train_grammar_only:
        if not (question_text.startswith("Does ") and "custody evidence" not in question_text):
            return -1
        if "Audited holder-and-location" in observation_text or "The complete location/holder" in observation_text:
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


def _render_01_world(
    entities: list[str],
    state: int,
    seed: int,
    style: str = "standard_00",
    swap_query: bool = False,
    reversed_premise: bool = False,
    add_distractors: bool = True,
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
    # Include participant-overlapping HOLDS facts on half of families so entity-presence doesn't shortcut.
    if (seed // 3) % 2 == 1:
        facts.append(("HOLDS", subj, e2))
        facts.append(("HOLDS", e4, item))

    if state == 0:
        facts.append(("HOLDS", item, subj) if reversed_premise else ("HOLDS", subj, item))
    elif reversed_premise:
        # Used in 01-TRAIN to supply reversed-fact negatives under CONTRADICTED / UNKNOWN.
        facts.append(("HOLDS", item, subj))

    if add_distractors:
        facts.append(("ROUTE", subj, e2))
        facts.append(("STATE", item, "active"))

    rng.shuffle(facts)

    sent_list = []
    for fact in facts:
        kind = fact[0]
        if kind == "HOLDS":
            _, h, obj = fact
            sent_list.append(
                f"{obj} is currently held in custody by {h}."
                if style == "custody_01"
                else f"{h} holds {obj}."
            )
        elif kind == "AT":
            _, x, loc = fact
            sent_list.append(
                f"{loc} serves as the present location of {x}."
                if style == "custody_01"
                else f"{x} is at {loc}."
            )
        elif kind == "CONTAINS":
            _, box, inner = fact
            sent_list.append(
                f"{box} encloses {inner} directly."
                if style == "custody_01"
                else f"{inner} is inside {box}."
            )
        elif kind == "STATE":
            _, x, val = fact
            sent_list.append(
                f"Current status tag for {x} reads {val}."
                if style == "custody_01"
                else f"{x} is {val}."
            )
        elif kind == "ROUTE":
            _, a, b = fact
            sent_list.append(
                f"A corridor links {a} to {b}."
                if style == "custody_01"
                else f"A route leads from {a} to {b}."
            )

    if add_distractors:
        sent_list.append(
            "Shift audit stamp: standard custody ledger format."
            if style == "custody_01"
            else "The report was copied onto a gray clipboard."
        )
        rng.shuffle(sent_list)

    comp = sorted([subj, item, e2, e4]) if complete_both else sorted([e2, e4])
    if style == "custody_01":
        inv = f"Audited holder-and-location rosters cover: {', '.join(comp)}."
        closure = "Items absent from audited rosters have no unlisted holders; unaudited items remain undetermined."
    else:
        inv = f"Location and possession records are complete for these items: {', '.join(comp)}."
        closure = "For a complete item record, an unlisted location or holder is ruled out."

    obs = " ".join([*sent_list, inv, closure])

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    if style == "custody_01":
        q = (
            f"Does custody evidence show that {q_subj} does not hold {q_item}?"
            if negated
            else f"Does custody evidence show that {q_subj} holds {q_item}?"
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


def generate_01_dataset(n_train_families: int = 180, n_eval_families: int = 80):
    """Generate fresh FF-LFM3-01 TRAIN (540) and EVAL (disjoint opaque names + unseen custody grammar)."""
    records = []

    def _pick(pool, split_tag, fam_idx):
        rng = random.Random(stable_seed("ff_lfm3_01_entities", split_tag, fam_idx))
        return rng.sample(pool, 6)

    for fam_idx in range(n_train_families):
        fam_id = f"FF01_TRAIN:F{fam_idx:03d}"
        ents = _pick(FRESH_TRAIN_NAMES, "TRAIN", fam_idx)
        for state in range(3):
            seed = stable_seed("ff_lfm3_01_state", "TRAIN", fam_idx, state)
            if state == 0:
                seed = (seed & ~1) | (fam_idx % 2)
            # In TRAIN, include reversed_premise on half of CONTRADICTED/UNKNOWN families so
            # Stage-2 teaching sees negative reversed relations without seeing Style 1 or opaque names.
            rev_in_train = (state in (1, 2)) and (fam_idx % 2 == 0)
            row = _render_01_world(
                ents,
                state,
                seed,
                style="standard_00",
                reversed_premise=rev_in_train,
                add_distractors=True,
            )
            records.append(
                {
                    "split": "TRAIN",
                    "view": "fresh_train",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:{state}",
                    **row,
                }
            )

    for fam_idx in range(n_eval_families):
        fam_id = f"FF01_EVAL:F{fam_idx:03d}"
        ents = _pick(FRESH_OPAQUE_EVAL_NAMES, "EVAL", fam_idx)
        for state in range(3):
            seed = stable_seed("ff_lfm3_01_state", "EVAL", fam_idx, state)
            if state == 0:
                seed = (seed & ~1) | (fam_idx % 2)
            base_row = _render_01_world(ents, state, seed, style="standard_00", add_distractors=True)
            records.append(
                {
                    "split": "EVAL",
                    "view": "fresh_base",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:base:{state}",
                    **base_row,
                }
            )
            cust_row = _render_01_world(ents, state, seed, style="custody_01", add_distractors=True)
            records.append(
                {
                    "split": "EVAL",
                    "view": "fresh_unseen_grammar",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:unseen_grammar:{state}",
                    **cust_row,
                }
            )
            neg_cust_row = _render_01_world(ents, state, seed, style="custody_01", add_distractors=True, negated=True)
            records.append(
                {
                    "split": "EVAL",
                    "view": "fresh_unseen_grammar_neg",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state,
                    "case_id": f"{fam_id}:unseen_grammar_neg:{state}",
                    **neg_cust_row,
                }
            )
            if state == 0:
                sq_row = _render_01_world(ents, state, seed, style="standard_00", swap_query=True, add_distractors=True)
                records.append(
                    {
                        "split": "EVAL",
                        "view": "fresh_swap_query",
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": state,
                        "case_id": f"{fam_id}:swap_query:{state}",
                        **sq_row,
                    }
                )
                rev_row = _render_01_world(ents, state, seed, style="standard_00", reversed_premise=True, add_distractors=True)
                records.append(
                    {
                        "split": "EVAL",
                        "view": "fresh_rev_trap",
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": state,
                        "case_id": f"{fam_id}:rev_trap:{state}",
                        **rev_row,
                    }
                )
                rev_para_row = _render_01_world(ents, state, seed, style="custody_01", reversed_premise=True, add_distractors=True)
                records.append(
                    {
                        "split": "EVAL",
                        "view": "fresh_compound_rev_unseen",
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": state,
                        "case_id": f"{fam_id}:compound_rev_unseen:{state}",
                        **rev_para_row,
                    }
                )
    return records
