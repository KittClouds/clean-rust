"""Family-disjoint controlled-English worlds, UB-07 compiler, UB-09 selector, and UB-12 role normalizer."""
import random
import re

from common import stable_seed

LABELS = ["SUPPORTED", "CONTRADICTED", "UNKNOWN"]
LABEL_TO_ID = {name: i for i, name in enumerate(LABELS)}

NAMES_TRAIN = (
    "Mira Nolan Lena Owen Iris Theo Cora Ezra Ada Hugo Vera Leon "
    "Nora Eli Sana Ivan Rhea Arlo Maya Finn Lyra Jude Esme Milo "
    "Anya Seth Lila Zane Rina Luca Kira Omar Nia Evan Tess Noel"
).split()

NOVEL_NAMES = (
    "Aster Briar Calyx Doria Elowen Faron Galen Halix Iskra Jorin Kelda Lumen "
    "Mavren Nerix Orien Pellar Quorin Rellix Sylven Torin Ulmar Vaela Wystan Xoria "
    "Ylva Zorven Baryn Caelum Daxen Elara Fenix Garin Hesper Ivara Jareth Kael"
).split()

assert set(NAMES_TRAIN).isdisjoint(NOVEL_NAMES), "Train and novel name pools must be disjoint"

NAME_RE = r"[A-Za-z][A-Za-z0-9]*"
_Q_DIRECT = re.compile(rf"^Does ({NAME_RE}) (not )?hold ({NAME_RE})\?$")
_Q_CLAIM = re.compile(rf"^Is the claim that ({NAME_RE}) holds ({NAME_RE}) (true|false)\?$")

_FACT_PATTERNS = [
    re.compile(rf"^({NAME_RE}) holds ({NAME_RE})\.$"),
    re.compile(rf"^({NAME_RE}) is in the possession of ({NAME_RE})\.$"),
    re.compile(rf"^({NAME_RE}) is at ({NAME_RE})\.$"),
    re.compile(rf"^({NAME_RE}) is where ({NAME_RE}) is located\.$"),
    re.compile(rf"^({NAME_RE}) contains ({NAME_RE})\.$"),
    re.compile(rf"^({NAME_RE}) is inside ({NAME_RE})\.$"),
    re.compile(rf"^A route leads from ({NAME_RE}) to ({NAME_RE})\.$"),
    re.compile(rf"^({NAME_RE}) is (?:active|inactive|open|closed)\.$"),
    re.compile(rf"^The activation state of ({NAME_RE}) is (?:active|inactive|open|closed)\.$"),
]
_HOLDS_PATTERNS = [
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE})\.$"), False),
    (re.compile(rf"^({NAME_RE}) is in the possession of ({NAME_RE})\.$"), True),
]
_NUISANCE_SENTENCES = {
    "The report was copied onto a gray clipboard.",
    "A heading on the page reads: routine inventory.",
}
_INVENTORY_PREFIXES = (
    "Location and possession records are complete for these items: ",
    "The complete location/holder inventories cover: ",
)


def compile_question(question_text: str) -> dict:
    """UB-07 input-only finite question compiler (no label or world metadata)."""
    if not isinstance(question_text, str):
        raise ValueError("question_text must be a str")
    m = _Q_DIRECT.fullmatch(question_text)
    if m:
        subj, neg, item = m.groups()
        op = "NOT" if neg else "IDENTITY"
        return {
            "subject": subj,
            "item": item,
            "operator_id": op,
            "canonical_question": f"Does {subj} hold {item}?",
        }
    m = _Q_CLAIM.fullmatch(question_text)
    if m:
        subj, item, truth_word = m.groups()
        op = "NOT" if truth_word == "false" else "IDENTITY"
        return {
            "subject": subj,
            "item": item,
            "operator_id": op,
            "canonical_question": f"Does {subj} hold {item}?",
        }
    raise ValueError(f"Unsupported question form: {question_text!r}")


def apply_operator(probs, operator_id: str):
    """Apply UB-07 three-valued probability operator; UNKNOWN (index 2) is invariant."""
    if operator_id == "IDENTITY":
        return probs
    if operator_id == "NOT":
        return probs[..., (1, 0, 2)]
    raise ValueError(f"Unknown operator_id: {operator_id}")


def _split_sentences(text: str) -> list[str]:
    parts = re.split(r"(?<=\.) ", text.strip())
    assert " ".join(parts) == text.strip(), f"Sentence split mismatch: {text!r}"
    return parts


