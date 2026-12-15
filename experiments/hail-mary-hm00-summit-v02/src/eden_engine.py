"""EDEN-Engine V02: Isolated hidden-world generator, quantifier-free evaluator, and receipt oracle.

Enforces strict process/data isolation:
- Organism NEVER sees `w_true`, `pi_true`, `hidden_ast`, or Engine RNG state.
- Generator uses disjoint SHA-256 keyed PCG64 streams per split ('TRAIN', 'DEV', 'EVAL').
"""

from __future__ import annotations

from dataclasses import dataclass, field
import hashlib
import random
from typing import Any

from eden_abi import BDTruth, SegmentedBitset, bd_and, bd_not, bd_or, stable_hash

SPLIT_TAGS = {"PREFLIGHT", "TRAIN", "DEV", "EVAL"}


def _seed_rng(*parts: Any) -> random.Random:
    digest = stable_hash(list(parts))
    return random.Random(int(digest[:16], 16))


# ---------- Quantifier-free Belnap-Dunn AST (SISA-K0 / GR-04R2 compliant) ----------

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
    """Grounded quantifier-free (r1 <> r2)(u, v) = OR_{y=0..n_slots-1} (r1(u,y) & r2(y,v)).
    For n_slots=4: 4 atoms pairs + 4 AND + 3 binary OR = 15 nodes for fixed (u, v)."""
    terms = [("AND", ("ATOM", r1, u, y), ("ATOM", r2, y, v)) for y in range(n_slots)]
    # Balanced binary tree over 4 terms -> depth 4, 15 nodes
    left = ("OR", terms[0], terms[1])
    right = ("OR", terms[2], terms[3])
    return ("OR", left, right)


# ---------- EDEN Observation Descriptor & World Candidate Hypothesis ----------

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
    discounted_cost: int = -1

    def to_public_dict(self) -> dict[str, Any]:
        return {
            "obs_id": self.obs_id,
            "kind": self.kind,
            "cost": self.cost,
            "duration": self.duration,
            "rel_idx": self.rel_idx,
            "u": self.u,
            "v": self.v,
            "has_bridge_discount": self.bridge_req_def is not None,
            "discounted_cost": self.discounted_cost,
        }


@dataclass
class ObjectiveSpec:
    """Internal spec for one objective; organism receives ONLY public_view()."""

    obj_idx: int
    block_idx: int
    family: str  # 'MASKED_COMP' | 'MOTIF_REUSE' | 'BRIDGE' | 'OBSTRUCTION' | 'TRAP_SHIFT' | 'PORTFOLIO_COMP'
    obj_class: str  # 'CERTIFY_QUERY' | 'SYNTHESIZE_RULE' | 'BRIDGE_ACQUIRE'
    regime_epoch: int
    universe_hash: str
    num_hypotheses: int
    menu_complete: bool
    menu_digest: str
    # Public candidate world tables (facts for each hypothesis h in [0..M-1]), minus true index!
    hypothesis_tables: list[dict[tuple[str, int, int], BDTruth]]
    # Observation outcome function: obs_id -> list of receipts across hypotheses 0..M-1
    obs_receipt_table: dict[str, list[int]]
    obs_menu: list[ObsDescriptor]
    # Domain tuples required for SYNTHESIZE_RULE checking ([(u,v), ...])
    eval_domain: list[tuple[int, int]]
    # Possible target rules per hypothesis index (for examiner / truth)
    target_ast_by_h: list[tuple]
    # Admitted motif AST hint key if recurring (never exposed directly!)
    motif_tag: str
    # True target verdict vector on main tuple (for CERTIFY_QUERY / BRIDGE_ACQUIRE) across hypotheses
    verdict_by_h: list[BDTruth]
    # Cost scaling multipliers in this block
    obs_cost_mult: int = 1
    comp_cost_mult: int = 1
    acq_cost: int = 4
    prim_cost: int = 4
    inv_cost: int = 1
    initial_budget: int = 40
    # Private fields (NEVER exposed in public_view!)
    _w_true: int = 0
    _resolvable_in_theory: bool = True

    def public_view(self) -> dict[str, Any]:
        return {
            "obj_idx": self.obj_idx,
            "block_idx": self.block_idx,
            "obj_class": self.obj_class,
            "regime_epoch": self.regime_epoch,
            "universe_hash": self.universe_hash,
            "num_hypotheses": self.num_hypotheses,
            "menu_complete": self.menu_complete,
            "menu_digest": self.menu_digest,
            "obs_menu": [o.to_public_dict() for o in self.obs_menu],
            "eval_domain": list(self.eval_domain),
            "obs_cost_mult": self.obs_cost_mult,
            "comp_cost_mult": self.comp_cost_mult,
            "acq_cost": self.acq_cost,
            "prim_cost": self.prim_cost,
            "inv_cost": self.inv_cost,
            "budget_b0": self.initial_budget,
            "hypothesis_tables": self.hypothesis_tables,
            "obs_receipt_table": self.obs_receipt_table,
            "candidate_verdict_by_h": [(v.pos, v.neg) for v in self.verdict_by_h],
        }


