"""Deterministic Kleene + cycle-safe fixed-point oracle for CLAUDIA-GF (gf_curriculum_v01).

Evaluates world state strictly from public inputs (or decoded serialized tensors):
- Explicit polarity (PRESENT_POS, PRESENT_NEG)
- Explicit SLOT completeness declarations (STATE, AT_LOC, PAIR_*, OUT_*)
- Conflict detection (contradictory observations -> UNKNOWN + conflict=True)
- Conditional GATE_EDGE and 1..3-hop upstream GATE_UPSTREAM_REACH / GATE_UPSTREAM_CONTAINS
- Cycle-safe two-pass monotone fixed-point (Pass A: definite SATISFIED + exact minimal causal depth;
  Pass B: possible not-VIOLATED closure) for REACHABLE and CONTAINS_TRANS
- Zero target leakage: NEVER inspects rec['tgt'].
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Dict, List, Optional, Set, Tuple

import numpy as np
import torch

from curriculum.gf_abi import (
    ACTION_INDEX,
    ACTION_ROLES,
    ACTION_TYPES,
    AUX_INV,
    CLAUSE_IDS,
    CLAUSE_INDEX,
    CLAUSE_TYPE,
    FQ_STATUS,
    GATE_LABEL_INV,
    KIND_INDEX,
    LEGALITY_NAMES,
    N_CLAUSE,
    POL_NEG,
    POL_POS,
    POL_SLOT,
    PRED_INDEX,
    PREDS,
    ROLE_INDEX,
    S_NA,
    S_SAT,
    S_UNK,
    S_VIO,
    SLOT_LABEL_INV,
    STATE_ATTRS,
    STATUS_INDEX,
    TEMPLATES,
    decode_slot_tuple,
    eidx,
)

S, V, U = "SATISFIED", "VIOLATED", "UNKNOWN"
INF = 10**6


@dataclass
class WorldIndex:
    n_ent: int
    pos_facts: Set[tuple]
    neg_facts: Set[tuple]
    slots: Set[tuple]
    edge_gates: Dict[Tuple[int, int], List[Tuple[int, str, str]]]
    upstream_reach_rules: List[Tuple[int, str, str, int, int]]
    upstream_contains_rules: List[Tuple[int, str, str, int, int]]
    policy_costs: Dict[str, float]
    policy_perms: Dict[str, bool]


def parse_world_from_inp(inp: dict) -> WorldIndex:
    n_ent = int(inp["n_ent"])
    pos_facts: Set[tuple] = set()
    neg_facts: Set[tuple] = set()
    for f in inp["observed_relations"]:
        pred = f["predicate"]
        args = f["args"]
        if pred == "STATE":
            tup = ("STATE", eidx(args[0]), args[1], args[2])
        elif pred == "AT_LOC":
            tup = ("AT_LOC", eidx(args[0]))
        else:
            tup = (pred, eidx(args[0]), eidx(args[1]))
        if f["polarity"] == "PRESENT_POS":
            pos_facts.add(tup)
        elif f["polarity"] == "PRESENT_NEG":
            neg_facts.add(tup)
        else:
            raise ValueError(f"Unexpected polarity: {f['polarity']}")

    slots: Set[tuple] = set()
    for sl in inp["complete_slots"]:
        sk = sl[0]
        if sk == "STATE":
            slots.add(("STATE", eidx(sl[1]), sl[2]))
        elif sk == "AT_LOC":
            slots.add(("AT_LOC", eidx(sl[1])))
        elif sk == "PAIR":
            slots.add(("PAIR", sl[1], eidx(sl[2]), eidx(sl[3])))
        elif sk == "OUT":
            slots.add(("OUT", sl[1], eidx(sl[2])))
        else:
            raise ValueError(f"Unknown slot tuple: {sl}")

    edge_gates: Dict[Tuple[int, int], List[Tuple[int, str, str]]] = {}
    upstream_reach_rules: List[Tuple[int, str, str, int, int]] = []
    upstream_contains_rules: List[Tuple[int, str, str, int, int]] = []
    for g in inp["gates"]:
        gk = g["kind"]
        ptrs = [eidx(x) for x in g["ptrs"]]
        attr, val = g["cond_attr"], g["cond_val"]
        if gk == "GATE_EDGE":
            edge_gates.setdefault((ptrs[0], ptrs[1]), []).append((ptrs[2], attr, val))
        elif gk == "GATE_UPSTREAM_REACH":
            upstream_reach_rules.append((ptrs[0], attr, val, ptrs[1], ptrs[2]))
        elif gk == "GATE_UPSTREAM_CONTAINS":
            upstream_contains_rules.append((ptrs[0], attr, val, ptrs[1], ptrs[2]))
        else:
            raise ValueError(f"Unknown gate kind: {gk}")

    pol = inp["policy"]
    costs = {ty: float(pol["action_costs"].get(ty, 1.0)) for ty in ACTION_TYPES}
    perms = {ty: bool(pol["permissions"].get(ty, True)) for ty in ACTION_TYPES}
    return WorldIndex(
        n_ent=n_ent,
        pos_facts=pos_facts,
        neg_facts=neg_facts,
        slots=slots,
        edge_gates=edge_gates,
        upstream_reach_rules=upstream_reach_rules,
        upstream_contains_rules=upstream_contains_rules,
        policy_costs=costs,
        policy_perms=perms,
    )


def parse_world_from_tokens(tok: np.ndarray, n_ent: int) -> WorldIndex:
    """Decode WorldIndex strictly from serialized public tok matrix [T, TOK_DIM]."""
    pos_facts: Set[tuple] = set()
    neg_facts: Set[tuple] = set()
    slots: Set[tuple] = set()
    edge_gates: Dict[Tuple[int, int], List[Tuple[int, str, str]]] = {}
    upstream_reach_rules: List[Tuple[int, str, str, int, int]] = []
    upstream_contains_rules: List[Tuple[int, str, str, int, int]] = []
    costs = {ty: 1.0 for ty in ACTION_TYPES}
    perms = {ty: True for ty in ACTION_TYPES}

    k_fact = KIND_INDEX["FACT"]
    k_slot = KIND_INDEX["SLOT"]
    k_gate = KIND_INDEX["GATE"]
    k_policy = KIND_INDEX["POLICY"]

    for row in tok:
        kind = int(round(float(row[0])))
        if kind < 0:
            continue
        label = int(round(float(row[1])))
        aux_id = int(round(float(row[2])))
        pol = int(round(float(row[3])))
        p0, p1, p2 = int(round(float(row[4]))), int(round(float(row[5]))), int(round(float(row[6])))
        n0, n1 = float(row[7]), float(row[8])

        if kind == k_fact:
            pred = PREDS[label]
            if pred == "STATE":
                attr, val = AUX_INV[aux_id]
                tup = ("STATE", p0, attr, val)
            elif pred == "AT_LOC":
                tup = ("AT_LOC", p0)
            else:
                tup = (pred, p0, p1)
            if pol == POL_POS:
                pos_facts.add(tup)
            elif pol == POL_NEG:
                neg_facts.add(tup)
        elif kind == k_slot and pol == POL_SLOT:
            slots.add(decode_slot_tuple(label, aux_id, p0, p1))
        elif kind == k_gate:
            gk = GATE_LABEL_INV[label]
            attr, val = AUX_INV[aux_id]
            if gk == "GATE_EDGE":
                edge_gates.setdefault((p0, p1), []).append((p2, attr, val))
            elif gk == "GATE_UPSTREAM_REACH":
                upstream_reach_rules.append((p0, attr, val, p1, p2))
            elif gk == "GATE_UPSTREAM_CONTAINS":
                upstream_contains_rules.append((p0, attr, val, p1, p2))
        elif kind == k_policy:
            from curriculum.gf_abi import POLICY_LABEL_INV

            ty = POLICY_LABEL_INV[label]
            costs[ty] = n0 * 3.0
            perms[ty] = n1 >= 0.5

    return WorldIndex(
        n_ent=int(n_ent),
        pos_facts=pos_facts,
        neg_facts=neg_facts,
        slots=slots,
        edge_gates=edge_gates,
        upstream_reach_rules=upstream_reach_rules,
        upstream_contains_rules=upstream_contains_rules,
        policy_costs=costs,
        policy_perms=perms,
    )


class GFOracle:
    """Cycle-safe Kleene fixed-point world evaluator."""

    def __init__(self, world: WorldIndex):
        self.w = world
        self.n = world.n_ent
        self._direct_cache: Dict[tuple, Tuple[bool, bool, bool, bool]] = {}
        self._solved_graph = False
        self.rules_by_target: Dict[Tuple[int, str, str], List[Tuple[str, int, int]]] = {}
        self.attr_has_rule: Set[Tuple[int, str]] = set()
        for ce, attr, val, s, d in self.w.upstream_reach_rules:
            self.rules_by_target.setdefault((ce, attr, val), []).append(("REACH", s, d))
            self.attr_has_rule.add((ce, attr))
        for ce, attr, val, s, d in self.w.upstream_contains_rules:
            self.rules_by_target.setdefault((ce, attr, val), []).append(("CONTAINS", s, d))
            self.attr_has_rule.add((ce, attr))

    def _ensure_graph_solved(self) -> None:
        if not self._solved_graph:
            self._solve()
            self._solved_graph = True

    def _slot_declared(self, pred: str, args: tuple) -> bool:
        sl = self.w.slots
        if pred == "STATE":
            return ("STATE", args[0], args[1]) in sl
        if pred == "AT_LOC":
            return ("AT_LOC", args[0]) in sl
        return ("PAIR", pred, args[0], args[1]) in sl or ("OUT", pred, args[0]) in sl

    def _direct_atom(self, pred: str, args: tuple) -> Tuple[bool, bool, bool, bool]:
        """Return (cert_pos, cert_neg, poss_pos, conflict) from direct facts & slots."""
        key = (pred,) + args
        if key in self._direct_cache:
            return self._direct_cache[key]

        pos_f = self.w.pos_facts
        neg_f = self.w.neg_facts

        if pred == "STATE":
            e, attr, val = args
            vals = STATE_ATTRS[attr]
            # Check attribute-wide direct conflict
            attr_conf = False
            pos_vals = []
            for v in vals:
                hp = ("STATE", e, attr, v) in pos_f
                hn = ("STATE", e, attr, v) in neg_f
                if hp and hn:
                    attr_conf = True
                if hp:
                    pos_vals.append(v)
            if len(pos_vals) >= 2:
                attr_conf = True

            if attr_conf:
                res = (False, False, True, True)
            else:
                hp = ("STATE", e, attr, val) in pos_f
                hn = ("STATE", e, attr, val) in neg_f
                other_hp = any(("STATE", e, attr, ov) in pos_f for ov in vals if ov != val)
                if hp:
                    res = (True, False, True, False)
                elif hn or other_hp:
                    res = (False, True, False, False)
                elif ("STATE", e, attr) in self.w.slots:
                    res = (False, True, False, False)
                else:
                    res = (False, False, True, False)
        else:
            hp = key in pos_f
            hn = key in neg_f
            if hp and hn:
                res = (False, False, True, True)
            elif hp:
                res = (True, False, True, False)
            elif hn:
                res = (False, True, False, False)
            elif self._slot_declared(pred, args):
                res = (False, True, False, False)
            else:
                res = (False, False, True, False)

        self._direct_cache[key] = res
        return res

    def _build_pair_matrices(self, pred: str) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
        n = self.n
        pos = np.zeros((n, n), dtype=bool)
        neg = np.zeros((n, n), dtype=bool)
        slot = np.zeros((n, n), dtype=bool)
        for f in self.w.pos_facts:
            if f[0] == pred:
                pos[f[1], f[2]] = True
        for f in self.w.neg_facts:
            if f[0] == pred:
                neg[f[1], f[2]] = True
        for sl in self.w.slots:
            if sl[0] == "PAIR" and sl[1] == pred:
                slot[sl[2], sl[3]] = True
            elif sl[0] == "OUT" and sl[1] == pred:
                slot[sl[2], :] = True
        np.fill_diagonal(pos, False)
        np.fill_diagonal(neg, False)
        np.fill_diagonal(slot, False)
        return pos, neg, slot

    def _solve(self) -> None:
        n = self.n
        rules_by_target = self.rules_by_target
        attr_has_rule = self.attr_has_rule

        # Vectorized direct edge matrices for CONNECTED, BLOCKED, CONTAINS
        c_pos, c_neg, c_slot = self._build_pair_matrices("CONNECTED")
        c_conf = c_pos & c_neg
        conn_S = c_pos & ~c_conf
        conn_P = c_pos | (~c_neg & ~c_slot)
        conn_P_nc = conn_P & ~c_conf
        np.fill_diagonal(conn_P, False)
        np.fill_diagonal(conn_P_nc, False)

        b_pos, b_neg, b_slot = self._build_pair_matrices("BLOCKED")
        b_conf = b_pos & b_neg
        b_abs_comp = (~b_pos) & (~b_neg) & b_slot
        b_cn = (b_neg & ~b_conf) | b_abs_comp
        blk_not_S = b_cn
        blk_not_P = ~(b_pos & ~b_conf)
        blk_not_P_nc = blk_not_P & ~b_conf
        np.fill_diagonal(blk_not_S, False)
        np.fill_diagonal(blk_not_P, False)
        np.fill_diagonal(blk_not_P_nc, False)

        k_pos, k_neg, k_slot = self._build_pair_matrices("CONTAINS")
        k_conf = k_pos & k_neg
        cont_S = k_pos & ~k_conf
        cont_P = k_pos | (~k_neg & ~k_slot)
        cont_P_nc = cont_P & ~k_conf
        np.fill_diagonal(cont_P, False)
        np.fill_diagonal(cont_P_nc, False)

        # Static shortest-hop distances for CONTAINS (independent of gates!)
        self.cont_dist_S = self._floyd_min_depth(cont_S, None)
        self.cont_dist_P = self._floyd_min_depth(cont_P, None)
        self.cont_dist_P_nc = self._floyd_min_depth(cont_P_nc, None)

        # ---- Pass A: Monotone positive closure for STATE + REACHABLE ----
        state_S: Dict[Tuple[int, str, str], int] = {}  # key -> min depth (INF if not S)
        # Seed direct S states (exclude those with direct conflict or direct negation)
        for e in range(n):
            for attr, vals in STATE_ATTRS.items():
                for val in vals:
                    cp, cn, _, cf = self._direct_atom("STATE", (e, attr, val))
                    if cp and not cf and not cn:
                        state_S[(e, attr, val)] = 1

        # Also precompute direct negation/conflict blockers so pos-closure cannot enter contradicted states
        conflicted_attrs: Set[Tuple[int, str]] = set()
        for e in range(n):
            for attr, vals in STATE_ATTRS.items():
                for val in vals:
                    _, _, _, cf = self._direct_atom("STATE", (e, attr, val))
                    if cf:
                        conflicted_attrs.add((e, attr))

        def run_pass_a(blocked_attrs: Set[Tuple[int, str]]) -> Tuple[Dict[Tuple[int, str, str], int], np.ndarray]:
            st_S: Dict[Tuple[int, str, str], int] = {}
            for e in range(n):
                for attr, vals in STATE_ATTRS.items():
                    if (e, attr) in blocked_attrs:
                        continue
                    for val in vals:
                        cp, cn, _, cf = self._direct_atom("STATE", (e, attr, val))
                        if cp and not cf and not cn:
                            st_S[(e, attr, val)] = 1

            # CONTAINS_TRANS upstream state derivations are static (cont_dist_S)
            for (ce, attr, val), rlist in rules_by_target.items():
                if (ce, attr) in blocked_attrs:
                    continue
                _, cn, _, cf = self._direct_atom("STATE", (ce, attr, val))
                if cn or cf:
                    continue
                for rkind, rs, rd in rlist:
                    if rkind == "CONTAINS":
                        d = int(self.cont_dist_S[rs, rd])
                        if d < INF:
                            prev = st_S.get((ce, attr, val), INF)
                            if d < prev:
                                st_S[(ce, attr, val)] = d

            reach_dist = np.full((n, n), INF, dtype=np.int64)
            max_iters = n + len(self.w.upstream_reach_rules) + 4
            for _ in range(max_iters):
                changed = False
                # Build edge step weights based on current st_S
                edge_gate_d = np.zeros((n, n), dtype=np.int64)
                edge_ok = conn_S & blk_not_S
                for (u, v), glist in self.w.edge_gates.items():
                    if not edge_ok[u, v]:
                        continue
                    max_gd = 0
                    ok_g = True
                    for ce, attr, val in glist:
                        if (ce, attr, val) not in st_S:
                            ok_g = False
                            break
                        # Direct STATE fact has gate upstream depth 0 (1 hop total for edge);
                        # upstream-derived STATE has depth = st_S[(ce, attr, val)]
                        has_upstream = (ce, attr, val) in rules_by_target
                        gd = st_S[(ce, attr, val)] if has_upstream else 0
                        if gd > max_gd:
                            max_gd = gd
                    if ok_g:
                        edge_gate_d[u, v] = max_gd
                    else:
                        edge_ok[u, v] = False

                new_dist = self._floyd_min_depth(edge_ok, edge_gate_d)
                if not np.array_equal(new_dist, reach_dist):
                    reach_dist = new_dist
                    changed = True

                # Trigger upstream reach rules
                for (ce, attr, val), rlist in rules_by_target.items():
                    if (ce, attr) in blocked_attrs:
                        continue
                    _, cn, _, cf = self._direct_atom("STATE", (ce, attr, val))
                    if cn or cf:
                        continue
                    for rkind, rs, rd in rlist:
                        if rkind == "REACH":
                            d = int(reach_dist[rs, rd])
                            if d < INF:
                                prev = st_S.get((ce, attr, val), INF)
                                if d < prev:
                                    st_S[(ce, attr, val)] = d
                                    changed = True
                if not changed:
                    break
            return st_S, reach_dist

        # Iteratively check if Pass A derives two contradictory values for the same (e, attr)
        blocked = set(conflicted_attrs)
        while True:
            state_S, reach_dist_S = run_pass_a(blocked)
            new_conf = set()
            for e in range(n):
                for attr, vals in STATE_ATTRS.items():
                    if (e, attr) in blocked:
                        continue
                    active_vals = [v for v in vals if (e, attr, v) in state_S]
                    if len(active_vals) >= 2:
                        new_conf.add((e, attr))
            if not new_conf:
                break
            blocked |= new_conf

        self.state_S = state_S
        self.reach_dist_S = reach_dist_S
        self.derived_conflicted_attrs = blocked

        # ---- Pass B: Monotone possibility closure (for UNKNOWN vs VIOLATED) ----
        def run_pass_b(exclude_conflicts: bool) -> Tuple[Dict[Tuple[int, str, str], int], np.ndarray]:
            c_ok_base = (conn_P_nc & blk_not_P_nc) if exclude_conflicts else (conn_P & blk_not_P)
            c_dist_base = self.cont_dist_P_nc if exclude_conflicts else self.cont_dist_P

            st_P: Dict[Tuple[int, str, str], int] = {}
            for e in range(n):
                for attr, vals in STATE_ATTRS.items():
                    if (e, attr) in blocked:
                        if not exclude_conflicts:
                            for v in vals:
                                st_P[(e, attr, v)] = 1
                        continue
                    for val in vals:
                        cp, cn, pp, cf = self._direct_atom("STATE", (e, attr, val))
                        if (e, attr, val) in state_S:
                            st_P[(e, attr, val)] = state_S[(e, attr, val)]
                        elif (e, attr) in attr_has_rule:
                            # Controlled by upstream rule(s) unless direct fact overrides/conflicts
                            if cp and not cf:
                                st_P[(e, attr, val)] = 1
                        else:
                            if pp and (not exclude_conflicts or not cf):
                                st_P[(e, attr, val)] = 1

            # Seed CONTAINS upstream possibilities
            for (ce, attr, val), rlist in rules_by_target.items():
                if (ce, attr) in blocked and exclude_conflicts:
                    continue
                _, cn, _, cf = self._direct_atom("STATE", (ce, attr, val))
                if cn and exclude_conflicts:
                    continue
                for rkind, rs, rd in rlist:
                    if rkind == "CONTAINS":
                        d = int(c_dist_base[rs, rd])
                        if d < INF:
                            # If direct cn exists alongside upstream possible, treat as potentially conflicting (unless excluded)
                            if not cn or not exclude_conflicts:
                                prev = st_P.get((ce, attr, val), INF)
                                if d < prev:
                                    st_P[(ce, attr, val)] = d

            reach_p = np.full((n, n), INF, dtype=np.int64)
            max_iters = n + len(self.w.upstream_reach_rules) + 4
            for _ in range(max_iters):
                changed = False
                edge_gate_d = np.zeros((n, n), dtype=np.int64)
                edge_ok = c_ok_base.copy()
                for (u, v), glist in self.w.edge_gates.items():
                    if not edge_ok[u, v]:
                        continue
                    max_gd = 0
                    ok_g = True
                    for ce, attr, val in glist:
                        if (ce, attr, val) not in st_P:
                            ok_g = False
                            break
                        has_upstream = (ce, attr, val) in rules_by_target
                        gd = st_P[(ce, attr, val)] if has_upstream else 0
                        if gd > max_gd:
                            max_gd = gd
                    if ok_g:
                        edge_gate_d[u, v] = max_gd
                    else:
                        edge_ok[u, v] = False

                new_dist = self._floyd_min_depth(edge_ok, edge_gate_d)
                if not np.array_equal(new_dist, reach_p):
                    reach_p = new_dist
                    changed = True

                for (ce, attr, val), rlist in rules_by_target.items():
                    if (ce, attr) in blocked and exclude_conflicts:
                        continue
                    _, cn, _, _ = self._direct_atom("STATE", (ce, attr, val))
                    if cn and exclude_conflicts:
                        continue
                    for rkind, rs, rd in rlist:
                        if rkind == "REACH":
                            d = int(reach_p[rs, rd])
                            if d < INF:
                                prev = st_P.get((ce, attr, val), INF)
                                if d < prev:
                                    st_P[(ce, attr, val)] = d
                                    changed = True
                if not changed:
                    break
            return st_P, reach_p

        self.state_P, self.reach_dist_P = run_pass_b(exclude_conflicts=False)
        self.state_P_nc, self.reach_dist_P_nc = run_pass_b(exclude_conflicts=True)
        self.rules_by_target = rules_by_target
        self.attr_has_rule = attr_has_rule

    def _floyd_min_depth(self, edge_ok: np.ndarray, edge_gate_d: Optional[np.ndarray]) -> np.ndarray:
        """Vectorized all-pairs minimal causal hop depth with optional gate-latency constraint.

        Transition from u -> v takes max(dist[s, u], gate_d[u, v]) + 1.
        Cycle-safe fixed-point relaxation in <= n steps.
        """
        n = self.n
        if not edge_ok.any():
            return np.full((n, n), INF, dtype=np.int64)

        gd = edge_gate_d if edge_gate_d is not None else np.zeros((n, n), dtype=np.int64)
        step_gd = np.where(edge_ok, gd, INF)
        dist = np.where(edge_ok, gd + 1, INF)

        for _ in range(n - 1):
            cand = np.maximum(dist[:, :, None], step_gd[None, :, :]).min(axis=1) + 1
            np.minimum(cand, INF, out=cand)
            new_dist = np.minimum(dist, cand)
            if np.array_equal(new_dist, dist):
                break
            dist = new_dist
        return dist

    def _effective_state_eval(self, e: int, attr: str, val: str) -> Tuple[str, bool, int]:
        key = (e, attr, val)
        if key not in self.rules_by_target and (e, attr) not in self.attr_has_rule:
            cp, cn, _, cf = self._direct_atom("STATE", key)
            if cf:
                return U, True, 1
            if cp:
                return S, False, 1
            if cn:
                return V, False, 1
            if ("STATE", e, attr) in self.w.slots:
                return V, False, 1
            return U, False, 1

        self._ensure_graph_solved()
        cp, cn, _, cf = self._direct_atom("STATE", key)
        if (e, attr) in self.derived_conflicted_attrs:
            return U, True, 1
        if key in self.rules_by_target:
            up_S = key in self.state_S
            up_P = key in self.state_P
            if (cn and up_S) or (cp and not up_P):
                return U, True, 1
            if up_S:
                return S, False, int(self.state_S[key])
            if up_P:
                conf = key not in self.state_P_nc
                return U, conf, int(self.state_P[key])
            depths = []
            for rkind, rs, rd in self.rules_by_target[key]:
                depths.append(self._refutation_depth(rkind, rs, rd))
            return V, False, max(depths) if depths else 1
        else:
            if cf:
                return U, True, 1
            if cp:
                return S, False, 1
            if cn:
                return V, False, 1
            if ("STATE", e, attr) in self.w.slots:
                return V, False, 1
            return U, False, 1

    def _refutation_depth(self, kind: str, src: int, dst: int) -> int:
        """Compute minimal frontier depth needed to refute REACH or CONTAINS."""
        n = self.n
        if kind == "CONTAINS":
            # BFS over possible CONTAINS edges from src
            dist_p = self.cont_dist_P[src]
            reach_nodes = [u for u in range(n) if u == src or dist_p[u] < INF]
            max_d = max((0 if u == src else int(dist_p[u])) for u in reach_nodes)
            return max_d + 1
        # REACH: frontier over Pass B reachable nodes from src
        dist_p = self.reach_dist_P[src]
        reach_nodes = [u for u in range(n) if u == src or dist_p[u] < INF]
        best = 1
        for u in reach_nodes:
            du = 0 if u == src else int(dist_p[u])
            cand = du + 1
            # Account for any gate on (u, dst) whose refutation took upstream hops
            if (u, dst) in self.w.edge_gates:
                for ce, attr, val in self.w.edge_gates[(u, dst)]:
                    st, _, gd = self._effective_state_eval(ce, attr, val)
                    if st == V and (ce, attr, val) in self.rules_by_target:
                        cand = max(cand, (du if du >= gd else gd) + 1)
            if cand > best:
                best = cand
        return best

    def evaluate_query(self, pred: str, args: tuple) -> Tuple[str, bool, int]:
        """Evaluate any query predicate -> (status_str, conflict, causal_depth)."""
        if pred == "STATE":
            return self._effective_state_eval(args[0], args[1], args[2])
        if pred == "REACHABLE":
            self._ensure_graph_solved()
            s, d = args[0], args[1]
            ds = int(self.reach_dist_S[s, d])
            if ds < INF:
                return S, False, ds
            dp = int(self.reach_dist_P[s, d])
            if dp < INF:
                conf = int(self.reach_dist_P_nc[s, d]) >= INF
                return U, conf, dp
            return V, False, self._refutation_depth("REACH", s, d)
        if pred == "CONTAINS_TRANS":
            self._ensure_graph_solved()
            s, d = args[0], args[1]
            ds = int(self.cont_dist_S[s, d])
            if ds < INF:
                return S, False, ds
            dp = int(self.cont_dist_P[s, d])
            if dp < INF:
                conf = int(self.cont_dist_P_nc[s, d]) >= INF
                return U, conf, dp
            return V, False, self._refutation_depth("CONTAINS", s, d)

        # Direct atomic predicates: AT_LOC, AT, CONNECTED, BLOCKED, HOLDS, CONTAINS
        cp, cn, _, cf = self._direct_atom(pred, args)
        if cf:
            return U, True, 1
        if cp:
            return S, False, 1
        if cn:
            return V, False, 1
        if self._slot_declared(pred, args):
            return V, False, 1
        return U, False, 1

    def is_container(self, entity: int, at: int) -> bool:
        if entity == at:
            return False
        if ("STATE", entity, "openness") in self.w.slots:
            return True
        for f in self.w.pos_facts | self.w.neg_facts:
            if f[0] == "STATE" and f[1] == entity and f[2] == "openness":
                return True
        return False

    def applicable_clauses(self, action_type: str, args: Dict[str, int]) -> List[str]:
        base = [c for c in CLAUSE_IDS if c.startswith(action_type + ":")]
        out = []
        for cid in base:
            if cid in ("DROP:positive:AT:1", "DROP:positive:STATE:0") and not self.is_container(args["target"], args["at"]):
                continue
            if cid in ("TAKE:positive:CONTAINS:0", "TAKE:positive:STATE:0") and not self.is_container(args["source"], args["at"]):
                continue
            if cid == "MOVE:positive:STATE:0" and (args["src"], args["dst"]) not in self.w.edge_gates:
                continue
            out.append(cid)
        return out

    def clause_eval(self, action_type: str, args: Dict[str, int], clause_id: str) -> Tuple[str, bool, int]:
        spec = TEMPLATES[clause_id]
        sign = clause_id.split(":")[1]
        if spec[0] == "STATE":
            return self.evaluate_query("STATE", (args[spec[1]], spec[2], spec[3]))
        if spec[0] == "AT_LOC":
            return self.evaluate_query("AT_LOC", (args[spec[1]],))
        if spec[0] == "GATE":
            glist = self.w.edge_gates.get((args["src"], args["dst"]), [])
            if not glist:
                return S, False, 1
            statuses = [self.evaluate_query("STATE", (ce, a, v)) for ce, a, v in glist]
            sts = [x[0] for x in statuses]
            confs = any(x[1] for x in statuses)
            max_d = max(x[2] for x in statuses)
            if V in sts:
                return V, False, max_d
            if U in sts:
                return U, confs, max_d
            return S, False, max_d
        if clause_id == "TAKE:positive:AT:1":
            cont = self.is_container(args["source"], args["at"])
            pair = (args["source"], args["at"]) if cont else (args["obj"], args["source"])
            return self.evaluate_query("AT", pair)

        st, conf, dep = self.evaluate_query(spec[0], (args[spec[1]], args[spec[2]]))
        if sign == "negative":
            st = {S: V, V: S, U: U}[st]
        return st, conf, dep


def compose_legality_str(statuses: List[str]) -> str:
    if V in statuses:
        return "CERTAIN_ILLEGAL"
    if U in statuses:
        return "UNRESOLVED"
    return "CERTAIN_LEGAL"


def evaluate_inp_targets(inp: dict) -> dict:
    """Compute exact gold candidates & fact_query_targets strictly from inp."""
    w = parse_world_from_inp(inp)
    orc = GFOracle(w)

    candidates = []
    for a in inp["actions"]:
        ty = a["type"]
        args = {r: eidx(v) for r, v in a["args"].items()}
        clauses = []
        confs = []
        depths = []
        for cid in orc.applicable_clauses(ty, args):
            st, cf, dep = orc.clause_eval(ty, args, cid)
            clauses.append((cid, st))
            confs.append(cf)
            depths.append(dep)
        sts = [s for _, s in clauses]
        candidates.append({
            "id": a["id"],
            "clauses": clauses,
            "legality": compose_legality_str(sts),
            "permission": bool(w.policy_perms[ty]),
            "conflict": bool(any(confs)),
            "depth": int(max(depths)) if depths else 1,
            "meta": dict(a.get("meta", {})),
        })

    fq_targets = []
    for fq in inp["fact_queries"]:
        pred = fq["predicate"]
        args = tuple(eidx(x) if i == 0 or pred not in ("STATE",) else x for i, x in enumerate(fq["args"]))
        if pred == "STATE":
            args = (eidx(fq["args"][0]), fq["args"][1], fq["args"][2])
        elif pred == "AT_LOC":
            args = (eidx(fq["args"][0]),)
        else:
            args = (eidx(fq["args"][0]), eidx(fq["args"][1]))
        st, cf, dep = orc.evaluate_query(pred, args)
        fq_targets.append({
            "id": fq["id"],
            "status": st,
            "conflict": bool(cf),
            "depth": int(dep),
            "meta": dict(fq.get("meta", {})),
        })

    return {"candidates": candidates, "fact_query_targets": fq_targets}


def evaluate_tokenized_item(item: dict) -> dict:
    """Evaluate strictly from serialized public tensors (tok, c_type, c_role, c_ent, q, n_ent).

    Returns numpy prediction arrays for Test 1 verification and OracleRef baseline.
    """
    from curriculum.gf_abi import ROLES

    w = parse_world_from_tokens(item["tok"], item["n_ent"])
    orc = GFOracle(w)

    C = len(item["c_type"])
    y_clause = np.full((C, N_CLAUSE), -1, dtype=np.int8)
    y_perm = np.zeros(C, dtype=np.int8)
    y_c_conflict = np.zeros(C, dtype=np.int8)
    c_depth = np.ones(C, dtype=np.int16)

    for k in range(C):
        ty = ACTION_TYPES[int(item["c_type"][k])]
        args = {}
        for j in range(4):
            r = int(item["c_role"][k, j])
            e = int(item["c_ent"][k, j])
            if r >= 0 and e >= 0:
                args[ROLES[r]] = e
        y_clause[k, CLAUSE_TYPE == int(item["c_type"][k])] = S_NA
        confs = []
        deps = []
        for cid in orc.applicable_clauses(ty, args):
            st, cf, dep = orc.clause_eval(ty, args, cid)
            y_clause[k, CLAUSE_INDEX[cid]] = STATUS_INDEX[st]
            confs.append(cf)
            deps.append(dep)
        y_perm[k] = 1 if w.policy_perms[ty] else 0
        y_c_conflict[k] = 1 if any(confs) else 0
        c_depth[k] = max(deps) if deps else 1

    Q = len(item["q"])
    y_q = np.zeros(Q, dtype=np.int8)
    y_q_conflict = np.zeros(Q, dtype=np.int8)
    q_depth = np.ones(Q, dtype=np.int16)
    for k in range(Q):
        qrow = item["q"][k]
        pred = PREDS[int(qrow[0])]
        aux_id = int(qrow[1])
        p0, p1 = int(qrow[2]), int(qrow[3])
        if pred == "STATE":
            attr, val = AUX_INV[aux_id]
            args = (p0, attr, val)
        elif pred == "AT_LOC":
            args = (p0,)
        else:
            args = (p0, p1)
        st, cf, dep = orc.evaluate_query(pred, args)
        y_q[k] = FQ_STATUS[st]
        y_q_conflict[k] = 1 if cf else 0
        q_depth[k] = dep

    return {
        "y_clause": y_clause,
        "y_perm": y_perm,
        "y_c_conflict": y_c_conflict,
        "y_q": y_q,
        "y_q_conflict": y_q_conflict,
        "c_depth": c_depth,
        "q_depth": q_depth,
    }


def evaluate_batch_tensors(batch: dict) -> dict:
    """Deterministic oracle batch forward returning high-confidence logits for OracleRef."""
    from curriculum.gf_abi import ROLES

    B = int(batch["n_ent"].shape[0])
    C = int(batch["c_type"].shape[1])
    Q = int(batch["q"].shape[1])
    device = batch["n_ent"].device

    clause_logits = np.full((B, C, N_CLAUSE, 4), -20.0, dtype=np.float32)
    perm_logits = np.full((B, C, 2), -20.0, dtype=np.float32)
    fq_logits = np.full((B, Q, 3), -20.0, dtype=np.float32)
    q_conf_logits = np.full((B, Q, 2), -20.0, dtype=np.float32)
    c_conf_logits = np.full((B, C, 2), -20.0, dtype=np.float32)

    tk = batch["tok_kind"].detach().cpu().numpy()
    tl = batch["tok_label"].detach().cpu().numpy()
    ta = batch["tok_aux"].detach().cpu().numpy()
    tp = batch["tok_polarity"].detach().cpu().numpy()
    tptr = batch["tok_ptr"].detach().cpu().numpy()
    tnum = batch["tok_num"].detach().cpu().numpy()
    tmask = batch["tok_mask"].detach().cpu().numpy()

    ctype = batch["c_type"].detach().cpu().numpy()
    crole = batch["c_role"].detach().cpu().numpy()
    cent = batch["c_ent"].detach().cpu().numpy()
    cmask = batch["c_mask"].detach().cpu().numpy()

    q_arr = batch["q"].detach().cpu().numpy()
    qmask = batch["q_mask"].detach().cpu().numpy()
    n_ent_arr = batch["n_ent"].detach().cpu().numpy()

    for b in range(B):
        m = tmask[b]
        tok = np.column_stack([
            tk[b, m],
            tl[b, m],
            ta[b, m],
            tp[b, m],
            tptr[b, m, 0],
            tptr[b, m, 1],
            tptr[b, m, 2],
            tnum[b, m, 0],
            tnum[b, m, 1],
        ]).astype(np.float32)

        n_c = int(cmask[b].sum())
        n_q = int(qmask[b].sum())
        item = {
            "tok": tok,
            "n_ent": int(n_ent_arr[b]),
            "c_type": ctype[b, :n_c],
            "c_role": crole[b, :n_c],
            "c_ent": cent[b, :n_c],
            "q": q_arr[b, :n_q],
        }
        res = evaluate_tokenized_item(item)
        for c in range(n_c):
            for cl in range(N_CLAUSE):
                st = int(res["y_clause"][c, cl])
                if st >= 0:
                    clause_logits[b, c, cl, st] = 20.0
            perm_logits[b, c, int(res["y_perm"][c])] = 20.0
            c_conf_logits[b, c, int(res["y_c_conflict"][c])] = 20.0
        for q_i in range(n_q):
            fq_logits[b, q_i, int(res["y_q"][q_i])] = 20.0
            q_conf_logits[b, q_i, int(res["y_q_conflict"][q_i])] = 20.0

    return {
        "clause": torch.from_numpy(clause_logits).to(device),
        "perm": torch.from_numpy(perm_logits).to(device),
        "fq": torch.from_numpy(fq_logits).to(device),
        "q_conflict": torch.from_numpy(q_conf_logits).to(device),
        "c_conflict": torch.from_numpy(c_conf_logits).to(device),
    }
