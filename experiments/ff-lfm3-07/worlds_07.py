"""Worlds, disjoint entity splits, and diagnostic/prospective suites for FF-LFM3-07."""
import random
import re

from common07 import contiguous_span_indices, stable_seed, word_spans
import worlds_00ab as w00
import worlds_01 as w01
import worlds_02 as w02
import worlds_03 as w03
import worlds_04 as w04
import worlds_05 as w05
import worlds_06 as w06

LABELS = w00.LABELS
NAME_RE = r"[A-Za-z][A-Za-z0-9]*(?: [A-Za-z][A-Za-z0-9]*){0,2}"

_ALL_PRIOR_NAMES_07 = w06._ALL_PRIOR_NAMES_06 | set(w06.FRESH06_EVAL_NAMES)

# Training entity pool (single words + alphanumeric codes + multi-word phrases; all disjoint from FF00..FF06 & Eval07)
TRAIN07_SINGLE_NAMES = (
    "Beryl5 Ardent9 Clove14 Delta22 Elms7 Fable31 Glade18 Heron44 "
    "Ivory6 Jasp82 Kestrel_unused Lynx55 Manor27 Noble63 Onyx19 Prism74 "
    "Quarry38 Regal91 Spire47 Talons62 Umber85 Valet16 Warden39 Yarrow58 "
    "Zenith71 Astor24 Beacon49 Cider15 Dawn83 Ember36 Frost64 Grove93 "
    "Haven12 Inlet41 Juniper57 Knoll68 Ledge79 Marsh84 Knoll90 Ridge11"
).replace("Kestrel_unused", "Lichen29").split()

TRAIN07_MULTI_NAMES = [
    "Beacon Hill Chamber",
    "Beacon Hill House",
    "Meadow Glen Office",
    "Meadow Glen Union",
    "Slate Bridge Firm",
    "Slate Bridge Board",
    "Oak Hollow Branch",
    "Oak Hollow Desk",
    "Spruce Bluff Hall",
    "Cliff Side Seat",
    "River Bend Coop",
    "Sun Dial Wing",
]

# Development extra multi-word names (disjoint from TRAIN07 and EVAL07)
DEV07_MULTI_NAMES = [
    "Azure Valley Holding",
    "Azure Valley Estate",
    "Cedar Point Quarter",
    "Cedar Point Cache",
    "Lark Spur Center",
    "Lark Spur Station",
    "Birch Rise Corner",
    "Flint Rock Works",
    "Alder Brook Port",
    "Moss Creek Unit",
    "Frost Crag Ward",
    "Dawn Star Ring",
]

# Prospective Eval 07 pool (disjoint single words, shared-root alphanumeric traps, and shared-prefix multi-word traps)
FRESH07_SINGLE_NAMES = (
    "Albatross Orin12 Valen77 Mirek204 Soren65 Talia319 Caelen18 Kael402 "
    "Vespera Wrenly Bramble26 Cinder74 Pelagic92 Solstice305 Veridian "
    "Halcyon41 Thistle58 Rowan619 Sorrel73 Laurel84 Fennick95 Meriden17 "
    "Tamarack Calyx52 Sylvan88 Astrid34 Balthor49 Cassian67 Doric78 Evander89"
).split()

FRESH07_TRAP_SINGLES = [
    ("Alton10", "Alton104"),
    ("Bran4", "Bran40"),
    ("Corin2", "Corin202"),
    ("Drel7", "Drel77"),
    ("Fenwick1", "Fenwick11"),
    ("Garrick5", "Garrick50"),
]

FRESH07_MULTI_NAMES = [
    "Northern Research Consortium",
    "Northern Research Syndicate",
    "Granite Harbor Vault",
    "Granite Harbor Trust",
    "Emerald Ridge Bureau",
    "Emerald Ridge Ledger",
    "Copper Pine Annex",
    "Copper Pine Depot",
    "Silver Fjord Reserve",
    "Amber Crest Priory",
    "Maple Stone Archive",
    "Basalt Bay Treasury",
    "Willow Reach Locker",
    "Opal Gate Guild",
]


def _word_bag(names: list[str]) -> set[str]:
    out = set()
    for nm in names:
        for w in nm.split():
            out.add(w)
    return out


_TR_BAG = _word_bag(TRAIN07_SINGLE_NAMES + TRAIN07_MULTI_NAMES)
_DEV_BAG = _word_bag(DEV07_MULTI_NAMES)
_EV_BAG = _word_bag(FRESH07_SINGLE_NAMES + [x for p in FRESH07_TRAP_SINGLES for x in p] + FRESH07_MULTI_NAMES)

