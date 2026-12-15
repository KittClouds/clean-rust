"""Controlled semantic worlds for FF-LFM3-04: Evidence-Set Interference."""
import random

from common04 import stable_seed
import worlds_00ab as w00
import worlds_01 as w01
import worlds_02 as w02
import worlds_03 as w03

LABELS = w00.LABELS

FRESH04_EVAL_NAMES = (
    "Kov41 Mer42 Tal43 Vex44 Zir45 Bol46 Can47 Dem48 "
    "Fip49 Gex50 Han51 Jor52 Kel53 Lum54 Mor55 Nav56 "
    "Osk57 Pav58 Qen59 Ral60 Siv61 Tor62 Uld63 Ven64 "
    "Wex65 Xal66 Yov67 Zek68 Biv69 Cor70 Dal71 Fex72 "
    "Giv73 Hor74 Jin75 Kav76 Lev77 Mox78 Nir79 Pos80"
).split()

_ALL_PRIOR_NAMES = (
    set(w00.NAMES_TRAIN)
    | set(w00.NOVEL_NAMES)
    | set(w01.FRESH_TRAIN_NAMES)
    | set(w01.FRESH_OPAQUE_EVAL_NAMES)
    | set(w02.FRESH02_TRAIN_NAMES)
    | set(w02.FRESH02_EVAL_NAMES)
    | set(w03.FRESH03_EVAL_NAMES)
)
assert set(FRESH04_EVAL_NAMES).isdisjoint(_ALL_PRIOR_NAMES)
assert len(FRESH04_EVAL_NAMES) == len(set(FRESH04_EVAL_NAMES)) == 40

LADDER_SIZES = (1, 2, 3, 5, 8)

_STYLE_SENTENCES = {
    "active_02": {
        "holds": lambda h, o: f"{h} holds {o}.",
        "inv": lambda comp: f"Location and possession records are complete for these items: {', '.join(comp)}.",
        "closure": "For a complete item record, an unlisted location or holder is ruled out.",
        "question": lambda s, i: f"Does {s} hold {i}?",
        "nonholds": [
            lambda a, b: f"{a} contains {b}.",
            lambda a, b: f"{a} is at {b}.",
            lambda a, _b: f"{a} is active.",
            lambda a, b: f"A route leads from {a} to {b}.",
        ],
    },
    "passive_02": {
        "holds": lambda h, o: f"{o} is held by {h}.",
        "inv": lambda comp: f"Records of holdings and locations are complete for: {', '.join(comp)}.",
        "closure": "For items in complete records, any unstated holding or location is false.",
        "question": lambda s, i: f"Does {s} hold {i}?",
        "nonholds": [
            lambda a, b: f"{a} houses {b}.",
            lambda a, b: f"{a} is stationed inside {b}.",
            lambda a, _b: f"{a} is active.",
            lambda a, b: f"A passage connects {a} to {b}.",
        ],
    },
    "entrust": {
        "holds": lambda h, o: f"{o} is entrusted to {h}.",
        "inv": lambda comp: f"Certified custody manifests list: {', '.join(comp)}.",
        "closure": "Unlisted items on certified manifests have no holders; uncertified items remain unverified.",
        "question": lambda s, i: f"Does manifest evidence show that {s} holds {i}?",
        "nonholds": [
            lambda a, b: f"{a} encloses {b} within.",
            lambda a, b: f"{a} sits at {b}.",
            lambda a, _b: f"Inspection shows {a} is active.",
            lambda a, b: f"Access leads from {a} to {b}.",
        ],
    },
}


def _latent_label(holds_pairs: list[tuple[str, str]], complete_items: set[str], q_subj: str, q_item: str) -> int:
    if (q_subj, q_item) in holds_pairs:
        return 0
    if q_subj in complete_items and q_item in complete_items:
        return 1
    return 2


def _make_filler_sentences(style: str, bystanders: list[str], count: int) -> list[str]:
    tmpls = _STYLE_SENTENCES[style]["nonholds"]
    out = []
    for k in range(count):
        a = bystanders[(2 * k) % len(bystanders)]
        b = bystanders[(2 * k + 1) % len(bystanders)]
        out.append(tmpls[k % len(tmpls)](a, b))
    return out


