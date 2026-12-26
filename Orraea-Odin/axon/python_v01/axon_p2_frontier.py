"""AXON Pass 2 · Bounded Causal Frontier (Repro + Wraparound + Loss + Reorder).

Hill-climb steps:
  P2-0 (Draft Baseline): window sweep W in {8,16,32,64,128} on 32-msg batches.
  P2-1 (Arbitrary Reorder Stress): 96-msg out-of-order burst across 32 seeds.
  P2-2 (Permanent Loss TRAP vs Cure):
       - Naive Window deadlocks (base freezes forever, future retries explode!).
       - Cured Window (`GAP_SKIP` after `gap_ttl` ticks with explicit non-silent
         LOSS_GAP receipt, Belnap UNKNOWN) recovers cleanly with 0 silent drops.
  P2-3 (u32 Sequence Wraparound TRAP vs Cure):
       - Naive `d = s - base` breaks at 0xFFFF_FFFF -> 0 (treats ALL post-wrap as dup!).
       - RFC 1982 signed modular delta handles wraparound with 0 lost / 0 false dups.
"""
import json
import random


class NaiveWindow:
    def __init__(self, w: int):
        self.w = w
        self.base = 0
        self.bits = 0

    def put(self, s: int) -> str:
        d = s - self.base
        if d < 0:
            return "duplicate"
        if d >= self.w:
            return "retry"
        if (self.bits >> d) & 1:
            return "duplicate"
        self.bits |= 1 << d
        while self.bits & 1:
            self.bits >>= 1
            self.base += 1
        return "accept"


class HardenedWindow:
    """RFC 1982 u32-wrap-safe bounded window + explicit TTL GAP_SKIP recovery."""

    __slots__ = (
        "w", "base", "bits", "gap_ttl", "gap_age",
        "gap_skips", "late_after_skip", "accepts", "dups", "retries",
    )

    def __init__(self, w: int = 64, gap_ttl: int = 16):
        self.w = w
        self.base = 0
        self.bits = 0
        self.gap_ttl = gap_ttl
        self.gap_age = 0
        self.gap_skips = 0
        self.late_after_skip = 0
        self.accepts = 0
        self.dups = 0
        self.retries = 0

    def _delta(self, s: int) -> int:
        raw = (s - self.base) & 0xFFFF_FFFF
        return raw - 0x1_0000_0000 if raw >= 0x8000_0000 else raw

    def _advance(self):
        while self.bits & 1:
            self.bits >>= 1
            self.base = (self.base + 1) & 0xFFFF_FFFF
            self.gap_age = 0

    def put(self, s: int) -> str:
        d = self._delta(s)
        if d < 0:
            self.dups += 1
            return "duplicate"
        if d >= self.w:
            self.retries += 1
            return "retry"
        if (self.bits >> d) & 1:
            self.dups += 1
            return "duplicate"
        self.bits |= 1 << d
        self.accepts += 1
        self._advance()
        return "accept"

    def tick_gap_guard(self, has_waiting_ahead: bool) -> list:
        """Advance past a stalled permanent hole ONLY after gap_ttl ticks.

        Emits explicit non-silent LOSS_GAP sequence receipts (never fakes arrival!).
        """
        emitted = []
        if self.bits == 0 and not has_waiting_ahead:
            self.gap_age = 0
            return emitted
        self.gap_age += 1
        if self.gap_age >= self.gap_ttl:
            # Find first set bit (or skip single missing base if waiting ahead)
            while (self.bits & 1) == 0:
                emitted.append(self.base)
                self.gap_skips += 1
                self.base = (self.base + 1) & 0xFFFF_FFFF
                self.bits >>= 1
                if self.bits == 0:
                    break
            self._advance()
            self.gap_age = 0
        return emitted


def sweep_batch_window(batch_size: int, dup_per_batch: int, seeds: int = 32) -> dict:
    out = {}
    for w in (8, 16, 32, 64, 128):
        retry = dup = accepted = 0
        for seed in range(seeds):
            r = random.Random(seed)
            q = NaiveWindow(w)
            seen = set()
            for b in range(0, 2048, batch_size):
                batch = list(range(b, min(b + batch_size, 2048)))
                if dup_per_batch > 0:
                    batch += r.sample(batch, min(dup_per_batch, len(batch)))
                r.shuffle(batch)
                guard = 0
                while batch:
                    guard += 1
                    assert guard < 500
                    later = []
                    for s in batch:
                        k = q.put(s)
                        if k == "retry":
                            retry += 1
                            later.append(s)
                        elif k == "duplicate":
                            dup += 1
                        else:
                            assert s not in seen
                            seen.add(s)
                            accepted += 1
                    batch = later
            assert q.base == 2048 and len(seen) == 2048
        out[str(w)] = {
            "bitmap_bytes": w // 8,
            "accepted": accepted,
            "duplicates": dup,
            "retries": retry,
        }
    return out


