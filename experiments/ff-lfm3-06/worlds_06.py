"""Prospective FF-LFM3-06 worlds: 06A fresh replication & 06C positional/grammatical role stress."""
import random
import re

from common06 import stable_seed
import worlds_00ab as w00
import worlds_01 as w01
import worlds_02 as w02
import worlds_03 as w03
import worlds_04 as w04
import worlds_05 as w05

LABELS = w00.LABELS
NAME_RE = r"[A-Za-z][A-Za-z0-9]*"

# Fresh 06 entities mixing single words, short codes, 1/2/3-digit suffixes (varied BPE tokenization).
FRESH06_EVAL_NAMES = (
    "Kestrel Tarin Trell7 Caldwell Nox104 Brix77 Quen8 Daro302 "
    "Maren9 Pell411 Yul503 Xar901 Zevor Rell Gant52 Fisk83 "
    "Wren Hark19 Sable Corvin Lark64 Vane208 Torn73 Odin92 "
    "Brink Cask404 Dusk615 Fern33 Gale707 Helm818 Jolt929 Keel142 "
    "Loom253 Mote364 Nock475 Pyre586 Quill Rune697 Silt708 Twig819"
).split()

_ALL_PRIOR_NAMES_06 = (
    w05._ALL_PRIOR_NAMES
    | set(w05.FRESH05_EVAL_NAMES)
)
assert set(FRESH06_EVAL_NAMES).isdisjoint(_ALL_PRIOR_NAMES_06), (
    f"Entity collision: {set(FRESH06_EVAL_NAMES) & _ALL_PRIOR_NAMES_06}"
)
assert len(FRESH06_EVAL_NAMES) == len(set(FRESH06_EVAL_NAMES)) == 40

_STYLE_SPECS_06 = {
    **w05._STYLE_SPECS_05,
    "unseen06_active_guards": {
        "holds": lambda h, o: f"{h} safeguards {o} directly.",
        "inv": lambda comp: f"Certified vault logs record: {', '.join(comp)}.",
        "closure": "Items missing from certified vault logs have no holders; unlogged items remain unverified.",
        "question": lambda s, i: f"Do audit records verify that {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} borders {b} directly.",
            lambda a, _b: f"Vault log marks {a} sealed.",
        ],
    },
    "unseen06_passive_steward": {
        "holds": lambda h, o: f"{o} falls under the stewardship of {h}.",
        "inv": lambda comp: f"Official stewardship rolls include: {', '.join(comp)}.",
        "closure": "Items absent from official stewardship rolls have no stewards; unrolled items remain unverified.",
        "question": lambda s, i: f"Does the stewardship roll show that {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} rests within {b}.",
            lambda a, _b: f"Roll check marks {a} verified.",
        ],
    },
    "unseen06_passive_lodged": {
        "holds": lambda h, o: f"{o} is lodged in trust with {h}.",
        "inv": lambda comp: f"Signed trust schedules enumerate: {', '.join(comp)}.",
        "closure": "Items absent from signed trust schedules have no holders; unscheduled items remain unverified.",
        "question": lambda s, i: f"Do signed trust schedules confirm {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} connects to {b}.",
            lambda a, _b: f"Schedule notes {a} active.",
        ],
    },
    "unseen06_custody_overlap": {
        "holds": lambda h, o: f"{o} is held under trust custody by {h}.",
        "inv": lambda comp: f"Trust custody rosters cover: {', '.join(comp)}.",
        "closure": "Items absent from trust custody rosters have no holders; uncovered items remain unverified.",
        "question": lambda s, i: f"Does trust custody evidence show that {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} stays near {b}.",
            lambda a, _b: f"Custody stamp notes {a} active.",
        ],
    },
    "unseen06_audit_overlap": {
        "holds": lambda h, o: f"{o} is logged in audit care of {h}.",
        "inv": lambda comp: f"Audit care ledgers list: {', '.join(comp)}.",
        "closure": "Items missing from audit care ledgers have no holders; unlisted items remain unverified.",
        "question": lambda s, i: f"Does audit care evidence show that {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} lies inside {b}.",
            lambda a, _b: f"Audit care marks {a} open.",
        ],
    },
}

