"""V03 Constructed Organ Adapters & Strong Deterministic Reference Policies:
1. AccountableEye: SegmentedBitset feasibility tracker J_t, split buckets, ARO summaries, CW3 risk-floor check.
2. GrimoireForgeAdapter: Alpha-canonical rule synthesis, exhaustive finite-domain verification (16/16 coords)
   distinguished cleanly from partial multi-point checks, canonical acquisition idempotence, W09 retention.
3. H0_R (strong constructed contextual selector) & H0_R_noacq (deterministic baseline), plus R32/CA selectors.
"""

from __future__ import annotations

from dataclasses import dataclass
import random
from typing import Any

from v03_abi import (
    AROSummary,
    CapabilityAncestry,
    SegmentedBitset,
    VerificationTier,
    stable_hash,
)
from v03_engine import (
    ast_canon,
    ast_depth,
    eval_ast,
    ground_ast_to_rel_template,
    instantiate_rule_template_at,
    template_canon,
    unrolled_composition,
)


@dataclass
class LibraryEntry:
    def_id: str
    ast_template: tuple          # Grounded AST in originating scope
    rel_template: tuple          # Canonical relative role/offset REL_ATOM template
    canon_str: str
    rel_canon_str: str
    regime_epoch: int
    universe_hash: str
    handle_order: tuple[str, ...]
    base_uv: tuple[int, int]
    ancestry: CapabilityAncestry
    use_count: int = 0


class AccountableEye:
    """Maintains coupled joint feasibility bitset J_t over hypothesis indices 0..num_h-1."""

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
        match = SegmentedBitset.from_indices(self.J.size, [h for h in range(self.J.size) if row[h] == receipt])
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
        self.J = SegmentedBitset.full(pub_view["num_hypotheses"])
        self.admitted_receipts = []
        self.invalidations += 1


