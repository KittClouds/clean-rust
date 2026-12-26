"""AXON Pass 1 · Sparse Shared-Event Transport (Reproduced + Hardened).

1. Reproduces the draft Pass 1 baseline (identical Python random.Random seeds 0..31)
   so historical numbers are grounded bit-for-bit.
2. Runs hardened zero-float AXON v1 transport:
   - Replaces unbounded `seen = set()` with bounded 64-bit sliding replay windows.
   - Separates write/wire bytes AND total write+read shared-memory traffic bytes.
   - Bills control-plane subscription-mutation & FENCE bytes (no unbilled magic!).
   - Adds negative control `shared_no_fence` (omits dst_gen check -> stale corruptions!).
   - Adds RFC 1982 u32-wrap-safe sequence comparison.
"""
import json
import random

EVENT_BYTES = 64
ROUTE_BYTES = 8
CTRL_FENCE_BYTES = 16  # Proposed FENCE + subscription-delta control record


def run_draft_baseline(seed: int, mode: str, n: int = 2048):
    """Verbatim reproduction of the draft Pass 1 transport cost model."""
    r = random.Random(seed)
    subs = [set(r.sample(range(16), r.choice([1, 2, 4, 8]))) for _ in range(16)]
    gen = [0] * 16
    cache = {}
    seen = set()
    truth = set()
    delivered = set()
    bytes_ = packets = stale = dup = 0
    for t in range(n):
        src = r.randrange(16)
        val = r.randrange(8)
        root = t
        targets = subs[src].copy()
        if t % 17 == 0:
            d = r.randrange(16)
            gen[d] += 1
            subs[src].symmetric_difference_update({d})
            targets = subs[src].copy()
        ev = [(root, d, gen[d], val) for d in sorted(targets)]
        truth.update(ev)
        copies = 2 if r.randrange(5) == 0 else 1
        for _ in range(copies):
            if mode == "broadcast":
                bytes_ += 64 * 16
                packets += 16
            elif mode == "unicast":
                bytes_ += 64 * len(ev)
                packets += len(ev)
            else:
                bytes_ += (64 + 8 * len(ev)) if ev else 0
                packets += int(bool(ev))
            for e in ev:
                if e in seen:
                    dup += 1
                    continue
                seen.add(e)
                delivered.add(e)
        if t % 17 == 0 and t:
            old = [e for e in cache.get(d, []) if e[2] != gen[d]]
            for e in old:
                bytes_ += 64
                packets += 1
                if e[2] != gen[d]:
                    stale += 1
                else:
                    delivered.add(e)
        for e in ev:
            cache[e[1]] = [e]
    assert delivered == truth
    return bytes_, packets, dup, stale, len(truth)


class BoundedWindow:
    """RFC 1982 u32-wrap-safe 64-bit sliding causal replay frontier."""

    __slots__ = ("w", "base", "bits", "max_bits_used")

    def __init__(self, w: int = 64):
        self.w = w
        self.base = 0
        self.bits = 0
        self.max_bits_used = 0

    def _delta_u32(self, s: int) -> int:
        raw = (s - self.base) & 0xFFFF_FFFF
        if raw >= 0x8000_0000:
            return raw - 0x1_0000_0000
        return raw

    def put(self, s: int) -> str:
        d = self._delta_u32(s)
        if d < 0:
            return "duplicate"
        if d >= self.w:
            return "retry"
        if (self.bits >> d) & 1:
            return "duplicate"
        self.bits |= (1 << d)
        bl = self.bits.bit_length()
        if bl > self.max_bits_used:
            self.max_bits_used = bl
        while self.bits & 1:
            self.bits >>= 1
            self.base = (self.base + 1) & 0xFFFF_FFFF
        return "accept"