def select_item_conditioned(observation_text: str, question_text: str) -> str:
    """UB-09 input-only filter retaining HOLDS sentences about queried entities plus closure."""
    cq = compile_question(question_text)
    queried = {cq["subject"], cq["item"]}
    sentences = _split_sentences(observation_text)
    kept = []
    for sent in sentences:
        is_inv = sent.startswith(_INVENTORY_PREFIXES)
        is_closure = sent.startswith("For a complete item record") or sent.startswith(
            "No unlisted location"
        )
        if is_inv or is_closure:
            kept.append(sent)
            continue
        for pat, _ in _HOLDS_PATTERNS:
            m = pat.fullmatch(sent)
            if m and (m.group(1) in queried or m.group(2) in queried):
                kept.append(sent)
                break
    assert any(s.startswith(_INVENTORY_PREFIXES) for s in kept), "Missing inventory in UB-09 selection"
    return " ".join(kept)


def normalize_roles(observation_text: str, question_text: str) -> tuple[str, str]:
    """UB-12 input-only role-coordinate normalizer: subject->Entity0, item->Entity1."""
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
        if matched_inv or sent in _NUISANCE_SENTENCES:
            continue
        if sent.startswith("For a complete item record") or sent.startswith("No unlisted location"):
            continue
        matched_fact = False
        for pat in _FACT_PATTERNS:
            m = pat.fullmatch(sent)
            if m:
                for g in m.groups():
                    if g not in ordered_names:
                        ordered_names.append(g)
                matched_fact = True
                break
        if not matched_fact:
            raise ValueError(f"Unsupported observation sentence in UB-12 normalizer: {sent!r}")

    assert not any(re.fullmatch(r"Entity\d+", n) for n in ordered_names), "Reserved Entity token in input"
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
            canon_items = sorted(
                (mapping[x] for x in items),
                key=lambda s: int(s[len("Entity") :]),
            )
            new_sents.append(prefix + (", ".join(canon_items) if canon_items else "none") + ".")
        else:
            new_sents.append(_sub(sent))
    return " ".join(new_sents), _sub(question_text)


def _render_world(
    entities: list[str],
    state: int,
    seed: int,
    paraphrase: bool = False,
    swap_query: bool = False,
    reversed_premise: bool = False,
    add_distractors: bool = False,
    negated: bool = False,
    negated_claim_style: bool = False,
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
        if reversed_premise:
            facts.append(("HOLDS", item, subj))
        else:
            facts.append(("HOLDS", subj, item))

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
                f"{obj} is in the possession of {h}." if paraphrase else f"{h} holds {obj}."
            )
        elif kind == "AT":
            _, x, loc = fact
            sent_list.append(
                f"{loc} is where {x} is located." if paraphrase else f"{x} is at {loc}."
            )
        elif kind == "CONTAINS":
            _, box, inner = fact
            sent_list.append(
                f"{box} contains {inner}." if paraphrase else f"{inner} is inside {box}."
            )
        elif kind == "STATE":
            _, x, val = fact
            sent_list.append(
                f"The activation state of {x} is {val}." if paraphrase else f"{x} is {val}."
            )
        elif kind == "ROUTE":
            _, a, b = fact
            sent_list.append(f"A route leads from {a} to {b}.")

    if add_distractors:
        sent_list.extend(sorted(_NUISANCE_SENTENCES))
        rng.shuffle(sent_list)

    if complete_both:
        comp = sorted([subj, item, e2, e4])
    else:
        comp = sorted([e2, e4])

    if paraphrase:
        inv = f"The complete location/holder inventories cover: {', '.join(comp)}."
        closure = "No unlisted location, holder, or state holds in its complete inventory."
    else:
        inv = f"Location and possession records are complete for these items: {', '.join(comp)}."
        closure = "For a complete item record, an unlisted location or holder is ruled out."

    obs = " ".join([*sent_list, inv, closure])

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    if negated:
        if negated_claim_style:
            q = f"Is the claim that {q_subj} holds {q_item} false?"
        else:
            q = f"Does {q_subj} not hold {q_item}?"
    elif paraphrase:
        q = f"Is the claim that {q_subj} holds {q_item} true?"
    else:
        q = f"Does {q_subj} hold {q_item}?"

    if swap_query or reversed_premise:
        assert state == 0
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


