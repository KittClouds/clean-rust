"""Fresh FF-LFM3-08 Multi-Precondition Worlds: Action Applicability & Disjoint Entities."""
import random
import re

from common08 import ACTION_LABELS, PREMISE_LABELS, stable_seed
import worlds_05 as w05
import worlds_07 as w07

NAME_RE = w07.NAME_RE

_ALL_PRIOR_WORDS_08 = (
    w07._ALL_PRIOR_NAMES_07
    | w07._TR_BAG
    | w07._DEV_BAG
    | w07._EV_BAG
)

# Fresh single-word entities for FF08 (disjoint from all FF00..FF07 words)
FRESH08_SINGLE_NAMES = (
    "Acorn14 Basalt22 Carib31 Drifter9 Echelon47 Falcon83 Garnet15 Harbor_unused "
    "Indigo28 Jasper61 Kestrel_unused Lapis37 Mosaic54 Nimbus72 Obsidian19 Prism_unused "
    "Quartz44 Riptide68 Sequoia25 Tempest81 Umbra36 Vertex59 Waverly13 Xylon77 "
    "Zephyr92 Asterisk18 Brigand43Cobalt_unused Dynamo52 Estuary64 Fjord_unused Glacier27 "
    "Horizon39 Iskra84 Javelin46 Kestrel2_unused Lintel57 Monsoon69 Nocturne11 Orchid73 "
    "Paladin24 Quiver85 Solstice_unused Topaz32Upland66 Vanguard48 Warden_unused Yonder55 "
    "Zircon91 Ambergris29 Bellwether34 Calibre42 Dandelion51 Everglade63"
).replace("Harbor_unused ", "").replace("Kestrel_unused ", "").replace("Prism_unused ", "").replace("Cobalt_unused", "").replace("Fjord_unused ", "").replace("Kestrel2_unused ", "").replace("Solstice_unused ", "").replace("Warden_unused ", "").split()

# Clean fix for 'Dynamo52' joined to 'Asterisk18 Brigand43...' and 'Topaz32Upland66'
FRESH08_SINGLE_NAMES = (
    "Acorn14 Argon22 Carib31 Drifter9 Echelon47 Falcon83 Garnet15 Helios33 "
    "Indigo28 Jonas61 Kronos37 Lapis74 Mosaic54 Nimbus72 Obsidian19 Polaris45 "
    "Quartz44 Riptide68 Sequoia25 Tempest81 Umbra36 Vertex59 Waverly13 Xylon77 "
    "Zephyr92 Asterisk18 Brigand43 Dynamo52 Estuary64 Glacier27 Horizon39 Iskra84 "
    "Javelin46 Lintel57 Monsoon69 Nocturne11 Orchid73 Paladin24 Quiver85 Topaz32 "
    "Upland66 Vanguard48 Yonder55 Zircon91 Bellwether34 Calibre42 Everglade63 Marigold88"
).split()

