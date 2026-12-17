"""AE-02B/C Semantic Counterfactual Suite (CT00..CT15) built strictly from open splits.

Tests directional causal semantic switching, permutation invariance/equivariance,
underidentified preservation, and acquired-state exchange across C0..C6 & H0..H5.
"""

from __future__ import annotations

import copy
import json
from pathlib import Path
from typing import Any, Dict, List, Mapping, Tuple

from .common import AE02_OPEN_POP_DIR, load_jsonl


def _recompute_world_exec(init_u8: List[int], verb: str, args: List[int], prim: str) -> List[int]:
    st = list(init_u8)
    if prim == "CLEAR":
        st[args[0]] = 0
    elif prim == "COPY":
        st[args[1]] = st[args[0]]
    elif prim == "MOVE":
        st[args[1]] = st[args[0]]
        st[args[0]] = 0
    elif prim == "SWAP":
        st[args[0]], st[args[1]] = st[args[1]], st[args[0]]
    return st


def build_ct00_to_ct15_benchmark(dev_eps: List[Dict[str, Any]], stress_eps: List[Dict[str, Any]]) -> Dict[str, List[Dict[str, Any]]]:
    """Construct controlled populations for all 16 counterfactual intervention families CT00..CT15."""
    pairs_raw = [e for e in dev_eps if e.get("pair_group_id") and e["query"]["query_kind"] == "EXECUTION"]
    by_gid: Dict[str, Dict[str, Dict[str, Any]]] = {}
    for e in pairs_raw:
        by_gid.setdefault(e["pair_group_id"], {})[e["pair_role"]] = e
    complete_pairs = [(g["twin_A"], g["twin_B"]) for g in by_gid.values() if "twin_A" in g and "twin_B" in g][:50]

    # CT00 Original + CT01 Meaning Permutation
    ct00 = [copy.deepcopy(a) for a, _ in complete_pairs]
    ct01 = [copy.deepcopy(b) for _, b in complete_pairs]

    # CT02 Nonce-word renaming (rename all nonce verbs cleanly across ep_A, equivariance!)
    ct02 = []
    rename_map_verbs = {"bask": "zovk", "clop": "wren", "dint": "plix", "furl": "kraz", "gasp": "vornx",
                        "heft": "blimq", "jolt": "quav", "knap": "snex", "lilt": "tril", "murk": "drim",
                        "nook": "fesp", "pelf": "glimq", "quip": "harx", "romp": "jink", "skid": "krel", "tarn": "mornq"}
    for a in ct00:
        c = copy.deepcopy(a)
        new_verbs = []
        v_sub = {}
        for idx, v in enumerate(c["nonce_verbs"]):
            nv = rename_map_verbs.get(v, f"nv{idx}")
            v_sub[v] = nv
            new_verbs.append(nv)
        c["nonce_verbs"] = new_verbs
        for ev in c["support_events"]:
            pt = ev["prompt_text"]
            for ov, nv in v_sub.items():
                pt = pt.replace(ov.capitalize(), nv.capitalize()).replace(ov, nv)
            ev["prompt_text"] = pt
        qt = c["query"]["prompt_text"]
        for ov, nv in v_sub.items():
            qt = qt.replace(ov.capitalize(), nv.capitalize()).replace(ov, nv)
        c["query"]["prompt_text"] = qt
        ct02.append(c)

    # CT03 Participant renaming (rename container surfaces consistently across episode -> equivariance!)
    ct03 = []
    surf_rename = {"Gale": "Cove", "Haze": "Vale", "Lark": "Fen", "Moss": "Glen", "North": "Ridge", "Opal": "Tor"}
    for a in ct00:
        c = copy.deepcopy(a)
        for cm in c["containers_meta"]:
            cm["surface"] = surf_rename.get(cm["surface"], cm["surface"])
        for item in c["support_events"] + [c["query"]]:
            pt = item["prompt_text"]
            for osurf, nsurf in surf_rename.items():
                pt = pt.replace(osurf, nsurf)
            item["prompt_text"] = pt
        ct03.append(c)

    # CT04 Operand-role reversal on query (for non-symmetric SWAP vs asymmetric COPY/MOVE!)
    ct04 = []
    for a in ct00:
        c = copy.deepcopy(a)
        q = c["query"]
        args = q["parsed_hint_d3_ast"]["clauses"][0]["action"]["args"]
        verb = q["parsed_hint_d3_ast"]["clauses"][0]["action"]["verb"]
        hm = c["evaluator_only"]["hidden_mapping"]
        if len(args) == 2:
            rev_args = [args[1], args[0]]
            s0 = c["containers_meta"][args[0]]["surface"]
            s1 = c["containers_meta"][args[1]]["surface"]
            # Swap surfaces in query prompt cleanly via temp placeholder
            q["prompt_text"] = f"{verb.capitalize()} {s1} into {s0}."
            q["parsed_hint_d3_ast"]["clauses"][0]["action"]["args"] = rev_args
            init_u8 = [int(x) for x in q["initial_obs"]]
            new_out = _recompute_world_exec(init_u8, verb, rev_args, hm[verb])
            c["evaluator_only"]["expected_world_states"] = [new_out]
        ct04.append(c)

    # CT05 Lawful support reordering (reverse support arrival order -> exact invariance!)
    ct05 = []
    for a in ct00:
        c = copy.deepcopy(a)
        c["support_events"] = list(reversed(c["support_events"]))
        ct05.append(c)

    # CT06 Same-meaning support substitution (replace support prompts with synonymous wording "v A with B" vs "v A into B")
    ct06 = []
    for a in ct00:
        c = copy.deepcopy(a)
        for ev in c["support_events"]:
            ev["prompt_text"] = ev["prompt_text"].replace(" into ", " with ")
        ct06.append(c)

    # CT07 Withheld support (same-split baseline with empty/withheld support)
    ct07 = []
    for a in ct00:
        c = copy.deepcopy(a)
        for ev in c["support_events"]:
            ev["source_authority"] = "WITHHELD"
            ev["final_obs"] = None
        c["evaluator_only"]["is_identifiable"] = False
        ct07.append(c)

    # CT08 Shuffled correspondence across episodes (exchange final_obs with i+1)
    ct08 = []
    for i, a in enumerate(ct00):
        c = copy.deepcopy(a)
        donor = ct00[(i + 1) % len(ct00)]
        for s_i, ev in enumerate(c["support_events"]):
            ev["final_obs"] = donor["support_events"][s_i % len(donor["support_events"])]["final_obs"]
        ct08.append(c)

    # CT09 Ambiguous / underidentified support (keep only 1 support event -> multiple primitives consistent)
    ct09 = []
    for a in ct00:
        c = copy.deepcopy(a)
        c["support_events"] = c["support_events"][:1]
        c["evaluator_only"]["is_identifiable"] = False
        ct09.append(c)

    # CT10 Conflicting support
    ct10 = [copy.deepcopy(e) for e in dev_eps if e.get("stratum") == "conflict_support"][:50]

    # CT11 Partial observation
    ct11 = [copy.deepcopy(e) for e in dev_eps if e.get("stratum") == "partial_obs"][:50]

    # CT12 Unseen initial-world values (multiworld probe swap on CT00 -> deterministic ground truth [6, 5, 4, 3])
    ct12 = []
    for a in ct00:
        c = copy.deepcopy(a)
        pr = c["evaluator_only"]["multiworld_probes"][0]
        c["query"]["initial_obs"] = [int(x) for x in pr["initial_state"]]
        c["evaluator_only"]["expected_world_states"] = [list(pr["expected_world"])]
        ct12.append(c)

    # CT13 Unfamiliar surface syntax ("Let <v> operate on <A> with <B>.")
    ct13 = []
    for a in ct00:
        c = copy.deepcopy(a)
        q = c["query"]
        verb = q["parsed_hint_d3_ast"]["clauses"][0]["action"]["verb"]
        args = q["parsed_hint_d3_ast"]["clauses"][0]["action"]["args"]
        s0 = c["containers_meta"][args[0]]["surface"]
        s1 = c["containers_meta"][args[1]]["surface"]
        q["prompt_text"] = f"Ensure {s0} and {s1} are {verb}ed."
        ct13.append(c)

    # CT14 Novel operation composition (`L1` unseen_composition slice)
    ct14 = [copy.deepcopy(e) for e in dev_eps if e["level"] == "L1"][:50]

    # CT15 Acquired-state exchange note: constructed live during organ execution by swapping e_A <-> e_B!
    ct15_pairs = list(zip(ct00, ct01))

    return {
        "CT00_original": ct00,
        "CT01_meaning_permutation": ct01,
        "CT02_nonce_renaming": ct02,
        "CT03_participant_renaming": ct03,
        "CT04_operand_role_reversal": ct04,
        "CT05_lawful_reordering": ct05,
        "CT06_same_meaning_substitution": ct06,
        "CT07_withheld_support": ct07,
        "CT08_shuffled_correspondence": ct08,
        "CT09_ambiguous_support": ct09,
        "CT10_conflicting_support": ct10,
        "CT11_partial_observation": ct11,
        "CT12_unseen_initial_world": ct12,
        "CT13_unfamiliar_syntax": ct13,
        "CT14_novel_composition": ct14,
        "CT15_state_exchange_pairs_meta": [{"a_id": a["episode_id"], "b_id": b["episode_id"]} for a, b in ct15_pairs],
    }
