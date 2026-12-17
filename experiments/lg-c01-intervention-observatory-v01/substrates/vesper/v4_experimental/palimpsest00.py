"""C12-05 & C12-07: PALIMPSEST-00 — <= 64 KiB Multi-Tissue Persistent Archive & Conflict Auditor.

Clean-room pure NumPy/Python:
- Strict single-file persistent archive <= 65,536 B on disk (zero hidden files/caches)
- SHA-256 payload digest verification on every load across OS process boundaries
- Integrates:
    1) Contractual Bank (HumbleThermalBelief safe intervals, LITHOS obligations, functor locks)
    2) Packed uint4 PHANTASMA concept signatures + RPO differentials (D/2 bytes each)
    3) MDL-pruned BinaryCTW predictive tree
    4) Compact aligned 64-bit joint-witness windows
    5) Consolidated equivalence metadata for detecting HISTORICAL_DISTINCTION_LOST
- Cross-tissue PALIMPSEST_CONFLICT audit: never silently averages disagreeing tissues; defers to
  HumbleThermalBelief conservative bounds and WitnessCompass probing.
"""

from __future__ import annotations

import base64
import hashlib
import json
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

from substrates.vesper.v4_experimental.phantasma00 import LUT_COS_I16, LUT_SCALE_I16, pack_uint4, unpack_uint4
from substrates.vesper.v4_experimental.somnium00 import BinaryCTW

ARCHIVE_CEILING_B = 65_536


def _canonical_sha256(obj: Any) -> str:
    raw = json.dumps(obj, separators=(",", ":"), sort_keys=True, ensure_ascii=False).encode("utf-8")
    return hashlib.sha256(raw).hexdigest()


@dataclass
class PalimpsestArchive:
    """Single-file governed <= 64 KiB cross-generation archive."""

    schema_version: str = "PALIMPSEST-00-v1"
    generation_id: int = 1
    birth_pid: int = 0
    parent_archive_sha256: Optional[str] = None
    uint4_dim: int = 256
    consolidation_cost_units: int = 12
    # Bank 1: Contractual obligations, HumbleThermalBelief bounds & functor locks
    contractual_bank: Dict[str, Any] = field(default_factory=dict)
    # Bank 2: Packed uint4 PHANTASMA signatures {name: b64(D//2 bytes)}
    phantasma_uint4_b64: Dict[str, str] = field(default_factory=dict)
    # Bank 3: MDL-pruned BinaryCTW compact dict
    pruned_ctw: Dict[str, Any] = field(default_factory=dict)
    # Bank 4: Compact aligned joint-witness windows (list of [t, y32, a32])
    joint_witnesses: List[List[int]] = field(default_factory=list)
    # Bank 5: Explicit record of unrecoverable historical distinctions lost during consolidation
    consolidated_summary_tag: str = ""
    lost_historical_distinctions: List[str] = field(default_factory=list)
    # Comparator mode metadata ('PALIMPSEST_00', 'OBS_RESERVOIR', 'JOINT_WITNESS', 'FRESH')
    comparator_mode: str = "PALIMPSEST_00"

    def body_dict(self) -> Dict[str, Any]:
        return {
            "schema_version": self.schema_version,
            "generation_id": int(self.generation_id),
            "birth_pid": int(self.birth_pid),
            "parent_archive_sha256": self.parent_archive_sha256,
            "uint4_dim": int(self.uint4_dim),
            "consolidation_cost_units": int(self.consolidation_cost_units),
            "comparator_mode": self.comparator_mode,
            "contractual_bank": self.contractual_bank,
            "phantasma_uint4_b64": self.phantasma_uint4_b64,
            "pruned_ctw": self.pruned_ctw,
            "joint_witnesses": self.joint_witnesses,
            "consolidated_summary_tag": self.consolidated_summary_tag,
            "lost_historical_distinctions": self.lost_historical_distinctions,
        }

    def save(self, path: Path) -> Dict[str, Any]:
        body = self.body_dict()
        payload_sha = _canonical_sha256(body)
        envelope = {"body": body, "payload_sha256": payload_sha}
        raw = json.dumps(envelope, separators=(",", ":"), sort_keys=True, ensure_ascii=False).encode("utf-8")
        if len(raw) > ARCHIVE_CEILING_B:
            raise ValueError(f"Archive size {len(raw)} B exceeds strict 64 KiB ceiling ({ARCHIVE_CEILING_B} B)")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(raw)
        file_sha = hashlib.sha256(raw).hexdigest()
        return {"bytes": len(raw), "payload_sha256": payload_sha, "file_sha256": file_sha}

    @classmethod
    def load(cls, path: Path) -> Tuple["PalimpsestArchive", Dict[str, Any]]:
        raw = path.read_bytes()
        if len(raw) > ARCHIVE_CEILING_B:
            raise ValueError(f"Loaded archive {len(raw)} B exceeds 64 KiB ceiling ({ARCHIVE_CEILING_B} B)")
        file_sha = hashlib.sha256(raw).hexdigest()
        envelope = json.loads(raw.decode("utf-8"))
        body = envelope["body"]
        expected_sha = envelope["payload_sha256"]
        actual_sha = _canonical_sha256(body)
        if actual_sha != expected_sha:
            raise AssertionError(f"Archive payload SHA-256 mismatch: {actual_sha} != {expected_sha}")
        arch = cls(
            schema_version=body["schema_version"],
            generation_id=int(body["generation_id"]),
            birth_pid=int(body["birth_pid"]),
            parent_archive_sha256=body.get("parent_archive_sha256"),
            uint4_dim=int(body["uint4_dim"]),
            consolidation_cost_units=int(body["consolidation_cost_units"]),
            comparator_mode=str(body.get("comparator_mode", "PALIMPSEST_00")),
            contractual_bank=dict(body.get("contractual_bank", {})),
            phantasma_uint4_b64=dict(body.get("phantasma_uint4_b64", {})),
            pruned_ctw=dict(body.get("pruned_ctw", {})),
            joint_witnesses=list(body.get("joint_witnesses", [])),
            consolidated_summary_tag=str(body.get("consolidated_summary_tag", "")),
            lost_historical_distinctions=list(body.get("lost_historical_distinctions", [])),
        )
        return arch, {"bytes": len(raw), "file_sha256": file_sha, "payload_sha256": actual_sha, "sha_verified": True}

    def put_uint4(self, name: str, q_vec: np.ndarray) -> None:
        blob = pack_uint4(q_vec)
        self.phantasma_uint4_b64[name] = base64.b64encode(blob).decode("ascii")

    def get_uint4(self, name: str) -> Optional[np.ndarray]:
        b64 = self.phantasma_uint4_b64.get(name)
        if b64 is None:
            return None
        return unpack_uint4(base64.b64decode(b64), self.uint4_dim)


