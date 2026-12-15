"""Constructed Organ Adapters for EDEN V02:
1. AccountableEye: Coupled SegmentedBitset feasibility tracker J_t, current-posterior split scoring,
   and Level-3 continuation checks.
2. GrimoireForgeAdapter: Quantifier-free Belnap-Dunn AST synthesis from public J_t evidence,
   bounded library probes (<= max_probe), abstraction/retention/retirement, and CapabilityAncestry.
3. H0NonNeuralCoordinator: Strong deterministic reference policy (thresholds tuned strictly on DEV).
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from eden_abi import BDTruth, CapabilityAncestry, DRORefusal, SegmentedBitset, stable_hash
from eden_engine import ast_canon, ast_depth, ast_nodes, eval_ast, unrolled_composition


@dataclass
class LibraryEntry:
    def_id: str
    ast_template: tuple
    canon_str: str
    regime_epoch: int
    universe_hash: str
    motif_tag_internal: str
    ancestry: CapabilityAncestry
    use_count: int = 0
    probe_overhead: int = 0


class AccountableEye:
    """Maintains coupled joint feasibility bitset J_t over hypothesis indices 0..M-1."""

    def __init__(self) -> None:
        self.J: SegmentedBitset | None = None
        self.admitted_receipts: list[tuple[str, int]] = []
        self.regime_epoch: int = 0
        self.universe_hash: str = ""
        self.invalidations: int = 0

    def reset_for_objective(self, pub_view: dict[str, Any]) -> None:
        new_epoch = pub_view["regime_epoch"]
        new_uhash = pub_view["universe_hash"]
        if self.regime_epoch != 0 and (new_epoch != self.regime_epoch or new_uhash != self.universe_hash):
            self.invalidations += 1
        self.regime_epoch = new_epoch
        self.universe_hash = new_uhash
        self.J = SegmentedBitset.full(pub_view["num_hypotheses"])
        self.admitted_receipts = []

    def observe(self, pub_view: dict[str, Any], obs_id: str, receipt: int) -> bool:
        assert self.J is not None
        row = pub_view["obs_receipt_table"][obs_id]
        match = SegmentedBitset.from_indices(
            self.J.size,
            [h for h in range(self.J.size) if row[h] == receipt],
        )
        new_J = self.J & match
        if new_J.is_empty():
            return False
        self.J = new_J
        self.admitted_receipts.append((obs_id, receipt))
        return True

    def surviving_indices(self) -> list[int]:
        assert self.J is not None
        return self.J.indices()

    def split_buckets(self, pub_view: dict[str, Any], obs_id: str) -> dict[int, int]:
        """Counts distinct receipt partitions induced on CURRENT posterior J_t."""
        assert self.J is not None
        row = pub_view["obs_receipt_table"][obs_id]
        buckets: dict[int, int] = {}
        for h in self.J.indices():
            r = row[h]
            buckets[r] = buckets.get(r, 0) + 1
        return buckets

    def refines_current_j(self, pub_view: dict[str, Any], obs_id: str) -> bool:
        return len(self.split_buckets(pub_view, obs_id)) >= 2

    def drift_reexpand_full(self, pub_view: dict[str, Any]) -> None:
        """Handles exogenous shift (W04 unannounced drift) by re-expanding live support J_t."""
        self.J = SegmentedBitset.full(pub_view["num_hypotheses"])
        self.admitted_receipts = []
        self.invalidations += 1


class GrimoireForgeAdapter:
    """Bounded quantifier-free Belnap-Dunn synthesis & selective library probe adapter."""

    def __init__(self, max_lib_slots: int = 4, max_probe: int = 8):
        self.max_lib_slots = max_lib_slots
        self.max_probe = max_probe
        self.library: list[LibraryEntry] = []

    def clear_library(self) -> None:
        self.library.clear()

    def valid_entries_for_scope(self, regime_epoch: int, universe_hash: str) -> list[LibraryEntry]:
        return [
            e for e in self.library
            if e.regime_epoch == regime_epoch and e.universe_hash == universe_hash
        ]

    def has_any_valid_bridge_def(self, regime_epoch: int, universe_hash: str) -> bool:
        return len(self.valid_entries_for_scope(regime_epoch, universe_hash)) > 0

    def synthesize_from_feasible(
        self,
        pub_view: dict[str, Any],
        surviving: list[int],
        expected_targets_in_J: list[tuple[int, int]] | None = None,
        depth_limit: int = 4,
    ) -> tuple[str, tuple | None, int]:
        """Searches quantifier-free ASTs (depth <= depth_limit) matching surviving hypotheses in J_t.

        Uses strictly public `hypothesis_tables` and candidate target outcomes established on J_t
        (either uniform truth across surviving hypotheses, or matching observed signature constraints).
        Returns (status: 'OK'|'INCOMPLETE'|'OBSTRUCTED', ast_or_none, probe_steps).
        """
        if not surviving:
            return "OBSTRUCTED", None, 1
        tables = pub_view["hypothesis_tables"]
        # Infer all ground atoms present in tables
        sample_tbl = tables[surviving[0]]
        handles = sorted({k[0] for k in sample_tbl.keys()})

        # Step 1: Try bounded library probe first (only matching epoch/hash, bounded <= max_probe!)
        steps = 0
        valid_lib = self.valid_entries_for_scope(pub_view["regime_epoch"], pub_view["universe_hash"])
        for entry in valid_lib[: self.max_probe]:
            steps += 1
            if expected_targets_in_J is not None:
                vals = [eval_ast(entry.ast_template, tables[h]) for h in surviving]
                if all((val.pos, val.neg) == expected_targets_in_J[h] for val, h in zip(vals, surviving)):
                    entry.use_count += 1
                    return "OK", entry.ast_template, steps

        # Step 2: Construct candidate AST from public table grammar
        # Build atomic basis from sensitive varying cells in surviving J or all table keys
        varying_atoms: list[tuple] = []
        const_atoms: list[tuple] = []
        for rh in handles:
            for u in range(4):
                for v in range(4):
                    vals = {tables[h][(rh, u, v)] for h in surviving}
                    atom = ("ATOM", rh, u, v)
                    if len(vals) > 1 or len(surviving) == 1:
                        varying_atoms.append(atom)
                    else:
                        const_atoms.append(atom)

        # Prioritize varying atoms + active eval domain atoms cleanly
        cand_atoms = varying_atoms[:6] + const_atoms[:4]
        candidates: list[tuple] = [("TRUE",), ("FALSE",)] + cand_atoms

        # Add unary NOT and binary AND/OR of depth 2..3
        for a in cand_atoms[:6]:
            candidates.append(("NOT", a))
        for i in range(min(len(cand_atoms), 5)):
            for j in range(i + 1, min(len(cand_atoms), 6)):
                a, b = cand_atoms[i], cand_atoms[j]
                candidates.append(("AND", a, b))
                candidates.append(("OR", a, b))
                candidates.append(("OR", ("NOT", a), b))
                xor_ast = ("OR", ("AND", a, ("NOT", b)), ("AND", ("NOT", a), b))
                candidates.append(xor_ast)
                candidates.append(("NOT", xor_ast))

        # Add unrolled 2-hop compositions if depth allows >= 4
        if depth_limit >= 4:
            for r1 in handles:
                for r2 in handles:
                    for u, v in pub_view["eval_domain"][:3]:
                        comp = unrolled_composition(r1, r2, u, v, n_slots=4)
                        candidates.append(comp)
                        if depth_limit >= 5:
                            candidates.append(("OR", comp, cand_atoms[0] if cand_atoms else ("TRUE",)))

        # Evaluate candidates over surviving J_t
        for ast in candidates:
            if ast_depth(ast) > depth_limit:
                continue
            steps += 1
            if expected_targets_in_J is not None:
                ok = True
                for h in surviving:
                    val = eval_ast(ast, tables[h])
                    if (val.pos, val.neg) != expected_targets_in_J[h]:
                        ok = False
                        break
                if ok:
                    return "OK", ast, steps

        return "INCOMPLETE", None, steps

    def retain_entry(
        self,
        ast_node: tuple,
        regime_epoch: int,
        universe_hash: str,
        receipts: list[tuple[str, int]],
        inv_deps: list[str],
        authority_event: str,
    ) -> tuple[bool, LibraryEntry | None]:
        """Admits a verified AST into bounded persistent library; evicts oldest least-used if full."""
        cstr = ast_canon(ast_node)
        for e in self.library:
            if e.canon_str == cstr and e.regime_epoch == regime_epoch and e.universe_hash == universe_hash:
                return True, e  # already retained cleanly

        if len(self.library) >= self.max_lib_slots:
            # Selective replacement (ARCH-V §4): evict stale/lowest-use entry
            self.library.sort(key=lambda e: (e.regime_epoch == regime_epoch and e.universe_hash == universe_hash, e.use_count))
            self.library.pop(0)

        did = f"def_{len(self.library)}_{stable_hash([cstr, regime_epoch, universe_hash])[:8]}"
        anc = CapabilityAncestry(
            def_id=did,
            executable_deps=[],
            evidential_receipts=[f"{oid}={r}" for oid, r in receipts],
            investigative_deps=list(inv_deps),
            authority_event=authority_event,
            dependency_epoch=regime_epoch,
        )
        entry = LibraryEntry(
            def_id=did,
            ast_template=ast_node,
            canon_str=cstr,
            regime_epoch=regime_epoch,
            universe_hash=universe_hash,
            motif_tag_internal="",
            ancestry=anc,
        )
        self.library.append(entry)
        return True, entry

    def retire_stale_or_slot(self, slot_idx: int) -> bool:
        if 0 <= slot_idx < len(self.library):
            self.library.pop(slot_idx)
            return True
        return False


class H0NonNeuralCoordinator:
    """Deterministic integrated non-neural coordinator (info-gain + cost heuristic + bounded retention)."""

    def __init__(self, acquire_in_block1_2: bool = True, max_probe_cost: int = 8):
        self.acquire_in_block1_2 = acquire_in_block1_2
        self.max_probe_cost = max_probe_cost

    def select_action(
        self,
        legal_actions: list[tuple[int, dict[str, Any]]],
        eye: AccountableEye,
        forge: GrimoireForgeAdapter,
        pub_view: dict[str, Any],
        state_summary: dict[str, Any],
    ) -> int:
        """Selects legal candidate index using exact splitting gain per cost + amortized retention."""
        # 1. If a transactional DRO is pending, advance cleanly
        for idx, act in legal_actions:
            if act["op_family"] == "ADVANCE_PENDING":
                return idx

        is_established = state_summary["verdict_established"]
        has_valid_lib = state_summary["has_valid_lib"]
        has_ast_ready = state_summary["has_ast_ready"]
        obj_class = pub_view["obj_class"]

        # 2. Retain useful library entry early in Block 1/2 to unlock Block 2 bridges & reuse
        if self.acquire_in_block1_2 and is_established and not has_valid_lib and pub_view["block_idx"] in (0, 1):
            for idx, act in legal_actions:
                if act["op_family"] == "ACQUIRE_DEF":
                    return idx

        # 3. If established & synthesis goal needs AST, try valid lib once else construct cleanly
        if is_established:
            if obj_class == "SYNTHESIZE_RULE" and not has_ast_ready:
                if has_valid_lib and not state_summary.get("invoke_failed_this_obj", False):
                    for idx, act in legal_actions:
                        if act["op_family"] == "INVOKE_DEF":
                            return idx
                for idx, act in legal_actions:
                    if act["op_family"] == "SYNTH_CONSTRUCT":
                        return idx
            # Submit certified query or certified AST!
            for idx, act in legal_actions:
                if act["op_family"] in ("COMMIT_AST", "COMMIT_QUERY"):
                    return idx

        # 4. Otherwise pick observation maximizing expected uncertainty split per cost unit!
        best_score = -1.0
        best_idx = None
        surv_n = max(1, len(eye.surviving_indices()))
        for idx, act in legal_actions:
            if act["op_family"] != "OBS":
                continue
            oid = act["args"][0]
            buckets = eye.split_buckets(pub_view, oid)
            if len(buckets) < 2:
                continue
            # Expected reduction fraction in |J| divided by actual cost (uses discounted bridge cost when available!)
            exp_rem = sum((c * c) / surv_n for c in buckets.values())
            gain = float(surv_n - exp_rem)
            cost = max(1, act["expected_cost"])
            score = gain / float(cost)
            if obj_class == "SYNTHESIZE_RULE" and oid == "obs_output":
                score *= 0.05  # Fallback only if probes cannot disambiguate
            if score > best_score:
                best_score = score
                best_idx = idx

        if best_idx is not None:
            return best_idx

        # 5. If no splitting observation exists and not established -> lawful DEFER!
        for idx, act in legal_actions:
            if act["op_family"] == "DEFER":
                return idx

        return legal_actions[0][0]