def render_04_world(
    subj: str,
    item: str,
    holds_pairs: list[tuple[str, str]],
    bystanders: list[str],
    complete_both: bool,
    style: str,
    seed: int,
    swap_query: bool = False,
    order_mode: str = "shuffled",
    anchor_pair: tuple[str, str] | None = None,
    n_filler: int = 0,
    extra_complete: list[str] | None = None,
    include_base_nonholds: bool = True,
) -> dict:
    """Render a semantic world cleanly with latent truth computed prior to text realization."""
    spec = _STYLE_SENTENCES[style]
    comp_set = {bystanders[0], bystanders[1]}
    if complete_both:
        comp_set.update([subj, item])
    if extra_complete:
        comp_set.update(extra_complete)
    comp = sorted(comp_set)

    q_subj, q_item = (item, subj) if swap_query else (subj, item)
    label = _latent_label(holds_pairs, comp_set, q_subj, q_item)
    q = spec["question"](q_subj, q_item)

    rng = random.Random(seed)
    ordered_holds = list(holds_pairs)
    if order_mode == "shuffled":
        rng.shuffle(ordered_holds)
    elif order_mode in ("decisive_first", "decisive_last"):
        assert anchor_pair is not None and anchor_pair in ordered_holds
        rest = [p for p in ordered_holds if p != anchor_pair]
        rng.shuffle(rest)
        ordered_holds = ([anchor_pair] + rest) if order_mode == "decisive_first" else (rest + [anchor_pair])
    else:
        raise ValueError(order_mode)

    holds_sents = [spec["holds"](h, o) for (h, o) in ordered_holds]
    nonholds_sents = _make_filler_sentences(style, bystanders, n_filler)
    if include_base_nonholds and n_filler == 0:
        nonholds_sents = _make_filler_sentences(style, bystanders, 2)

    if order_mode in ("decisive_first", "decisive_last"):
        body_sents = holds_sents + nonholds_sents
    else:
        body_sents = holds_sents + nonholds_sents
        rng.shuffle(body_sents)

    inv = spec["inv"](comp)
    closure = spec["closure"]
    obs = " ".join([*body_sents, inv, closure])

    return {
        "observation_text": obs,
        "question": q,
        "label": label,
        "completeness_bit": int(complete_both),
        "subject": q_subj,
        "item": q_item,
        "holds_count": len(holds_pairs),
        "n_filler": n_filler,
    }


def select_input_surface(row: dict) -> tuple[str, dict]:
    """Build exact model prompt & query span respecting filter_mode and prompt_order."""
    mode = row.get("filter_mode", "ub09")
    obs = row["observation_text"]
    q = row["question"]
    if mode == "ub09":
        sel_obs = w03.select_item_conditioned(obs, q)
    elif mode in ("keep_nonholds_filler", "keep_all_raw"):
        # Keep factual body sentences + inventory + closure verbatim for controlled ablations.
        sel_obs = obs
    else:
        raise ValueError(f"Unknown filter_mode: {mode}")

    p_order = row.get("prompt_order", "E_first")
    if p_order == "E_first":
        fmt = w00.make_prompt_formats(sel_obs, q)
        return fmt["E_first_text"], {"q": fmt["E_first_q_span"]}
    elif p_order == "Q_first":
        prefix = "Question: "
        text = f"{prefix}{q}\nObservation: {sel_obs}\nAnswer:"
        return text, {"q": (len(prefix), len(prefix) + len(q))}
    else:
        raise ValueError(f"Unknown prompt_order: {p_order}")


def _family_entities(fam_idx: int):
    rng = random.Random(stable_seed("ff_lfm3_04_entities", fam_idx))
    ents = rng.sample(FRESH04_EVAL_NAMES, 26)
    subj, item = ents[0], ents[1]
    ds = ents[2:14]       # 12 overlap distractors
    us = ents[14:26]      # 12 unrelated bystanders
    return subj, item, ds, us


def _distractor_sequence(subj: str, item: str, ds: list[str], k1_mode: str) -> list[tuple[str, str]]:
    """Deterministic ordered stream of unique overlapping non-(subj, item) distractors (max 8)."""
    rev = (item, subj)
    s_pool = [(subj, ds[0]), (subj, ds[1]), (subj, ds[2]), (subj, ds[3])]
    o_pool = [(ds[4], item), (ds[5], item), (ds[6], item), (ds[7], item)]
    if k1_mode == "reversed":
        seq = [rev, s_pool[0], o_pool[0], s_pool[1], o_pool[1], s_pool[2], o_pool[2], s_pool[3]]
    elif k1_mode == "subj":
        seq = [s_pool[0], o_pool[0], rev, o_pool[1], s_pool[1], o_pool[2], s_pool[2], s_pool[3]]
    else:  # obj
        seq = [o_pool[0], s_pool[0], rev, s_pool[1], o_pool[1], s_pool[2], o_pool[2], o_pool[3]]
    assert len(seq) == len(set(seq)) == 8 and (subj, item) not in seq
    return seq