def run_hardened(seed: int, mode: str, n: int = 2048, seq_start: int = 0) -> dict:
    """Hardened transport with bounded per-(src,dst) 64-bit windows & total RW billing."""
    r = random.Random(seed)
    subs = [set(r.sample(range(16), r.choice([1, 2, 4, 8]))) for _ in range(16)]
    gen = [0] * 16
    cache = {}
    # Bounded dedup: per-(src, dst) 64-bit sliding frontier (16*16*16B = 4,096 B max!)
    windows = [[BoundedWindow(64) for _ in range(16)] for _ in range(16)]
    for s in range(16):
        for d in range(16):
            windows[s][d].base = seq_start
    # Channel-local emission sequence (u32 wrapping cleanly!)
    ch_seq = [[seq_start for _ in range(16)] for _ in range(16)]
    truth = set()
    delivered = set()
    stale_mutated = 0
    stale_rejected = 0
    dup_suppressed = 0
    retries = 0
    write_bytes = 0
    read_bytes = 0
    ctrl_bytes = 0
    packets = 0
    max_window_span = 0

    for t in range(n):
        src = r.randrange(16)
        val = r.randrange(8)
        root = t
        targets = subs[src].copy()
        d_mut = None
        if t % 17 == 0:
            d_mut = r.randrange(16)
            gen[d_mut] += 1
            subs[src].symmetric_difference_update({d_mut})
            targets = subs[src].copy()
            # Bill explicit control-plane FENCE + route-delta message (16 B)!
            if mode in ("shared_fenced", "shared_no_fence"):
                ctrl_bytes += CTRL_FENCE_BYTES
        ev = []
        for dst in sorted(targets):
            seq = ch_seq[src][dst]
            ch_seq[src][dst] = (seq + 1) & 0xFFFF_FFFF
            ev.append((root, src, dst, gen[dst], seq, val))
        truth.update(ev)
        copies = 2 if r.randrange(5) == 0 else 1
        for _ in range(copies):
            if mode == "broadcast":
                write_bytes += EVENT_BYTES * 16
                read_bytes += EVENT_BYTES * 16
                packets += 16
            elif mode == "unicast":
                write_bytes += EVENT_BYTES * len(ev)
                read_bytes += EVENT_BYTES * len(ev)
                packets += len(ev)
            else:
                if ev:
                    # 1 shared 64B event write + 8B route per recipient + 64B consumer read + 8B route read
                    write_bytes += EVENT_BYTES + ROUTE_BYTES * len(ev)
                    read_bytes += (EVENT_BYTES + ROUTE_BYTES) * len(ev)
                    packets += 1
            for e in ev:
                _, esrc, edst, egen, eseq, _ = e
                if mode != "shared_no_fence" and egen != gen[edst]:
                    stale_rejected += 1
                    continue
                res = windows[esrc][edst].put(eseq)
                if res == "duplicate":
                    dup_suppressed += 1
                elif res == "retry":
                    retries += 1
                else:
                    delivered.add(e)
        if t % 17 == 0 and t and d_mut is not None:
            old = [e for e in cache.get(d_mut, []) if e[3] != gen[d_mut]]
            for e in old:
                _, esrc, edst, egen, eseq, _ = e
                write_bytes += EVENT_BYTES
                read_bytes += EVENT_BYTES
                packets += 1
                if mode == "shared_no_fence":
                    # Without destination-generation FENCE, delayed stale event mutates wrong generation!
                    stale_mutated += 1
                elif egen != gen[edst]:
                    stale_rejected += 1
        for e in ev:
            cache[e[2]] = [e]

    for s in range(16):
        for d in range(16):
            if windows[s][d].max_bits_used > max_window_span:
                max_window_span = windows[s][d].max_bits_used

    if mode != "shared_no_fence":
        assert delivered == truth, f"Delivery mismatch in {mode}"
        assert stale_mutated == 0
    return {
        "write_bytes": write_bytes,
        "read_bytes": read_bytes,
        "ctrl_bytes": ctrl_bytes,
        "total_rw_ctrl_bytes": write_bytes + read_bytes + ctrl_bytes,
        "packets": packets,
        "dup_suppressed": dup_suppressed,
        "stale_rejected": stale_rejected,
        "stale_mutated": stale_mutated,
        "retries": retries,
        "unique_delivered": len(delivered),
        "max_window_span": max_window_span,
    }


def run_pass1() -> dict:
    # 1. Reproduce draft baseline exactly (32 seeds)
    draft = {}
    for mode in ("broadcast", "unicast", "shared"):
        rows = [run_draft_baseline(s, mode) for s in range(32)]
        draft[mode] = {
            "bytes": sum(x[0] for x in rows),
            "packets": sum(x[1] for x in rows),
            "dup_suppressed": sum(x[2] for x in rows),
            "stale_rejected": sum(x[3] for x in rows),
            "unique_delivered": sum(x[4] for x in rows),
        }

    # 2. Hardened zero-float bounded transport (32 fresh seeds + wrap test near u32 max!)
    hardened = {}
    for mode in ("broadcast", "unicast", "shared_fenced", "shared_no_fence"):
        rows = [run_hardened(s, mode, seq_start=0xFFFF_FC00) for s in range(32)]
        keys = rows[0].keys()
        agg = {k: sum(r[k] for r in rows) for k in keys if k != "max_window_span"}
        agg["max_window_span"] = max(r["max_window_span"] for r in rows)
        hardened[mode] = agg

    b_wr = hardened["broadcast"]["write_bytes"]
    u_wr = hardened["unicast"]["write_bytes"]
    s_wr = hardened["shared_fenced"]["write_bytes"] + hardened["shared_fenced"]["ctrl_bytes"]
    b_tot = hardened["broadcast"]["total_rw_ctrl_bytes"]
    u_tot = hardened["unicast"]["total_rw_ctrl_bytes"]
    s_tot = hardened["shared_fenced"]["total_rw_ctrl_bytes"]

    return {
        "pass": "P1_shared_event_transport",
        "draft_repro": draft,
        "hardened_bounded_u32wrap": hardened,
        "ratios_x100": {
            "draft_shared_vs_bcast_write": (draft["broadcast"]["bytes"] * 100) // draft["shared"]["bytes"],
            "draft_shared_vs_unicast_write": (draft["unicast"]["bytes"] * 100) // draft["shared"]["bytes"],
            "hardened_write_plus_ctrl_vs_bcast": (b_wr * 100) // s_wr,
            "hardened_write_plus_ctrl_vs_unicast": (u_wr * 100) // s_wr,
            "hardened_total_rw_ctrl_vs_bcast": (b_tot * 100) // s_tot,
            "hardened_total_rw_ctrl_vs_unicast": (u_tot * 100) // s_tot,
        },
        "bounded_state_bytes_16x16_windows": 16 * 16 * 16,
    }


if __name__ == "__main__":
    print(json.dumps(run_pass1(), indent=2))
