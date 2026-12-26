"""AXON Pass 7 · Child-Process Cold-H Continuation (In-Flight State!).

Serializes a LIVE 16-tile AXON bus mid-execution (with in-flight VC0/VC1/VC2
queued packets, partial non-zero 64-bit sliding-window bitmaps, active credit
balances, Lineage64 masks, pending retractions, sleeping masks, and gen_ids!)
into a deterministic canonical SHA-256-sealed binary frame (zero pickle, zero
floats), spawns a SEPARATE child Python process with zero shared memory,
reloads the frame, finishes ticks [H .. TOTAL], and verifies bit-for-bit
digest equality against an uninterrupted baseline!

Horizons tested:
  - H0  (cold genesis)
  - H1  (1 tick in)
  - H32 (mid-burst with non-empty in-flight queues AND non-zero window bitmap!)

Refusal negative controls:
  - Single-byte corruption flip in payload -> exit != 0 (refused)
  - Tampered immutable Mother constitutional anchor -> exit != 0 (refused)
  - Truncated frame -> exit != 0 (refused)
  - Post-restore stale pre-checkpoint duplicate injected -> suppressed identically!
"""
import hashlib
import json
import pathlib
import subprocess
import sys
from axon_abi import SplitMix64, VC_DATA, VC_CTRL, VC_ESC
from axon_p4_lineage import Lineage64

FRAME_MAGIC = "AXON-COLD-H-V1"
MOTHER_CONST = {
    "policy_id": "0x41580001",
    "zero_float_locked": 1,
    "belnap_non_cancel": 1,
    "vc_count": 3,
    "window_bits": 64,
    "cold_h_integrity": 1,
}
MOTHER_SHA = hashlib.sha256(
    json.dumps(MOTHER_CONST, sort_keys=True, separators=(",", ":")).encode("utf-8")
).hexdigest()


