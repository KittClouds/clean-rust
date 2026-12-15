"""Disjoint curriculum (TRAIN_09), FF08+stress dev suites (DEV_09), and untouched TERMINAL_09 worlds."""
import random
import re

from common09 import ACTION_LABELS, PREMISE_LABELS, contiguous_span_indices, stable_seed, word_spans
import worlds_05 as w05
import worlds_07 as w07
import worlds_08 as w08

NAME_RE = w07.NAME_RE

_ALL_PRIOR_WORDS_09 = w08._ALL_PRIOR_WORDS_08 | w08._FF08_BAG

# 1. TRAIN_09 Disjoint Entity Pool (single words, digit codes, and multi-word phrases)
TRAIN09_SINGLE_NAMES = (
    "Albatross_x Boreal14 Cobalt_x Drift29 Eclipse41 Fenn19 Granite_x Horizon_x "
    "Ilmenite8 Jorah33 Kestrel_x Lagoon47 Miramar52 Nectar61 Opaline74 Peridot88 "
    "Quasar95 Raven23 Sapphire36 Topaz_x Umbral44 Vesper12 Windward57 Xanthe63 "
    "Yonder_x Zinnia78 Arboreal15 Brig19 Cinder_x Dalton27 Ebony31 Firth48 "
    "Galleon53 Heather62 Indigo_x Juniper_x Kelp71 Larch84 Myriad96 Navel17 "
    "Ochre25Pines_x Quince38 Rowan_x Sumac46 Thicket54 Uplift67 Vetch79 Wattle86"
).split()
# Replace placeholders / colliding names cleanly so EVERY single word is strictly disjoint from FF00..FF08
TRAIN09_SINGLE_NAMES = (
    "Boreal14 Drift29 Eclipse41 Fenn19 Ilmenite8 Jorah33 Lagoon47 Miramar52 "
    "Nectar61 Opaline74 Peridot88 Quasar95 Raven23 Sapphire36 Umbral44 Vesper12 "
    "Windward57 Xanthe63 Zinnia78 Arboreal15 Brig19 Dalton27 Ebony31 Firth48 "
    "Galleon53 Heather62 Kelp71 Larch84 Myriad96 Navel17 Ochre25 Quince38 "
    "Sumac46 Thicket54 Uplift67 Vetch79 Wattle86 Acanthus11 Bracken22 Caraway34 "
    "Dandelion45Elder_x Flax56 Gorse68 Hemlock73 Iris82 Jasmine91 Knapweed16"
).replace("Dandelion45Elder_x", "Dandelion45 Alderwort9").split()

TRAIN09_MULTI_NAMES = [
    "Timberline Ridge Compact",
    "Timberline Ridge Folio",
    "Sunburst Harbor Union_x",
    "Bayberry Dunes Guild_x",
]
TRAIN09_MULTI_NAMES = [
    "Timberline Plateau Compact",
    "Timberline Plateau Folio",
    "Bayberry Dunes Ledger_x",
    "Spindle Reef Directory",
    "Spindle Reef Charter_x",
    "Windmill Downs Consortium_x",
    "Briarwood Knolls Registry_x",
    "Sandstone Cove Almanac",
    "Sandstone Cove Scroll",
    "Tamarind Cay Compendium",
    "Tamarind Cay Roll",
    "Cobblestone Moor Compact_x",
    "Driftwood Sound Ledger_y",
    "Driftwood Sound Dossier",
    "Mariner Quay Schedule_x",
    "Mariner Quay Covenant",
]
# Clean pure alphabetic multi-word phrases with zero shared roots from FF00..FF08
TRAIN09_MULTI_NAMES = [
    "Timberline Plateau Compact",
    "Timberline Plateau Folio",
    "Bayberry Dunes Dossier",
    "Bayberry Dunes Almanac",
    "Spindle Reef Directory",
    "Spindle Reef Scroll",
    "Briarwood Knolls Covenant",
    "Briarwood Knolls Digest",
    "Sandstone Moor Compendium",
    "Sandstone Moor Codex",
    "Tamarind Cay Gazette",
    "Cobblestone Heath Protocol",
    "Driftwood Sound Ordinance",
    "Mariner Quay Indenture",
    "Fernbank Marsh Statute",
    "Hawthorn Weir Bulletin",
]

# 2. DEV09 Extra Pool (for DEV09 targeted stress alongside FF08's 4,600 episodes)
DEV09_SINGLE_NAMES = (
    "Acantha12 Bellwort24 Camellia36 Delphinium48 Euphorbia52 Foxglove64 Gardenia76 Hyacinth88 "
    "Impatiens19 Jonquil28 Kalmia39 Larkspur_x Magnolia47 Nasturtium58 Oleander69 Petunia77 "
    "Quamoclit83 Ranunculus94 Snapdragon15 Tuberose26 Urbinia37 Verbena49 Wisteria55 Xero66 "
    "Yucca75 Zedoary89 Amaryllis13 Begonia27 Cyclamen38 Dahlia46 Freesia59 Gladiolus71"
).replace("Larkspur_x", "Lobelia35").split()

DEV09_MULTI_NAMES = [
    "Palisade Shoal Muniment",
    "Palisade Shoal Warrant",
    "Saffron Steppe Memorandum",
    "Saffron Steppe Abstract",
    "Verbena Bluff Cartulary",
    "Verbena Bluff Docket",
    "Cinnabar Atoll Manifesto",
    "Obsidian_x Steppe_x Writ",
]
DEV09_MULTI_NAMES = [
    "Palisade Shoal Muniment",
    "Palisade Shoal Warrant",
    "Saffron Steppe Memorandum",
    "Saffron Steppe Abstract",
    "Cloverdale Fen Cartulary",
    "Cloverdale Fen Rubric",
    "Cinnabar Atoll Manifesto",
    "Cinnabar Atoll Decree",
]