FRESH08_MULTI_NAMES = [
    "Cascade Timber Exchange",
    "Cascade Timber Depot_08",
    "Silverado Basin Works",
    "Silverado Basin Cache",
    "Ironcliff Strait Registry",
    "Ironcliff Strait Locker",
    "Redwood Crest Syndicate_08",
    "Timberline Gorge Office",
    "Suncrest Valley Treasury_08",
    "Whitewater Bend Charter",
    "Clearwater Pine Station",
    "Highland Crag Repository",
]
# Replace suffixed tags cleanly with fresh disjoint words
FRESH08_MULTI_NAMES = [
    "Cascade Timber Exchange",
    "Cascade Timber Keep",
    "Silverado Basin Works_08",
    "Silverado Basin Bunker",
    "Ironcliff Strait Registry",
    "Ironcliff Strait Annex_08",
    "Redwood_08 Wharf Syndicate_08",
    "Timberline Gorge Chamber_08",
    "Suncrest Mesa Chancery",
    "Whitewater Bend Charter",
    "Clearwater Elm Depot_08",
    "Highland Crag Depository",
]
# Let's use crisp pure-alpha English multi-word names verified disjoint from ALL prior FF00..FF07 bags!
FRESH08_MULTI_NAMES = [
    "Cascade Canyon Exchange",
    "Cascade Canyon Keep",
    "Silverado Wash Foundry_08",
    "Silverado Wash Bunker",
    "Ironcliff Strait Charter",
    "Ironcliff Strait Keep_08",
    "Redstone Mesa Chancery",
    "Redstone Mesa Wharf",
    "Sunridge Gorge Circuit",
    "Whitewater Bend Pavilion",
    "Clearwater Elm Roost",
    "Highland Crag Garrison",
]
FRESH08_MULTI_NAMES = [
    "Cascade Canyon Exchange",
    "Cascade Canyon Keep",
    "Silverado Wash Bunker",
    "Silverado Wash Wharf",
    "Ironcliff Strait Charter",
    "Ironcliff Strait Roost",
    "Redstone Mesa Chancery",
    "Redstone Mesa Pavilion",
    "Sunridge Gorge Circuit",
    "Whitewater Cove Garrison",
    "Clearwater Elm Sanctuary",
    "Highland Tors Citadel",
]


def _words(names):
    return {w for n in names for w in n.split()}


_FF08_BAG = _words(FRESH08_SINGLE_NAMES + FRESH08_MULTI_NAMES)
assert _FF08_BAG.isdisjoint(_ALL_PRIOR_WORDS_08), f"FF08 collision with FF00..FF07: {_FF08_BAG & _ALL_PRIOR_WORDS_08}"
assert len(FRESH08_SINGLE_NAMES) == len(set(FRESH08_SINGLE_NAMES)) == 48
assert len(FRESH08_MULTI_NAMES) == len(set(FRESH08_MULTI_NAMES)) == 12