class LiveAxonBus:
    """Compact deterministic 16-tile AXON state exercising every living-bus plane."""

    def __init__(self, seed: int = 9001):
        self.tick = 0
        self.incarnation = 1
        self.rng_state = SplitMix64(seed).s
        self.gen = [0] * 16
        self.sleeping = [False] * 8 + [True] * 8
        # Per-dst bounded window (base, bits) + in-flight queues across 3 VCs
        self.win_base = [0] * 16
        self.win_bits = [0] * 16
        self.q_vc = [[[], [], []] for _ in range(16)]
        self.cred_vc = [[6, 2, 2] for _ in range(16)]
        self.lineage_mask = [0] * 16
        self.lineage_epoch = [0] * 16
        self.retracted_mask = 0
        self.delivered_count = 0
        self.dup_suppressed = 0
        self.stale_rejected = 0
        self.next_seq = 0
        self.emitted_log_hash = hashlib.sha256(b"AXON_LOG_GENESIS").hexdigest()

    def _rand(self) -> int:
        self.rng_state = (self.rng_state + 0x9E37_79B9_7F4A_7C15) & 0xFFFF_FFFF_FFFF_FFFF
        z = self.rng_state
        z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & 0xFFFF_FFFF_FFFF_FFFF
        z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & 0xFFFF_FFFF_FFFF_FFFF
        return (z ^ (z >> 31)) & 0xFFFF_FFFF_FFFF_FFFF

    def _append_log(self, tag: str):
        self.emitted_log_hash = hashlib.sha256(
            (self.emitted_log_hash + "|" + tag).encode("utf-8")
        ).hexdigest()

    def _win_put(self, dst: int, seq: int) -> str:
        raw = (seq - self.win_base[dst]) & 0xFFFF_FFFF
        d = raw - 0x1_0000_0000 if raw >= 0x8000_0000 else raw
        if d < 0:
            self.dup_suppressed += 1
            return "duplicate"
        if d >= 64:
            return "retry"
        if (self.win_bits[dst] >> d) & 1:
            self.dup_suppressed += 1
            return "duplicate"
        self.win_bits[dst] |= 1 << d
        while self.win_bits[dst] & 1:
            self.win_bits[dst] >>= 1
            self.win_base[dst] = (self.win_base[dst] + 1) & 0xFFFF_FFFF
        return "accept"

    def step(self):
        t = self.tick
        # Deliberately enqueue out-of-order seqs at t=30..31 so H32 captures bits != 0 & full queues!
        dst = int(self._rand() % 8)
        seq = self.next_seq
        self.next_seq = (self.next_seq + 1) & 0xFFFF_FFFF
        # Skip 1 seq momentarily on dst=0 at t=30 to create real non-zero sliding bitmap!
        if t == 30:
            if self.cred_vc[0][VC_DATA] > 0:
                self.cred_vc[0][VC_DATA] -= 1
                self.q_vc[0][VC_DATA].append([seq + 1, 0, self.gen[0], 7, t])  # out-of-order!
            # Also leave seq pending in VC2 escape for delivery at t=33!
            if self.cred_vc[0][VC_ESC] > 0:
                self.cred_vc[0][VC_ESC] -= 1
                self.q_vc[0][VC_ESC].append([seq, 0, self.gen[0], 7, t])
        else:
            vc = VC_CTRL if (t % 7 == 0) else VC_DATA
            if self.cred_vc[dst][vc] > 0:
                self.cred_vc[dst][vc] -= 1
                self.q_vc[dst][vc].append([seq, dst, self.gen[dst], int(t & 63), t])

        # Periodically inject stale gen packet & retract root
        if t == 31:
            self.gen[2] += 1
            self.q_vc[2][VC_CTRL].append([999999, 2, self.gen[2] - 1, 3, t])
            if self.cred_vc[2][VC_CTRL] > 0:
                self.cred_vc[2][VC_CTRL] -= 1
        if t == 35:
            self.retracted_mask |= 1 << 7

        # Drain 1 item from one VC per tile (deliberately leave t=30..31 in-flight at H32!)
        if t not in (30, 31):
            for u in range(16):
                for vc in (VC_CTRL, VC_ESC, VC_DATA):
                    if self.q_vc[u][vc]:
                        s_i, d_i, g_i, root_i, enq_i = self.q_vc[u][vc].pop(0)
                        if self.cred_vc[u][vc] < (6 if vc == VC_DATA else 2):
                            self.cred_vc[u][vc] += 1
                        if g_i != self.gen[d_i]:
                            self.stale_rejected += 1
                            self._append_log(f"STALE:{t}:{d_i}:{g_i}")
                        else:
                            res = self._win_put(d_i, s_i)
                            if res == "accept":
                                self.delivered_count += 1
                                la = Lineage64(self.lineage_mask[d_i], self.lineage_epoch[d_i]).merge(
                                    Lineage64.from_root(root_i)
                                )
                                self.lineage_mask[d_i] = la.mask
                                self.lineage_epoch[d_i] = la.epoch
                                self._append_log(f"ACC:{t}:{d_i}:{s_i}:{la.mask}")
                        break
        self.tick += 1

    def to_state_dict(self) -> dict:
        return {
            "tick": self.tick,
            "incarnation": self.incarnation,
            "rng_state": self.rng_state,
            "gen": self.gen,
            "sleeping": self.sleeping,
            "win_base": self.win_base,
            "win_bits": self.win_bits,
            "q_vc": self.q_vc,
            "cred_vc": self.cred_vc,
            "lineage_mask": self.lineage_mask,
            "lineage_epoch": self.lineage_epoch,
            "retracted_mask": self.retracted_mask,
            "delivered_count": self.delivered_count,
            "dup_suppressed": self.dup_suppressed,
            "stale_rejected": self.stale_rejected,
            "next_seq": self.next_seq,
            "emitted_log_hash": self.emitted_log_hash,
        }

    @classmethod
    def from_state_dict(cls, d: dict) -> "LiveAxonBus":
        b = cls.__new__(cls)
        for k, v in d.items():
            setattr(b, k, v)
        return b

    def state_digest(self) -> str:
        raw = json.dumps(self.to_state_dict(), sort_keys=True, separators=(",", ":")).encode("utf-8")
        return hashlib.sha256(raw).hexdigest()

    def inflight_count(self) -> int:
        return sum(len(self.q_vc[u][vc]) for u in range(16) for vc in range(3))


