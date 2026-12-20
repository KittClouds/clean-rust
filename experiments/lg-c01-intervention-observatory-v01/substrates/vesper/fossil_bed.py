"""Track B2: 64 KiB Bounded Fossil Bed & Historical Refinement (Commission 08, attempt a031).

Strict byte-accounted historical retention within `total_budget_bytes = 65_536`:
  Header + Stratum Tables + Per-Record Metadata (48 B/slot) + Serialized Payload Bytes <= 65,536 B!

Distinguishes six retention policies:
  1_LOSSY_SUMMARY_ONLY
  2_UNIFORM_RAW_RESERVOIR
  3_SURPRISE_ONLY_RESERVOIR
  4_BOUNDARY_WITNESS_ONLY
  5_MIXED_PROTECTED_STRATA_64KB
  6_COMPLETE_REPLAY_BOUNDED_REF

And audits historical refinement dispositions without EVER fabricating discarded distinctions:
  - REFINEMENT_SUPPORTED
  - REACQUISITION_REQUIRED
  - HISTORICAL_DISTINCTION_LOST
"""

from __future__ import annotations

import json
import math
import time
from dataclasses import dataclass
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import numpy as np


TOTAL_64KIB_BUDGET = 65_536
HEADER_ALLOC_OVERHEAD_BYTES = 1_024
RECORD_METADATA_BYTES = 48  # Stable ID + epoch + stratum tag + payload pointer + CRC header


@dataclass(frozen=True)
class FossilRecord:
    record_id: int
    epoch: int
    stratum: str
    payload: Dict[str, Any]
    payload_bytes: int
    total_slot_bytes: int
    surprise_score: float
    is_boundary_witness: bool
    is_revision_critical: bool
    reacquirable: bool = False