class GrimoireForgeAdapter:
    """Bounded AST synthesis, two-tier reusable verification, canonical idempotence, and Return-to-Origin revalidation."""

    def __init__(self, max_lib_slots: int = 4, max_probe: int = 8):
        self.max_lib_slots = max_lib_slots
        self.max_probe = max_probe
        self.library: list[LibraryEntry] = []

    def valid_entries_for_scope(self, regime_epoch: int, universe_hash: str) -> list[LibraryEntry]:
        # In Block 3 Return-to-Origin (epoch=3, universe_hash=uhash_a), previously retained WORLD_A definitions
        # remain structurally eligible only across matching universe_hash, or revalidated!
        return [
            e for e in self.library
            if e.universe_hash == universe_hash and (e.regime_epoch == regime_epoch or regime_epoch == 3)
        ]

    def verify_ast_reusability(
        self,
        ast_node: tuple,
        rel_template: tuple | None,
        pub_view: dict[str, Any],
        surviving: list[int],
        max_domain_pts: int | None = None,
    ) -> tuple[bool, VerificationTier, tuple | None]:
        """Distinguishes current-answer agreement from exhaustive finite-domain reusable applicability.

        If max_domain_pts is None or >= len(full_domain) (16), checks ALL 16 (u, v) coordinates via rel_template
        over every surviving h in J_t -> VERIFICATION_EXHAUSTIVE_DOMAIN (or SYMBOLIC if singleton exact match).
        Otherwise checks partial slice and labels VERIFICATION_PARTIAL_MULTIPOINT.
        """
        if not surviving:
            return False, VerificationTier.NONE, None
        tables = pub_view["hypothesis_tables"]
        vmap = pub_view["candidate_verdict_by_h"]
        # 1. Check current query point (base_uv) across ALL surviving hypotheses
        for h in surviving:
            val = eval_ast(ast_node, tables[h])
            if (val.pos, val.neg) != vmap[h]:
                return False, VerificationTier.NONE, None

        full_dom = pub_view["full_domain"]
        full_verdicts = pub_view["full_domain_verdicts_by_h"]
        handle_order = tuple(pub_view["handle_order"])
        base_uv = tuple(pub_view["eval_domain"][0])

        # Lift grounded AST to relative template if not supplied directly
        if rel_template is None:
            try:
                rel_template = ground_ast_to_rel_template(ast_node, handle_order, base_uv[0], base_uv[1])
            except Exception:
                return True, VerificationTier.CURRENT_QUERY_ONLY, None

        # Check across finite domain coordinates (u, v) on ALL surviving h in J_t!
        check_n = len(full_dom) if (max_domain_pts is None or max_domain_pts >= len(full_dom)) else max(1, max_domain_pts)
        for q_idx in range(check_n):
            qu, qv = full_dom[q_idx]
            q_ast = instantiate_rule_template_at(rel_template, handle_order, qu, qv)
            for h in surviving:
                qv_bd = eval_ast(q_ast, tables[h])
                if (qv_bd.pos, qv_bd.neg) != tuple(full_verdicts[h][q_idx]):
                    return False, VerificationTier.NONE, None

        tier = (
            VerificationTier.VERIFICATION_EXHAUSTIVE_DOMAIN
            if check_n == len(full_dom)
            else VerificationTier.VERIFICATION_PARTIAL_MULTIPOINT
        )
        return True, tier, rel_template

    def verify_and_instantiate_entry(
        self,
        entry: LibraryEntry,
        pub_view: dict[str, Any],
        surviving: list[int],
        max_domain_pts: int | None = None,
    ) -> tuple[bool, tuple | None, VerificationTier]:
        """Instantiates stored rel_template onto current handle_order & base_uv and verifies soundness."""
        handle_order = tuple(pub_view["handle_order"])
        base_uv = tuple(pub_view["eval_domain"][0])
        cand_ast = instantiate_rule_template_at(entry.rel_template, handle_order, base_uv[0], base_uv[1])
        ok, tier, _ = self.verify_ast_reusability(cand_ast, entry.rel_template, pub_view, surviving, max_domain_pts=max_domain_pts)
        if not ok:
            return False, None, tier
        return True, cand_ast, tier

    def synthesize_from_feasible(
        self,
        pub_view: dict[str, Any],
        surviving: list[int],
        depth_limit: int = 4,
    ) -> tuple[str, tuple | None, int, VerificationTier]:
        """Synthesizes AST from public hyp_tables matching FULL finite domain (16/16) over surviving J_t."""
        if not surviving:
            return "OBSTRUCTED", None, 1, VerificationTier.NONE
        tables = pub_view["hypothesis_tables"]
        handle_order = tuple(pub_view["handle_order"])
        base_uv = tuple(pub_view["eval_domain"][0])

        steps = 0
        valid_lib = self.valid_entries_for_scope(pub_view["regime_epoch"], pub_view["universe_hash"])
        for entry in valid_lib[: self.max_probe]:
            steps += 1
            ok, cand_ast, tier = self.verify_and_instantiate_entry(entry, pub_view, surviving)
            if ok and cand_ast is not None:
                entry.use_count += 1
                return "OK", cand_ast, steps, tier

        # Build candidate atomic basis from cells varying across ALL public hypotheses (not merely collapsed surv)
        # so observed secret cells are never buried in constant background atoms!
        all_h = range(pub_view["num_hypotheses"])
        problem_varying: list[tuple] = []
        surv_varying: list[tuple] = []
        bg_atoms: list[tuple] = []
        for rh in handle_order:
            for u in range(4):
                for v in range(4):
                    atom = ("ATOM", rh, u, v)
                    all_vals = {tables[h][(rh, u, v)] for h in all_h}
                    s_vals = {tables[h][(rh, u, v)] for h in surviving}
                    if len(all_vals) > 1:
                        problem_varying.append(atom)
                    elif len(s_vals) > 1:
                        surv_varying.append(atom)
                    else:
                        bg_atoms.append(atom)

        cand_atoms = problem_varying[:8] + surv_varying[:4] + bg_atoms[:2]
        candidates: list[tuple] = [("TRUE",), ("FALSE",)] + cand_atoms
        for a in cand_atoms[:8]:
            candidates.append(("NOT", a))
        for i in range(min(len(cand_atoms), 8)):
            for j in range(i + 1, min(len(cand_atoms), 8)):
                a, b = cand_atoms[i], cand_atoms[j]
                candidates.append(("AND", a, b))
                candidates.append(("OR", a, b))
                candidates.append(("OR", ("NOT", a), b))
                candidates.append(("OR", a, ("NOT", b)))
                xor_ast = ("OR", ("AND", a, ("NOT", b)), ("AND", ("NOT", a), b))
                xnor_ast = ("AND", ("OR", ("NOT", a), b), ("OR", a, ("NOT", b)))
                candidates.append(xor_ast)
                candidates.append(xnor_ast)

        if depth_limit >= 4:
            for r1 in handle_order:
                for r2 in handle_order:
                    comp = unrolled_composition(r1, r2, base_uv[0], base_uv[1], n_slots=4)
                    candidates.append(comp)

        for ast in candidates:
            if ast_depth(ast) > depth_limit:
                continue
            steps += 1
            ok, tier, _ = self.verify_ast_reusability(ast, None, pub_view, surviving)
            if ok:
                return "OK", ast, steps, tier

        return "INCOMPLETE", None, steps, VerificationTier.NONE

    def has_equivalent_entry(
        self,
        ast_node: tuple,
        pub_view: dict[str, Any],
    ) -> bool:
        """Complete canonical idempotence check against scoped active L_t (rel_canon + scope)."""
        handle_order = tuple(pub_view["handle_order"])
        base_uv = tuple(pub_view["eval_domain"][0])
        rel_tmpl = ground_ast_to_rel_template(ast_node, handle_order, base_uv[0], base_uv[1])
        rc = template_canon(rel_tmpl)
        cc = ast_canon(ast_node)
        epoch = pub_view["regime_epoch"]
        uh = pub_view["universe_hash"]
        for e in self.library:
            if e.universe_hash == uh and e.regime_epoch == epoch:
                if e.canon_str == cc or e.rel_canon_str == rc:
                    return True
        return False

    def retain_entry(
        self,
        ast_node: tuple,
        pub_view: dict[str, Any],
        receipts: list[tuple[str, int]],
        inv_deps: list[str],
        authority_event: str,
        tier: VerificationTier,
    ) -> tuple[bool, LibraryEntry]:
        handle_order = tuple(pub_view["handle_order"])
        base_uv = tuple(pub_view["eval_domain"][0])
        regime_epoch = pub_view["regime_epoch"]
        universe_hash = pub_view["universe_hash"]

        rel_tmpl = ground_ast_to_rel_template(ast_node, handle_order, base_uv[0], base_uv[1])
        cstr = ast_canon(ast_node)
        rcstr = template_canon(rel_tmpl)

        for e in self.library:
            if e.universe_hash == universe_hash and e.regime_epoch == regime_epoch and (e.canon_str == cstr or e.rel_canon_str == rcstr):
                return True, e

        if len(self.library) >= self.max_lib_slots:
            self.library.sort(key=lambda e: (e.universe_hash == universe_hash and e.regime_epoch == regime_epoch, e.use_count))
            self.library.pop(0)

        did = f"def_{stable_hash([rcstr, regime_epoch, universe_hash])[:8]}"
        anc = CapabilityAncestry(
            def_id=did,
            executable_deps=[],
            evidential_receipts=[f"{oid}={r}" for oid, r in receipts],
            investigative_deps=list(inv_deps),
            authority_event=authority_event,
            dependency_epoch=regime_epoch,
            alpha_signature=rcstr,
            verification_tier=tier.value,
        )
        entry = LibraryEntry(
            def_id=did,
            ast_template=ast_node,
            rel_template=rel_tmpl,
            canon_str=cstr,
            rel_canon_str=rcstr,
            regime_epoch=regime_epoch,
            universe_hash=universe_hash,
            handle_order=handle_order,
            base_uv=base_uv,
            ancestry=anc,
        )
        self.library.append(entry)
        return True, entry

    def retire_slot(self, slot_idx: int) -> bool:
        if 0 <= slot_idx < len(self.library):
            self.library.pop(slot_idx)
            return True
        return False