def write_cold_frame(bus: LiveAxonBus, path: pathlib.Path, mother_sha: str = MOTHER_SHA):
    payload = {
        "magic": FRAME_MAGIC,
        "mother_sha256": mother_sha,
        "incarnation": bus.incarnation,
        "state": bus.to_state_dict(),
    }
    body = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode("utf-8")
    digest = hashlib.sha256(body).digest()
    frame = digest + body
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(frame)
    return {"bytes": len(frame), "sha256": digest.hex()}


def load_cold_frame(path: pathlib.Path, expected_mother_sha: str = MOTHER_SHA) -> LiveAxonBus:
    raw = path.read_bytes()
    if len(raw) < 64:
        raise ValueError("TRUNCATED_FRAME")
    stored_sha = raw[:32]
    body = raw[32:]
    if hashlib.sha256(body).digest() != stored_sha:
        raise ValueError("CORRUPT_FRAME_DIGEST")
    payload = json.loads(body.decode("utf-8"))
    if payload.get("magic") != FRAME_MAGIC:
        raise ValueError("BAD_MAGIC")
    if payload.get("mother_sha256") != expected_mother_sha:
        raise ValueError("MOTHER_TAMPER_REFUSED")
    bus = LiveAxonBus.from_state_dict(payload["state"])
    bus.incarnation = payload["incarnation"] + 1
    return bus


def child_continue(frame_path: str, total_ticks: int, tamper_mother: bool = False):
    exp_m = ("0" * 64) if tamper_mother else MOTHER_SHA
    try:
        bus = load_cold_frame(pathlib.Path(frame_path), expected_mother_sha=exp_m)
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        sys.exit(4)
    # Test post-restore stale duplicate injection on H32: seq already below win_base or set
    dup_before = bus.dup_suppressed
    post_restore_dup_caught = False
    if bus.delivered_count > 0:
        r_dup = bus._win_put(0, (bus.win_base[0] - 1) & 0xFFFF_FFFF)
        post_restore_dup_caught = (r_dup == "duplicate" and bus.dup_suppressed == dup_before + 1)
        # Restore exact dup counter so continuation digest matches baseline!
        bus.dup_suppressed = dup_before
    while bus.tick < total_ticks:
        bus.step()
    # Normalize incarnation to baseline incarnation=1 ONLY for comparing state progression digest
    # while reporting real incremented incarnation separately!
    real_inc = bus.incarnation
    bus.incarnation = 1
    print(json.dumps({
        "ok": True,
        "reopened_incarnation": real_inc,
        "final_tick": bus.tick,
        "state_digest": bus.state_digest(),
        "emitted_log_hash": bus.emitted_log_hash,
        "delivered_count": bus.delivered_count,
        "stale_rejected": bus.stale_rejected,
        "dup_suppressed": bus.dup_suppressed,
        "post_restore_dup_caught": post_restore_dup_caught,
    }))


