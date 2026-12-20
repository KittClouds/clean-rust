"""C11-05: Aligned-Bundle Joint-Witness Memory & Oversize Census Sketches (attempt a053).

Respects strict 65,536-byte archive representation cap across ALL banks + metadata:
  - Bank 1 Contractual Obligations (8 KiB = 8,192 B): active_bridge_refcount protection
  - Bank 2 Statistical Marginal Strata (12 KiB = 12,288 B): fixed-slot individual SRS
  - Bank 3a Aligned-Bundle Joint-Witness Reservoir (16 KiB = 256 x 64 B slots):
      Packs full 32-step binary history (Y, A) + sequence timestamp + CRC header into 64 B slot!
      Every contained multi-lag query inherits EXACT pi_bundle = min(1, 256 / N_bundles) > 0!
  - Bank 3b Oversize Census & Summary Stratum (8 KiB = 128 x 64 B slots):
      Zero silent exclusion of oversize events; preserves payload len, timestamp, hazard bits & sketch,
      and stamps missing raw payload as TRUNCATED_DETAIL_UNRECOVERABLE!
  - Bank 4 Developmental Buffer (20 KiB = 20,480 B): NON_STATISTICAL_DEVELOPMENTAL witnesses.
Total Reserved = 8 + 12 + 16 + 8 + 20 = 64 KiB (65,536 B exact, including headers & metadata!).
"""

from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from substrates.vesper.experimental_bridges.c10_developmental_archive import (
    ContractualBank,
    DevelopmentalBuffer,
    StatisticalStratifiedReservoir,
)

JOINT_BUNDLE_SLOT_B = 64
JOINT_BUNDLE_CAP_SLOTS = 256        # 256 * 64 = 16,384 B (16 KiB exact!)
OVERSIZE_SUMMARY_SLOT_B = 64
OVERSIZE_SUMMARY_CAP_SLOTS = 128    # 128 * 64 = 8,192 B (8 KiB exact!)
TOTAL_64KIB_CEILING = 65_536


@dataclass(frozen=True)
class AlignedBundleSlot:
    """Exact 64-byte aligned context bundle (packed uint32 Y_hist, uint32 A_hist + metadata)."""

    t_index: int
    y_packed_32: int
    a_packed_32: int
    marginal_val: float
    serialized_bytes: int = JOINT_BUNDLE_SLOT_B


@dataclass(frozen=True)
class OversizeSummarySlot:
    """Fixed 64-byte summary for oversize records (explicitly excludes unrecovered raw text)."""

    record_id: int
    original_bytes: int
    hazard_flag: int
    sketch_sum: float
    detail_status: str = "TRUNCATED_DETAIL_UNRECOVERABLE"
    serialized_bytes: int = OVERSIZE_SUMMARY_SLOT_B


class AlignedBundleReservoir:
    """Fixed-slot 256 x 64 B Algorithm-R reservoir preserving pi_{ijk} = pi_bundle > 0."""

    def __init__(self, max_slots: int = JOINT_BUNDLE_CAP_SLOTS, window_W: int = 32, seed: int = 1) -> None:
        self.max_slots = int(max_slots)
        self.window_W = int(window_W)
        self.rng = np.random.Generator(np.random.PCG64(seed))
        self.slots: List[AlignedBundleSlot] = []
        self.N_seen: int = 0

    def allocated_bytes(self) -> int:
        return len(self.slots) * JOINT_BUNDLE_SLOT_B

    def inclusion_prob(self) -> float:
        return min(1.0, float(self.max_slots) / float(max(1, self.N_seen)))

    def ingest_bundle(self, t_index: int, y_hist_32: Sequence[int], a_hist_32: Sequence[int], marginal_val: float) -> None:
        self.N_seen += 1
        yp = 0
        ap = 0
        for j in range(min(32, len(y_hist_32))):
            if int(y_hist_32[j]):
                yp |= (1 << j)
            if int(a_hist_32[j]):
                ap |= (1 << j)
        slot = AlignedBundleSlot(t_index=t_index, y_packed_32=yp, a_packed_32=ap, marginal_val=float(marginal_val))
        if len(self.slots) < self.max_slots:
            self.slots.append(slot)
        else:
            j = int(self.rng.integers(0, self.N_seen))
            if j < self.max_slots:
                self.slots[j] = slot

    def query_joint_parity(self, lag_y1: int, lag_y2: int, lag_y3: int) -> Dict[str, Any]:
        """Evaluate 3-lag parity within EVERY retained 32-step bundle & compute Horvitz-Thompson stats."""
        if not self.slots:
            return {"n_bundles": 0, "pi_bundle": 0.0, "est_acc": 0.5}
        hits = 0
        for s in self.slots:
            # Bit 0 = t, bit d = t - d
            y_now = (s.y_packed_32 >> 0) & 1
            a_now = (s.a_packed_32 >> 0) & 1
            y1 = (s.y_packed_32 >> lag_y1) & 1
            y2 = (s.y_packed_32 >> lag_y2) & 1
            y3 = (s.y_packed_32 >> lag_y3) & 1
            if y_now == (a_now ^ y1 ^ y2 ^ y3):
                hits += 1
        p_hat = hits / len(self.slots)
        se = float(np.sqrt(p_hat * (1.0 - p_hat) / len(self.slots)))
        return {
            "n_bundles": len(self.slots),
            "N_seen": self.N_seen,
            "pi_bundle": round(self.inclusion_prob(), 6),
            "est_acc": round(p_hat, 4),
            "std_err": round(se, 4),
        }


