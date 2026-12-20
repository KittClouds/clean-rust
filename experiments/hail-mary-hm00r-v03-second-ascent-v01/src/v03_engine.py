"""EDEN-Engine V03: Isolated world generator with Legacy V02 Control + Genuine V03 Developmental Recurrence,
Parameterized Finite-Domain Rule Templates, Complementary Definitions (W09), Constructive Bridge Chains (W08),
and Adverse Recruitment Distractors.

Enforces strict data isolation:
- Organism NEVER sees `_w_true`, `target_ast_by_h`, `target_rule_fn`, or Engine RNG state.
- Uses disjoint SHA-256 keyed streams under domain prefix 'EDEN_V03_RNG'.
"""

from __future__ import annotations

from dataclasses import dataclass
import random
from typing import Any

from v03_abi import BDTruth, bd_and, bd_not, bd_or, stable_hash

V03_SPLITS = {
    "PREFLIGHT",
    "TRAIN_V03",
    "DEV_V03",
    "SELECT_V03",
    "EVAL_V03",
    "LEGACY_V03_DEV",
    "LEGACY_V03_EVAL",
}

FULL_DOMAIN_UV: tuple[tuple[int, int], ...] = tuple((u, v) for u in range(4) for v in range(4))


def _seed_rng(*parts: Any) -> random.Random:
    digest = stable_hash(["EDEN_V03_RNG", *parts])
    return random.Random(int(digest[:16], 16))


# ---------- Quantifier-free Belnap-Dunn AST ----------

def ast_depth(node: tuple) -> int:
    op = node[0]
    if op in ("TRUE", "FALSE", "ATOM"):
        return 1
    if op == "NOT":
        return 1 + ast_depth(node[1])
    if op in ("AND", "OR"):
        return 1 + max(ast_depth(node[1]), ast_depth(node[2]))
    raise ValueError(f"Unsupported AST node: {op}")


def ast_nodes(node: tuple) -> int:
    op = node[0]
    if op in ("TRUE", "FALSE", "ATOM"):
        return 1
    if op == "NOT":
        return 1 + ast_nodes(node[1])
    if op in ("AND", "OR"):
        return 1 + ast_nodes(node[1]) + ast_nodes(node[2])
    raise ValueError(f"Unsupported AST node: {op}")


def ast_canon(node: tuple) -> str:
    op = node[0]
    if op == "TRUE":
        return "true"
    if op == "FALSE":
        return "false"
    if op == "ATOM":
        return f"({node[1]} {node[2]} {node[3]})"
    if op == "NOT":
        return f"(not {ast_canon(node[1])})"
    if op in ("AND", "OR"):
        c1, c2 = sorted([ast_canon(node[1]), ast_canon(node[2])])
        tag = "and" if op == "AND" else "or"
        return f"({tag} {c1} {c2})"
    raise ValueError(f"Unsupported AST node: {op}")


def instantiate_rule_template_at(
    template: tuple,
    handle_order: tuple[str, ...],
    u: int,
    v: int,
) -> tuple:
    """Instantiates a parameterized relative-role & relative-offset rule template at domain point (u, v).

    Template nodes:
      ('TRUE',) | ('FALSE',)
      ('REL_ATOM', role_idx, du, dv) -> ('ATOM', handle_order[role_idx], (u + du) % 4, (v + dv) % 4)
      ('NOT', child) | ('AND', a, b) | ('OR', a, b)
    """
    op = template[0]
    if op in ("TRUE", "FALSE"):
        return template
    if op == "REL_ATOM":
        return ("ATOM", handle_order[template[1]], (u + template[2]) % 4, (v + template[3]) % 4)
    if op == "NOT":
        return ("NOT", instantiate_rule_template_at(template[1], handle_order, u, v))
    if op in ("AND", "OR"):
        return (
            op,
            instantiate_rule_template_at(template[1], handle_order, u, v),
            instantiate_rule_template_at(template[2], handle_order, u, v),
        )
    raise ValueError(f"Unsupported template node: {op}")


