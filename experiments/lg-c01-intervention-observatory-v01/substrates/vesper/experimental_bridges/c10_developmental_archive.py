"""Camp I C10-05: Three-Bank 64 KiB Developmental Archive (Commission 10, a044).

Implements strict 65,536-byte total representation ceiling across three orthogonal memory banks:
  - Contractual Bank (12 KiB = 12,288 B): active obligations + `active_bridge_refcount`.
      Zero silent eviction; refuses new obligations via `CAPACITY_SATURATED_REFUSE_NEW_OBLIGATION`
      when full of referenced obligations; demotion requires BOTH refcount==0 AND explicit authorization.
  - Statistical Reservoir (32 KiB = 32,768 B): fixed-slot size strata (`n_s = min(R_s, N_s)`, `pi_s = n_s/N_s`).
      Supports exact Horvitz-Thompson inference without size-eviction bias, plus explicit zero-inclusion log.
  - Developmental Buffer (20 KiB = 20,480 B): surprise, obstruction & future-distinction witnesses
      strictly stamped `NON_STATISTICAL_DEVELOPMENTAL` (blocked from unbiased population inference!).
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np


CONTRACTUAL_QUOTA_B = 12 * 1024   # 12,288 B
STATISTICAL_QUOTA_B = 32 * 1024   # 32,768 B
DEVELOPMENTAL_QUOTA_B = 20 * 1024  # 20,480 B
TOTAL_ARCHIVE_CAP_B = 65_536      # Exact 64 KiB (includes metadata overhead!)

RECORD_META_B = 48
BANK_HEADER_B = 128


@dataclass
class ContractualRecord:
    witness_id: str
    payload: Dict[str, Any]
    total_bytes: int
    active_bridge_refcount: int = 1
    retirement_authorized: bool = False


class ContractualBank:
    def __init__(self, quota_bytes: int = CONTRACTUAL_QUOTA_B) -> None:
        self.quota_bytes = int(quota_bytes)
        self.records: Dict[str, ContractualRecord] = {}
        self.used_bytes = BANK_HEADER_B
        self.refused_count = 0

    def admit(self, witness_id: str, payload: Dict[str, Any], active_refcount: int = 1) -> Dict[str, Any]:
        sz = len(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")) + RECORD_META_B
        if witness_id in self.records:
            return {"status": "ALREADY_PRESENT", "admitted": True}
        if self.used_bytes + sz <= self.quota_bytes:
            self.records[witness_id] = ContractualRecord(witness_id, payload, sz, active_bridge_refcount=active_refcount)
            self.used_bytes += sz
            return {"status": "ADMITTED", "admitted": True}

        # Try garbage collecting ONLY unreferenced AND authorized retirements (never silent active eviction!)
        reclaimed = 0
        for wid in list(self.records.keys()):
            r = self.records[wid]
            if r.active_bridge_refcount == 0 and r.retirement_authorized:
                self.used_bytes -= r.total_bytes
                del self.records[wid]
                reclaimed += 1
                if self.used_bytes + sz <= self.quota_bytes:
                    self.records[witness_id] = ContractualRecord(witness_id, payload, sz, active_bridge_refcount=active_refcount)
                    self.used_bytes += sz
                    return {"status": "ADMITTED_AFTER_AUTH_GC", "admitted": True, "reclaimed": reclaimed}

        self.refused_count += 1
        return {"status": "CAPACITY_SATURATED_REFUSE_NEW_OBLIGATION", "admitted": False}

    def attempt_demote(self, witness_id: str, authorized: bool = False) -> Dict[str, Any]:
        r = self.records.get(witness_id)
        if r is None:
            return {"demoted": False, "reason": "NOT_FOUND"}
        if r.active_bridge_refcount > 0:
            return {"demoted": False, "reason": "ACTIVE_BRIDGE_DEPENDENCY_REFCOUNT_NONZERO"}
        if not authorized:
            return {"demoted": False, "reason": "REFCOUNT_ZERO_BUT_RETIREMENT_UNAUTHORIZED"}
        self.used_bytes -= r.total_bytes
        del self.records[witness_id]
        return {"demoted": True, "reason": "AUTHORIZED_RETIREMENT"}


@dataclass(frozen=True)
class StatSlot:
    record_id: int
    value: float
    slot_bytes: int
    future_feature: Optional[int] = None


class StatisticalStratifiedReservoir:
    """Fixed-slot size-stratified reservoir supporting exact Horvitz-Thompson inference."""

    def __init__(self, strata_specs: Sequence[Tuple[str, int, int]], quota_bytes: int = STATISTICAL_QUOTA_B, seed: int = 1) -> None:
        # strata_specs: [(name, max_slot_bytes_inclusive, fixed_slot_cap_R)]
        self.quota_bytes = int(quota_bytes)
        self.rng = np.random.Generator(np.random.PCG64(seed))
        # Verify sum of stratum caps fits within statistical bank quota!
        reserved = BANK_HEADER_B + sum(max_b * r_cap for _, max_b, r_cap in strata_specs)
        assert reserved <= self.quota_bytes, f"Stratum reservation {reserved} exceeds {self.quota_bytes}"
        self.strata: Dict[str, Dict[str, Any]] = {}
        for s_name, max_b, r_cap in strata_specs:
            self.strata[s_name] = {"max_bytes": max_b, "R_s": r_cap, "N_s": 0, "slots": []}
        self.zero_inclusion_excluded: int = 0
        self.excluded_bytes_log: List[int] = []

    def used_bytes(self) -> int:
        return BANK_HEADER_B + sum(s["slot_bytes"] for st in self.strata.values() for s in st["slots"])

    def ingest(self, record_id: int, value: float, payload_size_b: int, future_feature: Optional[int] = None) -> None:
        slot_b = int(payload_size_b) + RECORD_META_B
        # Route into tightest matching fixed stratum
        target_name: Optional[str] = None
        for s_name, st in self.strata.items():
            if slot_b <= st["max_bytes"] and st["R_s"] > 0:
                target_name = s_name
                break
        if target_name is None:
            # Explicit zero-inclusion accounting for oversize or zero-capacity records!
            self.zero_inclusion_excluded += 1
            self.excluded_bytes_log.append(slot_b)
            return

        st = self.strata[target_name]
        st["N_s"] += 1
        n_obs = st["N_s"]
        r_cap = st["R_s"]
        slot = {"id": record_id, "value": float(value), "slot_bytes": slot_b, "future_feature": future_feature}
        if len(st["slots"]) < r_cap:
            st["slots"].append(slot)
        else:
            j = int(self.rng.integers(0, n_obs))
            if j < r_cap:
                st["slots"][j] = slot

    def horvitz_thompson_total(self) -> Dict[str, Any]:
        """Compute Y_hat = sum_s (N_s / n_s) sum_{i in R_s} y_i, handling n_s = min(R_s, N_s) & zero-inclusion guard."""
        total_hat = 0.0
        strata_pi: Dict[str, float] = {}
        for s_name, st in self.strata.items():
            N_s = st["N_s"]
            n_s = len(st["slots"])
            if N_s == 0 or n_s == 0:
                strata_pi[s_name] = 0.0
                continue
            pi_s = float(n_s) / float(N_s)  # Exact under Vitter SRS within stratum!
            strata_pi[s_name] = round(pi_s, 6)
            total_hat += (float(N_s) / float(n_s)) * sum(x["value"] for x in st["slots"])
        return {
            "ht_total_estimate": float(total_hat),
            "stratum_inclusion_probs": strata_pi,
            "excluded_zero_inclusion_count": self.zero_inclusion_excluded,
            "population_inference_valid_over_admitted_strata": self.zero_inclusion_excluded == 0,
        }


class DevelopmentalBuffer:
    """Strictly stamped NON_STATISTICAL_DEVELOPMENTAL surprise & witness memory."""

    stamp = "NON_STATISTICAL_DEVELOPMENTAL"
    statistical_inference_allowed = False

    def __init__(self, quota_bytes: int = DEVELOPMENTAL_QUOTA_B) -> None:
        self.quota_bytes = int(quota_bytes)
        self.items: List[Dict[str, Any]] = []
        self.used_bytes = BANK_HEADER_B
        self.evictions = 0

    def ingest_witness(self, record_id: int, surprise: float, payload: Dict[str, Any]) -> None:
        sz = len(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8")) + RECORD_META_B
        if sz + BANK_HEADER_B > self.quota_bytes:
            return
        while self.items and (self.used_bytes + sz > self.quota_bytes):
            # Evict lowest-surprise witness
            self.items.sort(key=lambda x: (x["surprise"], x["id"]))
            vic = self.items.pop(0)
            self.used_bytes -= vic["bytes"]
            self.evictions += 1
        if self.used_bytes + sz <= self.quota_bytes:
            self.items.append({"id": record_id, "surprise": float(surprise), "payload": payload, "bytes": sz})
            self.used_bytes += sz


class ThreeBankArchive:
    """Unified 64 KiB Three-Bank Archive combining Contractual, Statistical, and Developmental memories."""

    def __init__(self, seed: int = 1) -> None:
        self.contractual = ContractualBank(CONTRACTUAL_QUOTA_B)
        # Small <= 112 B (R=150 -> 16,800 B), Large <= 280 B (R=56 -> 15,680 B); sum + hdr = 32,608 <= 32,768 B
        self.statistical = StatisticalStratifiedReservoir(
            [("small_stratum", 112, 150), ("large_stratum", 280, 56)], quota_bytes=STATISTICAL_QUOTA_B, seed=seed
        )
        self.developmental = DevelopmentalBuffer(DEVELOPMENTAL_QUOTA_B)

    def total_serialized_bytes(self) -> int:
        return self.contractual.used_bytes + self.statistical.used_bytes() + self.developmental.used_bytes
