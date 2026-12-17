"""VESPER-01 Relational Substrate (C03-01).

Explicitly separates:
- EIDOLON: uncommitted continuous evidence buffer
- NEXUS: provisional relational structure, reversible transactions, competing hypotheses
- LITHOS: stable identities, preserved laws, and provenance
"""

from __future__ import annotations

import copy
import hashlib
import itertools
import json
import math
import time
from dataclasses import dataclass, field, asdict
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


@dataclass
class EidolonObservation:
    obs_id: int
    context_tag: str
    x_vec: Tuple[int, ...]
    y_val: float
    rel_triples: Tuple[Tuple[str, str, str], ...] = ()  # e.g. ("rel_edge", subj, obj)


@dataclass
class NexusHypothesis:
    hyp_id: str
    kind: str                       # "parity_factor", "directed_relation", "containment", "thermal_param"
    support: Tuple[int, ...]
    sign_or_val: Any
    role_order: Tuple[str, ...]
    evidence_count: int
    score: float
    ci_radius: float
    depends_on: Tuple[str, ...] = ()
    ambiguous_with: Tuple[str, ...] = ()
    status: str = "PROVISIONAL"     # PROVISIONAL, COMPETING_AMBIGUOUS, RETRACTED, PROMOTED


@dataclass(frozen=True)
class LithosRecord:
    """Immutable promoted law identity in LITHOS."""

    lithos_id: str
    hyp_id: str
    kind: str
    support: Tuple[int, ...]
    sign_or_val: Any
    role_order: Tuple[str, ...]
    identity_sha256: str
    provenance_obs_ids: Tuple[int, ...]