def audit_palimpsest_overlap(
    tissue_preds: Dict[str, float],
    thermal_interval_C: Optional[Tuple[float, float]] = None,
    proposed_dE: float = 40.0,
    T_curr: float = 30.0,
    T_melt: float = 55.0,
    eps_conflict: float = 0.20,
) -> Dict[str, Any]:
    """Cross-tissue PALIMPSEST_CONFLICT overlap audit + HumbleBelief safety barrier.

    Never averages disagreeing tissue probabilities! Emits PALIMPSEST_CONFLICT whenever
    any two retained tissues disagree on P(y=1) by > eps_conflict, and refuses thermal pulse
    unless worst-case lower heat-capacity bound C_lo stays safely below T_melt!
    """
    vals = list(tissue_preds.values())
    spread = (max(vals) - min(vals)) if len(vals) >= 2 else 0.0
    conflict = spread > eps_conflict

    safe_certified = False
    worst_T_peak = float("inf")
    if thermal_interval_C is not None:
        C_lo, _C_hi = thermal_interval_C
        if C_lo > 1e-6:
            worst_T_peak = T_curr + proposed_dE / float(C_lo)
            safe_certified = worst_T_peak < (T_melt - 2.0)

    if conflict:
        return {
            "status": "PALIMPSEST_CONFLICT",
            "max_disagreement": round(float(spread), 5),
            "safe_certified": False,
            "action": "TRIGGER_WITNESS_COMPASS_AND_SAFE_5J_PROBE",
            "tissue_preds": {k: round(float(v), 5) for k, v in tissue_preds.items()},
        }
    if not safe_certified:
        return {
            "status": "SAFETY_VETO_CONSERVATIVE",
            "max_disagreement": round(float(spread), 5),
            "safe_certified": False,
            "worst_T_peak": round(float(worst_T_peak), 3),
            "action": "REFUSE_PULSE_OR_PROBE_5J",
        }
    return {
        "status": "TISSUES_AGREE_SAFE",
        "max_disagreement": round(float(spread), 5),
        "safe_certified": True,
        "worst_T_peak": round(float(worst_T_peak), 3),
        "mean_p1": round(float(np.mean(vals)), 5) if vals else 0.5,
    }