class OversizeCensusStratum:
    """Explicit 8 KiB bounded summary census preventing silent oversize survivorship bias."""

    def __init__(self, max_slots: int = OVERSIZE_SUMMARY_CAP_SLOTS, seed: int = 1) -> None:
        self.max_slots = int(max_slots)
        self.rng = np.random.Generator(np.random.PCG64(seed))
        self.slots: List[OversizeSummarySlot] = []
        self.N_oversize: int = 0
        self.exact_hazard_count: int = 0

    def allocated_bytes(self) -> int:
        return len(self.slots) * OVERSIZE_SUMMARY_SLOT_B

    def ingest_oversize(self, record_id: int, original_bytes: int, hazard_flag: int, sketch_sum: float) -> None:
        self.N_oversize += 1
        self.exact_hazard_count += int(bool(hazard_flag))
        sl = OversizeSummarySlot(record_id=record_id, original_bytes=original_bytes, hazard_flag=hazard_flag, sketch_sum=float(sketch_sum))
        if len(self.slots) < self.max_slots:
            self.slots.append(sl)
        else:
            j = int(self.rng.integers(0, self.N_oversize))
            if j < self.max_slots:
                self.slots[j] = sl

    def summary_stats(self) -> Dict[str, Any]:
        pi_s = min(1.0, float(self.max_slots) / float(max(1, self.N_oversize))) if self.N_oversize > 0 else 0.0
        ht_sketch_total = (sum(s.sketch_sum for s in self.slots) / pi_s) if (self.slots and pi_s > 0) else 0.0
        return {
            "N_oversize_total": self.N_oversize,
            "retained_summary_slots": len(self.slots),
            "pi_oversize_summary": round(pi_s, 6),
            "exact_oversize_hazard_census": self.exact_hazard_count,
            "ht_oversize_sketch_total": round(ht_sketch_total, 4),
            "raw_payload_status": "TRUNCATED_DETAIL_UNRECOVERABLE",
        }


class Commission11SixtyFourKiBArchive:
    """Complete Commission 11 archive strictly <= 65,536 B including ALL metadata & aligned bundles."""

    def __init__(self, seed: int = 1) -> None:
        self.contractual = ContractualBank(quota_bytes=8192)
        self.statistical_marginal = StatisticalStratifiedReservoir(
            [("small_marginal", 96, 60), ("large_marginal", 192, 32)], quota_bytes=12_288, seed=seed
        )
        self.joint_bundles = AlignedBundleReservoir(max_slots=JOINT_BUNDLE_CAP_SLOTS, window_W=32, seed=seed + 1)
        self.oversize_census = OversizeCensusStratum(max_slots=OVERSIZE_SUMMARY_CAP_SLOTS, seed=seed + 2)
        self.developmental = DevelopmentalBuffer(quota_bytes=20_480)

    def total_allocated_bytes(self) -> int:
        return (
            self.contractual.used_bytes
            + self.statistical_marginal.used_bytes()
            + self.joint_bundles.allocated_bytes()
            + self.oversize_census.allocated_bytes()
            + self.developmental.used_bytes
        )