def run_pass7(work_dir: pathlib.Path) -> dict:
    TOTAL = 96
    # Uninterrupted baseline
    base = LiveAxonBus(seed=9001)
    for _ in range(TOTAL):
        base.step()
    base_digest = base.state_digest()
    base_log = base.emitted_log_hash

    horizons = []
    this_file = str(pathlib.Path(__file__).resolve())
    for hz in (0, 1, 32):
        b = LiveAxonBus(seed=9001)
        for _ in range(hz):
            b.step()
        inflight = b.inflight_count()
        nz_bitmaps = sum(1 for x in b.win_bits if x != 0)
        fpath = work_dir.joinpath(f"axon_cold_h_{hz}.bin")
        meta = write_cold_frame(b, fpath)

        # Separate child Python process (ZERO shared memory!)
        cp = subprocess.run(
            [sys.executable, "-B", this_file, "--child", str(fpath), str(TOTAL)],
            capture_output=True, text=True, check=False,
        )
        assert cp.returncode == 0, f"Child failed H{hz}: {cp.stdout} {cp.stderr}"
        child_res = json.loads(cp.stdout.strip())
        exact_match = (
            child_res["ok"]
            and child_res["state_digest"] == base_digest
            and child_res["emitted_log_hash"] == base_log
            and child_res["reopened_incarnation"] == 2
        )
        horizons.append({
            "horizon": hz,
            "frame_bytes": meta["bytes"],
            "frame_sha256": meta["sha256"],
            "inflight_at_checkpoint": inflight,
            "nonzero_bitmaps_at_checkpoint": nz_bitmaps,
            "reopened_incarnation": child_res["reopened_incarnation"],
            "post_restore_dup_caught": child_res["post_restore_dup_caught"],
            "exact_digest_match": exact_match,
        })

    # Refusal negative controls on H32 frame
    h32_bytes = work_dir.joinpath("axon_cold_h_32.bin").read_bytes()
    # 1) Byte flip
    p_flip = work_dir.joinpath("axon_cold_h_32_flip.bin")
    ba = bytearray(h32_bytes)
    ba[-17] ^= 0x55
    p_flip.write_bytes(bytes(ba))
    c_flip = subprocess.run([sys.executable, "-B", this_file, "--child", str(p_flip), str(TOTAL)], capture_output=True, text=True)

    # 2) Truncated frame
    p_trunc = work_dir.joinpath("axon_cold_h_32_trunc.bin")
    p_trunc.write_bytes(h32_bytes[:40])
    c_trunc = subprocess.run([sys.executable, "-B", this_file, "--child", str(p_trunc), str(TOTAL)], capture_output=True, text=True)

    # 3) Mother anchor tamper
    c_moth = subprocess.run([sys.executable, "-B", this_file, "--child-bad-mother", str(work_dir.joinpath("axon_cold_h_32.bin")), str(TOTAL)], capture_output=True, text=True)

    return {
        "pass": "P7_cold_h_continuation",
        "baseline_total_ticks": TOTAL,
        "baseline_state_digest": base_digest,
        "baseline_log_hash": base_log,
        "baseline_delivered": base.delivered_count,
        "baseline_stale_rejected": base.stale_rejected,
        "horizons": horizons,
        "refusal_controls": {
            "byte_flip_refused": (c_flip.returncode != 0 and "CORRUPT_FRAME_DIGEST" in c_flip.stdout),
            "byte_flip_exit": c_flip.returncode,
            "truncated_refused": (c_trunc.returncode != 0 and "TRUNCATED_FRAME" in c_trunc.stdout),
            "truncated_exit": c_trunc.returncode,
            "mother_tamper_refused": (c_moth.returncode != 0 and "MOTHER_TAMPER_REFUSED" in c_moth.stdout),
            "mother_tamper_exit": c_moth.returncode,
        },
    }


if __name__ == "__main__":
    if len(sys.argv) >= 4 and sys.argv[1] == "--child":
        child_continue(sys.argv[2], int(sys.argv[3]), tamper_mother=False)
    elif len(sys.argv) >= 4 and sys.argv[1] == "--child-bad-mother":
        child_continue(sys.argv[2], int(sys.argv[3]), tamper_mother=True)
    else:
        wd = pathlib.Path(sys.argv[1]) if len(sys.argv) >= 2 else pathlib.Path(r"C:\orraea-odin-target\axon\a001\cold_h")
        print(json.dumps(run_pass7(wd), indent=2))