assert _TR_BAG.isdisjoint(_ALL_PRIOR_NAMES_07), f"Train07 collides prior: {_TR_BAG & _ALL_PRIOR_NAMES_07}"
assert _DEV_BAG.isdisjoint(_ALL_PRIOR_NAMES_07), f"Dev07 collides prior: {_DEV_BAG & _ALL_PRIOR_NAMES_07}"
assert _EV_BAG.isdisjoint(_ALL_PRIOR_NAMES_07), f"Eval07 collides prior: {_EV_BAG & _ALL_PRIOR_NAMES_07}"
assert _TR_BAG.isdisjoint(_DEV_BAG), f"Train07 collides Dev07: {_TR_BAG & _DEV_BAG}"
assert _TR_BAG.isdisjoint(_EV_BAG), f"Train07 collides Eval07: {_TR_BAG & _EV_BAG}"
assert _DEV_BAG.isdisjoint(_EV_BAG), f"Dev07 collides Eval07: {_DEV_BAG & _EV_BAG}"


# Question & Fact grammars spanning FF00..FF06 + Train07 + Eval07 (ONLY used by world oracle, diagnostic annotator, and UB-09 selector)
_Q_PATTERNS_07 = [
    *w06._Q_PATTERNS_06,
    # Train07 unseen forms (used ONLY in TRAIN_07)
    (
        re.compile(rf"^Does ledger entry signed by {NAME_RE} confirm ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "tr07_q1"),
    ),
    (
        re.compile(rf"^Do certified notes from {NAME_RE} show ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "tr07_q2"),
    ),
    # Prospective Eval07 unseen forms (NEVER seen in TRAIN_07)
    (
        re.compile(rf"^Do sealed records signed by {NAME_RE} establish ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "ev07_q1"),
    ),
    (
        re.compile(rf"^Does the charter filed with {NAME_RE} confirm whether ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "ev07_q2"),
    ),
    (
        re.compile(rf"^Per review by {NAME_RE} and {NAME_RE}, does ({NAME_RE}) currently hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "ev07_q3"),
    ),
    (
        re.compile(rf"^Per review by {NAME_RE} and {NAME_RE}, does ({NAME_RE}) currently not hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), True, "ev07_q3_neg"),
    ),
    (
        re.compile(rf"^Does ({NAME_RE}) hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "ev07_base_mw"),
    ),
    (
        re.compile(rf"^Does ({NAME_RE}) not hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), True, "ev07_neg_mw"),
    ),
    (
        re.compile(rf"^Is ({NAME_RE}) holding ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "ev07_pas_mw"),
    ),
    (
        re.compile(rf"^Does the registry confirm that ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "ev07_reg_mw"),
    ),
    (
        re.compile(rf"^Is the claim that ({NAME_RE}) holds ({NAME_RE}) true\?$"),
        lambda m: (m.group(1), m.group(2), False, "tr07_claim_mw"),
    ),
]

_FACT_SPECS_07 = [
    *w06._FACT_SPECS_06,
    # Train07 active / passive / modified forms
    (re.compile(rf"^({NAME_RE}) keeps ({NAME_RE}) securely\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) is guarded by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) sits under watch of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^According to {NAME_RE}, ({NAME_RE}) holds ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^According to {NAME_RE}, ({NAME_RE}) is held by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE}) near {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) is held by ({NAME_RE}) under witness {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^While {NAME_RE} watches, ({NAME_RE}) holds ({NAME_RE}) inside {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^While {NAME_RE} watches, ({NAME_RE}) is held by ({NAME_RE}) inside {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) is held by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    # Prospective Eval07 unseen active/passive & unseen modifier forms
    (re.compile(rf"^({NAME_RE}) administers ({NAME_RE}) cleanly\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^Under charter, ({NAME_RE}) manages ({NAME_RE}) directly\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) remains entrusted unto ({NAME_RE}) under seal\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) is safeguarded through ({NAME_RE}) exclusively\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) rests under oversight of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^Per charter from {NAME_RE}, ({NAME_RE}) holds ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^Per charter from {NAME_RE}, ({NAME_RE}) is held by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE}) on behalf of {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) is held by ({NAME_RE}) on behalf of {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^After {NAME_RE} audits, ({NAME_RE}) holds ({NAME_RE}) within {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^After {NAME_RE} audits, ({NAME_RE}) is held by ({NAME_RE}) within {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    # Non-HOLDS distractors (single or multi-word)
    (re.compile(rf"^({NAME_RE}) borders ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) sits near ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Log marks ({NAME_RE}) verified\.$"), "OTHER", lambda m: (m.group(1),)),
]

_INVENTORY_PREFIXES_07 = (
    *w06._INVENTORY_PREFIXES_06,
    "Sealed records certify: ",
    "Charter custody sheets include: ",
    "Verified registry logs list: ",
)

_CLOSURE_PREFIXES_07 = (
    *w06._CLOSURE_PREFIXES_06,
    "Items missing from sealed records",
    "Items absent from charter custody sheets",
    "Items absent from verified registry logs",
)


def compile_question_07(question_text: str) -> dict:
    for pat, fn in _Q_PATTERNS_07:
        m = pat.fullmatch(question_text)
        if m:
            subj, item, is_neg, _ = fn(m)
            return {
                "subject": subj,
                "item": item,
                "operator_id": "NOT" if is_neg else "IDENTITY",
                "canonical_question": f"Does {subj} hold {item}?",
            }
    raise ValueError(f"Unsupported question_07: {question_text!r}")


def _parse_fact_07(sent: str):
    """Returns (kind, args_tuple, is_passive) or None."""
    for spec in _FACT_SPECS_07:
        pat, pk, afn = spec
        m = pat.fullmatch(sent)
        if m:
            res = afn(m)
            if pk == "HOLDS":
                if len(res) == 3:
                    h, o, pas = res
                else:
                    h, o = res
                    # Check whether FF00..06 swapped group order vs active
                    pas = 1 if ("held" in sent or "entrusted" in sent or "stewardship" in sent or "lodged" in sent or "audit care" in sent or "assigned" in sent or "registered" in sent) else 0
                return ("HOLDS", (h, o), int(pas))
            return ("OTHER", res, 0)
    return None


def select_item_conditioned_07(observation_text: str, question_text: str) -> str:
    """UB-09 sentence filter supporting FF00..FF07 grammars (without leaking roles to head)."""
    cq = compile_question_07(question_text)
    queried = {cq["subject"], cq["item"]}
    kept = []
    for sent in w05.split_sentences(observation_text):
        if sent in w05._NUISANCE_05:
            continue
        if sent.startswith(_INVENTORY_PREFIXES_07) or sent.startswith(_CLOSURE_PREFIXES_07):
            kept.append(sent)
            continue
        parsed = _parse_fact_07(sent)
        if parsed is not None:
            pk, args, _ = parsed
            if pk == "HOLDS" and (args[0] in queried or args[1] in queried):
                kept.append(sent)
            continue
        raise ValueError(f"Unrecognized sentence_07: {sent!r}")
    assert any(s.startswith(_INVENTORY_PREFIXES_07) for s in kept), f"Missing inv: {observation_text!r}"
    return " ".join(kept)


def symbolic_parser_predict_07(observation_text: str, question_text: str) -> int:
    cq = compile_question_07(question_text)
    subj, item, op = cq["subject"], cq["item"], cq["operator_id"]
    holds_pairs = set()
    complete_items = set()
    for sent in w05.split_sentences(observation_text):
        matched_inv = False
        for prefix in _INVENTORY_PREFIXES_07:
            if sent.startswith(prefix):
                body = sent[len(prefix) : -1]
                if body != "none":
                    complete_items.update(body.split(", "))
                matched_inv = True
                break
        if matched_inv or sent in w05._NUISANCE_05 or sent.startswith(_CLOSURE_PREFIXES_07):
            continue
        parsed = _parse_fact_07(sent)
        if parsed is not None and parsed[0] == "HOLDS":
            holds_pairs.add(parsed[1])
    if (subj, item) in holds_pairs:
        base_label = 0
    elif item in complete_items and subj in complete_items:
        base_label = 1
    else:
        base_label = 2
    if op == "NOT":
        return 1 if base_label == 0 else (0 if base_label == 1 else 2)
    return base_label


def find_subphrase_span_idx(txt: str, w_spans: list[tuple[int, int]], phrase: str, max_span_words: int = 4) -> int:
    """Locate the contiguous word-span index matching `phrase` cleanly (used for training targets & diagnostics ONLY)."""
    words = [txt[s:e] for s, e in w_spans]
    cands = contiguous_span_indices(len(words), max_span_words=max_span_words)
    matches = [idx for idx, (i, j) in enumerate(cands) if " ".join(words[i : j + 1]) == phrase]
    if len(matches) != 1:
        raise ValueError(f"Expected unique match for {phrase!r} in {words!r}, got {matches}")
    return matches[0]


def annotate_gold_spans(built_item: dict, question_text: str, max_span_words: int = 4) -> dict:
    """
    DIAGNOSTIC / AUX-TRAINING ONLY:
    Returns exact span indices inside `q_spans` and `c_spans` for role diagnostics and
    optional training-time auxiliary span supervision. NEVER called inside inference paths.
    """
    txt = built_item["text"]
    spans = built_item["spans"]
    cq = compile_question_07(question_text)
    qs, qe = spans["q"]
    qws = word_spans(txt, qs, qe)
    q_subj_idx = find_subphrase_span_idx(txt, qws, cq["subject"], max_span_words=max_span_words)
    q_obj_idx = find_subphrase_span_idx(txt, qws, cq["item"], max_span_words=max_span_words)

    cand_info = []
    for j in range(built_item["n_candidates"]):
        cs, ce = spans[f"c{j}"]
        csent = txt[cs:ce]
        parsed = _parse_fact_07(csent)
        assert parsed is not None and parsed[0] == "HOLDS", f"Non-HOLDS candidate: {csent!r}"
        _, (h, o), is_pas = parsed
        cws = word_spans(txt, cs, ce)
        h_idx = find_subphrase_span_idx(txt, cws, h, max_span_words=max_span_words)
        o_idx = find_subphrase_span_idx(txt, cws, o, max_span_words=max_span_words)
        arg1_idx, arg2_idx = (o_idx, h_idx) if is_pas else (h_idx, o_idx)
        cand_info.append(
            {
                "arg1_idx": arg1_idx,
                "arg2_idx": arg2_idx,
                "holder_idx": h_idx,
                "held_idx": o_idx,
                "is_passive": is_pas,
                "is_decisive": (h == cq["subject"] and o == cq["item"]),
            }
        )
    return {
        "q_subj_idx": q_subj_idx,
        "q_obj_idx": q_obj_idx,
        "cands": cand_info,
    }


def _render_custom_world(
    subj: str,
    item: str,
    holds_pairs: list[tuple[str, str]],
    bystanders: list[str],
    complete_both: bool,
    holds_fn,
    inv_fn,
    closure_str: str,
    q_fn,
    seed: int,
    swap_query: bool = False,
    operator_id: str = "IDENTITY",
    order_mode: str = "shuffle",
    anchor_pair: tuple[str, str] | None = None,
    extra_complete: list[str] | None = None,
    filter_mode: str = "ub09",
) -> dict:
    comp_set = {bystanders[0], bystanders[1]}
    if complete_both:
        comp_set.update([subj, item])
    if extra_complete:
        comp_set.update(extra_complete)
    comp = sorted(comp_set)

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    base_label = w04._latent_label(holds_pairs, comp_set, q_subj, q_item)
    label = (1 if base_label == 0 else (0 if base_label == 1 else 2)) if operator_id == "NOT" else base_label
    q = q_fn(q_subj, q_item)

    holds_sents = [holds_fn(h, o) for (h, o) in holds_pairs]
    nonholds_sents = [
        f"{bystanders[0]} borders {bystanders[1]}.",
        f"Log marks {bystanders[2]} verified.",
    ]
    if order_mode == "shuffle":
        body = holds_sents + nonholds_sents
        random.Random(seed).shuffle(body)
    else:
        assert anchor_pair is not None
        anchor_sent = holds_fn(*anchor_pair)
        others = [s for s in holds_sents if s != anchor_sent] + nonholds_sents
        random.Random(seed).shuffle(others)
        body = [anchor_sent, *others] if order_mode == "decisive_first" else [*others, anchor_sent]

    obs = " ".join([*body, inv_fn(comp), closure_str])
    return {
        "observation_text": obs,
        "question": q,
        "label": label,
        "completeness_bit": int(complete_both),
        "subject": q_subj,
        "item": q_item,
        "holds_count": len(holds_pairs),
        "operator_id": operator_id,
        "filter_mode": filter_mode,
    }


def _dstream_10(subj: str, item: str, ds: list[str], mode: str) -> list[tuple[str, str]]:
    if mode == "reversed":
        return [(item, subj), (subj, ds[0]), (ds[1], item), (subj, ds[2]), (ds[3], item), (subj, ds[4]), (ds[5], item), (subj, ds[6]), (ds[7], item), (subj, ds[8])]
    if mode == "subj":
        return [(subj, ds[0]), (subj, ds[1]), (subj, ds[2]), (subj, ds[3]), (subj, ds[4]), (subj, ds[5]), (subj, ds[6]), (subj, ds[7]), (subj, ds[8]), (subj, ds[9])]
    return [(ds[0], item), (ds[1], item), (ds[2], item), (ds[3], item), (ds[4], item), (ds[5], item), (ds[6], item), (ds[7], item), (ds[8], item), (ds[9], item)]


def build_07_train_worlds(n_families: int = 180) -> list[dict]:
    """
    TRAIN_07 (180 families x 6 rows = 1,080 balanced training rows):
    Covers modifiers (prefix/suffix/both), extra clause mentions, question preambles,
    active/passive grammar diversity, K in {1..10}, query swaps, negations, and multi-word entities.
    """
    rows = []
    for fam_idx in range(n_families):
        fam_id = f"FF07_TRAIN:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff07_train_pool", fam_idx))
        use_multi = (fam_idx % 4 == 3)
        if use_multi:
            multi_pick = rng.sample(TRAIN07_MULTI_NAMES, 4)
            singles = rng.sample(TRAIN07_SINGLE_NAMES, 22)
            subj, item = multi_pick[0], multi_pick[1]
            ds = [multi_pick[2], *singles[:9]]
            us = [multi_pick[3], *singles[9:22]]
        else:
            ents = rng.sample(TRAIN07_SINGLE_NAMES, 24)
            subj, item = ents[0], ents[1]
            ds, us = ents[2:12], ents[12:24]

        inv_fn = lambda comp: f"Verified registry logs list: {', '.join(comp)}."
        clo_str = "Items absent from verified registry logs have no holders; unlisted items remain unverified."
        mod_a, mod_b, qmod = us[3], us[4], us[5]

        def _add(view: str, state: int, world: dict, k_size: int):
            rows.append(
                {
                    **world,
                    "family_id": fam_id,
                    "view": view,
                    "state_idx": state,
                    "k_size": k_size,
                    "split": "train_07",
                }
            )

        state = fam_idx % 3
        comp = (fam_idx % 2 == 0) if state == 0 else (state == 1)
        k_sz = (1, 2, 3, 5, 8, 10)[fam_idx % 6]
        dstr = _dstream_10(subj, item, ds, ("reversed", "subj", "obj")[fam_idx % 3])
        h_pairs = ([(subj, item)] + dstr[: k_sz - 1]) if state == 0 else dstr[:k_sz]

        is_pas = (fam_idx % 2 == 1)
        base_h = (lambda h, o: f"{o} is held by {h}.") if is_pas else (lambda h, o: f"{h} holds {o}.")
        alt_h = (lambda h, o: f"{o} sits under watch of {h}.") if (fam_idx % 3 == 0) else ((lambda h, o: f"{o} is guarded by {h}.") if is_pas else (lambda h, o: f"{h} keeps {o} securely."))

        # 1. Clean dense K + base question
        q_base = lambda s, i: (f"Is {s} holding {i}?" if is_pas else f"Does {s} hold {i}?")
        _add("tr07_base", state, _render_custom_world(subj, item, h_pairs, us, comp, base_h, inv_fn, clo_str, q_base, stable_seed("tr07_1", fam_idx), extra_complete=us[6:9] if k_sz <= 3 else None), k_sz)

        # 2. Query-swap reversal (forces directional holder != held under weak world loss!)
        k_sw = (1, 3, 5, 8)[fam_idx % 4]
        h_sw = [(subj, item)] + _dstream_10(subj, item, ds, "subj")[: k_sw - 1]
        _add("tr07_swap", 0, _render_custom_world(subj, item, h_sw, us, (fam_idx % 2 == 1), alt_h, inv_fn, clo_str, q_base, stable_seed("tr07_2", fam_idx), swap_query=True), k_sw)

        # 3. Prefix/Suffix/Both clause modifiers
        mod_kind = fam_idx % 3
        if mod_kind == 0:
            mod_h = (lambda h, o: f"According to {mod_a}, {o} is held by {h}.") if is_pas else (lambda h, o: f"According to {mod_a}, {h} holds {o}.")
        elif mod_kind == 1:
            mod_h = (lambda h, o: f"{o} is held by {h} under witness {mod_a}.") if is_pas else (lambda h, o: f"{h} holds {o} near {mod_a}.")
        else:
            mod_h = (lambda h, o: f"While {mod_a} watches, {o} is held by {h} inside {mod_b}.") if is_pas else (lambda h, o: f"While {mod_a} watches, {h} holds {o} inside {mod_b}.")
        st3 = (state + 1) % 3
        c3 = (fam_idx % 2 == 1) if st3 == 0 else (st3 == 1)
        k3 = (1, 5, 8)[fam_idx % 3]
        hp3 = ([(subj, item)] + dstr[: k3 - 1]) if st3 == 0 else dstr[:k3]
        _add("tr07_mod", st3, _render_custom_world(subj, item, hp3, us, c3, mod_h, inv_fn, clo_str, q_base, stable_seed("tr07_3", fam_idx)), k3)

        # 4. Question preamble with distractor + no-'that' syntax + claim paraphrase diversity
        st4 = (state + 2) % 3
        c4 = (fam_idx % 2 == 0) if st4 == 0 else (st4 == 1)
        k4 = (1, 3, 5)[fam_idx % 3]
        hp4 = ([(subj, item)] + dstr[: k4 - 1]) if st4 == 0 else dstr[:k4]
        q4_kind = fam_idx % 3
        if q4_kind == 0:
            q4 = lambda s, i: f"Does ledger entry signed by {qmod} confirm {s} holds {i}?"
        elif q4_kind == 1:
            q4 = lambda s, i: f"Do certified notes from {qmod} show {s} holds {i}?"
        else:
            q4 = lambda s, i: f"Is the claim that {s} holds {i} true?"
        _add("tr07_qpre", st4, _render_custom_world(subj, item, hp4, us, c4, base_h, inv_fn, clo_str, q4, stable_seed("tr07_4", fam_idx)), k4)

        # 5. Combined alt grammar + modifier + q_preamble at varied K
        q5 = lambda s, i: f"Do certified notes from {qmod} show {s} holds {i}?"
        st5 = (fam_idx + 1) % 3
        c5 = (fam_idx % 2 == 0) if st5 == 0 else (st5 == 1)
        k5 = (1, 5, 8)[(fam_idx + 1) % 3]
        hp5 = ([(subj, item)] + dstr[: k5 - 1]) if st5 == 0 else dstr[:k5]
        _add("tr07_combo", st5, _render_custom_world(subj, item, hp5, us, c5, mod_h, inv_fn, clo_str, q5, stable_seed("tr07_5", fam_idx)), k5)

        # 6. Alt predicate (passive <-> active contrast with clean query)
        is_pas6 = not is_pas
        alt_h6 = (lambda h, o: f"{o} sits under watch of {h}.") if is_pas6 else (lambda h, o: f"{h} keeps {o} securely.")
        q6 = lambda s, i: f"Does {s} hold {i}?"
        st6 = (fam_idx + 2) % 3
        c6 = (fam_idx % 2 == 1) if st6 == 0 else (st6 == 1)
        _add("tr07_altpred", st6, _render_custom_world(subj, item, ([(subj, item)] + dstr[:4]) if st6 == 0 else dstr[:5], us, c6, alt_h6, inv_fn, clo_str, q6, stable_seed("tr07_6", fam_idx)), 5)

    return rows


def generate_07_dev_stress(n_families: int = 40) -> list[dict]:
    """DEV_07 diagnostic suite combining FF06C stress, FF06A failures/active ladder, and dev multi-word."""
    rows = []
    # Reuse FF06A failure + ladder subset & FF06C stress as dev data (keep n_families=60 for parity with 06)
    ev06a = [
        r for r in w06.generate_06a_prospective(n_families=60)
        if r["view"] in {
            "ladder06_active_k1", "ladder06_active_k8", "ladder06_active_k10",
            "unseen06_guards_k1", "unseen06_guards_k5",
            "unseen06_steward_k5", "unseen06_lodged_k1", "unseen06_lodged_k5", "unseen06_audit_k1",
        }
    ]
    ev06c = w06.generate_06c_role_stress(n_families=60)
    rows.extend([{**r, "split": "dev_06"} for r in ev06a])
    rows.extend([{**r, "split": "dev_06c"} for r in ev06c])

    # Small dev multi-word slice with Azure Valley etc.
    inv_fn = lambda comp: f"Verified registry logs list: {', '.join(comp)}."
    clo_str = "Items absent from verified registry logs have no holders; unlisted items remain unverified."
    for fam_idx in range(n_families):
        rng = random.Random(stable_seed("ff07_dev_mw", fam_idx))
        m_pick = rng.sample(DEV07_MULTI_NAMES, 6)
        subj, item = m_pick[0], m_pick[1]
        ds, us = m_pick[2:4], m_pick[4:6] + ["Drel7_dev_placeholder"]
        # Use valid DEV07 names for bystanders
        us = m_pick[4:6] + [m_pick[2]]
        mod = m_pick[3]
        h_fn = (lambda h, o: f"According to {mod}, {o} is held by {h}.") if (fam_idx % 2 == 1) else (lambda h, o: f"According to {mod}, {h} holds {o}.")
        q_fn = lambda s, i: f"Does the registry confirm that {s} holds {i}?"
        for state in range(3):
            hp = [(subj, item)] if state == 0 else [(item, subj)]
            cb = (fam_idx % 2 == 0) if state == 0 else (state == 1)
            w = _render_custom_world(subj, item, hp, us, cb, h_fn, inv_fn, clo_str, q_fn, stable_seed("dev_mw_w", fam_idx, state))
            rows.append({**w, "family_id": f"DEV07_MW:F{fam_idx:03d}", "view": "dev07_multiword_k1", "state_idx": state, "k_size": 1, "split": "dev_07"})
    return rows


def generate_07_prospective_eval(n_families: int = 60) -> list[dict]:
    """
    FROZEN PROSPECTIVE FF-LFM3-07 EVALUATION POPULATION:
    Completely fresh entities (single BPE-varied + multi-word + shared-prefix traps),
    unseen clause modifiers, unseen active/passive predicates, unseen question preambles,
    dense K in {1, 3, 5, 6, 8, 10}, order/filler invariance, swaps, and meaning-changing pairs.
    """
    rows = []
    inv_fn = lambda comp: f"Sealed records certify: {', '.join(comp)}."
    clo_str = "Items missing from sealed records have no holders; unrecorded items remain unverified."

    for fam_idx in range(n_families):
        fam_id = f"FF07_EVAL:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff07_eval_ent", fam_idx))
        singles = rng.sample(FRESH07_SINGLE_NAMES, 26)
        subj, item = singles[0], singles[1]
        ds, us = singles[2:14], singles[14:26]
        dstr = _dstream_10(subj, item, ds, ("reversed", "subj", "obj")[fam_idx % 3])
        d_noswap = _dstream_10(subj, item, ds, ("subj", "obj")[fam_idx % 2])
        sup_comp = (fam_idx % 2 == 0)

        def _h(st, kz):
            return ([(subj, item)] + dstr[: kz - 1]) if st == 0 else dstr[:kz]

        def _cb(st):
            return sup_comp if st == 0 else (st == 1)

        def _add(view: str, st: int, world: dict, kz: int):
            rows.append({**world, "family_id": fam_id, "view": view, "state_idx": st, "k_size": kz, "split": "prospective_07"})

        mod_a, mod_b, qmod1, qmod2 = us[2], us[3], us[4], us[5]
        is_pas = (fam_idx % 2 == 1)
        act_h = lambda h, o: f"{h} holds {o}."
        q_base = lambda s, i: f"Does {s} hold {i}?"

        # 1. Dense evidence ladder K in {1, 3, 5, 6, 8, 10} (unseen entities, active_02)
        for kz in (1, 3, 5, 6, 8, 10):
            for st in range(3):
                _add(f"eval07_active_k{kz}", st, _render_custom_world(subj, item, _h(st, kz), us, _cb(st), act_h, inv_fn, clo_str, q_base, stable_seed("ev07_act", fam_idx, kz, st)), kz)

        # 2. Exact-identity near-collision traps (e.g. Alton10 vs Alton104 at K=1 and K=6)
        trap_s, trap_s_alt = FRESH07_TRAP_SINGLES[fam_idx % len(FRESH07_TRAP_SINGLES)]
        trap_o, trap_o_alt = FRESH07_TRAP_SINGLES[(fam_idx + 1) % len(FRESH07_TRAP_SINGLES)]
        trap_d = [(trap_s_alt, trap_o), (trap_s, trap_o_alt), (trap_o, trap_s), (trap_s_alt, trap_o_alt), (trap_s, ds[0]), (ds[1], trap_o)]
        for kz in (1, 6):
            for st in range(3):
                hp = ([(trap_s, trap_o)] + trap_d[: kz - 1]) if st == 0 else trap_d[:kz]
                _add(f"eval07_trap_digit_k{kz}", st, _render_custom_world(trap_s, trap_o, hp, us, _cb(st), act_h, inv_fn, clo_str, q_base, stable_seed("ev07_trap", fam_idx, kz, st)), kz)

        # 3. Unseen multi-word entities + shared-prefix traps (e.g. Northern Research Consortium vs Syndicate)
        mw_pick = rng.sample(FRESH07_MULTI_NAMES, 6)
        # Ensure we include at least one true prefix-pair pair when available
        pair_bases = [
            ("Northern Research Consortium", "Northern Research Syndicate"),
            ("Granite Harbor Vault", "Granite Harbor Trust"),
            ("Emerald Ridge Bureau", "Emerald Ridge Ledger"),
            ("Copper Pine Annex", "Copper Pine Depot"),
        ]
        m_s, m_s_trap = pair_bases[fam_idx % len(pair_bases)]
        m_o, m_o_trap = pair_bases[(fam_idx + 1) % len(pair_bases)]
        m_ds = [m_s_trap, m_o_trap] + [m for m in mw_pick if m not in {m_s, m_s_trap, m_o, m_o_trap}]
        m_dlist = [(m_s_trap, m_o), (m_s, m_o_trap), (m_o, m_s), (m_ds[2], m_o), (m_s, m_ds[3])]
        m_mod = m_ds[4] if len(m_ds) > 4 else mod_a
        m_h = (lambda h, o: f"Per charter from {m_mod}, {o} is held by {h}.") if is_pas else (lambda h, o: f"Per charter from {m_mod}, {h} holds {o}.")
        m_q = lambda s, i: f"Do sealed records signed by {qmod1} establish {s} holds {i}?"
        for kz in (1, 5):
            for st in range(3):
                hp = ([(m_s, m_o)] + m_dlist[: kz - 1]) if st == 0 else m_dlist[:kz]
                _add(f"eval07_multiword_trap_k{kz}", st, _render_custom_world(m_s, m_o, hp, m_ds[-3:] if len(m_ds) >= 3 else us, _cb(st), m_h, inv_fn, clo_str, m_q, stable_seed("ev07_mw", fam_idx, kz, st)), kz)

        # 4. Unseen clause modifiers (single prefix, single suffix, double both) at K=1 and K=5
        mod_specs = [
            ("mod_prefix", (lambda h, o: f"Per charter from {mod_a}, {o} is held by {h}.") if is_pas else (lambda h, o: f"Per charter from {mod_a}, {h} holds {o}.")),
            ("mod_suffix", (lambda h, o: f"{o} is held by {h} on behalf of {mod_a}.") if is_pas else (lambda h, o: f"{h} holds {o} on behalf of {mod_a}.")),
            ("mod_both", (lambda h, o: f"After {mod_a} audits, {o} is held by {h} within {mod_b}.") if is_pas else (lambda h, o: f"After {mod_a} audits, {h} holds {o} within {mod_b}.")),
        ]
        for mtag, mh_fn in mod_specs:
            for kz in (1, 5):
                for st in range(3):
                    _add(f"eval07_{mtag}_k{kz}", st, _render_custom_world(subj, item, _h(st, kz), us, _cb(st), mh_fn, inv_fn, clo_str, q_base, stable_seed("ev07_mod", fam_idx, mtag, kz, st)), kz)

        # 5. Brand-new unseen grammatical constructions (non-endpoint active & passive)
        gram_specs = [
            ("unseen07_administers", lambda h, o: f"{h} administers {o} cleanly."),
            ("unseen07_manages", lambda h, o: f"Under charter, {h} manages {o} directly."),
            ("unseen07_entrusted_seal", lambda h, o: f"{o} remains entrusted unto {h} under seal."),
            ("unseen07_safeguarded", lambda h, o: f"{o} is safeguarded through {h} exclusively."),
            ("unseen07_oversight", lambda h, o: f"{o} rests under oversight of {h}."),
        ]
        for gtag, gh_fn in gram_specs:
            for kz in (1, 5):
                for st in range(3):
                    _add(f"eval07_{gtag}_k{kz}", st, _render_custom_world(subj, item, _h(st, kz), us, _cb(st), gh_fn, inv_fn, clo_str, q_base, stable_seed("ev07_gr", fam_idx, gtag, kz, st)), kz)

        # 6. Unseen question preambles (1 and 2 distractors, plus NOT operator wrap)
        qpre_specs = [
            ("qpre_sealed", lambda s, i: f"Do sealed records signed by {qmod1} establish {s} holds {i}?", "IDENTITY"),
            ("qpre_whether", lambda s, i: f"Does the charter filed with {qmod1} confirm whether {s} holds {i}?", "IDENTITY"),
            ("qpre_two_ents", lambda s, i: f"Per review by {qmod1} and {qmod2}, does {s} currently hold {i}?", "IDENTITY"),
            ("qpre_two_ents_neg", lambda s, i: f"Per review by {qmod1} and {qmod2}, does {s} currently not hold {i}?", "NOT"),
        ]
        for qtag, qf, op_id in qpre_specs:
            base_c = (lambda h, o: f"After {mod_a} audits, {o} is held by {h} within {mod_b}.") if is_pas else (lambda h, o: f"After {mod_a} audits, {h} holds {o} within {mod_b}.")
            for kz in (1, 5):
                for st in range(3):
                    _add(f"eval07_{qtag}_k{kz}", st, _render_custom_world(subj, item, _h(st, kz), us, _cb(st), base_c, inv_fn, clo_str, qf, stable_seed("ev07_qp", fam_idx, qtag, kz, st), operator_id=op_id), kz)

        # 7. Order invariance, filler invariance, query swaps, and meaning-changing pairs
        rev6 = _dstream_10(subj, item, ds, "reversed")[:6]
        for st in range(3):
            hp = ([(subj, item)] + dstr[:5]) if st == 0 else rev6
            anc = (subj, item) if st == 0 else (item, subj)
            s_o = stable_seed("ev07_ord", fam_idx, st)
            _add("eval07_order_first_k6", st, _render_custom_world(subj, item, hp, us, _cb(st), act_h, inv_fn, clo_str, q_base, s_o, order_mode="decisive_first", anchor_pair=anc), 6)
            _add("eval07_order_last_k6", st, _render_custom_world(subj, item, hp, us, _cb(st), act_h, inv_fn, clo_str, q_base, s_o, order_mode="decisive_last", anchor_pair=anc), 6)
            b1 = [(subj, item)] if st == 0 else [dstr[0]]
            _add("eval07_filler_inv_k8", st, _render_custom_world(subj, item, b1, us, _cb(st), act_h, inv_fn, clo_str, q_base, stable_seed("ev07_fil", fam_idx, st), extra_complete=us[2:10]), 1)

        # Swaps on mod_both and unseen07_safeguarded
        for stag, hfn in [("swap_mod_both", mod_specs[2][1]), ("swap_safeguarded", gram_specs[3][1])]:
            for kz in (1, 5):
                h_sw = [(subj, item)] + d_noswap[: kz - 1]
                _add(f"eval07_{stag}_k{kz}", 0, _render_custom_world(subj, item, h_sw, us, sup_comp, hfn, inv_fn, clo_str, q_base, stable_seed("ev07_sw", fam_idx, stag, kz), swap_query=True), kz)

        # Meaning-changing transitions on unseen double modifier
        mb_h = mod_specs[2][1]
        for lvl, kd in [("low", 1), ("high", 5)]:
            db = dstr[:kd]
            sm = stable_seed("ev07_mc", fam_idx, kd)
            _add(f"eval07_mc_base_unk_{lvl}", 2, _render_custom_world(subj, item, db, us, False, mb_h, inv_fn, clo_str, q_base, sm), kd)
            _add(f"eval07_mc_unk_to_sup_{lvl}", 0, _render_custom_world(subj, item, db + [(subj, item)], us, False, mb_h, inv_fn, clo_str, q_base, sm), kd + 1)
            _add(f"eval07_mc_unk_to_cont_{lvl}", 1, _render_custom_world(subj, item, db, us, True, mb_h, inv_fn, clo_str, q_base, sm), kd)

    return rows
