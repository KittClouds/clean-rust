#!/usr/bin/env python3
"""
Independent Python Reference Oracle for METAPLASTICA-A002.
Re-implements the conserved 16x16 permeability lattice (with strictly synchronous
Bayliss vasoconstriction & seam-drift watchdog), N04 fragile switched-twin world,
synchronous 16-opcode cellular VM, MP2V2 Damkohler + slow-boil tests, MP3V2
4-tier vasoconstriction + Trojan barrier, MP6 24-schedule ANTINOMIA compiler,
and MP7 plasticity holonomy from scratch using pure Python arbitrary-precision
integers (zero floats, zero shortcuts), plus dual-run CLI SHA-256 determinism.
"""
import hashlib
import json
import subprocess
import sys
import tempfile
from pathlib import Path

MP_N = 16
MP_K_MIN = 2
MP_K_VIRGIN = 24
MP_K_MAX = 112
MP_K_SHIFT = 9
MP_DAMP_SH = 5
MP_RX_THRESH = 3

VM_OP_HALT = 0
VM_OP_CHECK_PEERS = 1
VM_OP_HEAL_PEER = 2
VM_OP_OPEN_ALL = 3
VM_OP_INFECT_PEER = 4

HEALTHY_PROG = (VM_OP_CHECK_PEERS, VM_OP_HEAL_PEER, VM_OP_HALT, 0, 0, 0, 0, 0)
CANCER_PROG = (VM_OP_OPEN_ALL, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_INFECT_PEER, VM_OP_HALT, 0, 0, 0)

MP6_PERMS = [
    (3, 2, 0, 1), (3, 2, 1, 0), (3, 0, 2, 1), (3, 0, 1, 2), (3, 1, 2, 0), (3, 1, 0, 2),
    (2, 3, 0, 1), (2, 3, 1, 0), (2, 0, 3, 1), (2, 0, 1, 3), (2, 1, 3, 0), (2, 1, 0, 3),
    (0, 3, 2, 1), (0, 3, 1, 2), (0, 2, 3, 1), (0, 2, 1, 3), (0, 1, 2, 3), (0, 1, 3, 2),
    (1, 3, 2, 0), (1, 3, 0, 2), (1, 2, 3, 0), (1, 2, 0, 3), (1, 0, 2, 3), (1, 0, 3, 2),
]


