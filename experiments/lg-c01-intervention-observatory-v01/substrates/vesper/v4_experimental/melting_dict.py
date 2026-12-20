"""C12-03: The Melting Dictionary — Reversible Ontology, Ref-Counted LITHOS Retraction & Factored Delayed Senses.

Implements:
- Category discovery (ART-style resonance/vigilance) without preset category counts
- Reversible split / merge / dissolution with LITHOS bridge refcounting:
    Splitting or dissolving any category with active dependent bridges MUST transition those
    bridges to REVERIFICATION_REQUIRED (0 silent dependency corruptions!).
- Factored Delayed Sense Mixtures (K_max <= 4 per token): tracks paragraph-level ambiguous
    roles via local factor pruning instead of S^L Cartesian enumeration, retracting contradicted
    early interpretations cleanly when downstream physical consequences arrive.
"""

from __future__ import annotations

import json
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


@dataclass
class OntologyCategory:
    cat_id: str
    centroid: np.ndarray
    count: int = 1
    status: str = "ACTIVE"  # ACTIVE, SPLIT, MERGED, DISSOLVED
    parent_id: Optional[str] = None
    children_ids: List[str] = field(default_factory=list)
    active_bridge_refcount: int = 0

    def to_compact_dict(self) -> Dict[str, Any]:
        return {
            "id": self.cat_id,
            "c": [round(float(x), 4) for x in self.centroid.tolist()],
            "n": self.count,
            "st": self.status,
            "rc": self.active_bridge_refcount,
        }


@dataclass
class LithosBridge:
    bridge_id: str
    src_cat: str
    dst_cat: str
    law_payload: str
    status: str = "VERIFIED"  # VERIFIED, REVERIFICATION_REQUIRED, REVOKED
    invalidation_reason: Optional[str] = None