def generate_04_diag(n_families: int = 60) -> list[dict]:
    """Build Phase A/B diagnostic benchmark covering size ladder, overlap, filler, transitions, ordering, and swaps."""
    rows = []

    def _add(fam_idx, view, state, r, **extra):
        fam_id = f"FF04_EVAL:F{fam_idx:03d}"
        rows.append(
            {
                "split": "EVAL_04",
                "view": view,
                "family_id": fam_id,
                "family_idx": fam_idx,
                "base_state": state,
                "case_id": f"{fam_id}:{view}:s{state}",
                "operator_id": "IDENTITY",
                "filter_mode": extra.pop("filter_mode", "ub09"),
                "prompt_order": extra.pop("prompt_order", "E_first"),
                **r,
                **extra,
            }
        )

    for fam_idx in range(n_families):
        subj, item, ds, us = _family_entities(fam_idx)
        k1_mode = ("reversed", "subj", "obj")[fam_idx % 3]
        dstream = _distractor_sequence(subj, item, ds, k1_mode)
        sup_comp = (fam_idx % 2 == 0)

        def _holds_for(state: int, k_total: int) -> list[tuple[str, str]]:
            if state == 0:
                return [(subj, item)] + dstream[: k_total - 1]
            return dstream[:k_total]

        def _comp_for(state: int) -> bool:
            return sup_comp if state == 0 else (state == 1)

        # Track 1A: Active ladder K in {1, 2, 3, 5, 8} (monotone paired expansion per state)
        for k_sz in LADDER_SIZES:
            for state in range(3):
                seed = stable_seed("ff04_ladder_act", fam_idx, state, k_sz)
                r = render_04_world(
                    subj, item, _holds_for(state, k_sz), us, _comp_for(state),
                    style="active_02", seed=seed,
                )
                _add(
                    fam_idx, f"ladder_active_k{k_sz}", state, r,
                    k_size=k_sz, overlap_kind="mixed", k1_mode=k1_mode, style="active_02",
                )

        # Track 1B: Unseen entrust-passive ladder K in {1, 3, 5, 8}
        for k_sz in (1, 3, 5, 8):
            for state in range(3):
                seed = stable_seed("ff04_ladder_ent", fam_idx, state, k_sz)
                r = render_04_world(
                    subj, item, _holds_for(state, k_sz), us, _comp_for(state),
                    style="entrust", seed=seed,
                )
                _add(
                    fam_idx, f"ladder_entrust_k{k_sz}", state, r,
                    k_size=k_sz, overlap_kind="mixed", k1_mode=k1_mode, style="entrust",
                )

        # Track 2: Overlap decomposition & Length-matched controls (active_02)
        for state in range(3):
            cb = _comp_for(state)
            # 2a. Pure subject overlap at K=5 (no distractor mentions item)
            h_subj = ([(subj, item)] + [(subj, ds[j]) for j in range(4)]) if state == 0 else [(subj, ds[j]) for j in range(5)]
            r_so = render_04_world(subj, item, h_subj, us, cb, "active_02", stable_seed("ff04_so", fam_idx, state))
            _add(fam_idx, "ov_subj_only_k5", state, r_so, k_size=5, overlap_kind="subj_only", style="active_02")

            # 2b. Pure object overlap at K=5 (no distractor mentions subj)
            h_obj = ([(subj, item)] + [(ds[j], item) for j in range(4)]) if state == 0 else [(ds[j], item) for j in range(5)]
            r_oo = render_04_world(subj, item, h_obj, us, cb, "active_02", stable_seed("ff04_oo", fam_idx, state))
            _add(fam_idx, "ov_obj_only_k5", state, r_oo, k_size=5, overlap_kind="obj_only", style="active_02")

            # 2c. Unrelated HOLDS at K=5 (1 base HOLDS + 4 disjoint HOLDS) -> UB-09 vs unfiltered
            base_1 = [(subj, item)] if state == 0 else [dstream[0]]
            unrel_4 = [(us[2], us[3]), (us[4], us[5]), (us[6], us[7]), (us[8], us[9])]
            r_unr = render_04_world(subj, item, base_1 + unrel_4, us, cb, "active_02", stable_seed("ff04_unr", fam_idx, state))
            _add(fam_idx, "ov_unrelated_ub09_k5", state, r_unr, k_size=5, overlap_kind="unrelated_ub09", style="active_02", filter_mode="ub09")
            _add(fam_idx, "ov_unrelated_raw_k5", state, r_unr, k_size=5, overlap_kind="unrelated_raw", style="active_02", filter_mode="keep_all_raw")

            # 2d. Token-length-matched non-HOLDS filler at K=1 matching K=5 (4 non-HOLDS) & K=8 (7 non-HOLDS)
            for tag, nf in [("filler_nonholds_k5", 4), ("filler_nonholds_k8", 7)]:
                r_fil = render_04_world(
                    subj, item, base_1, us, cb, "active_02",
                    stable_seed("ff04_fil", fam_idx, state, nf), n_filler=nf,
                )
                _add(fam_idx, tag, state, r_fil, k_size=1, overlap_kind=tag, style="active_02", filter_mode="keep_nonholds_filler")

            # 2e. Strict UB-09 inventory-length control (K=1 HOLDS + 10 extra complete bystander items)
            r_inv = render_04_world(
                subj, item, base_1, us, cb, "active_02",
                stable_seed("ff04_inv", fam_idx, state), extra_complete=us[2:12],
            )
            _add(fam_idx, "filler_inv_k8", state, r_inv, k_size=1, overlap_kind="inv_padded", style="active_02", filter_mode="ub09")

        # Track 3: Paired meaning-changing evidence expansions (UNKNOWN -> SUPPORTED / CONTRADICTED)
        for tag_lvl, k_distr in [("low", 1), ("high", 4)]:
            d_base = dstream[:k_distr]
            s_base = stable_seed("ff04_mc", fam_idx, k_distr)
            # Base E: UNKNOWN (incomplete manifest, k_distr overlapping distractors)
            r_e_unk = render_04_world(subj, item, d_base, us, False, "active_02", s_base)
            # E'1: Add decisive HOLDS(subj, item) -> SUPPORTED (same incomplete manifest, k_distr+1 HOLDS)
            r_e_sup = render_04_world(subj, item, d_base + [(subj, item)], us, False, "active_02", s_base)
            # E'2: Make manifest complete -> CONTRADICTED (same k_distr HOLDS)
            r_e_cont = render_04_world(subj, item, d_base, us, True, "active_02", s_base)
            _add(fam_idx, f"mc_base_unk_{tag_lvl}", 2, r_e_unk, k_size=k_distr, style="active_02")
            _add(fam_idx, f"mc_unk_to_sup_{tag_lvl}", 0, r_e_sup, k_size=k_distr + 1, style="active_02")
            _add(fam_idx, f"mc_unk_to_cont_{tag_lvl}", 1, r_e_cont, k_size=k_distr, style="active_02")

        # Track 4A: Ordering (anchor sentence first vs last among K=5 overlapping HOLDS)
        rev_first_stream = _distractor_sequence(subj, item, ds, "reversed")[:5]
        for state in range(3):
            if state == 0:
                h_ord = [(subj, item)] + dstream[:4]
                anchor = (subj, item)
            else:
                h_ord = rev_first_stream
                anchor = (item, subj)
            cb = _comp_for(state)
            s_ord = stable_seed("ff04_ord", fam_idx, state)
            _add(
                fam_idx, "order_anchor_first_k5", state,
                render_04_world(subj, item, h_ord, us, cb, "active_02", s_ord, order_mode="decisive_first", anchor_pair=anchor),
                k_size=5, style="active_02",
            )
            _add(
                fam_idx, "order_anchor_last_k5", state,
                render_04_world(subj, item, h_ord, us, cb, "active_02", s_ord, order_mode="decisive_last", anchor_pair=anchor),
                k_size=5, style="active_02",
            )

        # Track 4B: Query role swap across K in {1, 3, 5, 8} (active) and {1, 5} (entrust)
        for style, ks in [("active_02", (1, 3, 5, 8)), ("entrust", (1, 5))]:
            for k_sz in ks:
                s_sw = stable_seed("ff04_qswp", fam_idx, style, k_sz)
                h_sw = [(subj, item)] + dstream[: k_sz - 1]
                r_sw = render_04_world(subj, item, h_sw, us, sup_comp, style, s_sw, swap_query=True)
                vtag = "swap_query_active" if style == "active_02" else "swap_query_entrust"
                _add(fam_idx, f"{vtag}_k{k_sz}", 0, r_sw, k_size=k_sz, style=style)

        # Track 4C: Query position Q_first diagnostic at K=1 and K=5 (active_02)
        for k_sz in (1, 5):
            for state in range(3):
                s_qf = stable_seed("ff04_ladder_act", fam_idx, state, k_sz)
                r_qf = render_04_world(subj, item, _holds_for(state, k_sz), us, _comp_for(state), "active_02", s_qf)
                _add(fam_idx, f"qfirst_active_k{k_sz}", state, r_qf, k_size=k_sz, style="active_02", prompt_order="Q_first")

    return rows
