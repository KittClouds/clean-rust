"""EDEN V02 Transactional ABI, Belnap-Dunn four-valued algebra, SegmentedBitset, and DRO ledger.

Isolated from Commission 01 V01 and all donor laboratories.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from enum import Enum
import hashlib
import json
from typing import Any


class BDTruth(Enum):
    """Four-valued Belnap-Dunn truth-support pair (pos, neg)."""

    NEITHER = (0, 0)
    TRUE = (1, 0)
    FALSE = (0, 1)
    BOTH = (1, 1)

    @property
    def pos(self) -> int:
        return self.value[0]

    @property
    def neg(self) -> int:
        return self.value[1]


def bd_not(v: BDTruth) -> BDTruth:
    return BDTruth((v.neg, v.pos))


def bd_and(a: BDTruth, b: BDTruth) -> BDTruth:
    return BDTruth((a.pos & b.pos, a.neg | b.neg))


def bd_or(a: BDTruth, b: BDTruth) -> BDTruth:
    return BDTruth((a.pos | b.pos, a.neg & b.neg))


class SegmentedBitset:
    """Exact segmented bitset using 64-bit integer words (no u64 overflow at >= 64 elements)."""

    def __init__(self, size: int, words: list[int] | None = None):
        if size <= 0:
            raise ValueError("SegmentedBitset size must be positive")
        self.size = size
        self.num_words = (size + 63) // 64
        if words is None:
            self.words = [0] * self.num_words
        else:
            if len(words) != self.num_words:
                raise ValueError("Word count mismatch for SegmentedBitset")
            self.words = [int(w) & ((1 << 64) - 1) for w in words]
            self._mask_tail()

    def _mask_tail(self) -> None:
        rem = self.size % 64
        if rem != 0:
            self.words[-1] &= (1 << rem) - 1

    @classmethod
    def full(cls, size: int) -> "SegmentedBitset":
        words = [(1 << 64) - 1] * ((size + 63) // 64)
        bs = cls(size, words)
        bs._mask_tail()
        return bs

    @classmethod
    def from_indices(cls, size: int, indices: list[int] | set[int]) -> "SegmentedBitset":
        bs = cls(size)
        for idx in indices:
            bs.set(idx)
        return bs

    def set(self, idx: int) -> None:
        if not (0 <= idx < self.size):
            raise IndexError(idx)
        self.words[idx >> 6] |= 1 << (idx & 63)

    def clear(self, idx: int) -> None:
        if not (0 <= idx < self.size):
            raise IndexError(idx)
        self.words[idx >> 6] &= ~(1 << (idx & 63))

    def test(self, idx: int) -> bool:
        if not (0 <= idx < self.size):
            return False
        return bool((self.words[idx >> 6] >> (idx & 63)) & 1)

    def count(self) -> int:
        return sum(w.bit_count() for w in self.words)

    def is_empty(self) -> bool:
        return all(w == 0 for w in self.words)

    def __and__(self, other: "SegmentedBitset") -> "SegmentedBitset":
        if self.size != other.size:
            raise ValueError("Size mismatch in bitset AND")
        return SegmentedBitset(self.size, [a & b for a, b in zip(self.words, other.words)])

    def __or__(self, other: "SegmentedBitset") -> "SegmentedBitset":
        if self.size != other.size:
            raise ValueError("Size mismatch in bitset OR")
        return SegmentedBitset(self.size, [a | b for a, b in zip(self.words, other.words)])

    def indices(self) -> list[int]:
        out: list[int] = []
        for wi, w in enumerate(self.words):
            base = wi << 6
            tmp = w
            while tmp:
                lsb = tmp & -tmp
                bit = lsb.bit_length() - 1
                out.append(base + bit)
                tmp ^= lsb
        return out

    def digest(self) -> str:
        payload = f"{self.size}:" + ",".join(f"{w:016x}" for w in self.words)
        return hashlib.sha256(payload.encode("utf-8")).hexdigest()[:16]


class DROState(str, Enum):
    PROPOSED = "PROPOSED"
    ADMITTED = "ADMITTED"
    PENDING = "PENDING"
    VERIFYING = "VERIFYING"
    COMMITTED = "COMMITTED"
    ABORTED = "ABORTED"


class DRORefusal(str, Enum):
    COMMITTED = "COMMITTED"
    ILLEGAL_INITIATION = "ILLEGAL_INITIATION"
    NEEDS_ACQUISITION = "NEEDS_ACQUISITION"
    SYNTHESIS_INCOMPLETE = "SYNTHESIS_INCOMPLETE"
    RESOURCE_LIMIT = "RESOURCE_LIMIT"
    VERIFICATION_FAILED = "VERIFICATION_FAILED"
    STALE_EVIDENCE = "STALE_EVIDENCE"
    CANCELLED = "CANCELLED"
    BUDGET_EXHAUSTED = "BUDGET_EXHAUSTED"


@dataclass
class BudgetLedger:
    """Enforces exact additive budget conservation B0 = spent + reserved + available."""

    initial_budget: int
    gate_fee: int = 1
    spent: int = 0
    reserved: int = 0
    available: int = field(init=False)
    peak_state_bytes: int = 0

    def __post_init__(self) -> None:
        if self.initial_budget < 0 or self.gate_fee < 0:
            raise ValueError("Budgets and gate fee must be non-negative")
        self.available = self.initial_budget
        self.assert_invariant()

    def assert_invariant(self) -> None:
        assert self.spent >= 0 and self.reserved >= 0 and self.available >= 0, (
            f"Negative budget component: spent={self.spent}, res={self.reserved}, avail={self.available}"
        )
        assert self.spent + self.reserved + self.available == self.initial_budget, (
            f"Conservation broken: {self.spent}+{self.reserved}+{self.available} != {self.initial_budget}"
        )

    def charge_gate(self) -> bool:
        """Charges deterministic proposal check fee; returns False if exhausted."""
        self.assert_invariant()
        if self.available < self.gate_fee:
            return False
        self.available -= self.gate_fee
        self.spent += self.gate_fee
        self.assert_invariant()
        return True

    def reserve(self, amount: int) -> bool:
        self.assert_invariant()
        if amount < 0 or self.available < amount:
            return False
        self.available -= amount
        self.reserved += amount
        self.assert_invariant()
        return True

    def consume_from_reserve(self, amount: int) -> bool:
        self.assert_invariant()
        if amount < 0 or self.reserved < amount:
            return False
        self.reserved -= amount
        self.spent += amount
        self.assert_invariant()
        return True

    def release_unused_reserve(self) -> int:
        self.assert_invariant()
        rel = self.reserved
        self.reserved = 0
        self.available += rel
        self.assert_invariant()
        return rel

    def record_occupancy(self, num_bytes: int) -> None:
        if num_bytes > self.peak_state_bytes:
            self.peak_state_bytes = num_bytes


@dataclass
class PendingDRO:
    op_id: str
    op_family: str
    args: dict[str, Any]
    state: DROState
    duration_total: int
    duration_elapsed: int
    reserved_max: int
    consumed_work: int
    dependency_epoch: int
    committed_inputs_digest: str
    tentative_payload: dict[str, Any] = field(default_factory=dict)
    organism_rng_state: dict[str, Any] | None = None

    def to_dict(self) -> dict[str, Any]:
        return {
            "op_id": self.op_id,
            "op_family": self.op_family,
            "args": self.args,
            "state": self.state.value,
            "duration_total": self.duration_total,
            "duration_elapsed": self.duration_elapsed,
            "reserved_max": self.reserved_max,
            "consumed_work": self.consumed_work,
            "dependency_epoch": self.dependency_epoch,
            "committed_inputs_digest": self.committed_inputs_digest,
            "tentative_payload": self.tentative_payload,
            "organism_rng_state": self.organism_rng_state,
        }

    @classmethod
    def from_dict(cls, d: dict[str, Any]) -> "PendingDRO":
        return cls(
            op_id=d["op_id"],
            op_family=d["op_family"],
            args=dict(d["args"]),
            state=DROState(d["state"]),
            duration_total=int(d["duration_total"]),
            duration_elapsed=int(d["duration_elapsed"]),
            reserved_max=int(d["reserved_max"]),
            consumed_work=int(d["consumed_work"]),
            dependency_epoch=int(d["dependency_epoch"]),
            committed_inputs_digest=str(d["committed_inputs_digest"]),
            tentative_payload=dict(d.get("tentative_payload", {})),
            organism_rng_state=d.get("organism_rng_state"),
        )


@dataclass
class CapabilityAncestry:
    """Separates executable AST dependencies from discovery/evidential/economic history."""

    def_id: str
    executable_deps: list[str]
    evidential_receipts: list[str]
    investigative_deps: list[str]
    authority_event: str
    dependency_epoch: int
    measured_counterfactual_roi: float | None = None  # Only set by controlled ablation, never inferred from trace

    def to_dict(self) -> dict[str, Any]:
        return {
            "def_id": self.def_id,
            "executable_deps": list(self.executable_deps),
            "evidential_receipts": list(self.evidential_receipts),
            "investigative_deps": list(self.investigative_deps),
            "authority_event": self.authority_event,
            "dependency_epoch": self.dependency_epoch,
            "measured_counterfactual_roi": self.measured_counterfactual_roi,
        }


@dataclass
class CandidateAction:
    """Unified structured action descriptor scored via shared f_theta(h, e(a))."""

    op_family: str
    args: tuple[Any, ...]
    expected_cost: int
    duration: int
    is_pure_observation: bool
    refines_current_j: bool
    lib_slot: int = -1
    legal: bool = True

    def key(self) -> str:
        return f"{self.op_family}:{self.args}"


def stable_hash(obj: Any) -> str:
    blob = json.dumps(obj, sort_keys=True, separators=(",", ":")).encode("utf-8")
    return hashlib.sha256(blob).hexdigest()