_Q_PATTERNS_06 = [
    *w05._Q_PATTERNS_05,
    (
        re.compile(rf"^Do audit records verify that ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "06_guards"),
    ),
    (
        re.compile(rf"^Does the stewardship roll show that ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "06_steward"),
    ),
    (
        re.compile(rf"^Do signed trust schedules confirm ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "06_lodged"),
    ),
    (
        re.compile(rf"^Does trust custody evidence show that ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "06_cust_ov"),
    ),
    (
        re.compile(rf"^Does audit care evidence show that ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "06_audit_ov"),
    ),
    (
        re.compile(rf"^Does audit log certified by {NAME_RE} confirm ({NAME_RE}) holds ({NAME_RE})\?$"),
        lambda m: (m.group(1), m.group(2), False, "06_q_byst"),
    ),
]

_FACT_SPECS_06 = [
    *w05._FACT_SPECS_05,
    # 06A unseen constructions
    (re.compile(rf"^({NAME_RE}) safeguards ({NAME_RE}) directly\.$"), "HOLDS", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) falls under the stewardship of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) is lodged in trust with ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) is held under trust custody by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) is logged in audit care of ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    # 06C positional stress forms (extra bystander names before/after/both)
    (re.compile(rf"^According to {NAME_RE}, ({NAME_RE}) holds ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^According to {NAME_RE}, ({NAME_RE}) is held by ({NAME_RE})\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^({NAME_RE}) holds ({NAME_RE}) near {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^({NAME_RE}) is held by ({NAME_RE}) under witness {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    (re.compile(rf"^While {NAME_RE} watches, ({NAME_RE}) holds ({NAME_RE}) inside {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^While {NAME_RE} watches, ({NAME_RE}) is held by ({NAME_RE}) inside {NAME_RE}\.$"), "HOLDS", lambda m: (m.group(2), m.group(1))),
    # 06A non-HOLDS distractors
    (re.compile(rf"^({NAME_RE}) borders ({NAME_RE}) directly\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Vault log marks ({NAME_RE}) (?:active|inactive|open|closed|sealed)\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^({NAME_RE}) rests within ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Roll check marks ({NAME_RE}) verified\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^({NAME_RE}) connects to ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Schedule notes ({NAME_RE}) active\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^({NAME_RE}) stays near ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Custody stamp notes ({NAME_RE}) active\.$"), "OTHER", lambda m: (m.group(1),)),
    (re.compile(rf"^({NAME_RE}) lies inside ({NAME_RE})\.$"), "OTHER", lambda m: (m.group(1), m.group(2))),
    (re.compile(rf"^Audit care marks ({NAME_RE}) open\.$"), "OTHER", lambda m: (m.group(1),)),
]

_INVENTORY_PREFIXES_06 = (
    *w05._INVENTORY_PREFIXES_05,
    "Certified vault logs record: ",
    "Official stewardship rolls include: ",
    "Signed trust schedules enumerate: ",
    "Trust custody rosters cover: ",
    "Audit care ledgers list: ",
)

_CLOSURE_PREFIXES_06 = (
    *w05._CLOSURE_PREFIXES_05,
    "Items missing from certified vault logs",
    "Items absent from official stewardship rolls",
    "Items absent from signed trust schedules",
    "Items absent from trust custody rosters",
    "Items missing from audit care ledgers",
)


def compile_question_06(question_text: str) -> dict:
    for pat, fn in _Q_PATTERNS_06:
        m = pat.fullmatch(question_text)
        if m:
            subj, item, is_neg, _ = fn(m)
            return {
                "subject": subj,
                "item": item,
                "operator_id": "NOT" if is_neg else "IDENTITY",
                "canonical_question": f"Does {subj} hold {item}?",
            }
    raise ValueError(f"Unsupported question_06: {question_text!r}")


def select_item_conditioned_06(observation_text: str, question_text: str) -> str:
    """UB-09 filter supporting all FF00..FF06 grammars."""
    cq = compile_question_06(question_text)
    queried = {cq["subject"], cq["item"]}
    kept = []
    for sent in w05.split_sentences(observation_text):
        if sent.startswith(_INVENTORY_PREFIXES_06) or sent.startswith(_CLOSURE_PREFIXES_06):
            kept.append(sent)
            continue
        for pat, pk, afn in _FACT_SPECS_06:
            m = pat.fullmatch(sent)
            if m:
                if pk == "HOLDS":
                    h, o = afn(m)
                    if h in queried or o in queried:
                        kept.append(sent)
                break
    assert any(s.startswith(_INVENTORY_PREFIXES_06) for s in kept), f"No inv kept: {observation_text!r}"
    return " ".join(kept)


def symbolic_parser_predict_06(observation_text: str, question_text: str) -> int:
    cq = compile_question_06(question_text)
    subj, item, op = cq["subject"], cq["item"], cq["operator_id"]
    holds_pairs, complete_items = set(), set()
    for sent in w05.split_sentences(observation_text):
        matched_inv = False
        for prefix in _INVENTORY_PREFIXES_06:
            if sent.startswith(prefix):
                body = sent[len(prefix) : -1]
                if body != "none":
                    complete_items.update(body.split(", "))
                matched_inv = True
                break
        if matched_inv or sent in w05._NUISANCE_05 or sent.startswith(_CLOSURE_PREFIXES_06):
            continue
        for pat, pk, afn in _FACT_SPECS_06:
            m = pat.fullmatch(sent)
            if m:
                if pk == "HOLDS":
                    holds_pairs.add(afn(m))
                break
    if (subj, item) in holds_pairs:
        base = 0
    elif subj in complete_items and item in complete_items:
        base = 1
    else:
        base = 2
    if op == "NOT":
        return 1 if base == 0 else (0 if base == 1 else 2)
    return base


def extract_ground_truth_holds_role(sent: str) -> tuple[str, str] | None:
    """EVALUATION ONLY: extract true (holder, held) from a candidate sentence."""
    for pat, pk, afn in _FACT_SPECS_06:
        m = pat.fullmatch(sent)
        if m:
            return afn(m) if pk == "HOLDS" else None
    return None


def _distractor_stream_10(subj: str, item: str, ds: list[str], k1_mode: str) -> list[tuple[str, str]]:
    """Deterministic stream of 10 unique overlapping non-(subj, item) pairs (supports up to K=10)."""
    rev = (item, subj)
    s_pool = [(subj, ds[j]) for j in range(5)]
    o_pool = [(ds[5 + j], item) for j in range(5)]
    if k1_mode == "reversed":
        seq = [rev, s_pool[0], o_pool[0], s_pool[1], o_pool[1], s_pool[2], o_pool[2], s_pool[3], o_pool[3], s_pool[4]]
    elif k1_mode == "subj":
        seq = [s_pool[0], o_pool[0], rev, o_pool[1], s_pool[1], o_pool[2], s_pool[2], o_pool[3], s_pool[3], o_pool[4]]
    else:
        seq = [o_pool[0], s_pool[0], rev, s_pool[1], o_pool[1], s_pool[2], o_pool[2], s_pool[3], o_pool[3], o_pool[4]]
    assert len(seq) == len(set(seq)) == 10 and (subj, item) not in seq
    return seq


def render_06_world(
    subj: str,
    item: str,
    holds_pairs: list[tuple[str, str]],
    bystanders: list[str],
    complete_both: bool,
    style: str,
    seed: int,
    swap_query: bool = False,
    extra_complete: list[str] | None = None,
    order_mode: str = "shuffled",
    anchor_pair: tuple[str, str] | None = None,
    custom_holds_fn=None,
    custom_question_fn=None,
) -> dict:
    spec = _STYLE_SPECS_06[style]
    comp_set = {bystanders[0], bystanders[1]}
    if complete_both:
        comp_set.update([subj, item])
    if extra_complete:
        comp_set.update(extra_complete)
    comp = sorted(comp_set)

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    label = w04._latent_label(holds_pairs, comp_set, q_subj, q_item)
    q = custom_question_fn(q_subj, q_item) if custom_question_fn else spec["question"](q_subj, q_item)

    rng = random.Random(seed)
    ordered = list(holds_pairs)
    if order_mode == "shuffled":
        rng.shuffle(ordered)
    elif order_mode in ("decisive_first", "decisive_last"):
        assert anchor_pair is not None and anchor_pair in ordered
        rest = [p for p in ordered if p != anchor_pair]
        rng.shuffle(rest)
        ordered = ([anchor_pair] + rest) if order_mode == "decisive_first" else (rest + [anchor_pair])
    else:
        raise ValueError(order_mode)

    holds_sents = [custom_holds_fn(h, o) if custom_holds_fn else spec["holds"](h, o) for (h, o) in ordered]
    nonholds_sents = [
        spec["nonholds"][k % len(spec["nonholds"])](bystanders[(2 * k) % len(bystanders)], bystanders[(2 * k + 1) % len(bystanders)])
        for k in range(2)
    ]
    body = holds_sents + nonholds_sents
    if order_mode == "shuffled":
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


def generate_06a_prospective(n_families: int = 60) -> list[dict]:
    """Fresh prospective 06A benchmark (disjoint FRESH06_EVAL_NAMES, unseen K=6,10 & unseen 06 grammars)."""
    rows = []

    def _add(fam_idx, view, state, r, **extra):
        fam_id = f"FF06A_EVAL:F{fam_idx:03d}"
        rows.append(
            {
                "split": "EVAL_06A",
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
        rng = random.Random(stable_seed("ff_lfm3_06a_entities", fam_idx))
        ents = rng.sample(FRESH06_EVAL_NAMES, 24)
        subj, item = ents[0], ents[1]
        ds, us = ents[2:14], ents[14:24]
        k1_mode = ("reversed", "subj", "obj")[fam_idx % 3]
        dstream = _distractor_stream_10(subj, item, ds, k1_mode)
        d_noswap = [p for p in dstream if p != (item, subj)]
        sup_comp = (fam_idx % 2 == 0)

        def _h(state, k_sz):
            return ([(subj, item)] + dstream[: k_sz - 1]) if state == 0 else dstream[:k_sz]

        def _cb(state):
            return sup_comp if state == 0 else (state == 1)

        # 1. Active ladder K in {1, 3, 5, 6(unseen), 8, 10(unseen)}
        for k_sz in (1, 3, 5, 6, 8, 10):
            for state in range(3):
                r = render_06_world(subj, item, _h(state, k_sz), us, _cb(state), "active_02", stable_seed("ff06a_act", fam_idx, k_sz, state))
                _add(fam_idx, f"ladder06_active_k{k_sz}", state, r, k_size=k_sz, style="active_02")

        # 2. Brand-new active ("guards") & brand-new passives ("steward", "lodged") across K in {1, 5, 6, 8}
        for style, tag in [
            ("unseen06_active_guards", "unseen06_guards"),
            ("unseen06_passive_steward", "unseen06_steward"),
            ("unseen06_passive_lodged", "unseen06_lodged"),
        ]:
            for k_sz in (1, 5, 6, 8):
                for state in range(3):
                    r = render_06_world(subj, item, _h(state, k_sz), us, _cb(state), style, stable_seed("ff06a_new", fam_idx, style, k_sz, state))
                    _add(fam_idx, f"{tag}_k{k_sz}", state, r, k_size=k_sz, style=style)

        # 3. Fresh custody-like preamble overlaps (both K=1 and K=5)
        for style, tag in [("unseen06_custody_overlap", "unseen06_custody"), ("unseen06_audit_overlap", "unseen06_audit")]:
            for k_sz in (1, 5):
                for state in range(3):
                    r = render_06_world(subj, item, _h(state, k_sz), us, _cb(state), style, stable_seed("ff06a_ovlap", fam_idx, style, k_sz, state))
                    _add(fam_idx, f"{tag}_k{k_sz}", state, r, k_size=k_sz, style=style)

        # 4. Ordering (first vs last at K=6), inventory length, and unfiltered unrelated HOLDS
        rev_stream = _distractor_stream_10(subj, item, ds, "reversed")[:6]
        for state in range(3):
            cb = _cb(state)
            h_ord = ([(subj, item)] + dstream[:5]) if state == 0 else rev_stream
            anc = (subj, item) if state == 0 else (item, subj)
            s_ord = stable_seed("ff06a_ord", fam_idx, state)
            _add(fam_idx, "order06_anchor_first_k6", state, render_06_world(subj, item, h_ord, us, cb, "active_02", s_ord, order_mode="decisive_first", anchor_pair=anc), k_size=6, style="active_02")
            _add(fam_idx, "order06_anchor_last_k6", state, render_06_world(subj, item, h_ord, us, cb, "active_02", s_ord, order_mode="decisive_last", anchor_pair=anc), k_size=6, style="active_02")

            b1 = [(subj, item)] if state == 0 else [dstream[0]]
            _add(fam_idx, "filler06_inv_k8", state, render_06_world(subj, item, b1, us, cb, "active_02", stable_seed("ff06a_inv", fam_idx, state), extra_complete=us[2:10]), k_size=1, style="active_02")
            unrel4 = [(us[2], us[3]), (us[4], us[5]), (us[6], us[7]), (us[8], us[9])]
            _add(fam_idx, "ov06_unrelated_raw_k5", state, render_06_world(subj, item, b1 + unrel4, us, cb, "active_02", stable_seed("ff06a_unr", fam_idx, state)), k_size=5, style="active_02", filter_mode="keep_all_raw")

        # 5. Meaning-changing pairs (low K=1->2/1 & high K=5->6/6)
        for lvl, kd in [("low", 1), ("high", 5)]:
            db = dstream[:kd]
            sb = stable_seed("ff06a_mc", fam_idx, kd)
            _add(fam_idx, f"mc06_base_unk_{lvl}", 2, render_06_world(subj, item, db, us, False, "active_02", sb), k_size=kd, style="active_02")
            _add(fam_idx, f"mc06_unk_to_sup_{lvl}", 0, render_06_world(subj, item, db + [(subj, item)], us, False, "active_02", sb), k_size=kd + 1, style="active_02")
            _add(fam_idx, f"mc06_unk_to_cont_{lvl}", 1, render_06_world(subj, item, db, us, True, "active_02", sb), k_size=kd, style="active_02")

        # 6. Query-swap counterfactuals across active (K=1,5,8,10), steward (K=1,5), lodged (K=1,5)
        for style, vtag, ks in [
            ("active_02", "swap06_active", (1, 5, 8, 10)),
            ("unseen06_passive_steward", "swap06_steward", (1, 5)),
            ("unseen06_passive_lodged", "swap06_lodged", (1, 5)),
        ]:
            for k_sz in ks:
                h_sw = [(subj, item)] + d_noswap[: k_sz - 1]
                r_sw = render_06_world(subj, item, h_sw, us, sup_comp, style, stable_seed("ff06a_swp", fam_idx, style, k_sz), swap_query=True)
                _add(fam_idx, f"{vtag}_k{k_sz}", 0, r_sw, k_size=k_sz, style=style)

    return rows


def generate_06c_role_stress(n_families: int = 60) -> list[dict]:
    """Generate 06C positional/clause stress cases breaking ws[0] / ws[-1] participant assumptions."""
    rows = []
    for fam_idx in range(n_families):
        fam_id = f"FF06C_STRESS:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff_lfm3_06c_entities", fam_idx))
        ents = rng.sample(FRESH06_EVAL_NAMES, 24)
        subj, item = ents[0], ents[1]
        ds, us = ents[2:14], ents[14:24]
        k1_mode = ("reversed", "subj", "obj")[fam_idx % 3]
        dstream = _distractor_stream_10(subj, item, ds, k1_mode)
        sup_comp = (fam_idx % 2 == 0)

        def _h(state, k_sz):
            return ([(subj, item)] + dstream[: k_sz - 1]) if state == 0 else dstream[:k_sz]

        def _cb(state):
            return sup_comp if state == 0 else (state == 1)

        mod_ent_a, mod_ent_b = us[2], us[3]
        # Vary active vs passive across families cleanly.
        is_pas = (fam_idx % 2 == 1)
        stress_fns = {
            "prefix": (lambda h, o: f"According to {mod_ent_a}, {o} is held by {h}.") if is_pas else (lambda h, o: f"According to {mod_ent_a}, {h} holds {o}."),
            "suffix": (lambda h, o: f"{o} is held by {h} under witness {mod_ent_a}.") if is_pas else (lambda h, o: f"{h} holds {o} near {mod_ent_a}."),
            "both": (lambda h, o: f"While {mod_ent_a} watches, {o} is held by {h} inside {mod_ent_b}.") if is_pas else (lambda h, o: f"While {mod_ent_a} watches, {h} holds {o} inside {mod_ent_b}."),
            "q_preamble": (lambda h, o: f"{o} is held by {h}.") if is_pas else (lambda h, o: f"{h} holds {o}."),
        }
        q_fns = {
            "q_preamble": lambda s, i: f"Does audit log certified by {mod_ent_a} confirm {s} holds {i}?",
        }
        base_style = "passive_02" if is_pas else "active_02"

        for tag in ("prefix", "suffix", "both", "q_preamble"):
            for k_sz in (1, 5):
                for state in range(3):
                    holds_list = _h(state, k_sz)
                    r = render_06_world(
                        subj, item, holds_list, us, _cb(state), base_style,
                        stable_seed("ff06c", fam_idx, tag, k_sz, state),
                        extra_complete=[mod_ent_a] if tag == "q_preamble" else None,
                        custom_holds_fn=stress_fns[tag],
                        custom_question_fn=q_fns.get(tag),
                    )
                    rows.append(
                        {
                            "split": "EVAL_06C",
                            "view": f"stress06_{tag}_k{k_sz}",
                            "stress_kind": tag,
                            "voice_kind": "passive" if is_pas else "active",
                            "k_size": k_sz,
                            "family_id": fam_id,
                            "family_idx": fam_idx,
                            "base_state": state,
                            "case_id": f"{fam_id}:{tag}:k{k_sz}:s{state}",
                            "operator_id": "IDENTITY",
                            "filter_mode": "ub09",
                            **r,
                        }
                    )
    return rows