class BoundedFossilBed:
    """Strictly byte-bounded streaming retention across explicit protected strata."""

    def __init__(
        self,
        total_budget_bytes: int = TOTAL_64KIB_BUDGET,
        policy: str = "5_MIXED_PROTECTED_STRATA_64KB",
        seed: int = 180831,
    ) -> None:
        self.total_budget_bytes = int(total_budget_bytes)
        self.policy = str(policy)
        self.rng = np.random.Generator(np.random.PCG64(seed))

        if policy == "1_LOSSY_SUMMARY_ONLY":
            self.quotas = {"summary": self.total_budget_bytes - HEADER_ALLOC_OVERHEAD_BYTES}
        elif policy == "2_UNIFORM_RAW_RESERVOIR":
            self.quotas = {"uniform": self.total_budget_bytes - HEADER_ALLOC_OVERHEAD_BYTES}
        elif policy == "3_SURPRISE_ONLY_RESERVOIR":
            self.quotas = {"surprise": self.total_budget_bytes - HEADER_ALLOC_OVERHEAD_BYTES}
        elif policy == "4_BOUNDARY_WITNESS_ONLY":
            self.quotas = {"boundary": self.total_budget_bytes - HEADER_ALLOC_OVERHEAD_BYTES}
        elif policy == "5_MIXED_PROTECTED_STRATA_64KB":
            usable = self.total_budget_bytes - HEADER_ALLOC_OVERHEAD_BYTES
            self.quotas = {
                "uniform": int(usable * (24_576 / 64_512)),
                "surprise": int(usable * (16_384 / 64_512)),
                "boundary": int(usable * (12_288 / 64_512)),
                "revision": usable - int(usable * (24_576 / 64_512)) - int(usable * (16_384 / 64_512)) - int(usable * (12_288 / 64_512)),
            }
        elif policy == "6_COMPLETE_REPLAY_BOUNDED_REF":
            self.quotas = {"replay": 100 * 1024 * 1024}  # Bounded test ceiling (100 MiB ref)
        else:
            raise ValueError(f"Unknown Fossil Bed policy: {policy}")

        self.strata: Dict[str, List[FossilRecord]] = {k: [] for k in self.quotas}
        self.stratum_bytes: Dict[str, int] = {k: 0 for k in self.quotas}
        self.stream_seen_per_stratum: Dict[str, int] = {k: 0 for k in self.quotas}
        self.evictions: Dict[str, int] = {k: 0 for k in self.quotas}
        self.rejected_too_large: int = 0
        self.surprise_saturated_events: int = 0
        self.total_ingested: int = 0
        self.lossy_summary_counts: Dict[Any, int] = {}
        self.cpu_s: float = 0.0

    def allocated_bytes(self) -> int:
        return HEADER_ALLOC_OVERHEAD_BYTES + sum(self.stratum_bytes.values())

    def peak_stratum_saturation(self) -> Dict[str, bool]:
        return {k: (self.evictions[k] > 0) for k in self.quotas}

    def all_retained_records(self) -> List[FossilRecord]:
        out: List[FossilRecord] = []
        for recs in self.strata.values():
            out.extend(recs)
        return out

    def _serialize_size(self, payload: Dict[str, Any]) -> int:
        return len(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8"))

    def _admit_reservoir(self, stratum: str, rec: FossilRecord) -> None:
        q = self.quotas[stratum]
        self.stream_seen_per_stratum[stratum] += 1
        seen_n = self.stream_seen_per_stratum[stratum]
        if rec.total_slot_bytes > q:
            self.rejected_too_large += 1
            return

        lst = self.strata[stratum]
        # Admit directly while under byte quota
        if self.stratum_bytes[stratum] + rec.total_slot_bytes <= q:
            lst.append(rec)
            self.stratum_bytes[stratum] += rec.total_slot_bytes
            return

        # Saturation recorded cleanly
        if stratum == "surprise":
            self.surprise_saturated_events += 1

        if stratum == "uniform":
            # Byte-safe Vitter Algorithm R replacement for variable-sized records:
            # if chosen for inclusion (j < R), swap out chosen slot j (plus random extra if rec > victim)
            j = int(self.rng.integers(0, seen_n))
            if j < len(lst):
                victim = lst.pop(j)
                self.stratum_bytes[stratum] -= victim.total_slot_bytes
                self.evictions[stratum] += 1
                while lst and (self.stratum_bytes[stratum] + rec.total_slot_bytes > q):
                    k_extra = int(self.rng.integers(0, len(lst)))
                    extra = lst.pop(k_extra)
                    self.stratum_bytes[stratum] -= extra.total_slot_bytes
                    self.evictions[stratum] += 1
                if self.stratum_bytes[stratum] + rec.total_slot_bytes <= q:
                    lst.append(rec)
                    self.stratum_bytes[stratum] += rec.total_slot_bytes
            else:
                self.evictions[stratum] += 1
        else:
            # FIFO / Priority eviction under strict cap: evict lowest-surprise or oldest until space fits
            lst.sort(key=lambda r: (r.surprise_score, r.epoch))
            while lst and (self.stratum_bytes[stratum] + rec.total_slot_bytes > q):
                ev = lst.pop(0)
                self.stratum_bytes[stratum] -= ev.total_slot_bytes
                self.evictions[stratum] += 1
            if self.stratum_bytes[stratum] + rec.total_slot_bytes <= q:
                lst.append(rec)
                self.stratum_bytes[stratum] += rec.total_slot_bytes

    def ingest(
        self,
        record_id: int,
        epoch: int,
        payload: Dict[str, Any],
        summary_key: Any,
        surprise_score: float = 0.0,
        is_surprise: bool = False,
        is_boundary_witness: bool = False,
        is_revision_critical: bool = False,
        reacquirable: bool = False,
    ) -> None:
        t0 = time.process_time()
        self.total_ingested += 1
        self.lossy_summary_counts[summary_key] = self.lossy_summary_counts.get(summary_key, 0) + 1

        if self.policy == "1_LOSSY_SUMMARY_ONLY":
            self.cpu_s += time.process_time() - t0
            return

        p_bytes = self._serialize_size(payload)
        slot_bytes = p_bytes + RECORD_METADATA_BYTES
        rec = FossilRecord(
            record_id=int(record_id),
            epoch=int(epoch),
            stratum="pending",
            payload=payload,
            payload_bytes=p_bytes,
            total_slot_bytes=slot_bytes,
            surprise_score=float(surprise_score),
            is_boundary_witness=bool(is_boundary_witness),
            is_revision_critical=bool(is_revision_critical),
            reacquirable=bool(reacquirable),
        )

        if self.policy == "6_COMPLETE_REPLAY_BOUNDED_REF":
            self.strata["replay"].append(rec)
            self.stratum_bytes["replay"] += slot_bytes
        elif self.policy == "2_UNIFORM_RAW_RESERVOIR":
            self._admit_reservoir("uniform", rec)
        elif self.policy == "3_SURPRISE_ONLY_RESERVOIR":
            if is_surprise:
                self._admit_reservoir("surprise", rec)
        elif self.policy == "4_BOUNDARY_WITNESS_ONLY":
            if is_boundary_witness:
                self._admit_reservoir("boundary", rec)
        elif self.policy == "5_MIXED_PROTECTED_STRATA_64KB":
            # Mixed routing: protected strata NEVER overwrite the uniform ordinary reservoir!
            self._admit_reservoir("uniform", rec)
            if is_surprise:
                self._admit_reservoir("surprise", rec)
            if is_boundary_witness:
                self._admit_reservoir("boundary", rec)
            if is_revision_critical:
                self._admit_reservoir("revision", rec)

        self.cpu_s += time.process_time() - t0

    def detect_split(self, group_fn: Callable[[FossilRecord], Any], feature_fn: Callable[[FossilRecord], Any]) -> Dict[str, Any]:
        """Check whether retained records prove a hidden split inside any previously collapsed bucket."""
        t0 = time.process_time()
        buckets: Dict[Any, set[Any]] = {}
        retained = self.all_retained_records()
        # Deduplicate record_id in case mixed strata retained the same ID in two strata
        unique_retained = {r.record_id: r for r in retained}.values()
        for r in unique_retained:
            g = group_fn(r)
            f = feature_fn(r)
            buckets.setdefault(g, set()).add(f)
        split_buckets = [g for g, vals in buckets.items() if len(vals) >= 2]
        self.cpu_s += time.process_time() - t0
        return {
            "split_detected": len(split_buckets) > 0,
            "split_buckets": split_buckets,
            "unique_retained_count": len(unique_retained),
        }

    def refine_spectrometer_history(
        self,
        total_record_ids: Sequence[int],
        feature_fn: Callable[[FossilRecord], Optional[int]],
        mode: str = "SELECTIVELY_RECRUITED",
        reacquirable_ids: Optional[set[int]] = None,
        relevant_bucket_ids: Optional[set[int]] = None,
    ) -> Dict[str, Any]:
        """Assign honest dispositions over all N original IDs without inventing lost classifications!
        Modes: COMPLETE_RECONSTRUCTION, LAZY_REFINEMENT, SELECTIVELY_RECRUITED
        """
        t0 = time.process_time()
        retained_by_id = {r.record_id: r for r in self.all_retained_records()}
        reac_set = reacquirable_ids or set()

        supported = 0
        reacq = 0
        lost = 0
        lazy_deferred = 0
        index_updates = 0

        for rid in total_record_ids:
            if mode == "SELECTIVELY_RECRUITED" and relevant_bucket_ids is not None and rid not in relevant_bucket_ids:
                lazy_deferred += 1
                continue
            r = retained_by_id.get(int(rid))
            if r is not None and feature_fn(r) is not None:
                supported += 1
                if mode != "LAZY_REFINEMENT":
                    index_updates += 1
                else:
                    lazy_deferred += 1
            elif int(rid) in reac_set:
                reacq += 1
            else:
                lost += 1

        self.cpu_s += time.process_time() - t0
        return {
            "mode": mode,
            "REFINEMENT_SUPPORTED": supported,
            "REACQUISITION_REQUIRED": reacq,
            "HISTORICAL_DISTINCTION_LOST": lost,
            "lazy_or_unrecruited": lazy_deferred,
            "index_updates": index_updates,
            "fabricated_classifications": 0,
        }