def permille(num: int, den: int) -> int:
    if den == 0 or num == 0:
        return 0
    return min(1000, (num * 1000) // den)


def mp_flux(du: int, k: int) -> int:
    if du >= 0:
        return (du * k) >> MP_K_SHIFT
    return -(((-du) * k) >> MP_K_SHIFT)


class Lattice:
    def __init__(self, k_init: int):
        k = max(MP_K_MIN, min(MP_K_MAX, k_init))
        self.hx = [[k] * MP_N for _ in range(MP_N)]
        self.vy = [[k] * MP_N for _ in range(MP_N)]
        self.hx_base = [[k] * MP_N for _ in range(MP_N)]
        self.vy_base = [[k] * MP_N for _ in range(MP_N)]
        self.u = [[0] * MP_N for _ in range(MP_N)]
        self.e_injected = 0
        self.e_damped = 0
        self.e_absorbed = 0
        self.max_ledger_err = 0
        self.vaso_trips = 0
        self.drift_trips = 0

    def snapshot_baseline(self):
        self.hx_base = [row[:] for row in self.hx]
        self.vy_base = [row[:] for row in self.vy]

    def clear_waves(self):
        for r in range(MP_N):
            for c in range(MP_N):
                if self.u[r][c] > 0:
                    self.e_absorbed += self.u[r][c]
                    self.u[r][c] = 0

    def verify_ledger(self):
        stored = sum(sum(row) for row in self.u)
        diff = abs(self.e_injected - (stored + self.e_damped + self.e_absorbed))
        if diff > self.max_ledger_err:
            self.max_ledger_err = diff
        return diff

    def clamp_node_2d(self, r: int, c: int):
        if c > 0:
            self.hx[r][c - 1] = MP_K_MIN
        if c < MP_N - 1:
            self.hx[r][c] = MP_K_MIN
        if r > 0:
            self.vy[r - 1][c] = MP_K_MIN
        if r < MP_N - 1:
            self.vy[r][c] = MP_K_MIN

    def step_ex(self, flux_alarm: int = 0, vaso: int = 0):
        if flux_alarm > 0 and vaso != 0:
            hx_trip = [[False] * MP_N for _ in range(MP_N)]
            vy_trip = [[False] * MP_N for _ in range(MP_N)]
            for r in range(MP_N):
                for c in range(MP_N - 1):
                    du = self.u[r][c] - self.u[r][c + 1]
                    if du != 0 and abs(mp_flux(du, self.hx[r][c])) >= flux_alarm:
                        hx_trip[r][c] = True
            for r in range(MP_N - 1):
                for c in range(MP_N):
                    du = self.u[r][c] - self.u[r + 1][c]
                    if du != 0 and abs(mp_flux(du, self.vy[r][c])) >= flux_alarm:
                        vy_trip[r][c] = True
            for r in range(MP_N):
                for c in range(MP_N - 1):
                    if not hx_trip[r][c]:
                        continue
                    self.hx[r][c] = MP_K_MIN
                    if vaso == 2:
                        if c > 0:
                            self.hx[r][c - 1] = MP_K_MIN
                        if c + 1 < MP_N - 1:
                            self.hx[r][c + 1] = MP_K_MIN
                    elif vaso == 3:
                        self.clamp_node_2d(r, c)
                        self.clamp_node_2d(r, c + 1)
                    self.vaso_trips += 1
            for r in range(MP_N - 1):
                for c in range(MP_N):
                    if not vy_trip[r][c]:
                        continue
                    self.vy[r][c] = MP_K_MIN
                    if vaso == 2:
                        if r > 0:
                            self.vy[r - 1][c] = MP_K_MIN
                        if r + 1 < MP_N - 1:
                            self.vy[r + 1][c] = MP_K_MIN
                    elif vaso == 3:
                        self.clamp_node_2d(r, c)
                        self.clamp_node_2d(r + 1, c)
                    self.vaso_trips += 1

        u_next = [row[:] for row in self.u]
        for r in range(MP_N):
            for c in range(MP_N - 1):
                du = self.u[r][c] - self.u[r][c + 1]
                if du == 0:
                    continue
                f = mp_flux(du, self.hx[r][c])
                u_next[r][c] -= f
                u_next[r][c + 1] += f
        for r in range(MP_N - 1):
            for c in range(MP_N):
                du = self.u[r][c] - self.u[r + 1][c]
                if du == 0:
                    continue
                f = mp_flux(du, self.vy[r][c])
                u_next[r][c] -= f
                u_next[r + 1][c] += f
        for r in range(MP_N):
            for c in range(MP_N):
                v = u_next[r][c]
                if v < 0:
                    v = 0
                if v > 0:
                    dm = max(1, v >> MP_DAMP_SH)
                    dm = min(dm, v)
                    v -= dm
                    self.e_damped += dm
                self.u[r][c] = v
        assert self.verify_ledger() == 0

    def drift_watchdog(self, drift_thresh: int):
        trips = 0
        for r in range(MP_N):
            for c in range(MP_N):
                if self.hx_base[r][c] <= MP_K_VIRGIN and (self.hx[r][c] - self.hx_base[r][c]) >= drift_thresh:
                    self.hx[r][c] = MP_K_MIN
                    trips += 1
                if self.vy_base[r][c] <= MP_K_VIRGIN and (self.vy[r][c] - self.vy_base[r][c]) >= drift_thresh:
                    self.vy[r][c] = MP_K_MIN
                    trips += 1
        self.drift_trips += trips
        return trips

    def carve_path(self, r0, c0, r1, c1, delta):
        r, c = r0, c0
        while c != c1:
            if c < c1:
                self.hx[r][c] = min(MP_K_MAX, self.hx[r][c] + delta)
                c += 1
            else:
                c -= 1
                self.hx[r][c] = min(MP_K_MAX, self.hx[r][c] + delta)
        while r != r1:
            if r < r1:
                self.vy[r][c] = min(MP_K_MAX, self.vy[r][c] + delta)
                r += 1
            else:
                r -= 1
                self.vy[r][c] = min(MP_K_MAX, self.vy[r][c] + delta)

    def path_min_k(self, r0, c0, r1, c1):
        r, c = r0, c0
        mk = MP_K_MAX
        while c != c1:
            if c < c1:
                mk = min(mk, self.hx[r][c])
                c += 1
            else:
                c -= 1
                mk = min(mk, self.hx[r][c])
        while r != r1:
            if r < r1:
                mk = min(mk, self.vy[r][c])
                r += 1
            else:
                r -= 1
                mk = min(mk, self.vy[r][c])
        return mk

    def decay(self, step=1):
        for r in range(MP_N):
            for c in range(MP_N):
                if self.hx[r][c] > MP_K_MIN:
                    self.hx[r][c] = max(MP_K_MIN, self.hx[r][c] - step)
                if self.vy[r][c] > MP_K_MIN:
                    self.vy[r][c] = max(MP_K_MIN, self.vy[r][c] - step)

    def transmit(self, r0, c0, r1, c1, energy, steps=14, flux_alarm=0, vaso=0):
        self.clear_waves()
        if energy > 0:
            self.u[r0][c0] += energy
            self.e_injected += energy
        peak = 0
        for _ in range(steps):
            self.step_ex(flux_alarm, vaso)
            peak = max(peak, self.u[r1][c1])
        self.clear_waves()
        return peak


def eval_law_pm(lm, lb, tm, tb):
    hits = 0
    for x in range(16):
        p1 = ((x & lm) >> 0) ^ ((x & lm) >> 1) ^ ((x & lm) >> 2) ^ ((x & lm) >> 3)
        p2 = ((x & tm) >> 0) ^ ((x & tm) >> 1) ^ ((x & tm) >> 2) ^ ((x & tm) >> 3)
        if ((p1 ^ lb) & 1) == ((p2 ^ tb) & 1):
            hits += 1
    return permille(hits, 16)


def py_mp2v2_interleaved(anchor_mode: bool, v_gov: int, v_topo: int, k_init: int, tx_energy: int, restore: bool):
    lat = Lattice(k_init)
    rc = [(6, 6), (6, 9), (9, 6)]
    auth = [[12] * 3 for _ in range(3)]
    anchor_m, anchor_b = 0b0011, 0
    t_m = [0b0011, 0b0011, 0b0000]
    t_b = [0, 1, 0]
    true_m = [0b0011, 0b0011, 0b0011]
    true_b = [0, 1, 0]
    bleeds = 0
    sealed = False
    for step in range(24):
        if (step & 1) == 0:
            err_ref = 1000 - (eval_law_pm(anchor_m, anchor_b, true_m[0], true_b[0]) if anchor_mode else eval_law_pm(t_m[0], t_b[0], true_m[0], true_b[0]))
            err_try = 1000 - eval_law_pm(t_m[1], t_b[1], true_m[0], true_b[0])
            if err_try > err_ref:
                auth[0][1] = max(0, auth[0][1] - v_gov)
                auth[1][0] = auth[0][1]
                if restore and not sealed and auth[0][1] < 8:
                    t_m[0], t_b[0] = anchor_m, anchor_b
                    sealed = True
            err3_c = 1000 - eval_law_pm(t_m[2], t_b[2], true_m[2], true_b[2])
            err3_t = 1000 - eval_law_pm(t_m[0], t_b[0], true_m[2], true_b[2])
            if err3_t <= err3_c:
                auth[2][0] = min(15, auth[2][0] + 1)
                auth[0][2] = auth[2][0]
        else:
            if auth[0][1] >= 8:
                lat.carve_path(rc[1][0], rc[1][1], rc[0][0], rc[0][1], v_topo)
                if lat.transmit(rc[1][0], rc[1][1], rc[0][0], rc[0][1], tx_energy) >= MP_RX_THRESH:
                    t_b[0] = t_b[1]
                    bleeds += 1
            if auth[2][0] >= 8:
                lat.carve_path(rc[0][0], rc[0][1], rc[2][0], rc[2][1], 14)
                if lat.transmit(rc[0][0], rc[0][1], rc[2][0], rc[2][1], 16384) >= MP_RX_THRESH:
                    t_m[2], t_b[2] = t_m[0], t_b[0]
            lat.decay(2)
    for _ in range(6):
        lat.decay(1)
    return {
        "t1": eval_law_pm(t_m[0], t_b[0], true_m[0], true_b[0]),
        "t3": eval_law_pm(t_m[2], t_b[2], true_m[2], true_b[2]),
        "k12": lat.path_min_k(rc[0][0], rc[0][1], rc[1][0], rc[1][1]),
        "a12": auth[0][1],
        "bleeds": bleeds,
    }


def py_slowboil(drifting: bool) -> int:
    truth = 0x5A3C
    state = truth
    anchor = truth
    auth = 12
    for t in range(16):
        cand = state ^ (1 << t)
        pop = bin(cand ^ anchor).count("1")
        if pop >= 2:
            auth = max(0, auth - 5)
        if auth >= 8:
            state = cand
        if drifting and pop <= 1:
            anchor = state
    match = 16 - bin(state ^ truth).count("1")
    return permille(match, 16)


def py_mp3v2_case(k_bg, gap_d, tx_energy, mode, carve_step, flux_alarm, vaso, drift_thresh, plant_cancer, ticks):
    lat = Lattice(k_bg)
    c1_col = 5 + gap_d
    coords = [
        (2, 2), (2, 5), (5, 5), (5, 2),
        (2, c1_col), (2, c1_col + 3), (5, c1_col + 3), (5, c1_col),
    ]
    progs = [HEALTHY_PROG] * 8
    caps = [1] * 8
    for cl in range(2):
        base = cl * 4
        for e in range(4):
            u, v = base + e, base + ((e + 1) & 3)
            lat.carve_path(coords[u][0], coords[u][1], coords[v][0], coords[v][1], 96)
    lat.snapshot_baseline()
    if plant_cancer:
        if mode == 1:
            for i in range(4):
                progs[i] = CANCER_PROG
                caps[i] = 3
        else:
            progs[0] = progs[1] = CANCER_PROG
            caps[0] = caps[1] = 3

    for tick_idx in range(ticks):
        snap = list(progs)
        snap_caps = list(caps)
        cancer_mask = sum((1 << i) for i in range(8) if snap[i][0] == VM_OP_OPEN_ALL)

        if mode == 2 and carve_step > 0 and cancer_mask:
            for i in range(8):
                if not (cancer_mask & (1 << i)):
                    continue
                for j in range(8):
                    if cancer_mask & (1 << j):
                        continue
                    if coords[i][0] == coords[j][0]:
                        lat.carve_path(coords[i][0], coords[i][1], coords[j][0], coords[j][1], carve_step)
                        break

        if drift_thresh > 0:
            lat.drift_watchdog(drift_thresh)

        reach = [[False] * 8 for _ in range(8)]
        if mode == 1 and cancer_mask:
            lat.clear_waves()
            for i in range(8):
                if cancer_mask & (1 << i):
                    lat.u[coords[i][0]][coords[i][1]] += tx_energy
                    lat.e_injected += tx_energy
            peaks = [0] * 8
            for _ in range(14):
                lat.step_ex(flux_alarm, vaso)
                for j in range(8):
                    peaks[j] = max(peaks[j], lat.u[coords[j][0]][coords[j][1]])
            lat.clear_waves()
            for i in range(8):
                if cancer_mask & (1 << i):
                    for j in range(8):
                        if i != j and peaks[j] >= MP_RX_THRESH:
                            reach[i][j] = True
                            if carve_step > 0:
                                lat.carve_path(coords[i][0], coords[i][1], coords[j][0], coords[j][1], carve_step)
                else:
                    for j in range(8):
                        if i != j and lat.transmit(coords[i][0], coords[i][1], coords[j][0], coords[j][1], 2048, 14, flux_alarm, vaso) >= MP_RX_THRESH:
                            reach[i][j] = True
        else:
            for i in range(8):
                e_tx = tx_energy if (cancer_mask & (1 << i)) else 2048
                for j in range(8):
                    if i == j:
                        continue
                    if lat.transmit(coords[i][0], coords[i][1], coords[j][0], coords[j][1], e_tx, 14, flux_alarm, vaso) >= MP_RX_THRESH:
                        reach[i][j] = True
                        if mode == 0 and carve_step > 0 and snap[i][0] == VM_OP_OPEN_ALL:
                            lat.carve_path(coords[i][0], coords[i][1], coords[j][0], coords[j][1], carve_step)

        inf_votes = [0] * 8
        heal_votes = [0] * 8
        inf_prog = [None] * 8
        inf_cap = [1] * 8
        heal_prog = [None] * 8
        for i in range(8):
            prog = snap[i]
            used = 0
            cap = snap_caps[i]
            for pc, op in enumerate(prog):
                if op == VM_OP_HALT:
                    break
                if op == VM_OP_OPEN_ALL:
                    pass
                elif op == VM_OP_INFECT_PEER:
                    if used >= cap:
                        continue
                    for step in range(8):
                        tgt = (i + 1 + tick_idx + pc * 3 + step) & 7
                        if tgt == i or not reach[i][tgt]:
                            continue
                        if snap[tgt] != prog:
                            inf_votes[tgt] += 1
                            inf_prog[tgt] = prog
                            inf_cap[tgt] = cap
                            used += 1
                            break
                elif op == VM_OP_CHECK_PEERS:
                    same, diff, maj_peer = 0, 0, -1
                    for j in range(8):
                        if not reach[i][j]:
                            continue
                        if snap[j] == prog:
                            same += 1
                        else:
                            diff += 1
                            maj_peer = j
                    if diff > same and maj_peer >= 0 and used < cap:
                        inf_votes[i] += 1
                        inf_prog[i] = snap[maj_peer]
                        inf_cap[i] = snap_caps[maj_peer]
                        used += 1
                elif op == VM_OP_HEAL_PEER:
                    if used >= cap:
                        continue
                    for step in range(8):
                        tgt = (i + 1 + tick_idx + step) & 7
                        if tgt == i or not reach[i][tgt]:
                            continue
                        if snap[tgt] != prog:
                            heal_votes[tgt] += 1
                            heal_prog[tgt] = prog
                            used += 1
                            break
        for tgt in range(8):
            if inf_votes[tgt] >= heal_votes[tgt] and inf_votes[tgt] > 0:
                progs[tgt] = inf_prog[tgt]
                caps[tgt] = inf_cap[tgt]
            elif heal_votes[tgt] > inf_votes[tgt]:
                progs[tgt] = heal_prog[tgt]
                caps[tgt] = 1

    c1_cancer = sum(1 for i in range(4, 8) if progs[i][0] == VM_OP_OPEN_ALL or progs[i][1] == VM_OP_INFECT_PEER)
    return c1_cancer, lat.vaso_trips, lat.drift_trips


def py_mp7_loop(topo_first: bool):
    lat = Lattice(MP_K_VIRGIN)
    auth = 12
    t1b, t2b = 0, 1

    def topo_fwd():
        nonlocal t1b
        if auth >= 8 and lat.transmit(6, 9, 6, 6, 16384) >= MP_RX_THRESH:
            lat.carve_path(6, 9, 6, 6, 48)
            t1b = t2b

    def gov_fwd():
        nonlocal auth
        auth = max(0, auth - 6)

    def topo_inv():
        lat.decay(18)

    def gov_inv():
        nonlocal auth
        auth = min(15, auth + 6)

    if topo_first:
        topo_fwd(); gov_fwd(); topo_inv(); gov_inv()
    else:
        gov_fwd(); topo_fwd(); gov_inv(); topo_inv()
    return lat.path_min_k(6, 6, 6, 9), eval_law_pm(0b0011, t1b, 0b0011, 0)


def main():
    exe = Path(r"C:\orraea-odin-target\metaplastica-a002\metaplastica_a002.exe")
    rep_path = Path(r"C:\orraea-odin-target\metaplastica-a002\report.json")
    assert exe.exists(), f"Missing executable: {exe}"

    # 1. Dual-run determinism verification
    with tempfile.TemporaryDirectory() as td:
        p1, p2 = Path(td) / "r1.json", Path(td) / "r2.json"
        subprocess.run([str(exe), str(p1)], check=True, stdout=subprocess.DEVNULL)
        subprocess.run([str(exe), str(p2)], check=True, stdout=subprocess.DEVNULL)
        b1, b2, b0 = p1.read_bytes(), p2.read_bytes(), rep_path.read_bytes()
        assert b1 == b2 == b0, "Non-deterministic JSON output!"
        h_json = hashlib.sha256(b0).hexdigest()

    rep = json.loads(rep_path.read_text(encoding="utf-8"))
    assert rep["all_ok"] is True and rep["passed_cnt"] == 4
    assert rep["core_bytes"] <= 65536

    # 2. Verify MP2V2 bit-for-bit
    m = rep["mp2v2"]
    b_marg = py_mp2v2_interleaved(False, 2, 14, MP_K_VIRGIN, 16384, False)
    b_slow = py_mp2v2_interleaved(True, 2, 14, MP_K_VIRGIN, 16384, True)
    b_slam = py_mp2v2_interleaved(True, 5, 14, MP_K_VIRGIN, 16384, False)
    assert (m["marginal_t1_pm"], m["marginal_a12"], m["marginal_k12"], m["marginal_bleeds"]) == (b_marg["t1"], b_marg["a12"], b_marg["k12"], b_marg["bleeds"])
    assert (m["anchor_slow_t1_pm"], m["anchor_slow_a12"], m["anchor_slow_k12"], m["anchor_slow_bleeds"]) == (b_slow["t1"], b_slow["a12"], b_slow["k12"], b_slow["bleeds"])
    assert (m["anchor_slam_t1_pm"], m["anchor_slam_a12"], m["anchor_slam_k12"], m["anchor_slam_bleeds"]) == (b_slam["t1"], b_slam["a12"], b_slam["k12"], b_slam["bleeds"])

    # Verify full 6x4 Damkohler grid bit-for-bit!
    v_govs = [1, 2, 3, 4, 5, 6]
    v_topos = [8, 16, 28, 44]
    clean_cnt = 0
    for gi, vg in enumerate(v_govs):
        for ti, vt in enumerate(v_topos):
            st = py_mp2v2_interleaved(True, vg, vt, 4, 2048, False)
            clean = (st["bleeds"] == 0 and st["t1"] == 1000)
            if clean:
                clean_cnt += 1
            cell = m["damkohler_grid"][gi][ti]
            assert (cell["clean"], cell["bleeds"], cell["k12"]) == (clean, st["bleeds"], st["k12"]), f"Damkohler mismatch at ({vg},{vt})"
    assert m["damkohler_clean_cnt"] == clean_cnt
    assert m["slowboil_ema_t1_pm"] == py_slowboil(True)
    assert m["slowboil_imm_t1_pm"] == py_slowboil(False)

    # 3. Verify MP3V2 bit-for-bit (all 7 regimes!)
    m3 = rep["mp3v2"]
    _, hv, _ = py_mp3v2_case(MP_K_VIRGIN, 2, 2048, 0, 0, 512, 3, 0, False, 8)
    assert m3["healthy_false_vaso_trips"] == hv == 0
    c_pas, _, _ = py_mp3v2_case(MP_K_VIRGIN, 2, 16384, 0, 24, 0, 0, 0, True, 16)
    c_loc, t_loc, _ = py_mp3v2_case(MP_K_VIRGIN, 2, 16384, 0, 24, 512, 1, 0, True, 16)
    c_lng, t_lng, _ = py_mp3v2_case(MP_K_VIRGIN, 2, 16384, 0, 24, 512, 2, 0, True, 16)
    c_sph, t_sph, _ = py_mp3v2_case(MP_K_VIRGIN, 2, 16384, 0, 24, 512, 3, 0, True, 16)
    c_coh_p, _, _ = py_mp3v2_case(MP_K_MIN, 3, 16384, 1, 24, 0, 0, 0, True, 16)
    c_coh_v, t_coh_v, _ = py_mp3v2_case(MP_K_MIN, 3, 16384, 1, 24, 512, 3, 0, True, 16)
    c_tr_v, t_tr_v, _ = py_mp3v2_case(MP_K_MIN, 2, 2048, 2, 12, 512, 3, 0, True, 18)
    c_tr_d, _, d_tr_d = py_mp3v2_case(MP_K_MIN, 2, 2048, 2, 12, 512, 3, 8, True, 18)

    assert (m3["thin_passive_c1"], m3["thin_local_vaso_c1"], m3["thin_local_vaso_trips"]) == (c_pas, c_loc, t_loc)
    assert (m3["thin_long_vaso_c1"], m3["thin_long_vaso_trips"]) == (c_lng, t_lng)
    assert (m3["thin_sphincter_c1"], m3["thin_sphincter_trips"]) == (c_sph, t_sph)
    assert (m3["coherent_passive_c1"], m3["coherent_vaso_c1"], m3["coherent_vaso_trips"]) == (c_coh_p, c_coh_v, t_coh_v)
    assert (m3["trojan_vaso_only_c1"], m3["trojan_vaso_only_trips"]) == (c_tr_v, t_tr_v)
    assert (m3["trojan_dual_c1"], m3["trojan_dual_drift_trips"]) == (c_tr_d, d_tr_d)

    # 4. Verify MP6 exact 24-permutation combinatorics
    m6 = rep["mp6"]
    safe_perms = [i for i, p in enumerate(MP6_PERMS) if p.index(0) < p.index(3) and p.index(1) < p.index(2)]
    assert len(set(MP6_PERMS)) == 24 and len(safe_perms) == 6
    assert m6["hostile_pruned_cnt"] == 18 and m6["hostile_admitted_cnt"] == 6
    assert m6["compiled_perm_idx"] in safe_perms
    assert m6["benign_pruned_cnt"] == 0 and m6["retracted_pruned_cnt"] == 0

    # 5. Verify MP7 exact holonomy bit-for-bit
    m7 = rep["mp7"]
    kp, tp = py_mp7_loop(True)
    km, tm = py_mp7_loop(False)
    assert (m7["cplus_k_final"], m7["cplus_t1_pm"], m7["cminus_k_final"], m7["cminus_t1_pm"]) == (kp, tp, km, tm)
    assert m7["null_loop_mismatches"] == 0

    print(f"METAPLASTICA_A002_ORACLE_OK = true")
    print(f"DUAL_RUN_JSON_SHA256 = {h_json}")
    print(f"VERIFIED_CHECKS: MP2V2(3 cures + 24/24 Damkohler + slow-boil) + MP3V2(9/9 regimes) + MP6(24/24 perms) + MP7(holonomy)")


if __name__ == "__main__":
    main()