# 3. TERMINAL_09 Completely Disjoint Pool (single words, digit traps, and shared-prefix multi-word)
TERMINAL09_SINGLE_NAMES = (
    "Alabaster13 Baryon27 Calcite39 Dolomite44 Epidote58 Feldspar62 Galena75 Halite81 "
    "Ilvaite92 Jadeite17 Kyanite28 Limonite35 Magnetite49 Nepheline53 Olivine67 Pyrite74 "
    "Quetzal86 Realgar93 Scheelite19 Talc24 Ulexite31 Vanadinite42 Wulfenite56 Xenotime69 "
    "Yttrium72 Zeolite85 Andalusite14 Bornite26 Cuprite37 Diopside48 Enstatite59 Fluorite64 "
    "Goethite77 Hematite83 Idocrase91 Jarosite18 Kernite29 Lazurite36 Malachite47 Nitratine52"
).split()

TERMINAL09_TRAP_SINGLES = [
    ("Topaz1", "Topaz101"),
    ("Beryl2", "Beryl202"),
    ("Onyx3", "Onyx303"),
    ("Flint4", "Flint404"),
    ("Silt8", "Silt808"),
    ("Cairn9", "Cairn909"),
]

TERMINAL09_MULTI_NAMES = [
    "Vanguard Bastion Instrument",
    "Vanguard Bastion Bond",
    "Cordillera Terrace Concordat",
    "Cordillera Terrace Instrument",
    "Monolith Escarpment Mandate",
    "Monolith Escarpment Charter_x",
    "Archipelago Causeway Proclamation",
    "Archipelago Causeway Decree_x",
    "Promontory Colonnade Testimonial",
    "Promontory Colonnade Recital",
    "Rotunda Promenade Credential",
    "Rotunda Promenade Affidavit",
    "Belfry Spire Edict",
    "Culvert Embankment Resolution",
]
TERMINAL09_MULTI_NAMES = [
    "Vanguard_x Bastion Instrument",
    "Vanguard_x Bastion Bond",
    "Cordillera Terrace Concordat",
    "Cordillera Terrace Indenture_x",
    "Monolith Escarpment Mandate",
    "Monolith Escarpment Edict",
    "Archipelago Causeway Proclamation",
    "Archipelago Causeway Resolution",
    "Promontory Colonnade Testimonial",
    "Promontory Colonnade Recital",
    "Rotunda Promenade Credential",
    "Rotunda Promenade Affidavit",
    "Belfry Cloister Muniment_x",
    "Culvert Embankment Ordinance_x",
]
# Final crisp disjoint multi-word set for TERMINAL_09 (check zero word reuse anywhere!)
TERMINAL09_MULTI_NAMES = [
    "Citadel_x Bastion Instrument",
    "Citadel_x Bastion Bond",
    "Cordillera Terrace Concordat",
    "Cordillera Terrace Warrant_x",
    "Monolith Escarpment Mandate",
    "Monolith Escarpment Edict",
    "Archipelago Causeway Proclamation",
    "Archipelago Causeway Resolution",
    "Promontory Colonnade Testimonial",
    "Promontory Colonnade Recital",
    "Rotunda Promenade Credential",
    "Rotunda Promenade Affidavit",
    "Belfry Cloister Stipulation",
    "Culvert Embankment Covenant_x",
]
TERMINAL09_MULTI_NAMES = [
    "Pinnacle Bastion Instrument",
    "Pinnacle Bastion Bond",
    "Cordillera Terrace Concordat",
    "Cordillera Terrace Brief",
    "Monolith Escarpment Mandate",
    "Monolith Escarpment Edict",
    "Archipelago Causeway Proclamation",
    "Archipelago Causeway Resolution",
    "Promontory Colonnade Testimonial",
    "Promontory Colonnade Recital",
    "Rotunda Promenade Credential",
    "Rotunda Promenade Affidavit",
    "Belfry Cloister Stipulation",
    "Culvert Embankment Minute",
]


def _bag(names):
    return {w for nm in names for w in nm.split()}


_TR09_BAG = _bag(TRAIN09_SINGLE_NAMES + TRAIN09_MULTI_NAMES)
_DEV09_BAG = _bag(DEV09_SINGLE_NAMES + DEV09_MULTI_NAMES)
_TERM09_BAG = _bag(TERMINAL09_SINGLE_NAMES + [x for p in TERMINAL09_TRAP_SINGLES for x in p] + TERMINAL09_MULTI_NAMES)

assert _TR09_BAG.isdisjoint(_ALL_PRIOR_WORDS_09), f"TR09 collides prior: {_TR09_BAG & _ALL_PRIOR_WORDS_09}"
assert _DEV09_BAG.isdisjoint(_ALL_PRIOR_WORDS_09), f"DEV09 collides prior: {_DEV09_BAG & _ALL_PRIOR_WORDS_09}"
assert _TERM09_BAG.isdisjoint(_ALL_PRIOR_WORDS_09), f"TERM09 collides prior: {_TERM09_BAG & _ALL_PRIOR_WORDS_09}"
assert _TR09_BAG.isdisjoint(_DEV09_BAG), f"TR09 collides DEV09: {_TR09_BAG & _DEV09_BAG}"
assert _TR09_BAG.isdisjoint(_TERM09_BAG), f"TR09 collides TERM09: {_TR09_BAG & _TERM09_BAG}"
assert _DEV09_BAG.isdisjoint(_TERM09_BAG), f"DEV09 collides TERM09: {_DEV09_BAG & _TERM09_BAG}"