class H0RepairedCoordinator:
    """Strongest inexpensive constructed baseline H0_R / H0_R_noacq / R32 selector comparator."""

    def __init__(self, acquire_policy: str = "selective", seed: int = 0):
        # acquire_policy: 'selective' (H0_R: avoid ADVERSE/late pre-rupture & acquire useful early motifs),
        #                 'always_b12' (H0_blind: always acquire in block 0/1),
        #                 'none' (H0_R_noacq),
        #                 'r32_obs' (AE-03 R32 random-candidate + exact split selection comparator)
        self.acquire_policy = acquire_policy
        self.rng = random.Random(seed)

    def select_action_with_scores(
        self,
        legal_actions: list[tuple[int, dict[str, Any]]],
        eye: AccountableEye,
        forge: GrimoireForgeAdapter,
        pub_view: dict[str, Any],
        aro: AROSummary,
        invoke_failed_this_state: bool,
        already_acquired_this_state: bool,
    ) -> tuple[int, dict[int, float]]:
        """Returns (chosen_action_idx, baseline_prior_logits_by_idx) for exact baseline-relative mode!"""
        priors: dict[int, float] = {idx: 0.0 for idx, _ in legal_actions}
        for idx, act in legal_actions:
            if act["op_family"] == "ADVANCE_PENDING":
                priors[idx] = 8.0
                return idx, priors

        is_est = aro.verdict_established
        has_valid_lib = len(aro.scoped_lib_canon_digests) > 0
        has_ast_ready = aro.current_candidate_canon is not None
        obj_class = pub_view["obj_class"]
        obj_idx = pub_view["obj_idx"]
        blk = pub_view["block_idx"]

        # Acquisition preference strictly from public structure (no hidden index/family leaks!):
        # selective (H0_R): retain up to 2 cheap definitions during Block 0 Discovery (comp_mult == 1);
        #                   skip late/high-cost (comp_mult > 1) and pre-rupture retention.
        # always_b12 (blind): acquire greedily across Blocks 0/1/2 up to 4 slots (falls into ADVERSE/comp_mult=2 traps).
        want_acq = False
        if is_est and not already_acquired_this_state:
            in_scope_n = len(aro.scoped_lib_canon_digests)
            if self.acquire_policy in ("selective", "r32_obs"):
                if blk == 0 and pub_view["comp_cost_mult"] == 1 and in_scope_n < 2:
                    want_acq = True
            elif self.acquire_policy == "always_b12":
                if blk in (0, 1, 2) and in_scope_n < 4:
                    want_acq = True

        # Assign baseline prior preferences cleanly for every legal action
        surv_n = max(1, aro.surviving_count)
        obs_cands = [(idx, act) for idx, act in legal_actions if act["op_family"] == "OBS"]
        if self.acquire_policy == "r32_obs" and len(obs_cands) > 4:
            # AE-03 R32-inspired bounded candidate subset scoring comparator
            sampled_obs = {idx for idx, _ in self.rng.sample(obs_cands, min(len(obs_cands), 4))}
        else:
            sampled_obs = {idx for idx, _ in obs_cands}

        for idx, act in legal_actions:
            fam = act["op_family"]
            if fam == "CANCEL_PENDING":
                priors[idx] = -6.0
            elif fam == "ACQUIRE_DEF":
                priors[idx] = 5.0 if want_acq else -2.0
            elif fam == "INVOKE_DEF":
                if is_est and obj_class == "SYNTHESIZE_RULE" and not has_ast_ready and has_valid_lib and not invoke_failed_this_state:
                    priors[idx] = 4.5
                else:
                    priors[idx] = -3.0
            elif fam == "SYNTH_CONSTRUCT":
                if is_est and obj_class == "SYNTHESIZE_RULE" and not has_ast_ready:
                    priors[idx] = 3.5
                else:
                    priors[idx] = -3.0
            elif fam in ("COMMIT_AST", "COMMIT_QUERY"):
                ready = is_est and (obj_class != "SYNTHESIZE_RULE" or has_ast_ready)
                priors[idx] = 6.0 if ready else -6.0
            elif fam == "OBS":
                if idx not in sampled_obs or is_est:
                    priors[idx] = -1.5
                else:
                    oid = act["args"][0]
                    buckets = eye.split_buckets(pub_view, oid)
                    if len(buckets) < 2:
                        priors[idx] = -4.0
                    else:
                        exp_rem = sum((c * c) / surv_n for c in buckets.values())
                        gain = float(surv_n - exp_rem)
                        cost = max(1, act["expected_cost"])
                        sc = gain / float(cost)
                        if obj_class == "SYNTHESIZE_RULE" and oid == "obs_output":
                            sc *= 0.05
                        priors[idx] = min(3.0, sc)
            elif fam == "DEFER":
                priors[idx] = 0.0 if (not is_est and not obs_cands) else -5.0

        best_idx = max(legal_actions, key=lambda ia: priors[ia[0]])[0]
        return best_idx, priors