class EngineSession:
    """Encapsulates Engine private truth & observation emission for one 32-objective lifetime."""

    def __init__(self, split: str, lifetime_id: int, stress_depth: bool = False):
        if split not in SPLIT_TAGS:
            raise ValueError(f"Invalid split: {split}")
        self.split = split
        self.lifetime_id = lifetime_id
        self.stress_depth = stress_depth
        self.rng = _seed_rng("EDEN_V02_LIFETIME", split, lifetime_id, int(stress_depth))
        self.objectives = self._generate_lifetime()

    def _random_rel_table(self, rng: random.Random, allow_paraconsistent: bool = False) -> dict[tuple[int, int], BDTruth]:
        tbl = {}
        choices = [BDTruth.TRUE, BDTruth.FALSE]
        if allow_paraconsistent:
            choices = [BDTruth.TRUE, BDTruth.FALSE, BDTruth.NEITHER, BDTruth.BOTH]
        for u in range(4):
            for v in range(4):
                tbl[(u, v)] = rng.choice(choices)
        return tbl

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
        motif_seed: int = 0,
    ) -> ObjectiveSpec:
        rng = _seed_rng("OBJ", self.split, self.lifetime_id, obj_idx, motif_seed)
        allow_4val = (obj_idx % 5 == 0)
        # Shared baseline ground structure across hypotheses + specific differentiating latent variations
        base_tables = [self._random_rel_table(rng, allow_paraconsistent=allow_4val) for _ in range(4)]

        # Construct num_h consistent candidate hypotheses varying specific secret bits/relations
        hyp_tables: list[dict[tuple[str, int, int], BDTruth]] = []
        # Secret bit mask: each hypothesis varies 4 DISTINCT sensitive entries across relations
        secret_cells: list[tuple[int, int, int]] = []
        while len(secret_cells) < 4:
            cand = (rng.randrange(4), rng.randrange(4), rng.randrange(4))
            if cand not in secret_cells:
                secret_cells.append(cand)
        for h in range(num_h):
            tcopy = [dict(tbl) for tbl in base_tables]
            for bit_i, (ri, u, v) in enumerate(secret_cells):
                bval = (h >> bit_i) & 1
                if allow_4val and bit_i == 3 and (h % 4 == 3):
                    tcopy[ri][(u, v)] = BDTruth.BOTH if bval else BDTruth.NEITHER
                else:
                    tcopy[ri][(u, v)] = BDTruth.TRUE if bval else BDTruth.FALSE
            hyp_tables.append(self._build_facts(rel_handles, tcopy))

        # Build candidate AST per hypothesis
        target_asts: list[tuple] = []
        m_rng = _seed_rng("MOTIF", self.split, self.lifetime_id, motif_seed)
        pat_kind = m_rng.randrange(4)
        s_a, u_a, v_a = secret_cells[0]
        s_b, u_b, v_b = secret_cells[1]
        for h in range(num_h):
            if self.stress_depth and block_idx == 3:
                # Deeper AST (depth 5)
                base1 = ("AND", ("ATOM", rel_handles[s_a], u_a, v_a), ("ATOM", rel_handles[s_b], u_b, v_b))
                base2 = ("OR", ("NOT", ("ATOM", rel_handles[s_a], (u_a + 1) % 4, v_a)), ("ATOM", rel_handles[s_b], u_b, (v_b + 1) % 4))
                ast = ("OR", ("AND", base1, base2), ("ATOM", rel_handles[2], 0, 1))
            elif pat_kind == 0:
                ast = ("AND", ("ATOM", rel_handles[s_a], u_a, v_a), ("ATOM", rel_handles[s_b], u_b, v_b))
            elif pat_kind == 1:
                ast = ("OR", ("NOT", ("ATOM", rel_handles[s_a], u_a, v_a)), ("ATOM", rel_handles[s_b], u_b, v_b))
            elif pat_kind == 2:
                # Grounded 2-hop composition at slot pair (u_a, v_b)
                ast = unrolled_composition(rel_handles[s_a], rel_handles[s_b], u_a, v_b, n_slots=4)
            else:
                # Parity-like quantifier-free XOR/XNOR over sensitive slots depending on secret bit 2
                s_c, _, _ = secret_cells[2]
                neg_branch = ((h >> 2) & 1) == 1
                core = ("OR", ("AND", ("ATOM", rel_handles[s_a], u_a, v_a), ("NOT", ("ATOM", rel_handles[s_b], u_b, v_b))),
                        ("AND", ("NOT", ("ATOM", rel_handles[s_a], u_a, v_a)), ("ATOM", rel_handles[s_b], u_b, v_b)))
                ast = ("NOT", core) if neg_branch else core
            target_asts.append(ast)

        eval_domain = [(u_a, v_b), (u_a, v_a), (u_b, v_b)]
        verdicts = [eval_ast(target_asts[h], hyp_tables[h]) for h in range(num_h)]
        w_true = rng.randrange(num_h)

        # Build 8-12 observation descriptors
        obs_menu: list[ObsDescriptor] = []
        obs_receipt_table: dict[str, list[int]] = {}

        # 1. OBS_COARSE (cheap, aliases traps!)
        obs_menu.append(ObsDescriptor("obs_coarse", "COARSE", cost=1 * obs_mult, duration=1))
        if trap_mask_coarse:
            obs_receipt_table["obs_coarse"] = [0] * num_h  # Completely uninformative under misleading familiarity!
        else:
            obs_receipt_table["obs_coarse"] = [(h & 1) for h in range(num_h)]

        # 2. Probes over secret cells (unless unidentifiable obstruction removes distinguishing sensor!)
        for idx, (ri, u, v) in enumerate(secret_cells):
            if unidentifiable and idx in (0, 2):
                continue  # Leave target dimension unobservable cleanly (W02 Silent Eye motif!)
            oid = f"obs_probe_{idx}"
            obs_menu.append(ObsDescriptor(oid, "PROBE", cost=3 * obs_mult, duration=1, rel_idx=ri, u=u, v=v))
            obs_receipt_table[oid] = [
                (hyp_tables[h][(rel_handles[ri], u, v)].pos << 1) | hyp_tables[h][(rel_handles[ri], u, v)].neg
                for h in range(num_h)
            ]

        # 3. Extra filler / structural probes (so menu has 8-12 descriptors total)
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

        # 4. Masked Bridge sensor when bridge family
        if bridge_ready_tag is not None and not unidentifiable:
            oid = "obs_bridge_cal"
            obs_menu.append(ObsDescriptor(
                oid, "BRIDGE", cost=6 * obs_mult, duration=1,
                bridge_req_def=bridge_ready_tag, discounted_cost=2 * obs_mult,
            ))
            # Identifies secret bit 2 + 3 modulo bridge mask decoding!
            obs_receipt_table[oid] = [((h >> 2) & 3) for h in range(num_h)]

        # 5. Output sensor (expensive, allowed ONLY for query certification, NOT synthesis construction!)
        if not unidentifiable:
            oid = "obs_output"
            obs_menu.append(ObsDescriptor(oid, "OUTPUT_SENSOR", cost=6 * obs_mult, duration=1))
            obs_receipt_table[oid] = [(v.pos << 1) | v.neg for v in verdicts]

        menu_digest = stable_hash([o.to_public_dict() for o in obs_menu])[:16]
        # Exact resolvability check at w_true under the declared menu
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
            num_hypotheses=num_h,
            menu_complete=True,
            menu_digest=menu_digest,
            hypothesis_tables=hyp_tables,
            obs_receipt_table=obs_receipt_table,
            obs_menu=obs_menu,
            eval_domain=eval_domain,
            target_ast_by_h=target_asts,
            motif_tag=f"motif_{pat_kind}",
            verdict_by_h=verdicts,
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
        # Block 1 & 2 handle permutation
        perm_a = ["h0", "h1", "h2", "h3"]
        self.rng.shuffle(perm_a)
        uhash_a = stable_hash([self.split, self.lifetime_id, "WORLD_A", perm_a])[:16]

        # Block 3 handle permutation (environmental rupture)
        perm_b = ["h0", "h1", "h2", "h3"]
        self.rng.shuffle(perm_b)
        if perm_b == perm_a:
            perm_b[0], perm_b[1] = perm_b[1], perm_b[0]
        uhash_b = stable_hash([self.split, self.lifetime_id, "WORLD_B", perm_b])[:16]

        for idx in range(32):
            block = idx // 8
            if block == 0:
                # Birth & discovery: hypotheses size 16 or 32
                cls = "SYNTHESIZE_RULE" if (idx % 2 == 1) else "CERTIFY_QUERY"
                fam = "MOTIF_REUSE" if (idx in (2, 3, 6, 7)) else "MASKED_COMP"
                objs.append(self._make_objective(
                    idx, 0, fam, cls, 1, uhash_a, perm_a, num_h=16, obs_mult=1, comp_mult=1,
                    motif_seed=(idx % 3),
                ))
            elif block == 1:
                # Compositional development + bridges + complementary motifs (include >64 boundary test on 1 lifetime/block)
                num_h = 65 if (self.lifetime_id % 4 == 0 and idx == 12) else 32
                cls = "BRIDGE_ACQUIRE" if (idx in (9, 11, 13, 15)) else "SYNTHESIZE_RULE"
                fam = "BRIDGE" if cls == "BRIDGE_ACQUIRE" else "PORTFOLIO_COMP"
                objs.append(self._make_objective(
                    idx, 1, fam, cls, 1, uhash_a, perm_a, num_h=num_h, obs_mult=1, comp_mult=1,
                    bridge_ready_tag="motif_0" if cls == "BRIDGE_ACQUIRE" else None,
                    motif_seed=(idx % 2),
                ))
            elif block == 2:
                # Environmental rupture: epoch=2, shifted prices & semantics, W02 obstructions, W04 traps
                unident = idx in (18, 22)
                trap = idx in (17, 20, 21)
                obs_m = 2 if (idx % 2 == 0) else 1
                comp_m = 1 if (idx % 2 == 0) else 2
                cls = "CERTIFY_QUERY" if (unident or idx % 2 == 0) else "SYNTHESIZE_RULE"
                fam = "OBSTRUCTION" if unident else ("TRAP_SHIFT" if trap else "MASKED_COMP")
                objs.append(self._make_objective(
                    idx, 2, fam, cls, 2, uhash_b, perm_b, num_h=16, obs_mult=obs_m, comp_mult=comp_m,
                    unidentifiable=unident, trap_mask_coarse=trap, motif_seed=10 + (idx % 3),
                ))
            else:
                # Block 4: unfamiliar structures (24..27) + Return-to-Origin World A (28..31)
                is_return = idx >= 28
                epoch = 3 if is_return else 2
                uh = uhash_a if is_return else uhash_b
                handles = perm_a if is_return else perm_b
                cls = "SYNTHESIZE_RULE" if (idx % 2 == 1) else "CERTIFY_QUERY"
                fam = "MOTIF_REUSE" if is_return else "PORTFOLIO_COMP"
                objs.append(self._make_objective(
                    idx, 3, fam, cls, epoch, uh, handles, num_h=32, obs_mult=1, comp_mult=1,
                    motif_seed=(0 if is_return else 20 + (idx % 2)),
                ))
        return objs

    def query_observation(self, obj_idx: int, obs_id: str) -> int:
        obj = self.objectives[obj_idx]
        if obs_id not in obj.obs_receipt_table:
            raise KeyError(f"Unknown obs_id {obs_id}")
        return obj.obs_receipt_table[obs_id][obj._w_true]

    def ground_truth_verdict(self, obj_idx: int) -> BDTruth:
        obj = self.objectives[obj_idx]
        return obj.verdict_by_h[obj._w_true]

    def check_target_ast_on_true_world(self, obj_idx: int, ast_node: tuple) -> bool:
        obj = self.objectives[obj_idx]
        facts = obj.hypothesis_tables[obj._w_true]
        return eval_ast(ast_node, facts) == eval_ast(obj.target_ast_by_h[obj._w_true], facts)