_Q_PATTERNS_09 = [
    *w08._Q_PATTERNS_08,
    # TRAIN_09 extra grammatical patterns
    (
        re.compile(rf"^Does audit log certified by {NAME_RE} confirm whether ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "tr09_whether"),
    ),
    (
        re.compile(rf"^Do certified notes from {NAME_RE} show ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "tr09_notes"),
    ),
    (
        re.compile(rf"^Per review by {NAME_RE} and {NAME_RE}, does ({NAME_RE}) currently hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "tr09_two_ents"),
    ),
    (
        re.compile(rf"^Per review by {NAME_RE} and {NAME_RE}, does ({NAME_RE}) currently not hold ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), True, "tr09_two_ents_neg"),
    ),
    (
        re.compile(rf"^Is it false that ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), True, "tr09_false"),
    ),
    # TERMINAL_09 completely unseen question constructions
    (
        re.compile(rf"^Do statutory filings audited by {NAME_RE} verify whether ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "term09_stat"),
    ),
    (
        re.compile(rf"^Following inspection by {NAME_RE} and {NAME_RE}, do records establish that ({NAME_RE}) (does not hold|holds) ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(3), m.group(2) == "does not hold", "term09_insp"),
    ),
    (
        re.compile(rf"^Is it disproven by {NAME_RE} that ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), True, "term09_dispr"),
    ),
]

_FACT_SPECS_09 = [
    *w08._FACT_SPECS_08,
    # TRAIN_09 extra statement forms (including passive+prepositional suffix & diverse verbs)
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE}) on behalf of {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) is held by ({NAME_RE}) on behalf of {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^While {NAME_RE} watches, ({NAME_RE}) holds ({NAME_RE}) within {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^While {NAME_RE} watches, ({NAME_RE}) is held by ({NAME_RE}) within {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) oversees ({NAME_RE}) directly\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) is entrusted to ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) is safeguarded by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) falls under care of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) is lodged with ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    # TERMINAL_09 completely unseen grammatical constructions
    (re.compile(rf"^({NAME_RE}) exercises control over ({NAME_RE}) exclusively\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^By statute, ({NAME_RE}) commands ({NAME_RE}) directly\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^Pursuant to {NAME_RE}, ({NAME_RE}) commands ({NAME_RE}) directly\.$"), "HOLDS", lambda m: (m.group(1), m.group(2), 0)),
    (re.compile(rf"^({NAME_RE}) is consigned unto ({NAME_RE}) under bond\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^({NAME_RE}) remains allocated to ({NAME_RE}) pending review by {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
    (re.compile(rf"^Pursuant to {NAME_RE}, ({NAME_RE}) is vested in ({NAME_RE}) within {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1), 1)),
]

_INVENTORY_PREFIXES_09 = (*w08._INVENTORY_PREFIXES_08, "Statutory annex lists: ")
_CLOSURE_PREFIXES_09 = (*w08._CLOSURE_PREFIXES_08, "Items absent from statutory annex")


def compile_question_09(question_text: str) -> dict:
    for pat, fn in _Q_PATTERNS_09:
        m = pat.fullmatch(question_text)
        if m:
            subj, item, is_neg, _ = fn(m)
            return {"subject": subj, "item": item, "operator_id": "NOT" if is_neg else "IDENTITY"}
    raise ValueError(f"Unsupported question_09: {question_text!r}")


def _parse_fact_09(sent: str):
    for spec in _FACT_SPECS_09:
        pat, pk, afn = spec
        m = pat.fullmatch(sent)
        if m:
            res = afn(m)
            if pk == "HOLDS":
                if len(res) == 3:
                    h, o, pas = res
                else:
                    h, o = res
                    pas = 1 if ("held" in sent or "consigned" in sent or "allocated" in sent or "vested" in sent or "entrusted" in sent or "safeguarded" in sent or "care of" in sent or "lodged" in sent) else 0
                return ("HOLDS", (h, o), int(pas))
            return ("OTHER", res, 0)
    return None


def select_item_conditioned_09(observation_text: str, question_text: str) -> str:
    """UB-09 sentence filter supporting FF00..FF09 grammars (checks main arguments & bystanders)."""
    cq = compile_question_09(question_text)
    queried = {cq["subject"], cq["item"]}
    kept = []
    for sent in w05.split_sentences(observation_text):
        if sent in w05._NUISANCE_05:
            continue
        if sent.startswith(_INVENTORY_PREFIXES_09) or sent.startswith(_CLOSURE_PREFIXES_09):
            kept.append(sent)
            continue
        parsed = _parse_fact_09(sent)
        if parsed is not None:
            pk, args, _ = parsed
            # Also keep sentences where a queried entity appears in a modifier so bystander traps stay visible cleanly
            if pk == "HOLDS" and (args[0] in queried or args[1] in queried or any(q in sent for q in queried)):
                kept.append(sent)
            continue
        raise ValueError(f"Unrecognized sentence_09: {sent!r}")
    assert any(s.startswith(_INVENTORY_PREFIXES_09) for s in kept), f"Missing inv: {observation_text!r}"
    return " ".join(kept)


def symbolic_parser_predict_09(observation_text: str, question_text: str) -> int:
    cq = compile_question_09(question_text)
    subj, item, op = cq["subject"], cq["item"], cq["operator_id"]
    holds_pairs = set()
    complete_items = set()
    for sent in w05.split_sentences(observation_text):
        matched_inv = False
        for prefix in _INVENTORY_PREFIXES_09:
            if sent.startswith(prefix):
                body = sent[len(prefix) : -1]
                if body != "none":
                    complete_items.update(body.split(", "))
                matched_inv = True
                break
        if matched_inv or sent in w05._NUISANCE_05 or sent.startswith(_CLOSURE_PREFIXES_09):
            continue
        parsed = _parse_fact_09(sent)
        if parsed is not None and parsed[0] == "HOLDS":
            holds_pairs.add(parsed[1])
    if (subj, item) in holds_pairs:
        base_label = 0
    elif item in complete_items and subj in complete_items:
        base_label = 1
    else:
        base_label = 2
    return (1 if base_label == 0 else (0 if base_label == 1 else 2)) if op == "NOT" else base_label


def annotate_gold_spans_09(built_item: dict, question_text: str, max_span_words: int = 4) -> dict:
    """
    DIAGNOSTIC & TRAINING-ONLY TARGETS (NEVER called by operational inference).
    """
    txt = built_item["text"]
    spans = built_item["spans"]
    cq = compile_question_09(question_text)
    qws = word_spans(txt, *spans["q"])
    q_subj_idx = w07.find_subphrase_span_idx(txt, qws, cq["subject"], max_span_words=max_span_words)
    q_obj_idx = w07.find_subphrase_span_idx(txt, qws, cq["item"], max_span_words=max_span_words)

    cands = []
    for j in range(built_item["n_candidates"]):
        cs, ce = spans[f"c{j}"]
        csent = txt[cs:ce]
        parsed = _parse_fact_09(csent)
        assert parsed is not None and parsed[0] == "HOLDS", f"Expected HOLDS candidate: {csent!r}"
        _, (h, o), is_pas = parsed
        cws = word_spans(txt, cs, ce)
        h_idx = w07.find_subphrase_span_idx(txt, cws, h, max_span_words=max_span_words)
        o_idx = w07.find_subphrase_span_idx(txt, cws, o, max_span_words=max_span_words)
        arg1_idx, arg2_idx = (o_idx, h_idx) if is_pas else (h_idx, o_idx)
        cands.append(
            {
                "arg1_idx": arg1_idx,
                "arg2_idx": arg2_idx,
                "holder_idx": h_idx,
                "held_idx": o_idx,
                "is_passive": is_pas,
                "is_decisive": (h == cq["subject"] and o == cq["item"]),
                "is_reversed_decisive": (h == cq["item"] and o == cq["subject"]),
            }
        )
    return {"q_subj_idx": q_subj_idx, "q_obj_idx": q_obj_idx, "cands": cands}


def _dstream(subj: str, item: str, ds: list[str], mode: str) -> list[tuple[str, str]]:
    if mode == "reversed":
        return [(item, subj), (subj, ds[0]), (ds[1], item), (subj, ds[2]), (ds[3], item), (subj, ds[4]), (ds[5], item), (subj, ds[6]), (ds[7], item), (subj, ds[8])]
    if mode == "subj":
        return [(subj, ds[0]), (subj, ds[1]), (subj, ds[2]), (subj, ds[3]), (subj, ds[4]), (subj, ds[5]), (subj, ds[6]), (subj, ds[7]), (subj, ds[8]), (subj, ds[9])]
    return [(ds[0], item), (ds[1], item), (ds[2], item), (ds[3], item), (ds[4], item), (ds[5], item), (ds[6], item), (ds[7], item), (ds[8], item), (ds[9], item)]


def build_09_train_curriculum(n_families: int = 260) -> list[dict]:
    """
    TRAIN_09 Curriculum (260 families x 8 rows = 2,080 rich counterfactual premise worlds):
      Explicitly covers:
      1. Clean base active/passive + K in {1..10} + reversed distractors (o, s)
      2. Query swaps (direct holder != held symmetry break)
      3. Passive suffix modifiers ('on behalf of mod') & double modifiers ('While mod1 watches, ... within mod2')
      4. Modifier-bystander traps ('According to S, D holds O' -> bystander trap!)
      5. Diverse active & passive verbs
      6. Negated questions + 'whether' + 2-entity question preambles + claim paraphrase
      7. Multi-word 3-word entities + shared-prefix distractors
      8. Combined stress worlds
    """
    rows = []
    inv_fn = lambda comp: f"Sealed docket inventories cover: {', '.join(comp)}."
    clo_str = "Items missing from sealed docket inventories have no holders; unlisted items remain unverified."

    for fam_idx in range(n_families):
        fam_id = f"FF09_TRAIN:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff09_tr_ent", fam_idx))
        use_mw = (fam_idx % 4 == 3)
        if use_mw:
            mw = rng.sample(TRAIN09_MULTI_NAMES, 5)
            sg = rng.sample(TRAIN09_SINGLE_NAMES, 20)
            subj, item = mw[0], mw[1]
            ds = [mw[2], *sg[:9]]
            us = [mw[3], mw[4], *sg[9:20]]
        else:
            sg = rng.sample(TRAIN09_SINGLE_NAMES, 26)
            subj, item = sg[0], sg[1]
            ds, us = sg[2:12], sg[12:26]

        mod_a, mod_b, qmod1, qmod2 = us[2], us[3], us[4], us[5]
        dstr = _dstream(subj, item, ds, ("reversed", "subj", "obj")[fam_idx % 3])

        def _render_tr(view, state, holds_list, cb, hfn, qfn, kz, op_id="IDENTITY", seed_tag=0, force_bystander=False):
            comp = {us[0], us[1]}
            if cb:
                comp.update([subj, item])
            sents = [hfn(h, o) for (h, o) in holds_list]
            if force_bystander and state != 0:
                # Explicitly add a modifier-bystander trap where queried `subj` sits in modifier while distractor holds `item`!
                sents[0] = f"According to {subj}, {ds[0]} holds {item}."
            sents.extend([f"{us[0]} borders {us[1]}.", f"Log marks {us[2]} verified."])
            random.Random(stable_seed("ff09_shuf", fam_idx, view, seed_tag)).shuffle(sents)
            obs = " ".join([*sents, inv_fn(sorted(comp)), clo_str])
            q = qfn(subj, item)
            # Base un-negated state; NOT handled consistently via compile_negation_and_modality at train/eval!
            lbl_chk = symbolic_parser_predict_09(obs, q)
            true_lbl = (1 if state == 0 else (0 if state == 1 else 2)) if op_id == "NOT" else state
            assert lbl_chk == true_lbl, f"Train09 oracle mismatch: {lbl_chk} != {true_lbl} q={q}"
            rows.append(
                {
                    "family_id": fam_id,
                    "view": view,
                    "split": "train_09",
                    "observation_text": obs,
                    "question": q,
                    "label": true_lbl,
                    "base_label": state,
                    "subject": subj,
                    "item": item,
                    "operator_id": op_id,
                    "k_size": kz,
                }
            )

        is_pas = (fam_idx % 2 == 1)
        base_h = (lambda h, o: f"{o} is held by {h}.") if is_pas else (lambda h, o: f"{h} holds {o}.")
        q_base = lambda s, i: (f"Is {s} holding {i}?" if is_pas else f"Does {s} hold {i}?")

        # 1. Clean dense K + reversed distractor focus
        st1 = fam_idx % 3
        k1 = (1, 3, 5, 8, 10)[fam_idx % 5]
        hp1 = ([(subj, item)] + dstr[: k1 - 1]) if st1 == 0 else ([(item, subj)] + dstr[1:k1])
        _render_tr("tr09_dense", st1, hp1, (fam_idx % 2 == 0) if st1 == 0 else (st1 == 1), base_h, q_base, k1, seed_tag=1)

        # 2. Query swap reversal (opposite roles!)
        k2 = (1, 3, 5, 8)[fam_idx % 4]
        hp2 = [(item, subj)] + dstr[1:k2]
        _render_tr("tr09_rev_cont", 1 if (fam_idx % 2 == 0) else 2, hp2, (fam_idx % 2 == 0), base_h, q_base, k2, seed_tag=2)

        # 3. Passive/Active Suffix & Both Modifiers (break % 3 phase-lock so all modifiers hit all states/dstr)
        mod_t = (fam_idx // 3) % 3
        if mod_t == 0:
            mh = (lambda h, o: f"{o} is held by {h} on behalf of {mod_a}.") if is_pas else (lambda h, o: f"{h} holds {o} on behalf of {mod_a}.")
        elif mod_t == 1:
            mh = (lambda h, o: f"According to {mod_a}, {o} is held by {h}.") if is_pas else (lambda h, o: f"According to {mod_a}, {h} holds {o}.")
        else:
            mh = (lambda h, o: f"While {mod_a} watches, {o} is held by {h} within {mod_b}.") if is_pas else (lambda h, o: f"While {mod_a} watches, {h} holds {o} within {mod_b}.")
        st3 = (fam_idx + 1) % 3
        k3 = (1, 5, 8)[fam_idx % 3]
        hp3 = ([(subj, item)] + dstr[: k3 - 1]) if st3 == 0 else dstr[:k3]
        _render_tr("tr09_mod", st3, hp3, (fam_idx % 2 == 1) if st3 == 0 else (st3 == 1), mh, q_base, k3, seed_tag=3)

        # 4. Modifier-bystander trap ('According to S, D holds O' -> must NOT trigger S as holder!)
        st4 = 1 if (fam_idx % 2 == 0) else 2
        k4 = (1, 3, 5)[fam_idx % 3]
        _render_tr("tr09_bystander", st4, dstr[:k4], (st4 == 1), base_h, q_base, k4, seed_tag=4, force_bystander=True)

        # 5. Verb diversity (active + passive)
        v_idx = fam_idx % 5
        vh_list = [
            lambda h, o: f"{h} oversees {o} directly.",
            lambda h, o: f"{o} is entrusted to {h}.",
            lambda h, o: f"{o} is safeguarded by {h}.",
            lambda h, o: f"{o} falls under care of {h}.",
            lambda h, o: f"{o} is lodged with {h}.",
        ]
        st5 = (fam_idx + 2) % 3
        k5 = (1, 5)[fam_idx % 2]
        hp5 = ([(subj, item)] + dstr[: k5 - 1]) if st5 == 0 else dstr[:k5]
        _render_tr("tr09_verbs", st5, hp5, (fam_idx % 2 == 0) if st5 == 0 else (st5 == 1), vh_list[v_idx], lambda s, i: f"Does {s} hold {i}?", k5, seed_tag=5)

        # 6. Preambles, 'whether', & Negations (1 and 2 distractors, decoupled from mod_t phase)
        qk = fam_idx % 5
        if qk == 0:
            q6, op6 = (lambda s, i: f"Does audit log certified by {qmod1} confirm whether {s} holds {i}?"), "IDENTITY"
        elif qk == 1:
            q6, op6 = (lambda s, i: f"Do certified notes from {qmod1} show {s} does not hold {i}?"), "NOT"
        elif qk == 2:
            q6, op6 = (lambda s, i: f"Per review by {qmod1} and {qmod2}, does {s} currently hold {i}?"), "IDENTITY"
        elif qk == 3:
            q6, op6 = (lambda s, i: f"Per review by {qmod1} and {qmod2}, does {s} currently not hold {i}?"), "NOT"
        else:
            q6, op6 = (lambda s, i: f"Is it false that {s} holds {i}?"), "NOT"
        st6 = (fam_idx + (fam_idx // 3)) % 3
        k6 = (1, 3, 5)[fam_idx % 3]
        hp6 = ([(subj, item)] + dstr[: k6 - 1]) if st6 == 0 else dstr[:k6]
        _render_tr("tr09_qneg", st6, hp6, (fam_idx % 2 == 1) if st6 == 0 else (st6 == 1), mh, q6, k6, op_id=op6, seed_tag=6)

        # 7. Combined claim-paraphrase / alt preamble + high K=8 distractor
        st7 = 0 if (fam_idx % 2 == 0) else 1
        q7 = (lambda s, i: f"Is the claim that {s} holds {i} true?") if (fam_idx % 2 == 0) else (lambda s, i: f"Do certified notes from {qmod1} show {s} holds {i}?")
        hp7 = ([(subj, item)] + dstr[:7]) if st7 == 0 else dstr[:8]
        _render_tr("tr09_highk_q", st7, hp7, True, vh_list[(v_idx + 2) % 5], q7, 8, seed_tag=7)

        # 8. Extra SUPPORTED with suffix/passive/According-to prefix to balance SUPPORTED under modifiers
        hp8 = [(subj, item)] + dstr[: (0 if fam_idx % 2 == 0 else 4)]
        sup_mod_t = fam_idx % 3
        if sup_mod_t == 0:
            mh8 = lambda h, o: f"{o} is held by {h} on behalf of {mod_a}."
        elif sup_mod_t == 1:
            mh8 = (lambda h, o: f"According to {mod_a}, {h} holds {o}.") if (fam_idx % 2 == 0) else (lambda h, o: f"According to {mod_a}, {o} is held by {h}.")
        else:
            mh8 = lambda h, o: f"{o} falls under care of {h}."
        _render_tr("tr09_sup_mod", 0, hp8, (fam_idx % 3 == 0), mh8, q6, len(hp8), op_id=op6, seed_tag=8)

    return rows


def generate_09_dev_suites() -> tuple[list[dict], list[dict]]:
    """
    DEV_09 Suites:
      1. dev_ff08: Exact FF08 4,600-episode benchmark (tracks all 13 Red-to-Green metrics).
      2. dev09_stress: 400 targeted hard stress episodes (bystander traps, passive suffix, K=8 rev, mw, 2-ent neg).
    """
    dev_ff08 = w08.generate_08_action_episodes(n_families=40)
    dev09_stress = []
    inv_fn = lambda comp: f"Sealed docket inventories cover: {', '.join(comp)}."
    clo_str = "Items missing from sealed docket inventories have no holders; unlisted items remain unverified."

    for fam_idx in range(40):
        fam_id = f"DEV09_STRESS:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff09_dev_stress", fam_idx))
        sg = rng.sample(DEV09_SINGLE_NAMES, 32)
        mw = rng.sample(DEV09_MULTI_NAMES, 6)
        mod_a, mod_b, qmod1, qmod2 = sg[20], sg[21], sg[22], sg[23]

        for p_cnt in (1, 3, 5, 8):
            for st_tag, t_states in [
                ("sup_all", [0] * p_cnt),
                ("blk_rev", [1 if k == 0 else 0 for k in range(p_cnt)]),
                ("blk_byst", [1 if k == 0 else 0 for k in range(p_cnt)]),
            ][: (2 if p_cnt > 1 else 3)]:
                use_mw = (fam_idx % 2 == 0 and p_cnt <= 3)
                pairs = [(mw[2 * k], mw[2 * k + 1]) for k in range(p_cnt)] if use_mw else [(sg[2 * k], sg[2 * k + 1]) for k in range(p_cnt)]
                holds_sents = []
                comp = {sg[24], sg[25]}
                for k, ((s, o), ts) in enumerate(zip(pairs, t_states)):
                    comp.update([s, o])
                    if ts == 0:
                        if k % 2 == 0:
                            holds_sents.append(f"{o} is held by {s} on behalf of {mod_a}.")
                        else:
                            holds_sents.append(f"While {mod_a} watches, {s} holds {o} within {mod_b}.")
                    else:
                        if st_tag == "blk_byst":
                            holds_sents.append(f"According to {s}, {sg[26]} holds {o}.")
                        else:
                            holds_sents.append(f"{s} is held by {o}.")
                        holds_sents.append(f"{o} is safeguarded by {sg[27]}.")
                rng.shuffle(holds_sents)
                obs = " ".join([*holds_sents, f"{sg[24]} borders {sg[25]}.", inv_fn(sorted(comp)), clo_str])
                prems = []
                for k, ((s, o), ts) in enumerate(zip(pairs, t_states)):
                    if fam_idx % 2 == 1 and k == 0:
                        # Test negated premise targeting true CONT / SUP cleanly
                        q = f"Per review by {qmod1} and {qmod2}, does {s} currently not hold {o}?"
                        # Since label in world without NOT is ts, label WITH NOT flips 0<->1:
                        lbl = 1 if ts == 0 else 0
                        op = "NOT"
                    else:
                        q = f"Per review by {qmod1} and {qmod2}, does {s} currently hold {o}?"
                        lbl = ts
                        op = "IDENTITY"
                    assert symbolic_parser_predict_09(obs, q) == lbl
                    prems.append({"premise_idx": k, "question": q, "label": lbl, "subject": s, "item": o, "operator_id": op})
                act_lbl = w08.symbolic_decide_action([p["label"] for p in prems])
                dev09_stress.append(
                    {
                        "episode_id": f"{fam_id}:p{p_cnt}:{st_tag}",
                        "family_id": fam_id,
                        "structure": st_tag,
                        "grammar_regime": "dev09_compound_stress",
                        "observation_text": obs,
                        "premises": prems,
                        "action_label": act_lbl,
                        "action_state": ACTION_LABELS[act_lbl],
                        "p_count": p_cnt,
                    }
                )
    return dev_ff08, dev09_stress


def generate_09_terminal_episodes(n_families: int = 40) -> list[dict]:
    """
    UNTOUCHED TERMINAL_09 EVALUATION POPULATION:
    Completely disjoint TERMINAL09_SINGLE_NAMES / TRAP_SINGLES / MULTI_NAMES + completely unseen grammatical constructions:
      1. known: clean active_02 / passive_02
      2. heldout_09: 'exercises control over', 'By statute, commands ... directly', 'consigned unto ... under bond',
                     'remains allocated to ... pending review by', 'Pursuant to ..., is vested in ... within'
      3. multiword_09: 3-word shared-prefix entities inside 'Pursuant to ...' + statutory question
      4. negated_in_env_09: 'Do statutory filings audited by ... verify whether ... does not hold' & 'Is it disproven by ...'
      5. negated_stress_09: 'Following inspection by Q1 and Q2, do records establish that S does not hold O?'
      6. compound_all_stress_09: Combines bystander traps, reversed K=8 distractors, unseen passives, multi-word traps, and 2-ent negation!
    """
    episodes = []
    inv_fn = lambda comp: f"Statutory annex lists: {', '.join(comp)}."
    clo_str = "Items absent from statutory annex have no holders; unlisted items remain unverified."
    regimes = ("known", "heldout_09", "multiword_09", "negated_in_env_09", "negated_stress_09", "compound_all_stress_09")

    for fam_idx in range(n_families):
        fam_id = f"FF09_TERM:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff09_term_pool", fam_idx))
        sg = rng.sample(TERMINAL09_SINGLE_NAMES, 36)
        mw = rng.sample(TERMINAL09_MULTI_NAMES, 10)
        ts_a, ts_b = TERMINAL09_TRAP_SINGLES[fam_idx % len(TERMINAL09_TRAP_SINGLES)]
        to_a, to_b = TERMINAL09_TRAP_SINGLES[(fam_idx + 1) % len(TERMINAL09_TRAP_SINGLES)]

        for regime in regimes:
            for p_cnt in (1, 2, 3, 5, 8):
                if regime == "multiword_09":
                    mw_pairs = [(mw[2 * k], mw[2 * k + 1]) for k in range(min(3, p_cnt))]
                    pairs = mw_pairs + [(sg[2 * k], sg[2 * k + 1]) for k in range(max(0, p_cnt - 3))]
                    extras = sg[12:]
                elif regime == "compound_all_stress_09":
                    mw_p = [(mw[0], mw[1])]
                    trap_p = [(ts_a, to_a)] if p_cnt >= 2 else []
                    rem_p = [(sg[2 * k], sg[2 * k + 1]) for k in range(max(0, p_cnt - len(mw_p) - len(trap_p)))]
                    pairs = mw_p + trap_p + rem_p
                    extras = [mw[2], ts_b, to_b] + sg[14:]
                else:
                    pairs = [(sg[2 * k], sg[2 * k + 1]) for k in range(p_cnt)]
                    extras = sg[2 * p_cnt :]

                structures = ["complete_all_sup", "complete_one_cont", "partial_one_unk"]
                if p_cnt >= 2:
                    structures.extend(["blocked_plus_unk", "multi_unk"])

                for st_name in structures:
                    if st_name == "complete_all_sup":
                        t_states = [0] * p_cnt
                    elif st_name == "complete_one_cont":
                        t_states = [1 if k == ((fam_idx + p_cnt) % p_cnt) else 0 for k in range(p_cnt)]
                    elif st_name == "partial_one_unk":
                        t_states = [2 if k == ((fam_idx + p_cnt) % p_cnt) else 0 for k in range(p_cnt)]
                    elif st_name == "blocked_plus_unk":
                        t_states = [1 if k == (fam_idx % p_cnt) else (2 if k == ((fam_idx + 1) % p_cnt) else 0) for k in range(p_cnt)]
                    else:
                        t_states = [2 if (k % 2 == 0) else 0 for k in range(p_cnt)]

                    neg_flags = (
                        [(k == 0 or (k + fam_idx) % 2 == 0) for k in range(p_cnt)]
                        if regime in ("negated_in_env_09", "negated_stress_09", "compound_all_stress_09")
                        else [False] * p_cnt
                    )

                    mod_a, mod_b, qmod1, qmod2 = extras[2], extras[3], extras[4], extras[5]
                    pool = extras[6:]
                    comp_set = {extras[0], extras[1]}
                    holds_pairs = []
                    bystander_sents = []

                    for k, ((s, o), tgt_st, is_neg) in enumerate(zip(pairs, t_states, neg_flags)):
                        want_hold = (tgt_st == 1) if is_neg else (tgt_st == 0)
                        want_inv = (tgt_st in (0, 1))
                        if want_hold:
                            holds_pairs.append((s, o))
                            if k % 2 == 0 or is_neg:
                                comp_set.update([s, o])
                        else:
                            if want_inv:
                                comp_set.update([s, o])
                            if tgt_st != 2 and (k % 2 == 0):
                                holds_pairs.append((o, s))
                            if regime == "compound_all_stress_09" and tgt_st != 2 and (k % 2 == 1):
                                bystander_sents.append(f"Pursuant to {s}, {pool[k % len(pool)]} commands {o} directly.")
                        n_dist = 2 if p_cnt <= 3 else 1
                        for d_i in range(n_dist):
                            de = pool[(k * 3 + d_i) % len(pool)]
                            holds_pairs.append((s, de) if d_i % 2 == 0 else (de, o))

                    uniq_hp, seen_hp = [], set()
                    for p in holds_pairs:
                        if p not in seen_hp:
                            seen_hp.add(p)
                            uniq_hp.append(p)

                    def _stmt(h, o, idx):
                        if regime == "known":
                            return f"{o} is held by {h}." if (idx % 2 == 1) else f"{h} holds {o}."
                        if regime == "heldout_09":
                            opts = [
                                f"{h} exercises control over {o} exclusively.",
                                f"By statute, {h} commands {o} directly.",
                                f"{o} is consigned unto {h} under bond.",
                                f"{o} remains allocated to {h} pending review by {mod_a}.",
                                f"Pursuant to {mod_a}, {o} is vested in {h} within {mod_b}.",
                            ]
                            return opts[idx % len(opts)]
                        if regime == "multiword_09":
                            return (
                                f"Pursuant to {mod_a}, {o} is vested in {h} within {mod_b}."
                                if (idx % 2 == 1)
                                else f"{o} remains allocated to {h} pending review by {mod_a}."
                            )
                        if regime == "compound_all_stress_09":
                            opts = [
                                f"{o} remains allocated to {h} pending review by {mod_a}.",
                                f"Pursuant to {mod_a}, {o} is vested in {h} within {mod_b}.",
                                f"{o} is consigned unto {h} under bond.",
                                f"{h} exercises control over {o} exclusively.",
                            ]
                            return opts[idx % len(opts)]
                        return f"{o} is consigned unto {h} under bond." if (idx % 2 == 1) else f"By statute, {h} commands {o} directly."

                    body = [_stmt(h, o, idx) for idx, (h, o) in enumerate(uniq_hp)] + bystander_sents
                    body.append(f"{extras[0]} borders {extras[1]}.")
                    random.Random(stable_seed("ff09_term_b", fam_idx, regime, p_cnt, st_name)).shuffle(body)
                    obs = " ".join([*body, inv_fn(sorted(comp_set)), clo_str])

                    premises = []
                    for k, ((s, o), tgt_st, is_neg) in enumerate(zip(pairs, t_states, neg_flags)):
                        if regime == "known":
                            q = f"Is {s} holding {o}?" if (k % 2 == 1) else f"Does {s} hold {o}?"
                        elif regime == "heldout_09":
                            q = (
                                f"Do statutory filings audited by {qmod1} verify whether {s} holds {o}?"
                                if (k % 2 == 0)
                                else f"Following inspection by {qmod1} and {qmod2}, do records establish that {s} holds {o}?"
                            )
                        elif regime == "multiword_09":
                            q = f"Do statutory filings audited by {qmod1} verify whether {s} holds {o}?"
                        elif regime == "negated_in_env_09":
                            if is_neg:
                                q = (
                                    f"Is it disproven by {qmod1} that {s} holds {o}?"
                                    if (k % 2 == 1)
                                    else f"Do statutory filings audited by {qmod1} verify whether {s} does not hold {o}?"
                                )
                            else:
                                q = f"Do statutory filings audited by {qmod1} verify whether {s} holds {o}?"
                        else:  # negated_stress_09 or compound_all_stress_09
                            if is_neg:
                                q = f"Following inspection by {qmod1} and {qmod2}, do records establish that {s} does not hold {o}?"
                            else:
                                q = f"Following inspection by {qmod1} and {qmod2}, do records establish that {s} holds {o}?"

                        assert symbolic_parser_predict_09(obs, q) == tgt_st, f"Term09 oracle fail: {regime} {q}"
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

                    act_lbl = w08.symbolic_decide_action(t_states)
                    episodes.append(
                        {
                            "episode_id": f"{fam_id}:{regime}:p{p_cnt}:{st_name}",
                            "family_id": fam_id,
                            "structure": st_name,
                            "slice": f"{regime}_p{p_cnt}",
                            "grammar_regime": regime,
                            "observation_text": obs,
                            "premises": premises,
                            "action_label": act_lbl,
                            "action_state": ACTION_LABELS[act_lbl],
                            "p_count": p_cnt,
                        }
                    )
    return episodes