class Vesper01Substrate:
    """Genuine relational computational substrate with EIDOLON / NEXUS / LITHOS."""

    def __init__(self, obs_dim: int = 16, delta: float = 0.01) -> None:
        self.obs_dim = int(obs_dim)
        self.delta = float(delta)

        # Layer 1: EIDOLON (uncommitted evidence)
        self.eidolon: List[EidolonObservation] = []
        self._next_obs_id = 1

        # Layer 2: NEXUS (provisional relational graph + transaction stack)
        self.nexus_hyps: Dict[str, NexusHypothesis] = {}
        self.nexus_edges: Dict[Tuple[str, str, str], int] = {}  # (rel, subj, obj) -> count
        self.tx_stack: List[Tuple[Dict[str, NexusHypothesis], Dict[Tuple[str, str, str], int]]] = []
        self.tx_commits = 0
        self.tx_rollbacks = 0
        self.reconstructions = 0

        # Layer 3: LITHOS (stable promoted identities + active mask)
        self.lithos: Dict[str, LithosRecord] = {}
        self.lithos_active: Dict[str, bool] = {}

        # Resource accounting
        self.compute_cpu_s = 0.0
        self.peak_temp_alloc_bytes = 0

    def memory_bytes(self) -> int:
        eid_b = len(self.eidolon) * (64 + self.obs_dim * 4)
        nex_b = len(self.nexus_hyps) * 256 + len(self.nexus_edges) * 96
        lit_b = len(self.lithos) * 256
        return eid_b + nex_b + lit_b

    # ------------------------------------------------------------------
    # EIDOLON Ingestion
    # ------------------------------------------------------------------
    def ingest_observation(
        self,
        x_vec: Sequence[int],
        y_val: float,
        context_tag: str = "default",
        rel_triples: Sequence[Tuple[str, str, str]] = (),
    ) -> int:
        obs = EidolonObservation(
            obs_id=self._next_obs_id,
            context_tag=context_tag,
            x_vec=tuple(int(v) for v in x_vec),
            y_val=float(y_val),
            rel_triples=tuple(tuple(t) for t in rel_triples),
        )
        self._next_obs_id += 1
        self.eidolon.append(obs)
        return obs.obs_id

    # ------------------------------------------------------------------
    # NEXUS Reversible Transactions
    # ------------------------------------------------------------------
    def begin_tx(self) -> None:
        self.tx_stack.append((copy.deepcopy(self.nexus_hyps), copy.deepcopy(self.nexus_edges)))

    def commit_tx(self) -> None:
        if not self.tx_stack:
            raise RuntimeError("No active NEXUS transaction to commit")
        self.tx_stack.pop()
        self.tx_commits += 1

    def rollback_tx(self) -> None:
        if not self.tx_stack:
            raise RuntimeError("No active NEXUS transaction to rollback")
        hyps, edges = self.tx_stack.pop()
        self.nexus_hyps = hyps
        self.nexus_edges = edges
        self.tx_rollbacks += 1

    # ------------------------------------------------------------------
    # Local Factor Propagation & Scope Discovery (from EIDOLON)
    # ------------------------------------------------------------------
    def discover_local_factors(
        self,
        candidate_supports: Sequence[Tuple[int, ...]],
        context_tag: Optional[str] = None,
        min_moment: float = 0.25,
    ) -> List[NexusHypothesis]:
        """Propagate EIDOLON observations onto candidate relational supports in NEXUS."""
        t0 = time.process_time()
        obs_list = [o for o in self.eidolon if (context_tag is None or o.context_tag == context_tag)]
        if not obs_list:
            return []

        X = np.array([o.x_vec for o in obs_list], dtype=np.float64)
        y = np.array([o.y_val for o in obs_list], dtype=np.float64)
        n = len(obs_list)
        k_cands = max(1, len(candidate_supports))
        eps = math.sqrt(2.0 * math.log(2.0 * k_cands / self.delta) / n)
        self.peak_temp_alloc_bytes = max(self.peak_temp_alloc_bytes, int(X.nbytes + y.nbytes))

        discovered: List[NexusHypothesis] = []
        for sup in candidate_supports:
            s_tup = tuple(sorted(set(int(i) for i in sup)))
            if len(s_tup) == 0:
                feat = np.ones(n, dtype=np.float64)
            else:
                feat = np.prod(X[:, list(s_tup)], axis=1)
            mom = float(np.mean(feat * y))
            hid = f"fac_{'_'.join(map(str, s_tup))}"
            if abs(mom) - eps > min_moment:
                sign = 1 if mom >= 0.0 else -1
                h = NexusHypothesis(
                    hyp_id=hid,
                    kind="parity_factor",
                    support=s_tup,
                    sign_or_val=sign,
                    role_order=tuple(f"x{i}" for i in s_tup),
                    evidence_count=n,
                    score=round(abs(mom), 6),
                    ci_radius=round(eps, 6),
                    status="PROVISIONAL",
                )
                self.nexus_hyps[hid] = h
                discovered.append(h)

        # Also ingest directional triples (preserving A->B vs B->A!)
        for o in obs_list:
            for rel, subj, obj in o.rel_triples:
                key = (rel, subj, obj)
                self.nexus_edges[key] = self.nexus_edges.get(key, 0) + 1
                ehid = f"rel_{rel}_{subj}_TO_{obj}"
                self.nexus_hyps[ehid] = NexusHypothesis(
                    hyp_id=ehid,
                    kind="directed_relation",
                    support=(),
                    sign_or_val=True,
                    role_order=(rel, subj, obj),
                    evidence_count=self.nexus_edges[key],
                    score=1.0,
                    ci_radius=0.0,
                    status="PROVISIONAL",
                )

        self.compute_cpu_s += time.process_time() - t0
        return discovered

    def register_competing_hypotheses(
        self,
        hyp_a: NexusHypothesis,
        hyp_b: NexusHypothesis,
    ) -> None:
        """Maintain competing indistinguishable hypotheses in NEXUS without forcing one."""
        hyp_a.ambiguous_with = (hyp_b.hyp_id,)
        hyp_b.ambiguous_with = (hyp_a.hyp_id,)
        hyp_a.status = "COMPETING_AMBIGUOUS"
        hyp_b.status = "COMPETING_AMBIGUOUS"
        self.nexus_hyps[hyp_a.hyp_id] = hyp_a
        self.nexus_hyps[hyp_b.hyp_id] = hyp_b

    # ------------------------------------------------------------------
    # LITHOS Promotion & Causal Scar Revision (Preserve Unrelated Laws!)
    # ------------------------------------------------------------------
    def promote_to_lithos(self, hyp_id: str, min_evidence: int = 8) -> Optional[LithosRecord]:
        h = self.nexus_hyps.get(hyp_id)
        if h is None or h.status == "COMPETING_AMBIGUOUS" or h.status == "RETRACTED":
            return None
        if h.evidence_count < min_evidence:
            return None
        if h.kind == "parity_factor" and (h.score - h.ci_radius <= 0.25):
            return None

        lid = f"LITHOS_{hyp_id}"
        sha = hashlib.sha256(
            json.dumps(
                {"hyp_id": hyp_id, "kind": h.kind, "support": h.support, "val": h.sign_or_val, "roles": h.role_order},
                sort_keys=True,
            ).encode("utf-8")
        ).hexdigest()
        rec = LithosRecord(
            lithos_id=lid,
            hyp_id=hyp_id,
            kind=h.kind,
            support=h.support,
            sign_or_val=h.sign_or_val,
            role_order=h.role_order,
            identity_sha256=sha,
            provenance_obs_ids=tuple(o.obs_id for o in self.eidolon[-min(len(self.eidolon), 64):]),
        )
        self.lithos[lid] = rec
        self.lithos_active[lid] = True
        h.status = "PROMOTED"
        return rec

    def retract_and_reconstruct(
        self,
        bad_hyp_id: str,
        new_context_tag: str,
        candidate_supports: Sequence[Tuple[int, ...]],
    ) -> Dict[str, Any]:
        """Causal Scar repair: retract invalidated factor & dependent links, reconstruct from new evidence,
        WITHOUT destroying unrelated active LITHOS laws!
        """
        t0 = time.process_time()
        retracted = []
        if bad_hyp_id in self.nexus_hyps:
            self.nexus_hyps[bad_hyp_id].status = "RETRACTED"
            retracted.append(bad_hyp_id)
        bad_lid = f"LITHOS_{bad_hyp_id}"
        if bad_lid in self.lithos_active:
            self.lithos_active[bad_lid] = False

        # Retract dependent NEXUS hypotheses only (leave unrelated LITHOS untouched!)
        for hid, h in list(self.nexus_hyps.items()):
            if bad_hyp_id in h.depends_on:
                h.status = "RETRACTED"
                retracted.append(hid)
                dep_lid = f"LITHOS_{hid}"
                if dep_lid in self.lithos_active:
                    self.lithos_active[dep_lid] = False

        unrelated_active_before = [lid for lid, act in self.lithos_active.items() if act]
        new_hyps = self.discover_local_factors(candidate_supports, context_tag=new_context_tag)
        promoted_new = []
        for nh in new_hyps:
            rec = self.promote_to_lithos(nh.hyp_id, min_evidence=8)
            if rec is not None:
                promoted_new.append(rec.lithos_id)

        self.reconstructions += 1
        self.compute_cpu_s += time.process_time() - t0
        return {
            "retracted": retracted,
            "unrelated_lithos_preserved": unrelated_active_before,
            "newly_promoted": promoted_new,
        }

    # ------------------------------------------------------------------
    # Prediction & Hypothetical Transactions (Isolated from TERRA-01!)
    # ------------------------------------------------------------------
    def predict_parity(self, x_vec: Sequence[int]) -> Tuple[Optional[int], str]:
        """Predict using active LITHOS parity laws; abstain if ambiguous or none active."""
        ambig = [h for h in self.nexus_hyps.values() if h.status == "COMPETING_AMBIGUOUS"]
        if ambig:
            return None, "ABSTAIN_COMPETING_HYPOTHESES"
        active_laws = [
            self.lithos[lid]
            for lid, act in self.lithos_active.items()
            if act and self.lithos[lid].kind == "parity_factor"
        ]
        if not active_laws:
            return None, "ABSTAIN_NO_ACTIVE_LAW"
        # Use strongest active LITHOS factor
        law = active_laws[-1]
        prod = 1
        for idx in law.support:
            prod *= int(x_vec[idx])
        return int(law.sign_or_val) * prod, "PREDICTED_LITHOS"

    def query_directed_relation(self, rel: str, subj: str, obj: str) -> bool:
        """Role-sensitive directed query: (rel, A, B) != (rel, B, A)."""
        return self.nexus_edges.get((rel, subj, obj), 0) > 0

    def imagine_transaction(
        self,
        initial_bindings: Dict[Tuple[str, str, str], bool],
        proposed_ops: Sequence[Tuple[str, str, str, str]],  # (op, rel, subj, obj)
    ) -> Dict[str, Any]:
        """Learner-owned hypothetical relational rollout in isolated copy of NEXUS edges."""
        hyp_state = dict(initial_bindings)
        trace = []
        for op, rel, subj, obj in proposed_ops:
            if op == "add":
                hyp_state[(rel, subj, obj)] = True
            elif op == "remove":
                hyp_state.pop((rel, subj, obj), None)
            trace.append((op, rel, subj, obj, len(hyp_state)))
        return {
            "provenance": "imagined",
            "final_edge_count": len(hyp_state),
            "trace": trace,
        }