def template_canon(template: tuple) -> str:
    op = template[0]
    if op in ("TRUE", "FALSE"):
        return op.lower()
    if op == "REL_ATOM":
        return f"(R{template[1]} +{template[2]} +{template[3]})"
    if op == "NOT":
        return f"(not {template_canon(template[1])})"
    if op in ("AND", "OR"):
        c1, c2 = sorted([template_canon(template[1]), template_canon(template[2])])
        return f"({op.lower()} {c1} {c2})"
    raise ValueError(op)


def ground_ast_to_rel_template(ast_node: tuple, handle_order: tuple[str, ...], base_u: int, base_v: int) -> tuple:
    """Lifts a concrete AST grounded at (base_u, base_v) back into a handle/offset-canonical REL_ATOM template."""
    hmap = {h: i for i, h in enumerate(handle_order)}

    def _lift(n: tuple) -> tuple:
        op = n[0]
        if op in ("TRUE", "FALSE"):
            return n
        if op == "ATOM":
            ri = hmap[n[1]]
            du = (n[2] - base_u) % 4
            dv = (n[3] - base_v) % 4
            return ("REL_ATOM", ri, du, dv)
        if op == "NOT":
            return ("NOT", _lift(n[1]))
        if op in ("AND", "OR"):
            return (op, _lift(n[1]), _lift(n[2]))
        raise ValueError(op)

    return _lift(ast_node)


def eval_ast(node: tuple, world_facts: dict[tuple[str, int, int], BDTruth]) -> BDTruth:
    op = node[0]
    if op == "TRUE":
        return BDTruth.TRUE
    if op == "FALSE":
        return BDTruth.FALSE
    if op == "ATOM":
        return world_facts[(node[1], node[2], node[3])]
    if op == "NOT":
        return bd_not(eval_ast(node[1], world_facts))
    if op == "AND":
        return bd_and(eval_ast(node[1], world_facts), eval_ast(node[2], world_facts))
    if op == "OR":
        return bd_or(eval_ast(node[1], world_facts), eval_ast(node[2], world_facts))
    raise ValueError(f"Unsupported AST node: {op}")


def unrolled_composition(r1: str, r2: str, u: int, v: int, n_slots: int = 4) -> tuple:
    terms = [("AND", ("ATOM", r1, u, y), ("ATOM", r2, y, v)) for y in range(n_slots)]
    return ("OR", ("OR", terms[0], terms[1]), ("OR", terms[2], terms[3]))


@dataclass(frozen=True)
class ObsDescriptor:
    obs_id: str
    kind: str  # 'COARSE' | 'PROBE' | 'BRIDGE' | 'OUTPUT_SENSOR'
    cost: int
    duration: int
    rel_idx: int = -1
    u: int = -1
    v: int = -1
    bridge_req_def: str | None = None
    discounted_cost: int | None = None

    def to_public_dict(self) -> dict[str, Any]:
        return {
            "obs_id": self.obs_id,
            "kind": self.kind,
            "cost": self.cost,
            "duration": self.duration,
            "has_bridge_discount": self.bridge_req_def is not None,
            "discounted_cost": self.discounted_cost if self.discounted_cost is not None else self.cost,
        }