class ReversibleOntologyManager:
    """Category lifecycle + LITHOS bridge dependency refcounting."""

    def __init__(self, vigilance: float = 0.82, max_categories: int = 32) -> None:
        self.vigilance = float(vigilance)
        self.max_categories = int(max_categories)
        self.categories: Dict[str, OntologyCategory] = {}
        self.bridges: Dict[str, LithosBridge] = {}
        self.audit_log: List[Dict[str, Any]] = []
        self._seq = 0

    @staticmethod
    def _cos(a: np.ndarray, b: np.ndarray) -> float:
        na = float(np.linalg.norm(a))
        nb = float(np.linalg.norm(b))
        if na < 1e-12 or nb < 1e-12:
            return 0.0
        return float(np.dot(a, b) / (na * nb))

    def ingest_observation(self, vec: np.ndarray) -> Tuple[str, str]:
        """Discover or match an active ontology category online (zero preset labels)."""
        v = np.asarray(vec, dtype=np.float64)
        best_cid = None
        best_sim = -1.0
        for cid, cat in self.categories.items():
            if cat.status != "ACTIVE":
                continue
            s = self._cos(v, cat.centroid)
            if s > best_sim:
                best_sim = s
                best_cid = cid
        if best_cid is not None and best_sim >= self.vigilance:
            cat = self.categories[best_cid]
            cat.centroid = (cat.centroid * cat.count + v) / float(cat.count + 1)
            cat.count += 1
            return best_cid, "MATCHED"
        self._seq += 1
        new_id = f"cat_{self._seq:03d}"
        self.categories[new_id] = OntologyCategory(cat_id=new_id, centroid=v.copy())
        self.audit_log.append({"op": "CREATE", "cat_id": new_id, "sim_best": round(best_sim, 4)})
        return new_id, "DISCOVERED"

    def register_bridge(self, bridge_id: str, src_cat: str, dst_cat: str, law_payload: str) -> LithosBridge:
        if src_cat not in self.categories or self.categories[src_cat].status != "ACTIVE":
            raise KeyError(f"Invalid active src_cat {src_cat}")
        if dst_cat not in self.categories or self.categories[dst_cat].status != "ACTIVE":
            raise KeyError(f"Invalid active dst_cat {dst_cat}")
        br = LithosBridge(bridge_id=bridge_id, src_cat=src_cat, dst_cat=dst_cat, law_payload=law_payload)
        self.bridges[bridge_id] = br
        self.categories[src_cat].active_bridge_refcount += 1
        if dst_cat != src_cat:
            self.categories[dst_cat].active_bridge_refcount += 1
        self.audit_log.append({"op": "REGISTER_BRIDGE", "bridge_id": bridge_id, "src": src_cat, "dst": dst_cat})
        return br

    def _invalidate_dependents(self, cat_id: str, reason: str) -> List[str]:
        affected: List[str] = []
        for bid, br in self.bridges.items():
            if br.status == "VERIFIED" and (br.src_cat == cat_id or br.dst_cat == cat_id):
                br.status = "REVERIFICATION_REQUIRED"
                br.invalidation_reason = reason
                affected.append(bid)
        return affected

    def split_category(self, cat_id: str, sub_centroid_a: np.ndarray, sub_centroid_b: np.ndarray) -> Dict[str, Any]:
        """Split a mixed category into two child categories, flagging all dependent bridges REVERIFICATION_REQUIRED."""
        cat = self.categories[cat_id]
        if cat.status != "ACTIVE":
            return {"status": "NOOP_INACTIVE", "affected_bridges": []}
        self._seq += 1
        child_a = f"cat_{self._seq:03d}"
        self._seq += 1
        child_b = f"cat_{self._seq:03d}"
        self.categories[child_a] = OntologyCategory(child_a, np.asarray(sub_centroid_a, dtype=np.float64), count=max(1, cat.count // 2), parent_id=cat_id)
        self.categories[child_b] = OntologyCategory(child_b, np.asarray(sub_centroid_b, dtype=np.float64), count=max(1, cat.count - cat.count // 2), parent_id=cat_id)
        cat.status = "SPLIT"
        cat.children_ids = [child_a, child_b]
        affected = self._invalidate_dependents(cat_id, f"PARENT_CATEGORY_SPLIT:{cat_id}->{child_a},{child_b}")
        cat.active_bridge_refcount = 0
        self.audit_log.append({"op": "SPLIT", "cat_id": cat_id, "children": [child_a, child_b], "reverify": affected})
        return {"status": "SPLIT_OK", "children": [child_a, child_b], "affected_bridges": affected}

    def merge_categories(self, cat_a: str, cat_b: str, compatible_consequences: bool) -> Dict[str, Any]:
        """Merge two categories; if consequences differ, flag dependents REVERIFICATION_REQUIRED."""
        ca, cb = self.categories[cat_a], self.categories[cat_b]
        if ca.status != "ACTIVE" or cb.status != "ACTIVE":
            return {"status": "NOOP_INACTIVE"}
        self._seq += 1
        merged_id = f"cat_{self._seq:03d}"
        tot = ca.count + cb.count
        new_c = (ca.centroid * ca.count + cb.centroid * cb.count) / float(tot)
        self.categories[merged_id] = OntologyCategory(merged_id, new_c, count=tot)
        ca.status = "MERGED"
        cb.status = "MERGED"
        affected: List[str] = []
        if not compatible_consequences:
            affected.extend(self._invalidate_dependents(cat_a, f"INCOMPATIBLE_MERGE:{cat_a}+{cat_b}"))
            affected.extend(self._invalidate_dependents(cat_b, f"INCOMPATIBLE_MERGE:{cat_a}+{cat_b}"))
            ca.active_bridge_refcount = 0
            cb.active_bridge_refcount = 0
        else:
            # Rebind bridges safely only when consequences proved identical
            for br in self.bridges.values():
                if br.src_cat in (cat_a, cat_b):
                    br.src_cat = merged_id
                    self.categories[merged_id].active_bridge_refcount += 1
                if br.dst_cat in (cat_a, cat_b):
                    br.dst_cat = merged_id
                    if br.src_cat != merged_id:
                        self.categories[merged_id].active_bridge_refcount += 1
        self.audit_log.append({"op": "MERGE", "inputs": [cat_a, cat_b], "merged": merged_id, "reverify": affected})
        return {"status": "MERGED_OK", "merged_id": merged_id, "affected_bridges": affected}

    def dissolve_category(self, cat_id: str, force_reverify_on_ref: bool = False) -> Dict[str, Any]:
        """Ref-counted LITHOS dissolution: blocks silent drop while bridges depend unless explicitly flagged."""
        cat = self.categories[cat_id]
        if cat.status != "ACTIVE":
            return {"dissolved": False, "reason": "NOT_ACTIVE", "affected_bridges": []}
        if cat.active_bridge_refcount > 0 and not force_reverify_on_ref:
            self.audit_log.append({"op": "DISSOLVE_BLOCKED", "cat_id": cat_id, "refcount": cat.active_bridge_refcount})
            return {"dissolved": False, "reason": "ACTIVE_BRIDGE_REFCOUNT_NONZERO", "affected_bridges": []}
        affected = self._invalidate_dependents(cat_id, f"CATEGORY_DISSOLVED:{cat_id}")
        cat.active_bridge_refcount = 0
        cat.status = "DISSOLVED"
        self.audit_log.append({"op": "DISSOLVE_OK", "cat_id": cat_id, "reverify": affected})
        return {"dissolved": True, "reason": "REVERIFICATION_EMITTED" if affected else "UNREFERENCED", "affected_bridges": affected}

    def serialized_bytes(self) -> int:
        doc = {
            "c": [cat.to_compact_dict() for cat in self.categories.values() if cat.status == "ACTIVE"],
            "b": [{"id": b.bridge_id, "s": b.src_cat, "d": b.dst_cat, "st": b.status} for b in self.bridges.values()],
        }
        return len(json.dumps(doc, separators=(",", ":"), sort_keys=True).encode("utf-8"))


class FactoredDelayedSenseTracker:
    """Maintains locally factored K_max <= 4 sense beams per ambiguous token across long paragraphs.

    Avoids S^L combinatorial explosion while enabling clean LITHOS retraction when downstream context
    or physical outcomes refute an earlier high-prior interpretation.
    """

    def __init__(self, k_max: int = 4) -> None:
        self.k_max = int(k_max)
        self.token_beams: Dict[int, Dict[str, float]] = {}
        self.retraction_events: List[Dict[str, Any]] = []
        self.total_factor_states_evaluated: int = 0

    def push_ambiguous_token(self, pos: int, word: str, candidate_priors: Dict[str, float]) -> None:
        items = sorted(candidate_priors.items(), key=lambda kv: kv[1], reverse=True)[: self.k_max]
        tot = sum(v for _, v in items) + 1e-12
        self.token_beams[pos] = {k: v / tot for k, v in items}
        self.total_factor_states_evaluated += len(items)

    def apply_downstream_constraint(self, pos: int, evidence_likelihoods: Dict[str, float], cue_label: str) -> Dict[str, Any]:
        beam = self.token_beams[pos]
        prev_top = max(beam.items(), key=lambda kv: kv[1])[0]
        updated = {}
        for sense, p in beam.items():
            updated[sense] = p * float(evidence_likelihoods.get(sense, 1e-4))
        tot = sum(updated.values()) + 1e-12
        updated = {k: v / tot for k, v in updated.items()}
        self.token_beams[pos] = updated
        new_top = max(updated.items(), key=lambda kv: kv[1])[0]
        retracted = new_top != prev_top
        if retracted:
            self.retraction_events.append({"pos": pos, "from": prev_top, "to": new_top, "cue": cue_label})
        return {
            "pos": pos,
            "prev_top": prev_top,
            "new_top": new_top,
            "retracted": retracted,
            "p_new_top": round(updated[new_top], 4),
        }