def make_prompt_formats(obs: str, q: str) -> dict:
    """Construct Q-first and E-first prompts plus exact character spans."""
    q_prefix = f"Question: {q}\nObservation: "
    q_first_text = f"{q_prefix}{obs}\nAnswer:"
    q_first_obs_span = (len(q_prefix), len(q_prefix) + len(obs))

    e_prefix = f"Observation: {obs}\nQuestion: "
    e_first_text = f"{e_prefix}{q}\nAnswer:"
    e_first_q_span = (len(e_prefix), len(e_prefix) + len(q))

    return {
        "Q_first_text": q_first_text,
        "Q_first_obs_span": q_first_obs_span,
        "E_first_text": e_first_text,
        "E_first_q_span": e_first_q_span,
    }


def generate_00ab_dataset(n_train_families: int = 180, n_eval_families: int = 60):
    """Generate family-disjoint TRAIN and EVAL splits plus all 00B paired semantic views."""
    records = []

    def _pick_entities(pool, split_tag, fam_idx):
        rng = random.Random(stable_seed("ff_lfm3_00ab_entities", split_tag, fam_idx))
        return rng.sample(pool, 6)

    for split_tag, n_fam in [("TRAIN", n_train_families), ("EVAL", n_eval_families)]:
        for fam_idx in range(n_fam):
            fam_id = f"{split_tag}:F{fam_idx:03d}"
            seen_entities = _pick_entities(NAMES_TRAIN, split_tag, fam_idx)
            novel_entities = _pick_entities(NOVEL_NAMES, split_tag, fam_idx)

            for state in range(3):
                seed = stable_seed("ff_lfm3_00ab_state", split_tag, fam_idx, state)
                # Ensure balanced completeness in SUPPORTED (state=0) via fam_idx parity.
                if state == 0:
                    seed = (seed & ~1) | (fam_idx % 2)
                base_row = _render_world(seen_entities, state, seed)
                records.append(
                    {
                        "split": split_tag,
                        "view": "base",
                        "family_id": fam_id,
                        "family_idx": fam_idx,
                        "base_state": state,
                        "case_id": f"{fam_id}:base:{state}",
                        **base_row,
                    }
                )

                if split_tag == "EVAL":
                    # Paraphrase, unseen names, distractors, and negated question views on all 180 cases.
                    para_row = _render_world(seen_entities, state, seed, paraphrase=True)
                    records.append(
                        {
                            "split": "EVAL",
                            "view": "paraphrase",
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": state,
                            "case_id": f"{fam_id}:paraphrase:{state}",
                            **para_row,
                        }
                    )
                    unseen_row = _render_world(novel_entities, state, seed)
                    records.append(
                        {
                            "split": "EVAL",
                            "view": "unseen_names",
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": state,
                            "case_id": f"{fam_id}:unseen_names:{state}",
                            **unseen_row,
                        }
                    )
                    dist_row = _render_world(seen_entities, state, seed, add_distractors=True)
                    records.append(
                        {
                            "split": "EVAL",
                            "view": "distractors",
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": state,
                            "case_id": f"{fam_id}:distractors:{state}",
                            **dist_row,
                        }
                    )
                    neg_row = _render_world(
                        seen_entities,
                        state,
                        seed,
                        negated=True,
                        negated_claim_style=(fam_idx % 2 == 1),
                    )
                    records.append(
                        {
                            "split": "EVAL",
                            "view": "negated_question",
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": state,
                            "case_id": f"{fam_id}:negated_question:{state}",
                            **neg_row,
                        }
                    )
                    if state == 0:
                        sq_row = _render_world(seen_entities, state, seed, swap_query=True)
                        records.append(
                            {
                                "split": "EVAL",
                                "view": "swap_query",
                                "family_id": fam_id,
                                "family_idx": fam_idx,
                                "base_state": state,
                                "case_id": f"{fam_id}:swap_query:{state}",
                                **sq_row,
                            }
                        )
                        rev_row = _render_world(seen_entities, state, seed, reversed_premise=True)
                        records.append(
                            {
                                "split": "EVAL",
                                "view": "reversed_premise_trap",
                                "family_id": fam_id,
                                "family_idx": fam_idx,
                                "base_state": state,
                                "case_id": f"{fam_id}:reversed_premise_trap:{state}",
                                **rev_row,
                            }
                        )

    return records