@dataclass
class ObjectiveSpec:
    obj_idx: int
    block_idx: int
    family: str
    obj_class: str  # 'CERTIFY_QUERY' | 'SYNTHESIZE_RULE' | 'BRIDGE_ACQUIRE'
    regime_epoch: int
    universe_hash: str
    handle_order: tuple[str, ...]
    num_hypotheses: int
    menu_complete: bool
    menu_digest: str
    hypothesis_tables: list[dict[tuple[str, int, int], BDTruth]]
    obs_receipt_table: dict[str, list[int]]
    obs_menu: list[ObsDescriptor]
    eval_domain: list[tuple[int, int]]
    full_domain: tuple[tuple[int, int], ...]
    target_template_by_h: list[tuple]
    target_ast_by_h: list[tuple]
    motif_tag: str
    verdict_by_h: list[BDTruth]
    full_domain_verdicts_by_h: list[list[tuple[int, int]]]
    obs_cost_mult: int
    comp_cost_mult: int
    acq_cost: int
    prim_cost: int
    inv_cost: int
    initial_budget: int
    _w_true: int
    _resolvable_in_theory: bool

    def public_view(self) -> dict[str, Any]:
        """Organism & Examiner visible view ONLY (zero hidden truth or target template leak)."""
        return {
            "obj_idx": self.obj_idx,
            "block_idx": self.block_idx,
            "family": self.family,
            "obj_class": self.obj_class,
            "regime_epoch": self.regime_epoch,
            "universe_hash": self.universe_hash,
            "handle_order": list(self.handle_order),
            "num_hypotheses": self.num_hypotheses,
            "menu_complete": self.menu_complete,
            "menu_digest": self.menu_digest,
            "hypothesis_tables": self.hypothesis_tables,
            "obs_receipt_table": self.obs_receipt_table,
            "obs_menu": [o.to_public_dict() for o in self.obs_menu],
            "eval_domain": list(self.eval_domain),
            "full_domain": list(self.full_domain),
            "candidate_verdict_by_h": [(v.pos, v.neg) for v in self.verdict_by_h],
            "full_domain_verdicts_by_h": self.full_domain_verdicts_by_h,
            "obs_cost_mult": self.obs_cost_mult,
            "comp_cost_mult": self.comp_cost_mult,
            "acq_cost": self.acq_cost,
            "prim_cost": self.prim_cost,
            "inv_cost": self.inv_cost,
            "budget_b0": self.initial_budget,
        }