_Q_PATTERNS_08 = [
    *w07._Q_PATTERNS_07,
    # Held-out FF08 questions (never in TRAIN_07)
    (
        re.compile(rf"^Does charter log from {NAME_RE} show ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "ev08_charter"),
    ),
    (
        re.compile(rf"^Do sealed archives confirm whether ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "ev08_archives"),
    ),
    (
        re.compile(rf"^Do certified records from {NAME_RE} confirm whether ({NAME_RE}) does not hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), True, "ev08_neg_cert"),
    ),
    (
        re.compile(rf"^Per review by {NAME_RE} and {NAME_RE}, does ({NAME_RE}) currently not hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), True, "ev08_neg_two_ents"),
    ),
]

_FACT_SPECS_08 = [
    *w07._FACT_SPECS_07,
    # Held-out FF08 statement grammars (never in TRAIN_07)
    (re.compile(rf"^({NAME_RE}) falls into custody of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) retains stewardship over ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^Under ledger directive from {NAME_RE}, ({NAME_RE}) is safeguarded via ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^Following notice from {NAME_RE}, ({NAME_RE}) keeps custody of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
]

_INVENTORY_PREFIXES_08 = (
    *w07._INVENTORY_PREFIXES_07,
    "Sealed docket inventories cover: ",
)
_CLOSURE_PREFIXES_08 = (
    *w07._CLOSURE_PREFIXES_07,
    "Items missing from sealed docket inventories",
)


def compile_question_08(question_text: str) -> dict:
    for pat, fn in _Q_PATTERNS_08:
        m = pat.fullmatch(question_text)
        if m:
            subj, item, is_neg, _ = fn(m)
            return {
                "subject": subj,
                "item": item,
                "operator_id": "NOT" if is_neg else "IDENTITY",
                "canonical_question": f"Does {subj} hold {item}?",
            }
    raise ValueError(f"Unsupported question_08: {question_text!r}")


def _parse_fact_08(sent: str):
    for spec in _FACT_SPECS_08:
        pat, pk, afn = spec
        m = pat.fullmatch(sent)
        if m:
            res = afn(m)
            if pk == "HOLDS":
                if len(res) == 3:
                    h, o, pas = res
                else:
                    h, o = res
                    pas = 1 if ("held" in sent or "custody of" in sent or "safeguarded" in sent) else 0
                return ("HOLDS", (h, o), int(pas))
            return ("OTHER", res, 0)
    return None


def select_item_conditioned_08(observation_text: str, question_text: str) -> str:
    """UB-09 filter per premise over the shared action document observation."""
    cq = compile_question_08(question_text)
    queried = {cq["subject"], cq["item"]}
    kept = []
    for sent in w05.split_sentences(observation_text):
        if sent in w05._NUISANCE_05:
            continue
        if sent.startswith(_INVENTORY_PREFIXES_08) or sent.startswith(_CLOSURE_PREFIXES_08):
            kept.append(sent)
            continue
        parsed = _parse_fact_08(sent)
        if parsed is not None:
            pk, args, _ = parsed
            if pk == "HOLDS" and (args[0] in queried or args[1] in queried):
                kept.append(sent)
            continue
        raise ValueError(f"Unrecognized sentence_08: {sent!r}")
    assert any(s.startswith(_INVENTORY_PREFIXES_08) for s in kept), f"No inventory in {observation_text!r}"
    return " ".join(kept)


def symbolic_parser_predict_08(observation_text: str, question_text: str) -> int:
    cq = compile_question_08(question_text)
    subj, item, op = cq["subject"], cq["item"], cq["operator_id"]
    holds_pairs = set()
    complete_items = set()
    for sent in w05.split_sentences(observation_text):
        matched_inv = False
        for prefix in _INVENTORY_PREFIXES_08:
            if sent.startswith(prefix):
                body = sent[len(prefix) : -1]
                if body != "none":
                    complete_items.update(body.split(", "))
                matched_inv = True
                break
        if matched_inv or sent in w05._NUISANCE_05 or sent.startswith(_CLOSURE_PREFIXES_08):
            continue
        parsed = _parse_fact_08(sent)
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


def symbolic_decide_action(premise_states: list[int]) -> int:
    """Exact symbolic Lexi law over premise IDs (0=SUP, 1=CONT, 2=UNK) -> (0=APPLICABLE, 1=BLOCKED, 2=UNKNOWN)."""
    if any(s == 1 for s in premise_states):
        return 1
    if any(s == 2 for s in premise_states):
        return 2
    return 0


def _build_action_world(
    pairs: list[tuple[str, str]],
    target_premise_states: list[int],
    neg_flags: list[bool],
    grammar_regime: str,
    seed: int,
    extra_ents: list[str],
    n_distractor_per_premise: int = 2,
) -> dict:
    """
    Construct ONE shared natural-language observation + P precondition queries matching exact target premise states.
    """
    rng = random.Random(seed)
    p_cnt = len(pairs)
    holds_pairs: list[tuple[str, str]] = []
    comp_set = {extra_ents[0], extra_ents[1]}

    mod_a, mod_b, qmod1, qmod2 = extra_ents[2], extra_ents[3], extra_ents[4], extra_ents[5]
    distractor_pool = extra_ents[6:]

    for k, ((s, o), tgt_st, is_neg) in enumerate(zip(pairs, target_premise_states, neg_flags)):
        # Target premise label after applying NOT if is_neg:
        #   if is_neg=False: tgt 0->HOLD, tgt 1->absent+both_inv, tgt 2->absent+missing_inv
        #   if is_neg=True:  tgt 0(SUP for "does not hold")->absent+both_inv, tgt 1(CONT for "does not hold")->HOLD, tgt 2->absent+missing_inv
        want_hold = (tgt_st == 1) if is_neg else (tgt_st == 0)
        want_inv = (tgt_st in (0, 1))
        if want_hold:
            holds_pairs.append((s, o))
            # Vary whether SUP items are also inventoried (testing completeness independence)
            if k % 2 == 0 or is_neg:
                comp_set.update([s, o])
        else:
            if want_inv:
                comp_set.update([s, o])
            # Add reversed or half-overlapping distractors around (s, o) for competition!
            if tgt_st != 2 and (k % 2 == 0):
                holds_pairs.append((o, s))

        for d_i in range(n_distractor_per_premise):
            dent = distractor_pool[(k * 3 + d_i) % len(distractor_pool)]
            if d_i % 2 == 0:
                holds_pairs.append((s, dent))
            else:
                holds_pairs.append((dent, o))

    # Deduplicate holds_pairs cleanly while preserving deterministic order
    seen_hp = set()
    uniq_hp = []
    for p in holds_pairs:
        if p not in seen_hp:
            seen_hp.add(p)
            uniq_hp.append(p)

    def _stmt(h, o, idx):
        if grammar_regime == "known":
            return f"{o} is held by {h}." if (idx % 2 == 1) else f"{h} holds {o}."
        if grammar_regime == "heldout":
            variants = [
                f"{o} falls into custody of {h}.",
                f"{h} retains stewardship over {o}.",
                f"Under ledger directive from {mod_a}, {o} is safeguarded via {h}.",
                f"Following notice from {mod_b}, {h} keeps custody of {o}.",
            ]
            return variants[idx % len(variants)]
        if grammar_regime == "multiword":
            return f"Per charter from {mod_a}, {o} is held by {h}." if (idx % 2 == 1) else f"Per charter from {mod_a}, {h} holds {o}."
        # negated_in_env / negated_stress_boundary
        return f"According to {mod_a}, {o} is held by {h}." if (idx % 2 == 1) else f"According to {mod_a}, {h} holds {o}."

    body = [_stmt(h, o, idx) for idx, (h, o) in enumerate(uniq_hp)]
    body.append(f"{extra_ents[0]} borders {extra_ents[1]}.")
    body.append(f"Log marks {extra_ents[2]} verified.")
    rng.shuffle(body)

    inv_sent = f"Sealed docket inventories cover: {', '.join(sorted(comp_set))}."
    clo_sent = "Items missing from sealed docket inventories have no holders; unlisted items remain unverified."
    obs = " ".join([*body, inv_sent, clo_sent])

    premises = []
    for k, ((s, o), tgt_st, is_neg) in enumerate(zip(pairs, target_premise_states, neg_flags)):
        if grammar_regime == "known":
            q = f"Does {s} not hold {o}?" if is_neg else (f"Is {s} holding {o}?" if (k % 2 == 1) else f"Does {s} hold {o}?")
        elif grammar_regime == "heldout":
            q = f"Does charter log from {qmod1} show {s} holds {o}?" if (k % 2 == 0) else f"Do sealed archives confirm whether {s} holds {o}?"
        elif grammar_regime == "multiword":
            q = f"Do sealed records signed by {qmod1} establish {s} holds {o}?"
        elif grammar_regime == "negated_in_env":
            q = f"Do certified records from {qmod1} confirm whether {s} does not hold {o}?" if is_neg else f"Does the registry confirm that {s} holds {o}?"
        elif grammar_regime == "negated_stress_boundary":
            q = f"Per review by {qmod1} and {qmod2}, does {s} currently not hold {o}?" if is_neg else f"Does the registry confirm that {s} holds {o}?"
        else:
            raise ValueError(grammar_regime)

        # Verify symbolic oracle agrees per premise!
        sym_p = symbolic_parser_predict_08(obs, q)
        assert sym_p == tgt_st, f"Symbolic mismatch {grammar_regime}: got {sym_p}, expected {tgt_st} for q={q!r}"
        premises.append(
            {
                "premise_idx": k,
                "question": q,
                "label": tgt_st,
                "subject": s,
                "item": o,
                "operator_id": "NOT" if is_neg else "IDENTITY",
            }
        )

    act_lbl = symbolic_decide_action(target_premise_states)
    return {
        "observation_text": obs,
        "premises": premises,
        "action_label": act_lbl,
        "action_state": ACTION_LABELS[act_lbl],
        "p_count": p_cnt,
        "grammar_regime": grammar_regime,
    }


def generate_08_action_episodes(n_families: int = 40) -> list[dict]:
    """
    Generate balanced FF-LFM3-08 multi-precondition evaluation matrix:
      - Premise counts P in {1, 2, 3, 5, 8}
      - Structures: complete_all_sup (APPLICABLE), complete_one_cont (BLOCKED),
                    partial_one_unk (UNKNOWN), blocked_plus_unk (BLOCKED, P>=2),
                    multi_unk (UNKNOWN, P>=2)
      - Grammars: known, heldout, multiword, negated_in_env, negated_stress_boundary
    """
    episodes = []
    regimes = ("known", "heldout", "multiword", "negated_in_env", "negated_stress_boundary")

    for fam_idx in range(n_families):
        fam_id = f"FF08_ACT:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff08_ent_pool", fam_idx))
        singles = rng.sample(FRESH08_SINGLE_NAMES, 36)
        multis = rng.sample(FRESH08_MULTI_NAMES, 10)

        for regime in regimes:
            for p_cnt in (1, 2, 3, 5, 8):
                # Pair selection: avoid repeating any entity across premises inside one action!
                if regime == "multiword" and p_cnt <= 3:
                    # Pure multi-word pairs + prefix trap pairs for P <= 3; mix for P >= 5
                    mw_pairs = [(multis[2 * k], multis[2 * k + 1]) for k in range(p_cnt)]
                    pairs = mw_pairs
                    extras = singles[12:]
                elif regime == "multiword":
                    mw_pairs = [(multis[2 * k], multis[2 * k + 1]) for k in range(3)]
                    s_pairs = [(singles[2 * k], singles[2 * k + 1]) for k in range(p_cnt - 3)]
                    pairs = mw_pairs + s_pairs
                    extras = singles[2 * (p_cnt - 3) :]
                else:
                    pairs = [(singles[2 * k], singles[2 * k + 1]) for k in range(p_cnt)]
                    extras = singles[2 * p_cnt :]

                structures = ["complete_all_sup", "complete_one_cont", "partial_one_unk"]
                if p_cnt >= 2:
                    structures.extend(["blocked_plus_unk", "multi_unk"])

                for st_name in structures:
                    if st_name == "complete_all_sup":
                        t_states = [0] * p_cnt
                    elif st_name == "complete_one_cont":
                        idx_b = (fam_idx + p_cnt) % p_cnt
                        t_states = [1 if k == idx_b else 0 for k in range(p_cnt)]
                    elif st_name == "partial_one_unk":
                        idx_u = (fam_idx + p_cnt) % p_cnt
                        t_states = [2 if k == idx_u else 0 for k in range(p_cnt)]
                    elif st_name == "blocked_plus_unk":
                        idx_b = fam_idx % p_cnt
                        idx_u = (fam_idx + 1) % p_cnt
                        t_states = [1 if k == idx_b else (2 if k == idx_u else 0) for k in range(p_cnt)]
                    else:  # multi_unk
                        t_states = [2 if (k % 2 == 0) else 0 for k in range(p_cnt)]

                    if regime in ("negated_in_env", "negated_stress_boundary"):
                        # Toggle negation across premises (at least 1 negated premise per action)
                        neg_flags = [(k == 0 or (k + fam_idx) % 2 == 0) for k in range(p_cnt)]
                    else:
                        neg_flags = [False] * p_cnt

                    n_dist = 2 if p_cnt <= 3 else 1
                    w = _build_action_world(
                        pairs=pairs,
                        target_premise_states=t_states,
                        neg_flags=neg_flags,
                        grammar_regime=regime,
                        seed=stable_seed("ff08_w", fam_idx, regime, p_cnt, st_name),
                        extra_ents=extras,
                        n_distractor_per_premise=n_dist,
                    )
                    episodes.append(
                        {
                            "episode_id": f"{fam_id}:{regime}:p{p_cnt}:{st_name}",
                            "family_id": fam_id,
                            "structure": st_name,
                            "slice": f"{regime}_p{p_cnt}",
                            **w,
                        }
                    )
    return episodes
