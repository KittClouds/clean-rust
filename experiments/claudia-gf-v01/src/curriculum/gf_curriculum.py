"""Repaired teaching environment generator (gf_curriculum_v01) for CLAUDIA-GF Stage 2.

Generates family-disjoint splits materialized under D:\\codex-runs\\claudia-gf-v01\\cache\\gf_curriculum_v01\\:
- TRAIN:            4,096 families / 8,192 roots (B1, B2, B3 depths 1..4, B4; <= 16 entities)
- DEV_IN:             512 families / 1,024 roots (family-disjoint + B2 role-filler disjoint; <= 16 entities)
- DEV_EXTRAP_DEPTH:   128 families /   256 roots (B3 exact minimal causal depths 5..6; <= 16 entities)
- DEV_EXTRAP_SIZE:    128 families /   256 roots (24..48 entities, depths 1..6)

All targets are computed strictly from public inputs via gf_oracle.evaluate_inp_targets.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import pickle
import time
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np

from curriculum.gf_abi import (
    ACTION_ROLES,
    ACTION_TYPES,
    B1_CELLS,
    MODULES,
    STATE_ATTRS,
    tokenize_root,
)
from curriculum.gf_oracle import evaluate_inp_targets

CACHE_DIR = Path(r"D:\codex-runs\claudia-gf-v01\cache\gf_curriculum_v01")

B1_ATOMIC_PREDS = ["STATE", "AT_LOC", "AT", "CONNECTED", "BLOCKED", "HOLDS", "CONTAINS"]
B1_ACTIVE_CELLS = [c for c in B1_CELLS if c != "NONE"]  # 8 cells

SPLIT_SEEDS = {
    "TRAIN": 2026120101,
    "DEV_IN": 2026120102,
    "DEV_EXTRAP_DEPTH": 2026120103,
    "DEV_EXTRAP_SIZE": 2026120104,
}


def is_dev_role_pair(u: int, v: int) -> bool:
    """Deterministic partition of unordered entity index pairs (u, v) for B2 TRAIN vs DEV disjointness."""
    a, b = (u, v) if u <= v else (v, u)
    if a == b:
        return (a % 5) == 0
    return ((a * 13 + b * 7) % 5) == 0


def _default_policy(rng: np.random.Generator, override_perms: Optional[Dict[str, bool]] = None) -> dict:
    costs = {ty: float(rng.integers(1, 4)) for ty in ACTION_TYPES}
    perms = {ty: bool(rng.random() < 0.75) for ty in ACTION_TYPES}
    if override_perms:
        perms.update(override_perms)
    return {"action_costs": costs, "permissions": perms}


def _make_empty_inp(n_ent: int, rng: np.random.Generator, override_perms=None) -> dict:
    return {
        "n_ent": int(n_ent),
        "observed_relations": [],
        "complete_slots": [],
        "gates": [],
        "goal": None,
        "policy": _default_policy(rng, override_perms),
        "actions": [],
        "fact_queries": [],
    }


def _add_fact(inp: dict, pred: str, args: list, polarity: str) -> None:
    inp["observed_relations"].append({"predicate": pred, "args": list(args), "polarity": polarity})


def _add_slot(inp: dict, slot: tuple) -> None:
    if slot not in inp["complete_slots"]:
        inp["complete_slots"].append(slot)


def _add_gate(inp: dict, kind: str, ptrs: list, attr: str, val: str) -> None:
    inp["gates"].append({"kind": kind, "ptrs": list(ptrs), "cond_attr": attr, "cond_val": val})


def _finalize_root(inp: dict, module: str, split: str, family: str, root: str, extra_meta: Optional[dict] = None) -> dict:
    tgt = evaluate_inp_targets(inp)
    meta = {"module": module, "split": split, "family": family, "root": root}
    if extra_meta:
        meta.update(extra_meta)
    return tokenize_root({"inp": inp, "tgt": tgt, "meta": meta})


def _flip_b1_cell(cell: str, flip_mode: int) -> str:
    """flip_mode 0: toggle completeness; flip_mode 1: toggle presence/negation."""
    comp = cell.startswith("COMPLETE_")
    kind = cell.split("_", 1)[1]
    if flip_mode == 0:
        new_comp = "INCOMPLETE_" if comp else "COMPLETE_"
        return new_comp + kind
    # toggle presence/negation/conflict
    nxt = {"PRESENT": "ABSENT", "ABSENT": "PRESENT", "NEGATED": "PRESENT", "CONFLICTING": "NEGATED"}[kind]
    return ("COMPLETE_" if comp else "INCOMPLETE_") + nxt


# ---------------------------------------------------------------------------
# Module B1: completeness_presence
# ---------------------------------------------------------------------------
def _apply_b1_atom(inp: dict, pred: str, args: list, cell: str, rng: np.random.Generator, use_out_slot: bool = False) -> None:
    comp = cell.startswith("COMPLETE_")
    kind = cell.split("_", 1)[1]

    if kind == "PRESENT":
        _add_fact(inp, pred, args, "PRESENT_POS")
    elif kind == "NEGATED":
        _add_fact(inp, pred, args, "PRESENT_NEG")
    elif kind == "CONFLICTING":
        _add_fact(inp, pred, args, "PRESENT_POS")
        if pred == "STATE" and rng.random() < 0.5:
            other_v = [v for v in STATE_ATTRS[args[1]] if v != args[2]][0]
            _add_fact(inp, "STATE", [args[0], args[1], other_v], "PRESENT_POS")
        else:
            _add_fact(inp, pred, args, "PRESENT_NEG")

    if comp:
        if pred == "STATE":
            _add_slot(inp, ("STATE", args[0], args[1]))
        elif pred == "AT_LOC":
            _add_slot(inp, ("AT_LOC", args[0]))
        else:
            if use_out_slot:
                _add_slot(inp, ("OUT", pred, args[0]))
            else:
                _add_slot(inp, ("PAIR", pred, args[0], args[1]))


def generate_b1_family(fam_idx: int, split: str, rng: np.random.Generator) -> List[dict]:
    fam_id = f"{split}_B1_{fam_idx:05d}"
    n_ent = int(rng.integers(10, 17))

    # Build 16 distinct query specs: 2 per B1 cell, cycling densely across all 7 predicates
    specs = []
    used_atom_keys = set()
    used_out_scopes = set()
    used_incomp_u = set()

    for q_idx in range(16):
        cell = B1_ACTIVE_CELLS[q_idx // 2]
        pred = B1_ATOMIC_PREDS[(fam_idx * 5 + q_idx) % len(B1_ATOMIC_PREDS)]
        # Pick fresh unique args so no two B1 query atoms share state/slot scopes
        for _ in range(80):
            if pred == "STATE":
                e = int(rng.integers(0, n_ent))
                attr = "openness" if (q_idx + fam_idx) % 2 == 0 else "activation"
                val = STATE_ATTRS[attr][int(rng.integers(0, 2))]
                key = ("STATE", e, attr)
                args = [e, attr, val]
                out_scope = None
            elif pred == "AT_LOC":
                e = int(rng.integers(0, n_ent))
                key = ("AT_LOC", e)
                args = [e]
                out_scope = None
            else:
                u, v = rng.choice(n_ent, size=2, replace=False).tolist()
                key = (pred, u, v)
                args = [u, v]
                out_scope = (pred, u)

            if key in used_atom_keys:
                continue
            if out_scope is not None and out_scope in used_out_scopes:
                continue
            # Avoid OUT slot leaking onto an incomplete query on same (pred, u)
            comp = cell.startswith("COMPLETE_")
            use_out = False
            if pred not in ("STATE", "AT_LOC") and comp and out_scope not in used_incomp_u and (rng.random() < 0.2):
                use_out = True
            used_atom_keys.add(key)
            if use_out and out_scope is not None:
                used_out_scopes.add(out_scope)
            elif not comp and out_scope is not None:
                used_incomp_u.add(out_scope)
            specs.append((pred, args, cell, use_out))
            break

    roots = []
    for r_i in range(2):
        inp = _make_empty_inp(n_ent, rng)
        r_specs = []
        for idx, (pred, args, cell, use_out) in enumerate(specs):
            c_use = cell if r_i == 0 else _flip_b1_cell(cell, idx % 2)
            # Re-check OUT slot safety on flipped root: always use PAIR slot in r_i==1 if flipping
            uo = use_out if r_i == 0 else False
            _apply_b1_atom(inp, pred, args, c_use, rng, use_out_slot=uo)
            r_specs.append((pred, args, c_use))

        # Add background decoy facts/slots on unused pairs/states so global counts cannot cheat
        for _ in range(int(rng.integers(4, 9))):
            dp = B1_ATOMIC_PREDS[int(rng.integers(0, len(B1_ATOMIC_PREDS)))]
            if dp == "STATE":
                de = int(rng.integers(0, n_ent))
                da = "openness" if rng.random() < 0.5 else "activation"
                if ("STATE", de, da) not in used_atom_keys:
                    dv = STATE_ATTRS[da][int(rng.integers(0, 2))]
                    _add_fact(inp, "STATE", [de, da, dv], "PRESENT_POS" if rng.random() < 0.7 else "PRESENT_NEG")
                    if rng.random() < 0.5:
                        _add_slot(inp, ("STATE", de, da))
            elif dp == "AT_LOC":
                de = int(rng.integers(0, n_ent))
                if ("AT_LOC", de) not in used_atom_keys:
                    _add_fact(inp, "AT_LOC", [de], "PRESENT_POS" if rng.random() < 0.7 else "PRESENT_NEG")
                    if rng.random() < 0.5:
                        _add_slot(inp, ("AT_LOC", de))
            else:
                du, dv = rng.choice(n_ent, size=2, replace=False).tolist()
                if (dp, du, dv) not in used_atom_keys and (dp, du) not in used_incomp_u and (dp, du) not in used_out_scopes:
                    _add_fact(inp, dp, [du, dv], "PRESENT_POS" if rng.random() < 0.7 else "PRESENT_NEG")
                    if rng.random() < 0.5:
                        _add_slot(inp, ("PAIR", dp, du, dv))

        # Add fact queries for all 16 specs
        for idx, (pred, args, c_use) in enumerate(r_specs):
            inp["fact_queries"].append({
                "id": f"q_{idx}",
                "predicate": pred,
                "args": list(args),
                "meta": {
                    "module": "B1_COMPLETENESS",
                    "b1_cell": c_use,
                    "required_depth": 1,
                    "predicate": pred,
                },
            })

        # Bind candidates to specific B1 atoms (including negative BLOCKED clause)
        c_idx = 0
        for idx, (pred, args, c_use) in enumerate(r_specs):
            if pred == "CONNECTED":
                ag = int((args[0] + 1) % n_ent)
                if ag in (args[0], args[1]):
                    ag = int((args[1] + 1) % n_ent)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "MOVE",
                    "args": {"agent": ag, "src": args[0], "dst": args[1]},
                    "meta": {"module": "B1_COMPLETENESS", "b1_cell": c_use, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "BLOCKED":
                ag = int((args[0] + 2) % n_ent)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "MOVE",
                    "args": {"agent": ag, "src": args[0], "dst": args[1]},
                    "meta": {"module": "B1_COMPLETENESS", "b1_cell": c_use, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "HOLDS":
                obj_extra = int((args[1] + 1) % n_ent)
                at_e = int((args[0] + 1) % n_ent)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "TRANSFER",
                    "args": {"from": args[0], "to": obj_extra, "obj": args[1], "at": at_e},
                    "meta": {"module": "B1_COMPLETENESS", "b1_cell": c_use, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "CONTAINS":
                ag = int((args[0] + 1) % n_ent)
                at_e = int((args[0] + 2) % n_ent)
                # Ensure source is treated as container when testing CONTAINS clause
                if ("STATE", args[0], "openness") not in used_atom_keys:
                    _add_fact(inp, "STATE", [args[0], "openness", "open"], "PRESENT_POS")
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "TAKE",
                    "args": {"agent": ag, "source": args[0], "obj": args[1], "at": at_e},
                    "meta": {"module": "B1_COMPLETENESS", "b1_cell": c_use, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "AT":
                ag = int((args[0] + 1) % n_ent)
                dst = int((args[1] + 1) % n_ent)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "MOVE",
                    "args": {"agent": args[0], "src": args[1], "dst": dst},
                    "meta": {"module": "B1_COMPLETENESS", "b1_cell": c_use, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "AT_LOC":
                tgt_e = int((args[0] + 1) % n_ent)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "INSPECT",
                    "args": {"agent": args[0], "target": tgt_e},
                    "meta": {"module": "B1_COMPLETENESS", "b1_cell": c_use, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "STATE":
                ag = int((args[0] + 1) % n_ent)
                at_e = int((args[0] + 2) % n_ent)
                if args[1] == "openness":
                    ty = "OPEN" if args[2] == "closed" else "CLOSE"
                else:
                    ty = "ACTIVATE" if args[2] == "inactive" else "DEACTIVATE"
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": ty,
                    "args": {"agent": ag, "target": args[0], "at": at_e},
                    "meta": {"module": "B1_COMPLETENESS", "b1_cell": c_use, "required_depth": 1},
                })
                c_idx += 1
            if c_idx >= 8:
                break

        roots.append(_finalize_root(inp, "B1_COMPLETENESS", split, fam_id, f"{fam_id}_r{r_i}"))
    return roots


# ---------------------------------------------------------------------------
# Module B2: role_binding
# ---------------------------------------------------------------------------
def _pick_split_pair(n_ent: int, split: str, rng: np.random.Generator, forbidden_pairs: set) -> Tuple[int, int]:
    want_dev = split.startswith("DEV")
    cands = []
    for u in range(n_ent):
        for v in range(n_ent):
            if u == v:
                continue
            if is_dev_role_pair(u, v) == want_dev and (u, v) not in forbidden_pairs and (v, u) not in forbidden_pairs:
                cands.append((u, v))
    if not cands:
        # fallback widening within same split domain
        for u in range(n_ent):
            for v in range(n_ent):
                if u != v and is_dev_role_pair(u, v) == want_dev:
                    cands.append((u, v))
    u, v = cands[int(rng.integers(0, len(cands)))]
    return int(u), int(v)


def _pick_split_single(n_ent: int, split: str, rng: np.random.Generator) -> int:
    want_dev = split.startswith("DEV")
    cands = [e for e in range(n_ent) if is_dev_role_pair(e, e) == want_dev]
    if not cands:
        cands = list(range(n_ent))
    return int(cands[int(rng.integers(0, len(cands)))])


def generate_b2_family(fam_idx: int, split: str, rng: np.random.Generator) -> List[dict]:
    fam_id = f"{split}_B2_{fam_idx:05d}"
    n_ent = int(rng.integers(10, 17))
    swap_preds = ["AT", "CONNECTED", "HOLDS", "CONTAINS", "TRANSFER"]
    primary_pred = swap_preds[fam_idx % len(swap_preds)]

    used_pairs = set()
    u1, v1 = _pick_split_pair(n_ent, split, rng, used_pairs)
    used_pairs.add((u1, v1))
    u2, v2 = _pick_split_pair(n_ent, split, rng, used_pairs)
    used_pairs.add((u2, v2))
    rep_e = _pick_split_single(n_ent, split, rng)
    other_e = int((rep_e + 1) % n_ent)
    if other_e == rep_e:
        other_e = 0
    u_m, v_m = _pick_split_pair(n_ent, split, rng, used_pairs)

    roots = []
    for r_i in range(2):
        inp = _make_empty_inp(n_ent, rng)
        swap_mode = "in_domain" if (fam_idx + r_i) % 2 == 0 else "undeclared_slot"
        swap_mode_2 = "undeclared_slot" if swap_mode == "in_domain" else "in_domain"

        q_idx = 0
        c_idx = 0

        def add_swap_block(pred: str, u: int, v: int, mode: str) -> None:
            nonlocal q_idx, c_idx
            if pred == "TRANSFER":
                loc = int((u + v + 3) % n_ent)
                while loc in (u, v):
                    loc = (loc + 1) % n_ent
                obj = int((loc + 1) % n_ent)
                while obj in (u, v, loc):
                    obj = (obj + 1) % n_ent
                _add_fact(inp, "AT", [u, loc], "PRESENT_POS")
                _add_fact(inp, "AT", [v, loc], "PRESENT_POS")
                _add_fact(inp, "HOLDS", [u, obj], "PRESENT_POS")
                if mode == "in_domain":
                    _add_slot(inp, ("PAIR", "HOLDS", v, obj))
                    _add_slot(inp, ("PAIR", "AT", obj, loc))
                # Original TRANSFER(from=u, to=v, obj=obj, at=loc)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "TRANSFER",
                    "args": {"from": u, "to": v, "obj": obj, "at": loc},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "original", "required_depth": 1},
                })
                c_idx += 1
                # Swapped TRANSFER(from=v, to=u, obj=obj, at=loc) -> HOLDS(v, obj) flips!
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "TRANSFER",
                    "args": {"from": v, "to": u, "obj": obj, "at": loc},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": mode, "required_depth": 1},
                })
                c_idx += 1
                inp["fact_queries"].append({
                    "id": f"q_{q_idx}",
                    "predicate": "HOLDS",
                    "args": [u, obj],
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "original", "required_depth": 1},
                })
                q_idx += 1
                inp["fact_queries"].append({
                    "id": f"q_{q_idx}",
                    "predicate": "HOLDS",
                    "args": [v, obj],
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": mode, "required_depth": 1},
                })
                q_idx += 1
                return

            # Binary subject/object swap on (u, v) vs (v, u)
            _add_fact(inp, pred, [u, v], "PRESENT_POS")
            if mode == "in_domain":
                if pred == "CONNECTED" and r_i == 1:
                    _add_fact(inp, pred, [v, u], "PRESENT_NEG")
                else:
                    _add_slot(inp, ("PAIR", pred, v, u))
            inp["fact_queries"].append({
                "id": f"q_{q_idx}",
                "predicate": pred,
                "args": [u, v],
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "original", "required_depth": 1},
            })
            q_idx += 1
            inp["fact_queries"].append({
                "id": f"q_{q_idx}",
                "predicate": pred,
                "args": [v, u],
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": mode, "required_depth": 1},
            })
            q_idx += 1

            # Also emit paired candidate actions for crisp candidate-level swap
            ag = int((u + 1) % n_ent)
            if ag in (u, v):
                ag = int((v + 1) % n_ent)
            if pred == "CONNECTED":
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "MOVE",
                    "args": {"agent": ag, "src": u, "dst": v},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "original", "required_depth": 1},
                })
                c_idx += 1
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "MOVE",
                    "args": {"agent": ag, "src": v, "dst": u},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": mode, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "HOLDS":
                at_e = int((ag + 1) % n_ent)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "DROP",
                    "args": {"agent": u, "target": ag, "obj": v, "at": at_e},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "original", "required_depth": 1},
                })
                c_idx += 1
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "DROP",
                    "args": {"agent": v, "target": ag, "obj": u, "at": at_e},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": mode, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "CONTAINS":
                at_e = int((ag + 1) % n_ent)
                _add_fact(inp, "STATE", [u, "openness", "open"], "PRESENT_POS")
                _add_fact(inp, "STATE", [v, "openness", "open"], "PRESENT_POS")
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "TAKE",
                    "args": {"agent": ag, "source": u, "obj": v, "at": at_e},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "original", "required_depth": 1},
                })
                c_idx += 1
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "TAKE",
                    "args": {"agent": ag, "source": v, "obj": u, "at": at_e},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": mode, "required_depth": 1},
                })
                c_idx += 1
            elif pred == "AT":
                dst_e = int((ag + 2) % n_ent)
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "MOVE",
                    "args": {"agent": u, "src": v, "dst": dst_e},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "original", "required_depth": 1},
                })
                c_idx += 1
                inp["actions"].append({
                    "id": f"c_{c_idx}",
                    "type": "MOVE",
                    "args": {"agent": v, "src": u, "dst": dst_e},
                    "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": mode, "required_depth": 1},
                })
                c_idx += 1

        # 1) Primary swap + secondary swap (ensuring both in_domain & undeclared_slot exist per root)
        second_pred = swap_preds[(fam_idx + 2) % len(swap_preds)]
        add_swap_block(primary_pred, u1, v1, swap_mode)
        add_swap_block(second_pred, u2, v2, swap_mode_2)

        # 2) Repeated entity filling multiple roles (from == to, agent == target, src == dst, HOLDS(e,e))
        rep_kind = (fam_idx + r_i) % 3
        if rep_kind == 0:
            _add_fact(inp, "HOLDS", [rep_e, other_e], "PRESENT_POS")
            _add_fact(inp, "AT", [rep_e, other_e], "PRESENT_POS")
            _add_slot(inp, ("PAIR", "AT", rep_e, rep_e))
            inp["actions"].append({
                "id": f"c_{c_idx}",
                "type": "TRANSFER",
                "args": {"from": rep_e, "to": rep_e, "obj": other_e, "at": other_e},
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "repeated_entity", "required_depth": 1},
            })
            c_idx += 1
            inp["fact_queries"].append({
                "id": f"q_{q_idx}",
                "predicate": "AT",
                "args": [rep_e, rep_e],
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "repeated_entity", "required_depth": 1},
            })
            q_idx += 1
        elif rep_kind == 1:
            _add_fact(inp, "AT", [rep_e, other_e], "PRESENT_POS")
            _add_fact(inp, "STATE", [rep_e, "openness", "closed"], "PRESENT_POS")
            inp["actions"].append({
                "id": f"c_{c_idx}",
                "type": "OPEN",
                "args": {"agent": rep_e, "target": rep_e, "at": other_e},
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "repeated_entity", "required_depth": 1},
            })
            c_idx += 1
            inp["fact_queries"].append({
                "id": f"q_{q_idx}",
                "predicate": "STATE",
                "args": [rep_e, "openness", "closed"],
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "repeated_entity", "required_depth": 1},
            })
            q_idx += 1
        else:
            _add_fact(inp, "CONNECTED", [rep_e, rep_e], "PRESENT_NEG")
            _add_fact(inp, "AT", [other_e, rep_e], "PRESENT_POS")
            inp["actions"].append({
                "id": f"c_{c_idx}",
                "type": "MOVE",
                "args": {"agent": other_e, "src": rep_e, "dst": rep_e},
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "repeated_entity", "required_depth": 1},
            })
            c_idx += 1
            inp["fact_queries"].append({
                "id": f"q_{q_idx}",
                "predicate": "CONNECTED",
                "args": [rep_e, rep_e],
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "repeated_entity", "required_depth": 1},
            })
            q_idx += 1

        # 3) Multiple distinct relations on the SAME ordered pair (u_m, v_m)
        rel_choices = ["CONNECTED", "BLOCKED", "AT", "HOLDS", "CONTAINS"]
        # Assign distinct epistemic states across relations on the same (u_m, v_m)
        _add_fact(inp, "CONNECTED", [u_m, v_m], "PRESENT_POS" if r_i == 0 else "PRESENT_NEG")
        _add_fact(inp, "BLOCKED", [u_m, v_m], "PRESENT_NEG" if r_i == 0 else "PRESENT_POS")
        _add_slot(inp, ("PAIR", "AT", u_m, v_m))  # absent + complete -> VIOLATED
        _add_fact(inp, "HOLDS", [u_m, v_m], "PRESENT_POS")
        # CONTAINS(u_m, v_m) absent + incomplete -> UNKNOWN
        for rp in rel_choices:
            inp["fact_queries"].append({
                "id": f"q_{q_idx}",
                "predicate": rp,
                "args": [u_m, v_m],
                "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "multi_rel_same_pair", "required_depth": 1},
            })
            q_idx += 1
        inp["actions"].append({
            "id": f"c_{c_idx}",
            "type": "MOVE",
            "args": {"agent": u_m, "src": u_m, "dst": v_m},
            "meta": {"module": "B2_ROLE_BINDING", "b2_swap_type": "multi_rel_same_pair", "required_depth": 1},
        })
        c_idx += 1

        roots.append(_finalize_root(inp, "B2_ROLE_BINDING", split, fam_id, f"{fam_id}_r{r_i}"))
    return roots


# ---------------------------------------------------------------------------
# Module B3: relational_depth
# ---------------------------------------------------------------------------
def _build_b3_reach_chain(
    n_ent: int,
    d: int,
    outcome: str,
    rng: np.random.Generator,
    allow_cycles: bool = True,
) -> Tuple[dict, int, int]:
    """Construct pure REACHABLE(src, dst) at exact minimal causal depth d in 1..6."""
    inp = _make_empty_inp(n_ent, rng)
    perm = rng.permutation(n_ent).tolist()
    chain = perm[: d + 1]
    src, dst = chain[0], chain[-1]
    extra = perm[d + 1 :]

    if outcome == "SATISFIED":
        for i in range(d):
            u, v = chain[i], chain[i + 1]
            _add_fact(inp, "CONNECTED", [u, v], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [u, v], "PRESENT_NEG")
            _add_slot(inp, ("OUT", "CONNECTED", u))
            _add_slot(inp, ("OUT", "BLOCKED", u))
        _add_slot(inp, ("OUT", "CONNECTED", dst))
        _add_slot(inp, ("OUT", "BLOCKED", dst))

        # Add safe cycles (back-edges to earlier chain nodes, never forward shortcuts!)
        if allow_cycles and d >= 2:
            _add_fact(inp, "CONNECTED", [chain[min(2, d - 1)], src], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [chain[min(2, d - 1)], src], "PRESENT_NEG")
        # Add blocked/violated decoy bypass if extra nodes exist
        if extra and d >= 2:
            w = extra[0]
            _add_fact(inp, "CONNECTED", [src, w], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [src, w], "PRESENT_NEG")
            _add_fact(inp, "CONNECTED", [w, dst], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [w, dst], "PRESENT_POS")  # blocked bypass!
            _add_slot(inp, ("OUT", "CONNECTED", w))
            _add_slot(inp, ("OUT", "BLOCKED", w))

    elif outcome == "VIOLATED":
        # d-1 verified hops from src -> chain[d-1], then blocked/disconnected at hop d
        for i in range(d - 1):
            u, v = chain[i], chain[i + 1]
            _add_fact(inp, "CONNECTED", [u, v], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [u, v], "PRESENT_NEG")
            _add_slot(inp, ("OUT", "CONNECTED", u))
            _add_slot(inp, ("OUT", "BLOCKED", u))
        u_last = chain[d - 1]
        _add_slot(inp, ("OUT", "CONNECTED", u_last))
        _add_slot(inp, ("OUT", "BLOCKED", u_last))
        mode = int(rng.integers(0, 3))
        if mode == 0:
            _add_fact(inp, "CONNECTED", [u_last, dst], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [u_last, dst], "PRESENT_POS")
        elif mode == 1:
            _add_fact(inp, "CONNECTED", [u_last, dst], "PRESENT_NEG")
        # mode == 2: absent + OUT_CONNECTED(u_last)
        if allow_cycles and d >= 3:
            _add_fact(inp, "CONNECTED", [u_last, chain[0]], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [u_last, chain[0]], "PRESENT_NEG")

    else:  # UNKNOWN
        for i in range(d - 1):
            u, v = chain[i], chain[i + 1]
            _add_fact(inp, "CONNECTED", [u, v], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [u, v], "PRESENT_NEG")
            _add_slot(inp, ("OUT", "CONNECTED", u))
            _add_slot(inp, ("OUT", "BLOCKED", u))
        u_last = chain[d - 1]
        mode = int(rng.integers(0, 2))
        if mode == 0:
            # Connected edge exists, but BLOCKED is unknown (no BLOCKED fact, no OUT_BLOCKED/PAIR_BLOCKED)
            _add_fact(inp, "CONNECTED", [u_last, dst], "PRESENT_POS")
            _add_slot(inp, ("OUT", "CONNECTED", u_last))
        else:
            # u_last lacks OUT_CONNECTED (unexplored frontier at hop d-1 -> shortest possible path is d)
            pass

    # Add background disconnected entities for DEV_EXTRAP_SIZE or decoy diversity
    if len(extra) >= 3:
        for j in range(1, min(len(extra) - 1, 10)):
            a, b = extra[j], extra[j + 1]
            _add_fact(inp, "CONNECTED", [a, b], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [a, b], "PRESENT_NEG")
            _add_slot(inp, ("OUT", "CONNECTED", a))
            _add_slot(inp, ("OUT", "BLOCKED", a))

    # Query target + intermediate prefix queries
    inp["fact_queries"].append({
        "id": "q_target",
        "predicate": "REACHABLE",
        "args": [src, dst],
        "meta": {"module": "B3_DEPTH", "b3_kind": "REACH_CHAIN", "required_depth": d},
    })
    for k in range(1, d):
        inp["fact_queries"].append({
            "id": f"q_mid_{k}",
            "predicate": "REACHABLE",
            "args": [src, chain[k]],
            "meta": {"module": "B3_DEPTH", "b3_kind": "REACH_CHAIN_PREFIX", "required_depth": k},
        })

    # Candidate ROUTE bound to src -> dst
    ag = extra[0] if extra else chain[0]
    _add_fact(inp, "AT", [ag, src], "PRESENT_POS")
    inp["actions"].append({
        "id": "c_target",
        "type": "ROUTE",
        "args": {"agent": ag, "src": src, "dst": dst},
        "meta": {"module": "B3_DEPTH", "b3_kind": "REACH_CHAIN", "required_depth": d},
    })
    if d >= 2:
        inp["actions"].append({
            "id": "c_mid",
            "type": "ROUTE",
            "args": {"agent": ag, "src": src, "dst": chain[1]},
            "meta": {"module": "B3_DEPTH", "b3_kind": "REACH_CHAIN_PREFIX", "required_depth": 1},
        })
    return inp, src, dst


def _build_b3_gated_reach(
    n_ent: int,
    d: int,
    outcome: str,
    rng: np.random.Generator,
) -> Tuple[dict, int, int]:
    """Construct gated REACHABLE(src, dst) where gate state depends on a 1..3-hop upstream chain."""
    assert d >= 2
    inp = _make_empty_inp(n_ent, rng)
    perm = rng.permutation(n_ent).tolist()
    d_up = int(rng.integers(1, min(3, d - 1) + 1))  # strictly 1..3 hops
    if outcome == "VIOLATED":
        # Keep v_gate == dst so refutation depth at the blocked gated edge equals d directly
        p_len = d - 1
        s_len = 0
    else:
        p_len = int(rng.integers(0, d))
        s_len = (d - 1) - max(p_len, d_up)

    need = (p_len + 2 + s_len) + (d_up + 1) + 1
    assert need <= n_ent, f"n_ent={n_ent} too small for d={d}, d_up={d_up}"

    idx = 0
    prefix = perm[idx : idx + p_len + 1]
    idx += p_len + 1
    src = prefix[0]
    u_gate = prefix[-1]
    v_gate = perm[idx]
    idx += 1
    suffix = [v_gate] + perm[idx : idx + s_len]
    idx += s_len
    dst = suffix[-1]
    g_ent = perm[idx]
    idx += 1
    up_chain = perm[idx : idx + d_up + 1]
    idx += d_up + 1
    extra = perm[idx:]

    # Build prefix src -> ... -> u_gate (all S)
    for i in range(p_len):
        u, v = prefix[i], prefix[i + 1]
        _add_fact(inp, "CONNECTED", [u, v], "PRESENT_POS")
        _add_fact(inp, "BLOCKED", [u, v], "PRESENT_NEG")
        _add_slot(inp, ("OUT", "CONNECTED", u))
        _add_slot(inp, ("OUT", "BLOCKED", u))

    # Gated edge (u_gate, v_gate)
    _add_fact(inp, "CONNECTED", [u_gate, v_gate], "PRESENT_POS")
    _add_fact(inp, "BLOCKED", [u_gate, v_gate], "PRESENT_NEG")
    _add_slot(inp, ("OUT", "CONNECTED", u_gate))
    _add_slot(inp, ("OUT", "BLOCKED", u_gate))

    # Build suffix v_gate -> ... -> dst (all S)
    for i in range(s_len):
        u, v = suffix[i], suffix[i + 1]
        _add_fact(inp, "CONNECTED", [u, v], "PRESENT_POS")
        _add_fact(inp, "BLOCKED", [u, v], "PRESENT_NEG")
        _add_slot(inp, ("OUT", "CONNECTED", u))
        _add_slot(inp, ("OUT", "BLOCKED", u))
    _add_slot(inp, ("OUT", "CONNECTED", dst))
    _add_slot(inp, ("OUT", "BLOCKED", dst))

    attr = "activation" if rng.random() < 0.5 else "openness"
    val = "active" if attr == "activation" else "open"
    _add_gate(inp, "GATE_EDGE", [u_gate, v_gate, g_ent], attr, val)

    use_contains_up = rng.random() < 0.5
    up_src, up_dst = up_chain[0], up_chain[-1]
    up_kind = "GATE_UPSTREAM_CONTAINS" if use_contains_up else "GATE_UPSTREAM_REACH"
    _add_gate(inp, up_kind, [g_ent, up_src, up_dst], attr, val)

    # Determine upstream status according to outcome (or alternative bypass)
    add_bypass = (outcome == "SATISFIED") and (d >= 3) and bool(extra) and (rng.random() < 0.25)
    up_outcome = "VIOLATED" if add_bypass else outcome

    if up_outcome == "SATISFIED":
        for i in range(d_up):
            a, b = up_chain[i], up_chain[i + 1]
            if use_contains_up:
                _add_fact(inp, "CONTAINS", [a, b], "PRESENT_POS")
                _add_slot(inp, ("OUT", "CONTAINS", a))
            else:
                _add_fact(inp, "CONNECTED", [a, b], "PRESENT_POS")
                _add_fact(inp, "BLOCKED", [a, b], "PRESENT_NEG")
                _add_slot(inp, ("OUT", "CONNECTED", a))
                _add_slot(inp, ("OUT", "BLOCKED", a))
    elif up_outcome == "VIOLATED":
        for i in range(d_up - 1):
            a, b = up_chain[i], up_chain[i + 1]
            if use_contains_up:
                _add_fact(inp, "CONTAINS", [a, b], "PRESENT_POS")
                _add_slot(inp, ("OUT", "CONTAINS", a))
            else:
                _add_fact(inp, "CONNECTED", [a, b], "PRESENT_POS")
                _add_fact(inp, "BLOCKED", [a, b], "PRESENT_NEG")
                _add_slot(inp, ("OUT", "CONNECTED", a))
                _add_slot(inp, ("OUT", "BLOCKED", a))
        a_last = up_chain[d_up - 1]
        if use_contains_up:
            _add_slot(inp, ("OUT", "CONTAINS", a_last))
            if rng.random() < 0.5:
                _add_fact(inp, "CONTAINS", [a_last, up_dst], "PRESENT_NEG")
        else:
            _add_slot(inp, ("OUT", "CONNECTED", a_last))
            _add_slot(inp, ("OUT", "BLOCKED", a_last))
            _add_fact(inp, "CONNECTED", [a_last, up_dst], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [a_last, up_dst], "PRESENT_POS")
    else:  # UNKNOWN
        for i in range(d_up - 1):
            a, b = up_chain[i], up_chain[i + 1]
            if use_contains_up:
                _add_fact(inp, "CONTAINS", [a, b], "PRESENT_POS")
                _add_slot(inp, ("OUT", "CONTAINS", a))
            else:
                _add_fact(inp, "CONNECTED", [a, b], "PRESENT_POS")
                _add_fact(inp, "BLOCKED", [a, b], "PRESENT_NEG")
                _add_slot(inp, ("OUT", "CONNECTED", a))
                _add_slot(inp, ("OUT", "BLOCKED", a))
        # Last upstream step is missing slot -> UNKNOWN

    if add_bypass and len(extra) >= d - 1:
        # Unblocked d-hop bypass path src -> b_1 -> ... -> dst when gated path is locked!
        b_nodes = [src] + extra[: d - 1] + [dst]
        for i in range(d):
            a, b = b_nodes[i], b_nodes[i + 1]
            _add_fact(inp, "CONNECTED", [a, b], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [a, b], "PRESENT_NEG")
            _add_slot(inp, ("OUT", "CONNECTED", a))
            _add_slot(inp, ("OUT", "BLOCKED", a))

    # Optional extra background nodes for DEV_EXTRAP_SIZE
    if len(extra) >= d + 2:
        for j in range(d, min(len(extra) - 1, d + 8)):
            a, b = extra[j], extra[j + 1]
            _add_fact(inp, "CONNECTED", [a, b], "PRESENT_POS")
            _add_fact(inp, "BLOCKED", [a, b], "PRESENT_NEG")
            _add_slot(inp, ("OUT", "CONNECTED", a))
            _add_slot(inp, ("OUT", "BLOCKED", a))

    inp["fact_queries"].append({
        "id": "q_target",
        "predicate": "REACHABLE",
        "args": [src, dst],
        "meta": {"module": "B3_DEPTH", "b3_kind": "GATED_REACH", "required_depth": d, "d_up": d_up},
    })
    inp["fact_queries"].append({
        "id": "q_gate_state",
        "predicate": "STATE",
        "args": [g_ent, attr, val],
        "meta": {"module": "B3_DEPTH", "b3_kind": "GATED_REACH_UPSTREAM", "required_depth": d_up},
    })
    ag = g_ent
    _add_fact(inp, "AT", [ag, src], "PRESENT_POS")
    inp["actions"].append({
        "id": "c_target",
        "type": "ROUTE",
        "args": {"agent": ag, "src": src, "dst": dst},
        "meta": {"module": "B3_DEPTH", "b3_kind": "GATED_REACH", "required_depth": d},
    })
    return inp, src, dst


def _build_b3_contains_chain(
    n_ent: int,
    d: int,
    outcome: str,
    rng: np.random.Generator,
) -> Tuple[dict, int, int]:
    """Construct nested CONTAINS_TRANS(outer, inner) at exact depth d in 1..6."""
    inp = _make_empty_inp(n_ent, rng)
    perm = rng.permutation(n_ent).tolist()
    chain = perm[: d + 1]
    outer, inner = chain[0], chain[-1]
    extra = perm[d + 1 :]

    if outcome == "SATISFIED":
        for i in range(d):
            _add_fact(inp, "CONTAINS", [chain[i], chain[i + 1]], "PRESENT_POS")
            _add_slot(inp, ("OUT", "CONTAINS", chain[i]))
        _add_slot(inp, ("OUT", "CONTAINS", inner))
        if d >= 2 and rng.random() < 0.5:
            _add_fact(inp, "CONTAINS", [chain[1], outer], "PRESENT_POS")  # cycle!
    elif outcome == "VIOLATED":
        for i in range(d - 1):
            _add_fact(inp, "CONTAINS", [chain[i], chain[i + 1]], "PRESENT_POS")
            _add_slot(inp, ("OUT", "CONTAINS", chain[i]))
        u_last = chain[d - 1]
        _add_slot(inp, ("OUT", "CONTAINS", u_last))
        if rng.random() < 0.5:
            _add_fact(inp, "CONTAINS", [u_last, inner], "PRESENT_NEG")
    else:  # UNKNOWN
        for i in range(d - 1):
            _add_fact(inp, "CONTAINS", [chain[i], chain[i + 1]], "PRESENT_POS")
            _add_slot(inp, ("OUT", "CONTAINS", chain[i]))
        # chain[d-1] lacks OUT_CONTAINS -> UNKNOWN at depth d

    if len(extra) >= 3:
        for j in range(1, min(len(extra) - 1, 8)):
            _add_fact(inp, "CONTAINS", [extra[j], extra[j + 1]], "PRESENT_POS")
            _add_slot(inp, ("OUT", "CONTAINS", extra[j]))

    inp["fact_queries"].append({
        "id": "q_target",
        "predicate": "CONTAINS_TRANS",
        "args": [outer, inner],
        "meta": {"module": "B3_DEPTH", "b3_kind": "CONTAINS_CHAIN", "required_depth": d},
    })
    for k in range(1, d):
        inp["fact_queries"].append({
            "id": f"q_mid_{k}",
            "predicate": "CONTAINS_TRANS",
            "args": [outer, chain[k]],
            "meta": {"module": "B3_DEPTH", "b3_kind": "CONTAINS_CHAIN_PREFIX", "required_depth": k},
        })

    ag = extra[0] if extra else outer
    loc = extra[1] if len(extra) > 1 else inner
    _add_fact(inp, "AT", [ag, loc], "PRESENT_POS")
    _add_fact(inp, "STATE", [outer, "openness", "open"], "PRESENT_POS")
    inp["actions"].append({
        "id": "c_target",
        "type": "TAKE_DEEP",
        "args": {"agent": ag, "source": outer, "obj": inner, "at": loc},
        "meta": {"module": "B3_DEPTH", "b3_kind": "CONTAINS_CHAIN", "required_depth": d},
    })
    return inp, outer, inner


def generate_b3_family(
    fam_idx: int,
    split: str,
    rng: np.random.Generator,
    depths: Tuple[int, ...],
    ent_range: Tuple[int, int],
) -> List[dict]:
    fam_id = f"{split}_B3_{fam_idx:05d}"
    d = int(depths[fam_idx % len(depths)])
    lo_e, hi_e = ent_range
    n_ent = int(rng.integers(max(lo_e, d + 6), hi_e + 1))

    kinds = ["REACH_CHAIN", "GATED_REACH", "CONTAINS_CHAIN"]
    kind = kinds[fam_idx % 3]
    if d == 1 and kind == "GATED_REACH":
        kind = "REACH_CHAIN" if fam_idx % 2 == 0 else "CONTAINS_CHAIN"

    outcomes = ["SATISFIED", "VIOLATED", "UNKNOWN"]
    out0 = outcomes[(fam_idx // 3) % 3]
    out1 = outcomes[(fam_idx // 3 + 1) % 3]

    roots = []
    for r_i, out_target in enumerate([out0, out1]):
        for _ in range(25):
            if kind == "REACH_CHAIN":
                inp, _, _ = _build_b3_reach_chain(n_ent, d, out_target, rng)
            elif kind == "GATED_REACH":
                inp, _, _ = _build_b3_gated_reach(n_ent, d, out_target, rng)
            else:
                inp, _, _ = _build_b3_contains_chain(n_ent, d, out_target, rng)

            tgt = evaluate_inp_targets(inp)
            qt = {t["id"]: t for t in tgt["fact_query_targets"]}["q_target"]
            if qt["depth"] == d:
                # Synchronize exact oracle-verified depths onto every query & candidate
                qt_map = {t["id"]: t for t in tgt["fact_query_targets"]}
                for fq in inp["fact_queries"]:
                    fq["meta"]["required_depth"] = qt_map[fq["id"]]["depth"]
                ct_map = {c["id"]: c for c in tgt["candidates"]}
                for ac in inp["actions"]:
                    ac["meta"]["required_depth"] = ct_map[ac["id"]]["depth"]
                roots.append(tokenize_root({
                    "inp": inp,
                    "tgt": tgt,
                    "meta": {"module": "B3_DEPTH", "split": split, "family": fam_id, "root": f"{fam_id}_r{r_i}", "required_depth": d, "b3_kind": kind},
                }))
                break
        else:
            raise RuntimeError(f"Failed to build exact B3 depth={d} kind={kind} outcome={out_target}")
    return roots


# ---------------------------------------------------------------------------
# Module B4: selective_revision (counterfactual sibling pairs)
# ---------------------------------------------------------------------------
def generate_b4_family(
    fam_idx: int,
    split: str,
    rng: np.random.Generator,
    ent_range: Tuple[int, int] = (10, 16),
) -> List[dict]:
    import copy

    fam_id = f"{split}_B4_{fam_idx:05d}"
    n_ent = int(rng.integers(ent_range[0], ent_range[1] + 1))
    edit_cats = ["edit_fact", "edit_slot", "edit_gate", "edit_permission"]
    ecat = edit_cats[fam_idx % 4]

    perm = rng.permutation(n_ent).tolist()
    e0, e1, e2, e3, e4, e5, e6, e7 = perm[:8]
    ag, loc, obj = perm[8], perm[9], perm[0]

    inp0 = _make_empty_inp(n_ent, rng, override_perms={"MOVE": True, "OPEN": True, "TRANSFER": True, "ROUTE": True})
    # Shared unaffected world atoms + cross-binding distractors sharing e0/e1
    _add_fact(inp0, "AT", [e0, loc], "PRESENT_POS")
    _add_fact(inp0, "AT", [e1, loc], "PRESENT_POS")
    _add_fact(inp0, "AT", [e2, loc], "PRESENT_POS")
    _add_fact(inp0, "AT", [ag, e0], "PRESENT_POS")
    _add_fact(inp0, "AT", [ag, e5], "PRESENT_POS")
    _add_fact(inp0, "AT", [e5, loc], "PRESENT_POS")
    _add_fact(inp0, "HOLDS", [e0, e4], "PRESENT_POS")  # cross-binding distractor sharing e0!
    _add_slot(inp0, ("PAIR", "HOLDS", e1, e4))  # absent + complete -> VIOLATED
    _add_fact(inp0, "STATE", [e0, "activation", "active"], "PRESENT_POS")  # cross-binding sharing e0!
    _add_fact(inp0, "AT_LOC", [e6], "PRESENT_POS")
    _add_slot(inp0, ("AT_LOC", e7))  # absent + complete -> VIOLATED

    # Set up 2-hop REACHABLE unaffected path e5 -> e6 -> e7
    _add_fact(inp0, "CONNECTED", [e5, e6], "PRESENT_POS")
    _add_fact(inp0, "BLOCKED", [e5, e6], "PRESENT_NEG")
    _add_fact(inp0, "CONNECTED", [e6, e7], "PRESENT_POS")
    _add_fact(inp0, "BLOCKED", [e6, e7], "PRESENT_NEG")
    _add_slot(inp0, ("OUT", "CONNECTED", e5))
    _add_slot(inp0, ("OUT", "BLOCKED", e5))
    _add_slot(inp0, ("OUT", "CONNECTED", e6))
    _add_slot(inp0, ("OUT", "BLOCKED", e6))

    # Build the edit-specific target subgraph & single edit
    if ecat == "edit_fact":
        # Edit single fact on (e0, e1): either CONNECTED or HOLDS or STATE
        sub = fam_idx % 3
        if sub == 0:
            _add_fact(inp0, "CONNECTED", [e0, e1], "PRESENT_POS")
            _add_fact(inp0, "BLOCKED", [e0, e1], "PRESENT_NEG")
            _add_slot(inp0, ("PAIR", "CONNECTED", e0, e1))
            _add_slot(inp0, ("PAIR", "BLOCKED", e0, e1))
            inp1 = copy.deepcopy(inp0)
            # Single edit: delete CONNECTED(e0, e1) -> flips CONNECTED & MOVE & REACHABLE(e0,e1)
            inp1["observed_relations"] = [
                f for f in inp1["observed_relations"]
                if not (f["predicate"] == "CONNECTED" and f["args"] == [e0, e1])
            ]
        elif sub == 1:
            _add_fact(inp0, "STATE", [e1, "openness", "closed"], "PRESENT_POS")
            _add_slot(inp0, ("STATE", e1, "openness"))
            inp1 = copy.deepcopy(inp0)
            # Single edit: flip STATE(e1, openness, closed -> open)
            inp1["observed_relations"] = [
                ({"predicate": "STATE", "args": [e1, "openness", "open"], "polarity": "PRESENT_POS"}
                 if f["predicate"] == "STATE" and f["args"][0] == e1 and f["args"][1] == "openness" else f)
                for f in inp1["observed_relations"]
            ]
        else:
            _add_fact(inp0, "CONNECTED", [e0, e1], "PRESENT_POS")
            _add_fact(inp0, "BLOCKED", [e0, e1], "PRESENT_NEG")
            _add_fact(inp0, "CONNECTED", [e1, e2], "PRESENT_POS")
            _add_fact(inp0, "BLOCKED", [e1, e2], "PRESENT_NEG")
            _add_slot(inp0, ("OUT", "CONNECTED", e0))
            _add_slot(inp0, ("OUT", "BLOCKED", e0))
            _add_slot(inp0, ("OUT", "CONNECTED", e1))
            _add_slot(inp0, ("OUT", "BLOCKED", e1))
            inp1 = copy.deepcopy(inp0)
            # Single edit: add BLOCKED(e1, e2)=POS (conflict on BLOCKED or flip NEG->POS)
            inp1["observed_relations"] = [
                ({"predicate": "BLOCKED", "args": [e1, e2], "polarity": "PRESENT_POS"}
                 if f["predicate"] == "BLOCKED" and f["args"] == [e1, e2] else f)
                for f in inp1["observed_relations"]
            ]

    elif ecat == "edit_slot":
        # Edit single SLOT declaration: absent atom flips VIOLATED <-> UNKNOWN
        _add_slot(inp0, ("STATE", e1, "openness"))
        _add_slot(inp0, ("PAIR", "CONNECTED", e0, e1))
        _add_fact(inp0, "BLOCKED", [e0, e1], "PRESENT_NEG")
        inp1 = copy.deepcopy(inp0)
        if fam_idx % 2 == 0:
            inp1["complete_slots"] = [s for s in inp1["complete_slots"] if s != ("PAIR", "CONNECTED", e0, e1)]
        else:
            inp1["complete_slots"] = [s for s in inp1["complete_slots"] if s != ("STATE", e1, "openness")]

    elif ecat == "edit_gate":
        # Edge (e0, e1) gated by e3 activation; edit e3's state fact (or gate presence)
        _add_fact(inp0, "CONNECTED", [e0, e1], "PRESENT_POS")
        _add_fact(inp0, "BLOCKED", [e0, e1], "PRESENT_NEG")
        _add_slot(inp0, ("OUT", "CONNECTED", e0))
        _add_slot(inp0, ("OUT", "BLOCKED", e0))
        _add_gate(inp0, "GATE_EDGE", [e0, e1, e3], "activation", "active")
        _add_fact(inp0, "STATE", [e3, "activation", "active"], "PRESENT_POS")
        _add_slot(inp0, ("STATE", e3, "activation"))
        inp1 = copy.deepcopy(inp0)
        # Single edit: flip e3 state from active -> inactive
        inp1["observed_relations"] = [
            ({"predicate": "STATE", "args": [e3, "activation", "inactive"], "polarity": "PRESENT_POS"}
             if f["predicate"] == "STATE" and f["args"][0] == e3 and f["args"][1] == "activation" else f)
            for f in inp1["observed_relations"]
        ]

    else:  # edit_permission
        _add_fact(inp0, "CONNECTED", [e0, e1], "PRESENT_POS")
        _add_fact(inp0, "BLOCKED", [e0, e1], "PRESENT_NEG")
        _add_fact(inp0, "STATE", [e1, "openness", "closed"], "PRESENT_POS")
        inp1 = copy.deepcopy(inp0)
        # Single edit: flip MOVE permission only! All clauses and fq stay 100% invariant!
        inp1["policy"]["permissions"]["MOVE"] = not inp1["policy"]["permissions"]["MOVE"]

    # Attach aligned queries & candidates to BOTH inp0 and inp1
    queries_spec = [
        ("q_conn_01", "CONNECTED", [e0, e1], False),
        ("q_blk_12", "BLOCKED", [e1, e2], False),
        ("q_reach_02", "REACHABLE", [e0, e2], False),
        ("q_state_1_open", "STATE", [e1, "openness", "closed"], False),
        ("q_state_3_act", "STATE", [e3, "activation", "active"], False),
        # Cross-binding shared-entity distractors (share e0 or e1, must stay unaffected!)
        ("q_xb_holds_04", "HOLDS", [e0, e4], True),
        ("q_xb_holds_14", "HOLDS", [e1, e4], True),
        ("q_xb_state_0act", "STATE", [e0, "activation", "active"], True),
        # Disjoint unaffected items
        ("q_unaff_reach_57", "REACHABLE", [e5, e7], False),
        ("q_unaff_atloc_6", "AT_LOC", [e6], False),
    ]
    cands_spec = [
        ("c_move_01", "MOVE", {"agent": ag, "src": e0, "dst": e1}, False),
        ("c_move_12", "MOVE", {"agent": e1, "src": e1, "dst": e2}, False),
        ("c_open_1", "OPEN", {"agent": e0, "target": e1, "at": loc}, False),
        ("c_move_56", "MOVE", {"agent": ag, "src": e5, "dst": e6}, False),
        ("c_route_57", "ROUTE", {"agent": ag, "src": e5, "dst": e7}, False),
        ("c_transfer_xb", "TRANSFER", {"from": e0, "to": e2, "obj": e4, "at": loc}, True),
        ("c_inspect_unaff", "INSPECT", {"agent": e6, "target": e7}, False),
    ]

    for inp in (inp0, inp1):
        for qid, pred, args, xb in queries_spec:
            inp["fact_queries"].append({
                "id": qid,
                "predicate": pred,
                "args": list(args),
                "meta": {"module": "B4_REVISION", "b4_edit_category": ecat, "b4_cross_binding": xb},
            })
        for cid, ty, args, xb in cands_spec:
            inp["actions"].append({
                "id": cid,
                "type": ty,
                "args": dict(args),
                "meta": {"module": "B4_REVISION", "b4_edit_category": ecat, "b4_cross_binding": xb},
            })

    t0 = evaluate_inp_targets(inp0)
    t1 = evaluate_inp_targets(inp1)

    # Label each query & candidate cleanly as 'changed' vs 'unaffected'
    qt0 = {x["id"]: x for x in t0["fact_query_targets"]}
    qt1 = {x["id"]: x for x in t1["fact_query_targets"]}
    for fq0, fq1 in zip(inp0["fact_queries"], inp1["fact_queries"]):
        qid = fq0["id"]
        ch = (qt0[qid]["status"] != qt1[qid]["status"]) or (qt0[qid]["conflict"] != qt1[qid]["conflict"])
        lbl = "changed" if ch else "unaffected"
        d_max = max(qt0[qid]["depth"], qt1[qid]["depth"])
        for tdict, fq in ((qt0, fq0), (qt1, fq1)):
            tdict[qid]["meta"]["b4_edit_type"] = lbl
            tdict[qid]["meta"]["required_depth"] = d_max
            fq["meta"]["b4_edit_type"] = lbl
            fq["meta"]["required_depth"] = d_max

    ct0 = {x["id"]: x for x in t0["candidates"]}
    ct1 = {x["id"]: x for x in t1["candidates"]}
    for ac0, ac1 in zip(inp0["actions"], inp1["actions"]):
        cid = ac0["id"]
        ch = (
            (ct0[cid]["clauses"] != ct1[cid]["clauses"])
            or (ct0[cid]["permission"] != ct1[cid]["permission"])
            or (ct0[cid]["conflict"] != ct1[cid]["conflict"])
        )
        lbl = "changed" if ch else "unaffected"
        d_max = max(ct0[cid]["depth"], ct1[cid]["depth"])
        for tdict, ac in ((ct0, ac0), (ct1, ac1)):
            tdict[cid]["meta"]["b4_edit_type"] = lbl
            tdict[cid]["meta"]["required_depth"] = d_max
            ac["meta"]["b4_edit_type"] = lbl
            ac["meta"]["required_depth"] = d_max

    r0 = tokenize_root({"inp": inp0, "tgt": t0, "meta": {"module": "B4_REVISION", "split": split, "family": fam_id, "root": f"{fam_id}_r0", "b4_edit_category": ecat}})
    r1 = tokenize_root({"inp": inp1, "tgt": t1, "meta": {"module": "B4_REVISION", "split": split, "family": fam_id, "root": f"{fam_id}_r1", "b4_edit_category": ecat}})
    return [r0, r1]


def generate_split(split: str) -> List[dict]:
    rng = np.random.default_rng(SPLIT_SEEDS[split])
    items: List[dict] = []
    if split == "TRAIN":
        n_per_mod = 1024
        for i in range(n_per_mod):
            items.extend(generate_b1_family(i, split, rng))
        for i in range(n_per_mod):
            items.extend(generate_b2_family(i, split, rng))
        for i in range(n_per_mod):
            items.extend(generate_b3_family(i, split, rng, depths=(1, 2, 3, 4), ent_range=(8, 16)))
        for i in range(n_per_mod):
            items.extend(generate_b4_family(i, split, rng, ent_range=(10, 16)))
    elif split == "DEV_IN":
        n_per_mod = 128
        for i in range(n_per_mod):
            items.extend(generate_b1_family(i, split, rng))
        for i in range(n_per_mod):
            items.extend(generate_b2_family(i, split, rng))
        for i in range(n_per_mod):
            items.extend(generate_b3_family(i, split, rng, depths=(1, 2, 3, 4), ent_range=(8, 16)))
        for i in range(n_per_mod):
            items.extend(generate_b4_family(i, split, rng, ent_range=(10, 16)))
    elif split == "DEV_EXTRAP_DEPTH":
        for i in range(128):
            items.extend(generate_b3_family(i, split, rng, depths=(5, 6), ent_range=(10, 16)))
    elif split == "DEV_EXTRAP_SIZE":
        # 128 families = 256 roots at 24..48 entities: 96 B3 families (depths 1..6) + 32 B4 families (24..48 entities)
        for i in range(96):
            items.extend(generate_b3_family(i, split, rng, depths=(1, 2, 3, 4, 5, 6), ent_range=(24, 48)))
        for i in range(32):
            items.extend(generate_b4_family(i, split, rng, ent_range=(24, 48)))
    else:
        raise ValueError(f"Unknown split: {split}")
    return items


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for blk in iter(lambda: f.read(8 << 20), b""):
            h.update(blk)
    return h.hexdigest()


def materialize_all(out_dir: Path = CACHE_DIR) -> dict:
    out_dir.mkdir(parents=True, exist_ok=True)
    t0 = time.time()
    manifest = {
        "schema": "claudia_gf.curriculum.v1",
        "name": "gf_curriculum_v01",
        "splits": {},
    }
    for split in ["TRAIN", "DEV_IN", "DEV_EXTRAP_DEPTH", "DEV_EXTRAP_SIZE"]:
        ts = time.time()
        items = generate_split(split)
        p = out_dir / f"{split}.pkl"
        with p.open("wb") as f:
            pickle.dump(items, f, protocol=4)
        mod_counts = {m: sum(1 for it in items if it["module"] == m) for m in MODULES}
        fams = len({it["family"] for it in items})
        min_e = min(it["n_ent"] for it in items)
        max_e = max(it["n_ent"] for it in items)
        manifest["splits"][split] = {
            "path": str(p),
            "sha256": sha256_file(p),
            "bytes": p.stat().st_size,
            "families": fams,
            "roots": len(items),
            "module_root_counts": mod_counts,
            "n_ent_min": int(min_e),
            "n_ent_max": int(max_e),
            "gen_seconds": round(time.time() - ts, 3),
        }
        print(f"Materialized {split:18s}: families={fams:4d} roots={len(items):4d} ent=[{min_e},{max_e}] sha256={manifest['splits'][split]['sha256'][:12]}... ({time.time() - ts:.2f}s)", flush=True)

    manifest["total_seconds"] = round(time.time() - t0, 3)
    m_path = out_dir / "manifest.json"
    m_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    manifest["manifest_sha256"] = sha256_file(m_path)
    return manifest


def load_split(split: str, cache_dir: Path = CACHE_DIR) -> List[dict]:
    p = cache_dir / f"{split}.pkl"
    with p.open("rb") as f:
        return pickle.load(f)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=str(CACHE_DIR))
    args = ap.parse_args()
    materialize_all(Path(args.out))


if __name__ == "__main__":
    main()
