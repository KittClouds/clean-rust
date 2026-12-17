"""Track C09-02: Developmental Interface Monoid — VESPER-REC (attempt a036).

Implements exact non-attention compositional interface summaries:
  1. Additive Path Summary Monoid (d, l, h): (d+e, min(l, d+m), max(h, d+n))
  2. Deterministic Interface Monoid (M_w, H_w): exact end-state map + cumulative interior hazard
  3. Relational Nondeterministic Summary R_w subseteq (S x {0,1})^2: preserves hidden-correlation hazards
  4. Witness-Driven Hazard-Aware Partition Refinement (CEGAR-style splitting without phantom melts)
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Callable, Dict, FrozenSet, Iterable, List, Optional, Sequence, Set, Tuple


@dataclass(frozen=True)
class PathSummary:
    """Additive path extrema monoid tracking endpoint displacement d, min l, max h."""

    d: float
    l: float
    h: float

    @staticmethod
    def identity() -> "PathSummary":
        return PathSummary(0.0, 0.0, 0.0)

    def compose(self, other: "PathSummary") -> "PathSummary":
        return PathSummary(
            d=self.d + other.d,
            l=min(self.l, self.d + other.l),
            h=max(self.h, self.d + other.h),
        )


@dataclass(frozen=True)
class DetInterfaceSummary:
    """Deterministic finite-state summary (M_w, H_w):
    M_w[s] = final state after executing w from start s
    H_w[s] = 1 iff any intermediate or final step triggers hazard along execution of w from s.
    """

    M: Tuple[int, ...]
    H: Tuple[int, ...]

    @staticmethod
    def identity(n_states: int) -> "DetInterfaceSummary":
        return DetInterfaceSummary(M=tuple(range(n_states)), H=tuple([0] * n_states))

    def compose(self, other: "DetInterfaceSummary") -> "DetInterfaceSummary":
        """Execute `self` first, THEN `other`."""
        n = len(self.M)
        m_new = tuple(other.M[self.M[s]] for s in range(n))
        h_new = tuple(1 if (self.H[s] or other.H[self.M[s]]) else 0 for s in range(n))
        return DetInterfaceSummary(M=m_new, H=h_new)

    def byte_size(self) -> int:
        # 2 tuples of length n integers (8B pointer/int amortized + 64B header)
        return 64 + 16 * len(self.M)


@dataclass(frozen=True)
class RelInterfaceSummary:
    """Nondeterministic/abstract relational summary R_w: mapping (s, h_in) -> frozenset of (s_out, h_out)."""

    n_states: int
    edges: Tuple[Tuple[FrozenSet[Tuple[int, int]], FrozenSet[Tuple[int, int]]], ...]

    @staticmethod
    def from_det(det: DetInterfaceSummary) -> "RelInterfaceSummary":
        rows = []
        for s in range(det.n_states if hasattr(det, "n_states") else len(det.M)):
            s2 = det.M[s]
            hz = det.H[s]
            r0 = frozenset([(s2, hz)])
            r1 = frozenset([(s2, 1)])
            rows.append((r0, r1))
        return RelInterfaceSummary(n_states=len(det.M), edges=tuple(rows))

    @staticmethod
    def from_edges(n_states: int, trans_fn: Dict[Tuple[int, int], FrozenSet[Tuple[int, int]]]) -> "RelInterfaceSummary":
        rows = []
        for s in range(n_states):
            r0 = trans_fn.get((s, 0), frozenset())
            r1 = trans_fn.get((s, 1), frozenset())
            rows.append((r0, r1))
        return RelInterfaceSummary(n_states=n_states, edges=tuple(rows))

    def compose(self, other: "RelInterfaceSummary") -> "RelInterfaceSummary":
        """Exact relational composition (self followed by other) preserving coupled state-hazard reachability."""
        n = self.n_states
        rows = []
        for s in range(n):
            row_h: List[FrozenSet[Tuple[int, int]]] = []
            for h_in in (0, 1):
                reached: Set[Tuple[int, int]] = set()
                for s_mid, h_mid in self.edges[s][h_in]:
                    reached.update(other.edges[s_mid][h_mid])
                row_h.append(frozenset(reached))
            rows.append((row_h[0], row_h[1]))
        return RelInterfaceSummary(n_states=n, edges=tuple(rows))

    def image(self, start_pairs: Iterable[Tuple[int, int]]) -> FrozenSet[Tuple[int, int]]:
        out: Set[Tuple[int, int]] = set()
        for s, h in start_pairs:
            out.update(self.edges[s][h])
        return frozenset(out)

    def has_hazard(self, start_state: int, start_h: int = 0) -> bool:
        return any(h == 1 for _, h in self.edges[start_state][start_h])


def abstract_stepwise_galois(
    alpha_partition: Tuple[Tuple[int, ...], ...],
    ops: Sequence[DetInterfaceSummary],
) -> FrozenSet[Tuple[int, int]]:
    """Evaluate gamma o alpha stepwise composition (may create Phantom Melts!)."""
    # Map each concrete state to its abstract block index
    state_to_block: Dict[int, int] = {}
    for bi, blk in enumerate(alpha_partition):
        for s in blk:
            state_to_block[s] = bi

    # Start from state 0, hazard=0; track abstract block + hazard
    cur_pairs: Set[Tuple[int, int]] = {(0, 0)}
    for op in ops:
        # Concretize (gamma) all members of the block, apply concrete op, re-abstract block!
        next_blocks_and_h: Set[Tuple[int, int]] = set()
        for concrete_s, h_in in cur_pairs:
            bi = state_to_block[concrete_s]
            for s_rep in alpha_partition[bi]:  # gamma(alpha(s)) loses exact state identity!
                s_next = op.M[s_rep]
                h_next = 1 if (h_in or op.H[s_rep]) else 0
                next_blocks_and_h.add((s_next, h_next))
        cur_pairs = next_blocks_and_h
    return frozenset(cur_pairs)


def refine_partition_cegar(
    initial_partition: Tuple[Tuple[int, ...], ...],
    ops: Sequence[DetInterfaceSummary],
    max_iters: int = 16,
) -> Dict[str, Any]:
    """Hazard-aware witness-driven partition refinement eliminating Phantom Melts & successor splits."""
    blocks: List[Tuple[int, ...]] = [tuple(sorted(b)) for b in initial_partition]
    history_sizes = [len(blocks)]

    for _ in range(max_iters):
        state_to_b = {s: bi for bi, b in enumerate(blocks) for s in b}
        changed = False
        new_blocks: List[Tuple[int, ...]] = []
        for b in blocks:
            if len(b) <= 1:
                new_blocks.append(b)
                continue
            # Signature of each state inside block under available primitive ops: (next_block, hazard)
            sigs: Dict[Tuple[Tuple[int, int], ...], List[int]] = {}
            for s in b:
                sig = tuple((state_to_b[op.M[s]], op.H[s]) for op in ops)
                sigs.setdefault(sig, []).append(s)
            if len(sigs) > 1:
                changed = True
                for grp in sigs.values():
                    new_blocks.append(tuple(sorted(grp)))
            else:
                new_blocks.append(b)
        blocks = new_blocks
        if len(blocks) != history_sizes[-1]:
            history_sizes.append(len(blocks))
        if not changed:
            break

    return {
        "block_count_trajectory": history_sizes,
        "final_blocks": [list(b) for b in blocks],
        "n_final_classes": len(blocks),
    }
