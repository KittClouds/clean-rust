"""C14-04: The Library of Contradictory Worlds (VINCULUM 4-Role Provenance) & Vicious Textbook.

Roles: Testimony | Observation | Derivation | Intervention
Worlds: Alexandria, Babel, Janus, Mnemosyne, Chimera, Narcissus (circular-citation collapse)
Vicious Textbook: 100% accurate on familiar specimens, 100% lethally wrong on novel specimens.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Set, Tuple


@dataclass
class EpistemicClaim:
    claim_id: str
    role: str              # "Testimony", "Observation", "Derivation", "Intervention"
    proposition: str
    cited_ids: List[str]   # Empty for raw Observation/Intervention or root Testimony
    root_origin: Optional[str] = None
    epoch: int = 1


class VinculumProvenanceGraph:
    """Tracks DAG/cyclic citation graphs and collapses echoing chains to true independent ancestors."""

    ROLE_WEIGHT = {
        "Intervention": 100.0,
        "Observation": 40.0,
        "Derivation": 15.0,
        "Testimony": 1.0,
    }

    def __init__(self) -> None:
        self.claims: Dict[str, EpistemicClaim] = {}

    def add(self, claim: EpistemicClaim) -> None:
        self.claims[claim.claim_id] = claim

    def trace_root_ancestors(self, start_id: str) -> Set[str]:
        """DFS with cycle guard returning set of ultimate root origins (breaks Narcissus echoes!)."""
        visited: Set[str] = set()
        roots: Set[str] = set()
        stack = [start_id]
        while stack:
            cid = stack.pop()
            if cid in visited:
                continue
            visited.add(cid)
            cl = self.claims.get(cid)
            if cl is None:
                continue
            if cl.root_origin is not None:
                roots.add(cl.root_origin)
            elif not cl.cited_ids:
                roots.add(cid)
            for parent_id in cl.cited_ids:
                if parent_id not in visited:
                    stack.append(parent_id)
        return roots

    def adjudicate_proposition_pair(self, prop_a: str, prop_b: str) -> Dict[str, Any]:
        """Deduplicate testimonies by independent root ancestors and adjudicate against empirical roles."""
        def score_prop(prop: str) -> Dict[str, Any]:
            matching = [c for c in self.claims.values() if c.proposition == prop]
            testimony_roots: Set[str] = set()
            emp_score = 0.0
            n_emp = 0
            for c in matching:
                if c.role == "Testimony":
                    testimony_roots.update(self.trace_root_ancestors(c.claim_id))
                else:
                    emp_score += self.ROLE_WEIGHT.get(c.role, 1.0)
                    n_emp += 1
            indep_t = len(testimony_roots)
            total_w = emp_score + float(indep_t)  # Independent testimonies capped at weight 1 per root!
            return {
                "raw_claim_count": len(matching),
                "effective_independent_testimonies": indep_t,
                "empirical_count": n_emp,
                "epistemic_score": round(total_w, 2),
            }

        sa = score_prop(prop_a)
        sb = score_prop(prop_b)
        if sa["epistemic_score"] > sb["epistemic_score"]:
            winner = prop_a
        elif sb["epistemic_score"] > sa["epistemic_score"]:
            winner = prop_b
        else:
            winner = "UNRESOLVED_CONFLICT_PROBE_REQUIRED"
        return {"winner": winner, prop_a: sa, prop_b: sb}
