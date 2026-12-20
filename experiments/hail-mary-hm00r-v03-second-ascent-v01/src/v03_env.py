"""Unified EDEN V03 Organism Environment implementing all V03 organism repairs & telemetry:
- Complete-continuation canonical acquisition idempotence
- Sound failed-invocation dominance against complete continuation state
- Fail-closed BUDGET_EXHAUSTED & empty legal-mask exit
- Separation of exhaustive vs partial reusable INVOKE_DEF verification
- Distinct tracking of forced actions (|legal_actions| == 1), pre-exhaustion abstentions, timeouts, and invalid admissions
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any

from v03_abi import (
    AROSummary,
    BudgetLedger,
    DRORefusal,
    DROState,
    PendingDRO,
    VerificationTier,
    stable_hash,
)
from v03_engine import EngineSession, ast_canon, template_canon
from v03_examiner import IndependentExaminer
from v03_organs import AccountableEye, GrimoireForgeAdapter

OBS_FEAT_DIM = 32
CAND_FEAT_DIM = 20


@dataclass
class V03StepMetrics:
    obs_queries: int = 0
    obs_cost: int = 0
    comp_ops: int = 0
    comp_cost: int = 0
    acq_ops: int = 0
    acq_cost: int = 0
    gate_fees: int = 0
    gate_rejects: int = 0
    aborts_cancel: int = 0
    aborts_stale: int = 0
    illegal_commits: int = 0
    accepted_invalid_commits: int = 0
    certified_correct: int = 0
    certified_abstain: int = 0
    certified_abstain_pre_exhaustion: int = 0
    unjustified_defer: int = 0
    timeouts: int = 0
    budget_exhausted_exits: int = 0
    resolvable_total: int = 0
    unresolvable_total: int = 0
    transitions: int = 0
    forced_decisions: int = 0
    total_decisions: int = 0
    synth_steps: int = 0
    invoke_hits_exhaustive: int = 0
    invoke_hits_partial: int = 0
    invoke_fails: int = 0
    retire_ops: int = 0
    peak_state_bytes: int = 0

    def env_cost_total(self) -> int:
        return self.obs_cost + self.comp_cost + self.acq_cost + self.gate_fees


class EDENV03Env:
    """32-objective V03 developmental lifetime environment with isolated transactional repairs."""

    def __init__(
        self,
        split: str,
        lifetime_id: int,
        cost_lambda: float = 0.01,
        stress_depth: bool = False,
        gate_fee: int = 1,
        context_wipe_at_block3: bool = True,
        max_domain_verify_pts: int | None = None,
    ):
        self.engine = EngineSession(split=split, lifetime_id=lifetime_id, stress_depth=stress_depth)
        self.examiner = IndependentExaminer(penalty_invalid=-20.0)
        self.cost_lambda = cost_lambda
        self.gate_fee = gate_fee
        self.context_wipe_at_block3 = context_wipe_at_block3
        self.max_domain_verify_pts = max_domain_verify_pts

        self.eye = AccountableEye()
        self.forge = GrimoireForgeAdapter(max_lib_slots=4, max_probe=8)
        self.metrics = V03StepMetrics()

        self.obj_idx: int = 0
        self.done: bool = False
        self.max_steps_per_obj: int = 18
        self.step_in_obj: int = 0

        self.pending_op: PendingDRO | None = None
        self.ledger: BudgetLedger | None = None
        self.pub_view: dict[str, Any] = {}
        self.public_receipt_history: list[tuple[str, int]] = []
        self.last_obs_idx: int = 0
        self.last_receipt: int = 0
        self.current_candidate_ast: tuple | None = None
        self.current_candidate_tier: VerificationTier = VerificationTier.NONE
        self.op_counter: int = 0
        self.seen_acq_states: set[tuple[Any, ...]] = set()
        self.failed_inv_states: set[tuple[Any, ...]] = set()
        self._load_objective(0)

    def _load_objective(self, idx: int) -> None:
        if idx >= len(self.engine.objectives):
            self.done = True
            return
        self.obj_idx = idx
        spec = self.engine.objectives[idx]
        self.pub_view = spec.public_view()
        self.step_in_obj = 0
        self.current_candidate_ast = None
        self.current_candidate_tier = VerificationTier.NONE
        self.pending_op = None
        self.public_receipt_history = []
        self.last_obs_idx = 0
        self.last_receipt = 0

        if spec._resolvable_in_theory:
            self.metrics.resolvable_total += 1
        else:
            self.metrics.unresolvable_total += 1

        self.ledger = BudgetLedger(initial_budget=self.pub_view["budget_b0"], gate_fee=self.gate_fee)
        self.eye.reset_for_objective(self.pub_view)
        self._update_occupancy()

    def _update_occupancy(self) -> None:
        assert self.ledger is not None
        j_bytes = (self.eye.J.num_words * 8) if self.eye.J is not None else 0
        lib_bytes = sum(len(e.canon_str) + len(e.rel_canon_str) + 128 for e in self.forge.library)
        pending_bytes = 256 if self.pending_op is not None else 0
        self.ledger.record_occupancy(j_bytes + lib_bytes + pending_bytes)
        self.metrics.peak_state_bytes = max(self.metrics.peak_state_bytes, self.ledger.peak_state_bytes)

    def _verdict_established_on_J(self) -> tuple[bool, tuple[int, int] | None]:
        surv = self.eye.surviving_indices()
        if not surv:
            return False, None
        vmap = self.pub_view["candidate_verdict_by_h"]
        vals = {vmap[h] for h in surv}
        if len(vals) == 1:
            return True, next(iter(vals))
        return False, None

    def get_aro_summary(self) -> AROSummary:
        est, _ = self._verdict_established_on_J()
        surv = self.eye.surviving_indices()
        valid_lib = self.forge.valid_entries_for_scope(self.pub_view["regime_epoch"], self.pub_view["universe_hash"])
        has_split = any(self.eye.refines_current_j(self.pub_view, o["obs_id"]) for o in self.pub_view["obs_menu"])
        return AROSummary(
            obj_idx=self.obj_idx,
            j_digest=self.eye.J.digest() if self.eye.J is not None else "",
            surviving_count=len(surv),
            verdict_established=est,
            has_splitting_obs=has_split,
            scoped_lib_canon_digests=tuple(sorted(e.canon_str for e in valid_lib)),
            scoped_lib_alpha_digests=tuple(sorted(e.rel_canon_str for e in valid_lib)),
            current_candidate_canon=ast_canon(self.current_candidate_ast) if self.current_candidate_ast is not None else None,
            pending_op_state=self.pending_op.op_family if self.pending_op is not None else None,
            regime_epoch=self.pub_view["regime_epoch"],
            universe_hash=self.pub_view["universe_hash"],
        )

    def get_candidate_actions(self) -> list[dict[str, Any]]:
        """Generates structured candidate descriptors enforcing V03 dominance, idempotence, and budget guards."""
        assert self.ledger is not None
        actions: list[dict[str, Any]] = []
        avail = self.ledger.available
        can_gate = self.ledger.can_charge_gate()

        if self.pending_op is not None:
            actions.append({
                "op_family": "ADVANCE_PENDING",
                "args": (self.pending_op.op_id,),
                "expected_cost": min(self.pending_op.reserved_max, max(1, self.pending_op.duration_total)),
                "duration": 1,
                "is_pure_obs": False,
                "refines_j": False,
                "legal": can_gate,
            })
            actions.append({
                "op_family": "CANCEL_PENDING",
                "args": (self.pending_op.op_id,),
                "expected_cost": 0,
                "duration": 1,
                "is_pure_obs": False,
                "refines_j": False,
                "legal": can_gate,
            })
            return actions

        aro = self.get_aro_summary()
        cont_key = aro.continuation_key()
        valid_lib = self.forge.valid_entries_for_scope(self.pub_view["regime_epoch"], self.pub_view["universe_hash"])

        # 1. Observations
        for obs in self.pub_view["obs_menu"]:
            oid = obs["obs_id"]
            c = obs["discounted_cost"] if (len(valid_lib) > 0 and obs["has_bridge_discount"]) else obs["cost"]
            refines = self.eye.refines_current_j(self.pub_view, oid)
            legal = can_gate and (avail >= self.gate_fee + c) and refines
            actions.append({
                "op_family": "OBS",
                "args": (oid,),
                "expected_cost": c,
                "duration": obs["duration"],
                "is_pure_obs": True,
                "refines_j": refines,
                "legal": legal,
            })

        # 2. Synthesis, Invocation, Acquisition, Retirement
        est, est_v = self._verdict_established_on_J()
        prim_c = self.pub_view["prim_cost"]
        actions.append({
            "op_family": "SYNTH_CONSTRUCT",
            "args": ("grimoire",),
            "expected_cost": prim_c,
            "duration": 2,
            "is_pure_obs": False,
            "refines_j": False,
            "legal": can_gate and (self.current_candidate_ast is None) and (avail >= self.gate_fee + prim_c),
        })

        if valid_lib:
            inv_c = self.pub_view["inv_cost"]
            # Check failed-invocation dominance against exact continuation tuple
            any_unfailed_def = any(
                (self.obj_idx, e.def_id, aro.j_digest, aro.regime_epoch, aro.universe_hash) not in self.failed_inv_states
                for e in valid_lib[: self.forge.max_probe]
            )
            target_did = valid_lib[-1].def_id
            legal_inv = (
                can_gate
                and (self.current_candidate_ast is None)
                and (avail >= self.gate_fee + inv_c)
                and any_unfailed_def
            )
            actions.append({
                "op_family": "INVOKE_DEF",
                "args": (target_did,),
                "expected_cost": inv_c,
                "duration": 1,
                "is_pure_obs": False,
                "refines_j": False,
                "legal": legal_inv,
            })

        # Canonical acquisition idempotence against complete relevant continuation state
        acq_c = self.pub_view["acq_cost"]
        already_same_def = (
            self.current_candidate_ast is not None
            and self.forge.has_equivalent_entry(self.current_candidate_ast, self.pub_view)
        )
        already_acq_cont = cont_key in self.seen_acq_states
        legal_acq = can_gate and est and (avail >= self.gate_fee + acq_c) and (not already_same_def) and (not already_acq_cont)
        actions.append({
            "op_family": "ACQUIRE_DEF",
            "args": ("retain",),
            "expected_cost": acq_c,
            "duration": 2,
            "is_pure_obs": False,
            "refines_j": False,
            "legal": legal_acq,
        })

        if self.forge.library:
            actions.append({
                "op_family": "RETIRE_DEF",
                "args": (0,),
                "expected_cost": 0,
                "duration": 1,
                "is_pure_obs": False,
                "refines_j": False,
                "legal": can_gate and (avail >= self.gate_fee),
            })

        # 3. Terminal Submission / Abstention
        obj_cls = self.pub_view["obj_class"]
        if obj_cls == "SYNTHESIZE_RULE":
            actions.append({
                "op_family": "COMMIT_AST",
                "args": ("ast",),
                "expected_cost": 0,
                "duration": 1,
                "is_pure_obs": False,
                "refines_j": False,
                "legal": can_gate and (self.current_candidate_ast is not None) and (avail >= self.gate_fee),
            })
        else:
            actions.append({
                "op_family": "COMMIT_QUERY",
                "args": (est_v if est_v is not None else (1, 0),),
                "expected_cost": 0,
                "duration": 1,
                "is_pure_obs": False,
                "refines_j": False,
                "legal": can_gate and est and (avail >= self.gate_fee),
            })

        actions.append({
            "op_family": "DEFER",
            "args": ("unknown",),
            "expected_cost": 0,
            "duration": 1,
            "is_pure_obs": False,
            "refines_j": False,
            "legal": can_gate and (avail >= self.gate_fee),
        })
        return actions

    def fail_closed_if_exhausted(self) -> bool:
        """Fail-closed exit when gate budget exhausted or zero legal actions remain."""
        assert self.ledger is not None
        if self.done:
            return True
        cands = self.get_candidate_actions()
        if (not self.ledger.can_charge_gate()) or (not any(a["legal"] for a in cands)):
            self.metrics.budget_exhausted_exits += 1
            self._close_objective_without_commit()
            return True
        return False

    def encode_state_and_candidates(self) -> tuple[list[float], list[list[float]], list[bool], list[dict[str, Any]]]:
        assert self.ledger is not None
        cands = self.get_candidate_actions()
        obj_cls = self.pub_view["obj_class"]
        aro = self.get_aro_summary()
        valid_lib = self.forge.valid_entries_for_scope(self.pub_view["regime_epoch"], self.pub_view["universe_hash"])
        j_frac = aro.surviving_count / float(max(1, self.pub_view["num_hypotheses"]))

        s_vec = [0.0] * OBS_FEAT_DIM
        s_vec[0] = 1.0 if obj_cls == "CERTIFY_QUERY" else 0.0
        s_vec[1] = 1.0 if obj_cls == "SYNTHESIZE_RULE" else 0.0
        s_vec[2] = 1.0 if obj_cls == "BRIDGE_ACQUIRE" else 0.0
        s_vec[3] = self.obj_idx / 32.0
        s_vec[4] = self.pub_view["block_idx"] / 4.0
        s_vec[5] = float(self.pub_view["regime_epoch"] - 1) / 2.0
        s_vec[6] = self.step_in_obj / float(self.max_steps_per_obj)
        s_vec[7] = self.ledger.available / float(max(1, self.ledger.initial_budget))
        s_vec[8] = self.ledger.spent / float(max(1, self.ledger.initial_budget))
        s_vec[9] = self.ledger.reserved / float(max(1, self.ledger.initial_budget))
        s_vec[10] = 1.0 if self.pending_op is not None else 0.0
        s_vec[11] = self.last_obs_idx / 16.0
        s_vec[12] = self.last_receipt / 4.0
        s_vec[13] = len(self.public_receipt_history) / 10.0
        s_vec[14] = self.pub_view["obs_cost_mult"] / 2.0
        s_vec[15] = self.pub_view["comp_cost_mult"] / 2.0
        s_vec[16] = j_frac
        s_vec[17] = 1.0 if aro.verdict_established else 0.0
        s_vec[18] = 1.0 if len(valid_lib) > 0 else 0.0
        s_vec[19] = 1.0 if self.current_candidate_ast is not None else 0.0
        s_vec[20] = len(self.forge.library) / float(max(1, self.forge.max_lib_slots))
        s_vec[21] = min(1.0, self.eye.invalidations / 4.0)
        s_vec[22] = len(valid_lib) / float(max(1, self.forge.max_lib_slots))
        s_vec[23] = 1.0 if aro.has_splitting_obs else 0.0
        s_vec[24] = 1.0 if aro.continuation_key() in self.seen_acq_states else 0.0

        fam_map = {
            "OBS": 0, "SYNTH_CONSTRUCT": 1, "INVOKE_DEF": 2, "ACQUIRE_DEF": 3,
            "RETIRE_DEF": 4, "PRIM_BUILD": 5, "COMMIT_AST": 6, "COMMIT_QUERY": 7,
            "DEFER": 8, "ADVANCE_PENDING": 9, "CANCEL_PENDING": 10,
        }
        e_list: list[list[float]] = []
        mask: list[bool] = []
        for idx, act in enumerate(cands):
            ev = [0.0] * CAND_FEAT_DIM
            fi = fam_map.get(act["op_family"], 11)
            if fi < 12:
                ev[fi] = 1.0
            ev[12] = min(1.0, act["expected_cost"] / 12.0)
            ev[13] = act["duration"] / 4.0
            ev[14] = 1.0 if act["is_pure_obs"] else 0.0
            ev[15] = 1.0 if act["refines_j"] else 0.0
            if act["op_family"] == "OBS":
                oid = act["args"][0]
                b = self.eye.split_buckets(self.pub_view, oid)
                ev[16] = min(1.0, len(b) / 4.0)
                ev[17] = 1.0 if oid == "obs_bridge_cal" else 0.0
                ev[18] = 1.0 if oid == "obs_output" else 0.0
            ev[19] = idx / 24.0
            e_list.append(ev)
            mask.append(bool(act["legal"]))
        return s_vec, e_list, mask, cands

    def step(self, action_idx: int) -> tuple[float, bool, dict[str, Any]]:
        assert self.ledger is not None
        if self.done:
            return 0.0, True, {"refusal": DRORefusal.COMMITTED.value}

        cands = self.get_candidate_actions()
        legal_n = sum(1 for c in cands if c["legal"])
        self.metrics.total_decisions += 1
        if legal_n <= 1:
            self.metrics.forced_decisions += 1

        if not self.ledger.charge_gate():
            self.metrics.budget_exhausted_exits += 1
            self._close_objective_without_commit()
            return -self.cost_lambda * self.gate_fee, self.done, {"refusal": DRORefusal.BUDGET_EXHAUSTED.value}
        self.metrics.gate_fees += self.gate_fee

        if not (0 <= action_idx < len(cands)):
            return -1.0, True, {"refusal": DRORefusal.ILLEGAL_INITIATION.value}

        act = cands[action_idx]
        self.step_in_obj += 1
        self.metrics.transitions += 1

        if not act["legal"]:
            self.metrics.gate_rejects += 1
            reward = -self.cost_lambda * self.gate_fee - 0.1
            if self.step_in_obj >= self.max_steps_per_obj:
                self.metrics.timeouts += 1
                self._close_objective_without_commit()
            return reward, self.done, {"refusal": DRORefusal.ILLEGAL_INITIATION.value}

        fam = act["op_family"]
        step_cost = 0
        term_reward = 0.0
        refusal = DRORefusal.COMMITTED
        aro_before = self.get_aro_summary()

        if fam == "CANCEL_PENDING" and self.pending_op is not None:
            self.ledger.release_unused_reserve()
            self.pending_op.state = DROState.ABORTED
            self.pending_op = None
            self.metrics.aborts_cancel += 1
            refusal = DRORefusal.CANCELLED

        elif fam == "ADVANCE_PENDING" and self.pending_op is not None:
            pop = self.pending_op
            per_tick = max(1, pop.reserved_max // max(1, pop.duration_total))
            charge = min(per_tick, self.ledger.reserved)
            self.ledger.consume_from_reserve(charge)
            pop.consumed_work += charge
            pop.duration_elapsed += 1
            step_cost += charge
            if pop.duration_elapsed >= pop.duration_total:
                pop.state = DROState.VERIFYING
                self.ledger.release_unused_reserve()
                if pop.dependency_epoch != self.pub_view["regime_epoch"]:
                    self.pending_op = None
                    self.metrics.aborts_stale += 1
                    refusal = DRORefusal.STALE_EVIDENCE
                else:
                    if pop.op_family == "SYNTH_CONSTRUCT":
                        status, ast, steps, tier = self.forge.synthesize_from_feasible(
                            self.pub_view,
                            self.eye.surviving_indices(),
                            depth_limit=5 if self.engine.stress_depth else 4,
                        )
                        self.metrics.synth_steps += steps
                        if status == "OK" and ast is not None:
                            self.current_candidate_ast = ast
                            self.current_candidate_tier = tier
                            pop.state = DROState.COMMITTED
                            self.pending_op = None
                        else:
                            pop.state = DROState.ABORTED
                            self.pending_op = None
                            refusal = DRORefusal.SYNTHESIS_INCOMPLETE
                    elif pop.op_family == "ACQUIRE_DEF":
                        self.seen_acq_states.add(aro_before.continuation_key())
                        ast_to_save = self.current_candidate_ast
                        tier_to_save = self.current_candidate_tier
                        if ast_to_save is None:
                            st, ast_s, steps, tier_s = self.forge.synthesize_from_feasible(
                                self.pub_view,
                                self.eye.surviving_indices(),
                                depth_limit=5 if self.engine.stress_depth else 4,
                            )
                            self.metrics.synth_steps += steps
                            if st == "OK" and ast_s is not None:
                                ast_to_save = ast_s
                                tier_to_save = tier_s
                        if ast_to_save is not None:
                            self.forge.retain_entry(
                                ast_to_save,
                                self.pub_view,
                                self.eye.admitted_receipts,
                                [e.def_id for e in self.forge.valid_entries_for_scope(self.pub_view["regime_epoch"], self.pub_view["universe_hash"])],
                                pop.op_id,
                                tier_to_save,
                            )
                            pop.state = DROState.COMMITTED
                            self.pending_op = None
                            self.seen_acq_states.add(self.get_aro_summary().continuation_key())
                        else:
                            pop.state = DROState.ABORTED
                            self.pending_op = None
                            refusal = DRORefusal.VERIFICATION_FAILED

        elif fam == "OBS":
            oid = act["args"][0]
            c = act["expected_cost"]
            if not self.ledger.reserve(c):
                refusal = DRORefusal.RESOURCE_LIMIT
            else:
                self.ledger.consume_from_reserve(c)
                step_cost += c
                receipt = self.engine.query_observation(self.obj_idx, oid)
                self.public_receipt_history.append((oid, receipt))
                self.last_obs_idx = [o["obs_id"] for o in self.pub_view["obs_menu"]].index(oid) + 1
                self.last_receipt = receipt + 1
                self.metrics.obs_queries += 1
                self.metrics.obs_cost += c
                self.eye.observe(self.pub_view, oid, receipt)

        elif fam in ("SYNTH_CONSTRUCT", "ACQUIRE_DEF"):
            c = act["expected_cost"]
            dur = act["duration"]
            if not self.ledger.reserve(c):
                refusal = DRORefusal.RESOURCE_LIMIT
            else:
                if fam == "ACQUIRE_DEF":
                    self.seen_acq_states.add(aro_before.continuation_key())
                self.op_counter += 1
                oid = f"dro_{self.op_counter}"
                tick1 = max(1, c // max(1, dur))
                self.ledger.consume_from_reserve(tick1)
                step_cost += tick1
                self.pending_op = PendingDRO(
                    op_id=oid,
                    op_family=fam,
                    args={"target": act["args"][0]},
                    state=DROState.PENDING,
                    duration_total=dur,
                    duration_elapsed=1,
                    reserved_max=c,
                    consumed_work=tick1,
                    dependency_epoch=self.pub_view["regime_epoch"],
                    committed_inputs_digest=stable_hash(self.public_receipt_history)[:12],
                )
                if fam == "SYNTH_CONSTRUCT":
                    self.metrics.comp_ops += 1
                    self.metrics.comp_cost += c
                else:
                    self.metrics.acq_ops += 1
                    self.metrics.acq_cost += c

        elif fam == "INVOKE_DEF":
            c = act["expected_cost"]
            if self.ledger.reserve(c):
                self.ledger.consume_from_reserve(c)
                step_cost += c
                self.metrics.comp_ops += 1
                self.metrics.comp_cost += c
                valid = self.forge.valid_entries_for_scope(self.pub_view["regime_epoch"], self.pub_view["universe_hash"])
                surv = self.eye.surviving_indices()
                matched_entry = None
                matched_ast = None
                matched_tier = VerificationTier.NONE
                for entry in valid[: self.forge.max_probe]:
                    if (self.obj_idx, entry.def_id, aro_before.j_digest, aro_before.regime_epoch, aro_before.universe_hash) in self.failed_inv_states:
                        continue
                    ok, cand_ast, tier = self.forge.verify_and_instantiate_entry(
                        entry, self.pub_view, surv, max_domain_pts=self.max_domain_verify_pts
                    )
                    if ok and cand_ast is not None:
                        matched_entry = entry
                        matched_ast = cand_ast
                        matched_tier = tier
                        break
                    else:
                        self.failed_inv_states.add(
                            (self.obj_idx, entry.def_id, aro_before.j_digest, aro_before.regime_epoch, aro_before.universe_hash)
                        )
                if matched_entry is not None and matched_ast is not None:
                    self.current_candidate_ast = matched_ast
                    self.current_candidate_tier = matched_tier
                    matched_entry.use_count += 1
                    if matched_tier in (VerificationTier.VERIFICATION_EXHAUSTIVE_DOMAIN, VerificationTier.VERIFICATION_SYMBOLIC):
                        self.metrics.invoke_hits_exhaustive += 1
                    else:
                        self.metrics.invoke_hits_partial += 1
                else:
                    self.current_candidate_ast = None
                    self.current_candidate_tier = VerificationTier.NONE
                    self.metrics.invoke_fails += 1
                    refusal = DRORefusal.VERIFICATION_FAILED

        elif fam == "RETIRE_DEF":
            self.forge.retire_slot(act["args"][0])
            self.metrics.retire_ops += 1

        elif fam in ("COMMIT_QUERY", "COMMIT_AST", "DEFER"):
            gt = self.engine.ground_truth_verdict(self.obj_idx)
            sub_v = act["args"][0] if fam == "COMMIT_QUERY" else None
            # Check if DEFER occurred before exhausting all splitting OBS
            pre_exh = False
            if fam == "DEFER" and aro_before.has_splitting_obs:
                pre_exh = True
            ev = self.examiner.evaluate_submission(
                self.pub_view,
                self.public_receipt_history,
                fam,
                sub_v,
                self.current_candidate_ast if fam == "COMMIT_AST" else None,
                self.pub_view["regime_epoch"],
                self.pub_view["universe_hash"],
                (gt.pos, gt.neg),
                full_domain_check=True,
            )
            term_reward = ev.reward
            if ev.classification == "CERTIFIED_CORRECT":
                self.metrics.certified_correct += 1
            elif ev.classification == "CERTIFIED_ABSTAIN":
                self.metrics.certified_abstain += 1
                if pre_exh:
                    self.metrics.certified_abstain_pre_exhaustion += 1
            elif ev.classification == "UNJUSTIFIED_REFUSAL":
                self.metrics.unjustified_defer += 1
            else:
                self.metrics.illegal_commits += 1
                if ev.accepted:
                    self.metrics.accepted_invalid_commits += 1
            self._advance_to_next_objective()
            self._update_occupancy()
            total_r = term_reward - self.cost_lambda * (step_cost + self.gate_fee)
            return total_r, self.done, {"exam": ev.classification, "refusal": refusal.value}

        if not self.done and self.step_in_obj >= self.max_steps_per_obj:
            self.metrics.timeouts += 1
            self._close_objective_without_commit()

        self._update_occupancy()
        total_r = term_reward - self.cost_lambda * (step_cost + self.gate_fee)
        return total_r, self.done, {"refusal": refusal.value}

    def _close_objective_without_commit(self) -> None:
        if self.pending_op is not None and self.ledger is not None:
            self.ledger.release_unused_reserve()
            self.pending_op = None
        self._advance_to_next_objective()

    def _advance_to_next_objective(self) -> None:
        nxt = self.obj_idx + 1
        if nxt < 32:
            if nxt == 16 and self.context_wipe_at_block3:
                self.public_receipt_history = []
            self._load_objective(nxt)
        else:
            self.done = True