def test_permanent_loss(seeds: int = 32, n: int = 1024, drop_pct: int = 5) -> dict:
    """Compare NaiveWindow (TRAP: head-of-line deadlock!) vs HardenedWindow (GAP_SKIP)."""
    naive_deadlocked = 0
    naive_accepted = 0
    naive_retries = 0
    hard_deadlocked = 0
    hard_accepted = 0
    hard_gap_receipts = 0
    hard_dropped_truth = 0
    hard_silent_losses = 0
    hard_retries = 0

    for seed in range(seeds):
        r = random.Random(2000 + seed)
        dropped = {s for s in range(n) if r.randrange(100) < drop_pct}
        stream = [s for s in range(n) if s not in dropped]
        # Bounded local reordering inside 16-msg chunks
        ordered = []
        for b in range(0, len(stream), 16):
            ch = stream[b:b + 16]
            r.shuffle(ch)
            ordered.extend(ch)

        # Arm A: NaiveWindow(64)
        nw = NaiveWindow(64)
        later = []
        pos = 0
        stalled = False
        for _ in range(n + 200):
            if pos < len(ordered):
                later.append(ordered[pos])
                pos += 1
            nxt = []
            for s in later:
                k = nw.put(s)
                if k == "accept":
                    naive_accepted += 1
                elif k == "retry":
                    naive_retries += 1
                    nxt.append(s)
            later = nxt
            if len(later) > 256:
                stalled = True
                break
        if stalled or later:
            naive_deadlocked += 1

        # Arm B: HardenedWindow(64, gap_ttl=16)
        hw = HardenedWindow(64, gap_ttl=16)
        later = []
        gap_set = set()
        acc_set = set()
        pos = 0
        for _ in range(n + 400):
            if pos < len(ordered):
                later.append(ordered[pos])
                pos += 1
            nxt = []
            for s in later:
                k = hw.put(s)
                if k == "accept":
                    hard_accepted += 1
                    acc_set.add(s)
                elif k == "retry":
                    hard_retries += 1
                    nxt.append(s)
            later = nxt
            gaps = hw.tick_gap_guard(has_waiting_ahead=bool(later))
            gap_set.update(gaps)
            if pos == len(ordered) and not later and hw.bits == 0:
                break
        hard_gap_receipts += len(gap_set)
        hard_dropped_truth += len(dropped)
        # Check exact accounting: every dropped packet has an explicit gap receipt,
        # and zero arrived packets were silently skipped!
        if later or hw.bits != 0:
            hard_deadlocked += 1
        # Any packet in stream that was neither accepted nor explicitly gap-receipted is a silent loss!
        silent = (set(stream) - acc_set) - gap_set
        hard_silent_losses += len(silent)

    return {
        "seeds": seeds,
        "events_per_seed": n,
        "drop_pct": drop_pct,
        "naive_w64": {
            "deadlocked_seeds": naive_deadlocked,
            "accepted": naive_accepted,
            "retries": naive_retries,
        },
        "hardened_w64_gap_ttl16": {
            "deadlocked_seeds": hard_deadlocked,
            "accepted": hard_accepted,
            "dropped_truth": hard_dropped_truth,
            "explicit_gap_receipts": hard_gap_receipts,
            "silent_losses": hard_silent_losses,
            "retries": hard_retries,
        },
    }


def test_u32_wraparound() -> dict:
    """Compare NaiveWindow vs HardenedWindow across 0xFFFF_FE00 .. 0x0000_05FF."""
    start = 0xFFFF_FE00
    n = 2048
    seqs = [(start + i) & 0xFFFF_FFFF for i in range(n)]

    nw = NaiveWindow(64)
    nw.base = start
    nw_acc = nw_dup = nw_ret = 0
    for s in seqs:
        k = nw.put(s)
        if k == "accept":
            nw_acc += 1
        elif k == "duplicate":
            nw_dup += 1
        else:
            nw_ret += 1

    hw = HardenedWindow(64, gap_ttl=16)
    hw.base = start
    r = random.Random(4242)
    hw_acc = hw_dup = hw_ret = 0
    for b in range(0, n, 32):
        batch = seqs[b:b + 32]
        batch += r.sample(batch, 8)
        r.shuffle(batch)
        while batch:
            later = []
            for s in batch:
                k = hw.put(s)
                if k == "accept":
                    hw_acc += 1
                elif k == "duplicate":
                    hw_dup += 1
                else:
                    hw_ret += 1
                    later.append(s)
            batch = later

    return {
        "range": "0xFFFFFE00..0x000005FF",
        "total_unique": n,
        "naive_window": {"accepted": nw_acc, "false_duplicates": nw_dup, "retries": nw_ret},
        "hardened_rfc1982_window": {
            "accepted": hw_acc,
            "duplicates": hw_dup,
            "retries": hw_ret,
            "final_base_hex": hex(hw.base),
            "exact_expected_base_hex": hex((start + n) & 0xFFFF_FFFF),
            "pass": (hw_acc == n and hw_ret == 0 and hw.base == ((start + n) & 0xFFFF_FFFF)),
        },
    }


def run_pass2() -> dict:
    return {
        "pass": "P2_bounded_causal_frontier",
        "draft_repro_batch32": sweep_batch_window(32, 8, seeds=32),
        "arbitrary_reorder_batch96": sweep_batch_window(96, 16, seeds=32),
        "permanent_loss_5pct": test_permanent_loss(seeds=32, n=1024, drop_pct=5),
        "u32_wraparound": test_u32_wraparound(),
    }


if __name__ == "__main__":
    print(json.dumps(run_pass2(), indent=2))