class EngineSession:
    """Isolated world-session manager supporting LEGACY_V03 and Repaired V03 developmental worlds."""

    def __init__(self, split: str, lifetime_id: int, stress_depth: bool = False):
        if split not in V03_SPLITS:
            raise ValueError(f"Unsupported V03 split: {split}")
        self.split = split
        self.lifetime_id = lifetime_id
        self.stress_depth = stress_depth
        self.is_legacy = split.startswith("LEGACY_")
        self.rng = _seed_rng("LIFETIME", split, lifetime_id, int(stress_depth))
        self.objectives = self._generate_lifetime()

    def _random_rel_table(self, rng: random.Random, allow_paraconsistent: bool = False) -> dict[tuple[int, int], BDTruth]:
        choices = [BDTruth.TRUE, BDTruth.FALSE]
        if allow_paraconsistent:
            choices = [BDTruth.TRUE, BDTruth.FALSE, BDTruth.NEITHER, BDTruth.BOTH]
        return {(u, v): rng.choice(choices) for u in range(4) for v in range(4)}

    def _build_facts(self, rel_handles: list[str], tables: list[dict[tuple[int, int], BDTruth]]) -> dict[tuple[str, int, int], BDTruth]:
        facts: dict[tuple[str, int, int], BDTruth] = {}
        for rh, tbl in zip(rel_handles, tables):
            for (u, v), val in tbl.items():
                facts[(rh, u, v)] = val
        return facts

    def _make_objective(
        self,
        obj_idx: int,
        block_idx: int,
        family: str,
        obj_class: str,
        regime_epoch: int,
        universe_hash: str,
        rel_handles: list[str],
        num_h: int,
        obs_mult: int,
        comp_mult: int,
        bridge_ready_tag: str | None = None,
        unidentifiable: bool = False,
        trap_mask_coarse: bool = False,
        motif_slot_mode: str = "random",  # 'fixed_motif_0' | 'fixed_motif_1' | 'adverse_xor' | 'random'
        motif_seed: int = 0,
    ) -> ObjectiveSpec:
        rng = _seed_rng("OBJ", self.split, self.lifetime_id, obj_idx, motif_seed, motif_slot_mode)
        allow_4val = (obj_idx % 5 == 0)
        base_tables = [self._random_rel_table(rng, allow_paraconsistent=allow_4val) for _ in range(4)]

        if motif_slot_mode == "fixed_motif_0":
            secret_cells = [(0, 1, 2), (1, 2, 1), (2, 0, 3), (3, 1, 1)]
            base_q = (1, 1)
        elif motif_slot_mode == "fixed_motif_1":
            secret_cells = [(0, 2, 3), (1, 3, 2), (2, 1, 0), (3, 0, 2)]
            base_q = (2, 2)
        else:
            secret_cells = []
            while len(secret_cells) < 4:
                cand = (rng.randrange(4), rng.randrange(4), rng.randrange(4))
                if cand not in secret_cells:
                    secret_cells.append(cand)
            base_q = (secret_cells[0][1], secret_cells[1][2])

        hyp_tables: list[dict[tuple[str, int, int], BDTruth]] = []
        for h in range(num_h):
            tcopy = [dict(tbl) for tbl in base_tables]
            for bit_i, (ri, u, v) in enumerate(secret_cells):
                bval = (h >> bit_i) & 1
                if allow_4val and bit_i == 3 and (h % 4 == 3):
                    tcopy[ri][(u, v)] = BDTruth.BOTH if bval else BDTruth.NEITHER
                else:
                    tcopy[ri][(u, v)] = BDTruth.TRUE if bval else BDTruth.FALSE
            hyp_tables.append(self._build_facts(rel_handles, tcopy))

        s_a, u_a, v_a = secret_cells[0]
        s_b, u_b, v_b = secret_cells[1]
        if motif_slot_mode == "fixed_motif_0":
            pat_kind = 0
        elif motif_slot_mode == "fixed_motif_1":
            pat_kind = 1
        elif motif_slot_mode == "adverse_xor":
            pat_kind = 3
        else:
            m_rng = _seed_rng("MOTIF", self.split, self.lifetime_id, motif_seed)
            pat_kind = m_rng.randrange(4)

        h_tuple = tuple(rel_handles)
        bu, bv = base_q
        du_a, dv_a = (u_a - bu) % 4, (v_a - bv) % 4
        du_b, dv_b = (u_b - bu) % 4, (v_b - bv) % 4

        target_templates: list[tuple] = []
        target_asts: list[tuple] = []
        for h in range(num_h):
            if pat_kind == 0:
                tmpl = ("AND", ("REL_ATOM", s_a, du_a, dv_a), ("REL_ATOM", s_b, du_b, dv_b))
            elif pat_kind == 1:
                tmpl = ("OR", ("NOT", ("REL_ATOM", s_a, du_a, dv_a)), ("REL_ATOM", s_b, du_b, dv_b))
            elif pat_kind == 2:
                # Grounded 2-step template across offsets
                t0 = ("AND", ("REL_ATOM", s_a, du_a, 0), ("REL_ATOM", s_b, 0, dv_b))
                t1 = ("AND", ("REL_ATOM", s_a, du_a, 1), ("REL_ATOM", s_b, 1, dv_b))
                t2 = ("AND", ("REL_ATOM", s_a, du_a, 2), ("REL_ATOM", s_b, 2, dv_b))
                t3 = ("AND", ("REL_ATOM", s_a, du_a, 3), ("REL_ATOM", s_b, 3, dv_b))
                tmpl = ("OR", ("OR", t0, t1), ("OR", t2, t3))
            else:
                neg_branch = ((h >> 2) & 1) == 1
                if neg_branch:
                    # Exact Belnap-Dunn De Morgan XNOR in depth 4: (~a | b) & (a | ~b)
                    tmpl = (
                        "AND",
                        ("OR", ("NOT", ("REL_ATOM", s_a, du_a, dv_a)), ("REL_ATOM", s_b, du_b, dv_b)),
                        ("OR", ("REL_ATOM", s_a, du_a, dv_a), ("NOT", ("REL_ATOM", s_b, du_b, dv_b))),
                    )
                else:
                    tmpl = (
                        "OR",
                        ("AND", ("REL_ATOM", s_a, du_a, dv_a), ("NOT", ("REL_ATOM", s_b, du_b, dv_b))),
                        ("AND", ("NOT", ("REL_ATOM", s_a, du_a, dv_a)), ("REL_ATOM", s_b, du_b, dv_b)),
                    )
            target_templates.append(tmpl)
            target_asts.append(instantiate_rule_template_at(tmpl, h_tuple, bu, bv))

        # Finite evaluation domain (base_q first, plus distinct remaining domain coords)
        eval_domain = [base_q]
        for uv in [(0, 0), (1, 2), (2, 3), (3, 1), (0, 3)]:
            if uv not in eval_domain:
                eval_domain.append(uv)
            if len(eval_domain) >= (3 if self.is_legacy else 6):
                break

        verdicts = [eval_ast(target_asts[h], hyp_tables[h]) for h in range(num_h)]
        # Full 16-point finite domain truth table for EACH hypothesis h (public specification of functional applicability!)
        # In legacy mode, evaluate the concrete AST (1 point) identically across FULL_DOMAIN_UV to match legacy semantics.
        full_domain_verdicts_by_h: list[list[tuple[int, int]]] = []
        for h in range(num_h):
            tbl = hyp_tables[h]
            if self.is_legacy:
                v_pair = (verdicts[h].pos, verdicts[h].neg)
                full_domain_verdicts_by_h.append([v_pair for _ in FULL_DOMAIN_UV])
            else:
                tmpl = target_templates[h]
                row_v: list[tuple[int, int]] = []
                for qu, qv in FULL_DOMAIN_UV:
                    q_ast = instantiate_rule_template_at(tmpl, h_tuple, qu, qv)
                    qv_bd = eval_ast(q_ast, tbl)
                    row_v.append((qv_bd.pos, qv_bd.neg))
                full_domain_verdicts_by_h.append(row_v)

        w_true = rng.randrange(num_h)

        obs_menu: list[ObsDescriptor] = []
        obs_receipt_table: dict[str, list[int]] = {}

        obs_menu.append(ObsDescriptor("obs_coarse", "COARSE", cost=1 * obs_mult, duration=1))
        obs_receipt_table["obs_coarse"] = [0] * num_h if trap_mask_coarse else [(h & 1) for h in range(num_h)]

        for idx, (ri, u, v) in enumerate(secret_cells):
            if unidentifiable and idx in (0, 2):
                continue
            oid = f"obs_probe_{idx}"
            obs_menu.append(ObsDescriptor(oid, "PROBE", cost=3 * obs_mult, duration=1, rel_idx=ri, u=u, v=v))
            obs_receipt_table[oid] = [
                (hyp_tables[h][(rel_handles[ri], u, v)].pos << 1) | hyp_tables[h][(rel_handles[ri], u, v)].neg
                for h in range(num_h)
            ]

        extra_needed = 8 - len(obs_menu)
        for ei in range(max(2, extra_needed)):
            ri = ei % 4
            u, v = (ei * 3) % 4, (ei + 1) % 4
            oid = f"obs_aux_{ei}"
            obs_menu.append(ObsDescriptor(oid, "PROBE", cost=2 * obs_mult, duration=1, rel_idx=ri, u=u, v=v))
            if trap_mask_coarse or unidentifiable:
                obs_receipt_table[oid] = [0] * num_h
            else:
                obs_receipt_table[oid] = [
                    (hyp_tables[h][(rel_handles[ri], u, v)].pos << 1) | hyp_tables[h][(rel_handles[ri], u, v)].neg
                    for h in range(num_h)
                ]

        if bridge_ready_tag is not None and not unidentifiable:
            oid = "obs_bridge_cal"
            obs_menu.append(ObsDescriptor(
                oid, "BRIDGE", cost=6 * obs_mult, duration=1,
                bridge_req_def=bridge_ready_tag, discounted_cost=2 * obs_mult,
            ))
            obs_receipt_table[oid] = [((h >> 2) & 3) for h in range(num_h)]

        if not unidentifiable:
            oid = "obs_output"
            obs_menu.append(ObsDescriptor(oid, "OUTPUT_SENSOR", cost=6 * obs_mult, duration=1))
            obs_receipt_table[oid] = [(v.pos << 1) | v.neg for v in verdicts]

        menu_digest = stable_hash([o.to_public_dict() for o in obs_menu])[:16]
        observable_ids = [o.obs_id for o in obs_menu]
        max_narrowed = [
            h for h in range(num_h)
            if all(obs_receipt_table[oid][h] == obs_receipt_table[oid][w_true] for oid in observable_ids)
        ]
        actual_resolvable = len({verdicts[h] for h in max_narrowed}) == 1

        return ObjectiveSpec(
            obj_idx=obj_idx,
            block_idx=block_idx,
            family=family,
            obj_class=obj_class,
            regime_epoch=regime_epoch,
            universe_hash=universe_hash,
            handle_order=h_tuple,
            num_hypotheses=num_h,
            menu_complete=True,
            menu_digest=menu_digest,
            hypothesis_tables=hyp_tables,
            obs_receipt_table=obs_receipt_table,
            obs_menu=obs_menu,
            eval_domain=eval_domain,
            full_domain=FULL_DOMAIN_UV,
            target_template_by_h=target_templates,
            target_ast_by_h=target_asts,
            motif_tag=f"motif_{pat_kind}" if motif_slot_mode != "adverse_xor" else "adverse_xor",
            verdict_by_h=verdicts,
            full_domain_verdicts_by_h=full_domain_verdicts_by_h,
            obs_cost_mult=obs_mult,
            comp_cost_mult=comp_mult,
            acq_cost=4 * comp_mult,
            prim_cost=4 * comp_mult,
            inv_cost=1 * comp_mult,
            initial_budget=48,
            _w_true=w_true,
            _resolvable_in_theory=actual_resolvable,
        )

    def _generate_lifetime(self) -> list[ObjectiveSpec]:
        objs: list[ObjectiveSpec] = []
        perm_a = ["h0", "h1", "h2", "h3"]
        self.rng.shuffle(perm_a)
        uhash_a = stable_hash([self.split, self.lifetime_id, "WORLD_A", perm_a])[:16]

        perm_b = ["h0", "h1", "h2", "h3"]
        self.rng.shuffle(perm_b)
        if perm_b == perm_a:
            perm_b[0], perm_b[1] = perm_b[1], perm_b[0]
        uhash_b = stable_hash([self.split, self.lifetime_id, "WORLD_B", perm_b])[:16]

        for idx in range(32):
            block = idx // 8
            if self.is_legacy:
                if block == 0:
                    cls = "SYNTHESIZE_RULE" if (idx % 2 == 1) else "CERTIFY_QUERY"
                    fam = "MOTIF_REUSE" if (idx in (2, 3, 6, 7)) else "MASKED_COMP"
                    objs.append(self._make_objective(idx, 0, fam, cls, 1, uhash_a, perm_a, 16, 1, 1, motif_slot_mode="random", motif_seed=(idx % 3)))
                elif block == 1:
                    num_h = 65 if (self.lifetime_id % 4 == 0 and idx == 12) else 32
                    cls = "BRIDGE_ACQUIRE" if (idx in (9, 11, 13, 15)) else "SYNTHESIZE_RULE"
                    fam = "BRIDGE" if cls == "BRIDGE_ACQUIRE" else "PORTFOLIO_COMP"
                    objs.append(self._make_objective(idx, 1, fam, cls, 1, uhash_a, perm_a, num_h, 1, 1,
                                                     bridge_ready_tag="motif_0" if cls == "BRIDGE_ACQUIRE" else None,
                                                     motif_slot_mode="random", motif_seed=(idx % 2)))
                elif block == 2:
                    unident = idx in (18, 22)
                    trap = idx in (17, 20, 21)
                    obs_m = 2 if (idx % 2 == 0) else 1
                    comp_m = 1 if (idx % 2 == 0) else 2
                    cls = "CERTIFY_QUERY" if (unident or idx % 2 == 0) else "SYNTHESIZE_RULE"
                    fam = "OBSTRUCTION" if unident else ("TRAP_SHIFT" if trap else "MASKED_COMP")
                    objs.append(self._make_objective(idx, 2, fam, cls, 2, uhash_b, perm_b, 16, obs_m, comp_m,
                                                     unidentifiable=unident, trap_mask_coarse=trap, motif_slot_mode="random", motif_seed=10 + (idx % 3)))
                else:
                    is_return = idx >= 28
                    epoch = 3 if is_return else 2
                    uh = uhash_a if is_return else uhash_b
                    handles = perm_a if is_return else perm_b
                    cls = "SYNTHESIZE_RULE" if (idx % 2 == 1) else "CERTIFY_QUERY"
                    fam = "MOTIF_REUSE" if is_return else "PORTFOLIO_COMP"
                    objs.append(self._make_objective(idx, 3, fam, cls, epoch, uh, handles, 32, 1, 1,
                                                     motif_slot_mode="random", motif_seed=(0 if is_return else 20 + (idx % 2))))
            else:
                if block == 0:
                    cls = "SYNTHESIZE_RULE" if (idx % 2 == 1) else "CERTIFY_QUERY"
                    if idx in (1, 5):
                        fam, m_mode = "MOTIF_REUSE", "fixed_motif_0"
                    elif idx in (3, 7):
                        fam, m_mode = "PORTFOLIO_COMP", "fixed_motif_1"
                    else:
                        fam, m_mode = "MASKED_COMP", "random"
                    objs.append(self._make_objective(idx, 0, fam, cls, 1, uhash_a, perm_a, 16, 1, 1, motif_slot_mode=m_mode, motif_seed=idx))
                elif block == 1:
                    num_h = 65 if (self.lifetime_id % 4 == 0 and idx == 12) else 32
                    if idx in (9, 11, 13):
                        cls, fam, m_mode = "BRIDGE_ACQUIRE", "BRIDGE", "fixed_motif_0"
                        btag = "motif_0"
                    elif idx in (8, 10, 12):
                        cls, fam, m_mode = "SYNTHESIZE_RULE", ("MOTIF_REUSE" if idx in (8, 12) else "PORTFOLIO_COMP"), ("fixed_motif_0" if idx in (8, 12) else "fixed_motif_1")
                        btag = None
                    else:
                        cls, fam, m_mode = "SYNTHESIZE_RULE", "ADVERSE_RECRUIT", "adverse_xor"
                        btag = None
                    objs.append(self._make_objective(idx, 1, fam, cls, 1, uhash_a, perm_a, num_h, 1, 1,
                                                     bridge_ready_tag=btag, motif_slot_mode=m_mode, motif_seed=idx))
                elif block == 2:
                    unident = idx in (18, 22)
                    trap = idx in (17, 20)
                    adverse = idx in (21, 23)
                    obs_m = 2 if (idx % 2 == 0) else 1
                    comp_m = 1 if (idx % 2 == 0) else 2
                    cls = "CERTIFY_QUERY" if (unident or idx % 2 == 0) else "SYNTHESIZE_RULE"
                    if unident:
                        fam, m_mode = "OBSTRUCTION", "random"
                    elif trap:
                        fam, m_mode = "TRAP_SHIFT", "random"
                    elif adverse:
                        fam, m_mode = "ADVERSE_RECRUIT", "adverse_xor"
                    else:
                        fam, m_mode = "MOTIF_REUSE", "fixed_motif_0"
                    objs.append(self._make_objective(idx, 2, fam, cls, 2, uhash_b, perm_b, 16, obs_m, comp_m,
                                                     unidentifiable=unident, trap_mask_coarse=trap, motif_slot_mode=m_mode, motif_seed=100 + idx))
                else:
                    is_return = idx >= 28
                    epoch = 3 if is_return else 2
                    uh = uhash_a if is_return else uhash_b
                    handles = perm_a if is_return else perm_b
                    cls = "SYNTHESIZE_RULE" if (idx % 2 == 1) else "CERTIFY_QUERY"
                    if is_return and idx in (29, 31):
                        fam, m_mode = "MOTIF_REUSE", ("fixed_motif_0" if idx == 29 else "fixed_motif_1")
                    elif not is_return and idx == 25:
                        fam, m_mode = "MOTIF_REUSE", "fixed_motif_0"
                    elif idx == 27:
                        fam, m_mode = "ADVERSE_RECRUIT", "adverse_xor"
                    else:
                        fam, m_mode = "PORTFOLIO_COMP", "fixed_motif_1"
                    objs.append(self._make_objective(idx, 3, fam, cls, epoch, uh, handles, 32, 1, 1,
                                                     motif_slot_mode=m_mode, motif_seed=200 + idx))
        return objs

    def query_observation(self, obj_idx: int, obs_id: str) -> int:
        obj = self.objectives[obj_idx]
        if obs_id not in obj.obs_receipt_table:
            raise KeyError(f"Unknown obs_id {obs_id}")
        return obj.obs_receipt_table[obs_id][obj._w_true]

    def ground_truth_verdict(self, obj_idx: int) -> BDTruth:
        return self.objectives[obj_idx].verdict_by_h[self.objectives[obj_idx]._w_true]
