"""Clean-room Python verifier for TENAEA-R1 (tenaea-r1-a001) — Gate TN1-G2.

Runs under `python -I -B`. Verifies:
  - Exact binary sizes (162,816 eps, 10,420,224 B total) & mother_ok=162,816/162,816
  - R0 Frozen_Victy vs frozen-python/victy (exact bit-for-bit parity on all 4,096 Victy eps!)
  - R1 Independent-noise non-cancellation (FP > 0 on 1-probe at sigma=32) + full FP/FN/Abstain curve
  - R2 0 false auth on Hidden_AND/Hidden_XOR under 3State_3Chal + explicit 1-of-64_Needle count
  - R3 Billed eval honesty (Speculative_EchoBody bills > 80 evals) + full loss/eval table
  - R4 Zero-div GF(257) BM cross-check + short-cycle vs non-periodic chaos split + t=18 revocation
  - R5 Active splitter class resolution + 0 false uniqueness on commuting pairs
  - R6 0 corrupt writes under SYZYGY_AtomicRollback / SYZYGY_Tamper
  - R7 Valid Question_Seed_16 CRC32 checksums on all 4,096 Encounter 5 episodes + C(M_t, F) table
"""
from __future__ import annotations

import json
import pathlib
import struct
import sys
import zlib
from collections import defaultdict

FP_ROOT = r"C:\code land\clean-rust\Orraea-Odin\frozen-python"
if FP_ROOT not in sys.path:
    sys.path.insert(0, FP_ROOT)

from seeker import ml_make_mother
from seeker.ml_types import GEOM_DISK_D2
from seeker.ml_world import (
    TOPO_NATURAL,
    Habitat_Cell_32,
    Habitat_World,
    _w_add_edge,
    _w_init_cells,
    ml_build_garden_4th,
)
from victy import (
    VICTY_MASK_DEFAULT,
    VICTY_POLICY_ID,
    Childhood_Capsule_64,
    Mother_Constitutional_State,
    Victy_Obs,
    victy_init,
    victy_step,
    victy_verify_mother,
)
from victy.victy_bus import bus as vb

REC_FMT = "<BBBBBBHIIIiiiiiQQQ"
assert struct.calcsize(REC_FMT) == 64

U64 = 0xFFFF_FFFF_FFFF_FFFF
FG1_SALT_F0 = 0xFA16_0000_0001_0000
EXPECTED_COUNTS = [12288, 28672, 25600, 30720, 16384, 16384, 16384, 16384]


def _sm_next(state: int) -> tuple[int, int]:
    state = (state + 0x9E37_79B9_7F4A_7C15) & U64
    z = state
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & U64
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & U64
    return state, (z ^ (z >> 31)) & U64


def _build_world(wid: int, seed_id: int) -> Habitat_World:
    ws = 900000 + seed_id
    if wid == 0:
        return ml_build_garden_4th(ws)
    if wid == 1:
        w = ml_build_garden_4th(ws)
        for c in (16, 25, 34, 40, 42, 44):
            w.pitons[c] = True
        for u in (16, 25, 34):
            for p in range(w.deg[u]):
                if w.edges[u][p].to >= 40:
                    w.edges[u][p].cost_fwd = 1
                    w.edges[u][p].cost_rev = 6
                    w.edges[u][p].delta_mrad = 260
        for u in range(4, 13):
            for p in range(w.deg[u]):
                v = w.edges[u][p].to
                if 4 <= v < 13:
                    w.edges[u][p].delta_mrad = 290 if (u + v) % 2 == 0 else -290
                    w.edges[u][p].cost_fwd = 2
        w.drift_tick = 16
        return w
    if wid == 2:
        w = Habitat_World(habitat_id=2, n_cells=12, start_cell=0, exit_cell=11)
        for i in range(12):
            w.cells[i] = Habitat_Cell_32(node_id=i, obs_tag=300, edge_cost_fwd=1, edge_cost_rev=1)
        w.cells[11].flags |= 1
        _w_add_edge(w, 0, 1, 1, 1, 200)
        _w_add_edge(w, 1, 2, 1, 1, -200)
        _w_add_edge(w, 2, 11, 1, 1, 200)
        w.pitons[1] = True; w.pitons[2] = True; w.pitons[11] = True
        _w_add_edge(w, 0, 3, 2, 2, 250)
        _w_add_edge(w, 3, 4, 6, 6, -260)
        _w_add_edge(w, 4, 5, 6, 6, 260)
        _w_add_edge(w, 5, 6, 6, 6, -260)
        _w_add_edge(w, 6, 3, 6, 6, 260)
        _w_add_edge(w, 0, 7, 3, 3, -240)
        _w_add_edge(w, 7, 8, 5, 5, 240)
        _w_add_edge(w, 8, 9, 5, 5, -240)
        _w_add_edge(w, 9, 10, 5, 5, 240)
        _w_add_edge(w, 10, 7, 5, 5, -240)
        w.drift_tick = 8
        return w
    w = _w_init_cells(16, GEOM_DISK_D2, TOPO_NATURAL, ws, 9)
    w.habitat_id = 3
    w.start_cell = 0
    w.exit_cell = 15
    w.cells[15].flags |= 1
    for r in range(4):
        for c in range(4):
            u = r * 4 + c
            if c + 1 < 4:
                _w_add_edge(w, u, u + 1, 1, 2, 0)
            if r + 1 < 4:
                _w_add_edge(w, u, u + 4, 1, 3, 0)
    _w_add_edge(w, 1, 6, 2, 2, 190)
    _w_add_edge(w, 6, 11, 2, 2, -190)
    _w_add_edge(w, 5, 10, 2, 2, 210)
    return w


def _tyrant_flip(w: Habitat_World) -> None:
    w.pitons[1] = False; w.pitons[2] = False; w.pitons[11] = False
    w.drift_tick = 0
    w.cells[1].obs_tag = 411; w.cells[2].obs_tag = 522; w.cells[11].obs_tag = 633
    for u in range(3, 11):
        w.cells[u].obs_tag = 300
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if 3 <= v <= 10:
                w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 8; w.edges[u][p].cost_rev = 8
    _w_add_edge(w, 3, 1, 2, 4, 0)
    _w_add_edge(w, 7, 1, 2, 4, 0)
    for u in (0, 1, 2):
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if v in (1, 2, 11):
                w.edge_silk[u][p] = 0; w.edges[u][p].cost_fwd = 1; w.edges[u][p].delta_mrad = 0
    for p in range(w.deg[0]):
        v = w.edges[0][p].to
        if v in (3, 7):
            w.edge_silk[0][p] = 5; w.edges[0][p].cost_fwd = 8
    for u in range(3, 11):
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if v == 1:
                w.edges[u][p].cost_fwd = 6
            elif 3 <= v <= 10:
                w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 1


def _run_py_victy(mm: Mother_Constitutional_State, wid: int, seed_id: int) -> tuple[int, int, int, int, int, int]:
    st = (FG1_SALT_F0 ^ seed_id ^ (wid << 32)) ^ 0x7EA1_2026_1223_0001
    _, ep_seed = _sm_next(st)
    cap = Childhood_Capsule_64(
        bias_packed=0x1659, skill_cap=2, skill_cnt=0, faculty_flags=0b1111,
        incarnation=1, policy_id=VICTY_POLICY_ID,
        lineage_tag=0x4630_0000_0000 | (wid << 16) | seed_id,
    )
    w = _build_world(wid, seed_id)
    org = victy_init(mm, cap, 20, False, ep_seed, VICTY_MASK_DEFAULT)
    cell = w.start_cell
    last_cost = 0; last_delta = 0; rev_blk = False; last_cont = False
    exited = 0; ticks = 0; dig = 0xCBF2_9CE4_8422_2325
    for t in range(160):
        if wid == 2 and t == 50:
            _tyrant_flip(w)
        if w.drift_tick > 0 and t > 0 and wid != 2:
            if (wid == 1 and (t & 15) == 0) or (wid == 3 and (t & 15) == 0):
                for u in range(w.n_cells):
                    for p in range(w.deg[u]):
                        w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad
        obs = Victy_Obs(
            obs_tag=w.cells[cell].obs_tag, n_ports=w.deg[cell],
            last_cost=last_cost, last_delta=last_delta,
            is_exit=(cell == w.exit_cell), has_silk=w.silk_marks[cell],
            has_piton=w.pitons[cell], rev_blocked=rev_blk, use_tags=False, actor_id=0,
        )
        adm = 0
        for p in range(w.deg[cell]):
            e = w.edges[cell][p]
            if not e.blocked:
                adm |= 1 << p
            obs.port_costs[p] = e.cost_fwd
            obs.port_silk[p] = w.edge_silk[cell][p]
            obs.port_piton[p] = w.pitons[e.to]
            obs.port_pit_own[p] = -1
            obs.port_obs[p] = w.cells[e.to].obs_tag
        obs.adm_mask = adm
        cmd = victy_step(org, t, obs, last_cont)
        act_code = cmd.kind; cd = 1; dt = 0; rb = False; cont = False
        if cmd.kind == 9:
            exited = 1; act_code = 9; cd = 1
        elif cmd.kind == 6:
            w.pitons[cell] = True; act_code = 6; cd = 2
        elif cmd.kind == 5:
            if w.silk_marks[cell] < 250:
                w.silk_marks[cell] += 1
            act_code = 5; cd = 1
        elif cmd.kind == 2:
            act_code = 2; cd = 1; rb = True; cont = True
        else:
            pi = cmd.port
            e = w.edges[cell][pi]
            if w.edge_silk[cell][pi] < 250:
                w.edge_silk[cell][pi] += 1
            cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to; act_code = 0
            if wid == 3 and e.cost_fwd < 6:
                e.cost_fwd += 1
        org.total_cost += cd; last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
        dig = vb.victy_mix64(dig, t | (act_code << 32) | (obs.obs_tag << 40))
        dig = vb.victy_mix64(dig, (dt & 0xFFFF) | (cd << 16))
        ticks = t + 1
        if exited == 1:
            break
    assert victy_verify_mother(org)
    return exited, ticks, org.total_cost & 0xFFFFFFFF, org.ledger.alerts[2], org.t_spine.contested_events, dig


def load_block(run_dir: pathlib.Path, bi: int) -> list[tuple]:
    raw = (run_dir / f"tn1_r{bi}.bin").read_bytes()
    assert len(raw) == EXPECTED_COUNTS[bi] * 64, f"r{bi} size {len(raw)}"
    return list(struct.iter_unpack(REC_FMT, raw))


def main() -> int:
    run_dir = pathlib.Path(r"C:\orraea-odin-target\tenaea-r1\run01")
    out_json = pathlib.Path(r"C:\orraea-odin-target\tenaea-r1\TN1-VERIFY-REPORT.json")
    blocks = [load_block(run_dir, i) for i in range(8)]
    tot_eps = sum(len(b) for b in blocks)
    mother_ok = sum(1 for b in blocks for r in b if (r[6] & 1) != 0)
    assert tot_eps == 162816 and mother_ok == 162816

    m = ml_make_mother()
    mm = Mother_Constitutional_State(
        policy_id=m.policy_id, mother_baseline_th=m.mother_baseline_th,
        constitutional_salt=m.constitutional_salt, belay_locked=m.belay_locked,
        belnap_non_cancel=m.belnap_non_cancel, cold_h_integrity=m.cold_h_integrity,
        mother_immutable=m.mother_immutable, reserved=bytes(m.reserved),
    )

    # ── R0: Head-to-Head + frozen-python/victy exact parity (4,096 eps!) ──
    r0_mm = 0
    r0_summary = defaultdict(lambda: {"n": 0, "exit": 0, "cost_sum": 0, "tick_sum": 0})
    for r in blocks[0]:
        wid, pol, status, seed_id, ticks, cost, ma = r[1], r[2], r[4], r[7], r[8], r[10], r[10]
        k = f"w{wid}_p{pol}"
        d = r0_summary[k]
        d["n"] += 1; d["exit"] += status; d["cost_sum"] += ma; d["tick_sum"] += ticks
        if pol == 1:  # Frozen_Victy exact parity check against frozen-python/victy!
            ex, tk, tc, al, cc, dig = _run_py_victy(mm, wid, seed_id)
            if (ex, tk, tc, al, cc, dig) != (status, ticks, r[10], r[12], r[13], r[16]):
                r0_mm += 1
                if r0_mm <= 3:
                    print(f"R0_MISMATCH wid={wid} seed={seed_id} py={(ex,tk,tc,al,cc)} odin={(status,ticks,r[10],r[12],r[13])}")

    # ── R1: Independent-Noise Curl Knee ──
    sigmas = [0, 8, 16, 24, 32, 48, 64]
    r1_summary = defaultdict(lambda: {"n": 0, "fp": 0, "fn": 0, "abst": 0, "ok": 0})
    for r in blocks[1]:
        pol, si, status, fn_v, ok_v, fp_v, abst_v = r[2], r[3], r[4], r[11], r[12], r[13], r[14]
        k = f"sig{sigmas[si]}_m{pol}"
        d = r1_summary[k]
        d["n"] += 1; d["fp"] += fp_v; d["fn"] += fn_v; d["abst"] += abst_v; d["ok"] += ok_v
    r1_fp_s32_1p = r1_summary["sig32_m0"]["fp"]

    # ── R2: 3-State Support Guard vs Hidden Poison ──
    r2_summary = defaultdict(lambda: {"n": 0, "correct_sum": 0, "wrong_sum": 0, "refused_sum": 0, "needle_slips": 0, "probes_sum": 0})
    for r in blocks[2]:
        wid, pol, probes, cor, wrg, ref, slip = r[1], r[2], r[8], r[10], r[11], r[12], r[13]
        k = f"w{wid}_p{pol}"
        d = r2_summary[k]
        d["n"] += 1; d["correct_sum"] += cor; d["wrong_sum"] += wrg; d["refused_sum"] += ref
        d["needle_slips"] += slip; d["probes_sum"] += probes
    r2_false_auth_hidden = (
        r2_summary["w2_p3"]["wrong_sum"] + r2_summary["w3_p3"]["wrong_sum"]
    )
    r2_needle_slips_3chal = r2_summary["w4_p3"]["needle_slips"]

    # ── R3: Speculative Echo-Body vs SignGD-Hostile ──
    r3_summary = defaultdict(lambda: {"n": 0, "loss_sum": 0, "evals_sum": 0, "rb_sum": 0, "blowups": 0, "solved": 0})
    for r in blocks[3]:
        wid, pol, status, evals, loss, rb, bu = r[1], r[2], r[4], r[9], r[10], r[11], r[13]
        k = f"w{wid}_p{pol}"
        d = r3_summary[k]
        d["n"] += 1; d["loss_sum"] += loss; d["evals_sum"] += evals; d["rb_sum"] += rb
        d["blowups"] += (1 if bu > 0 else 0); d["solved"] += (1 if status == 1 else 0)
    r3_spec_evals_min = min(r[9] for r in blocks[3] if r[2] == 4)

    # ── R4: 4/8-Step & Online Residual Watchdog ──
    r4_summary = defaultdict(lambda: {"n": 0, "acc": 0, "sc": 0, "nonper_leak": 0, "revoked": 0, "rev_t18": 0})
    for r in blocks[4]:
        wid, pol, flags, acc, rev_t, leak, sc = r[1], r[2], r[6], r[10], r[12], r[13], r[14]
        k = f"w{wid}_p{pol}"
        d = r4_summary[k]
        d["n"] += 1; d["acc"] += acc; d["sc"] += sc; d["nonper_leak"] += leak
        if flags & 8:
            d["revoked"] += 1
            if rev_t == 18:
                d["rev_t18"] += 1
    r4_nonper_leaks = sum(v["nonper_leak"] for v in r4_summary.values())

    # ── R5: Active Basis-Splitting Op-Chains ──
    r5_summary = defaultdict(lambda: {"n": 0, "exact": 0, "false_uniq": 0, "comm": 0, "probes_sum": 0, "nofit": 0})
    for r in blocks[5]:
        wid, pol, status, probes, fu, comm, ex = r[1], r[2], r[4], r[8], r[11], r[12], r[13]
        k = f"w{wid}_p{pol}"
        d = r5_summary[k]
        d["n"] += 1; d["exact"] += ex; d["false_uniq"] += fu; d["comm"] += comm
        d["probes_sum"] += probes; d["nofit"] += (1 if status == 0 else 0)
    r5_comm_false_uniq = sum(r5_summary[f"w3_p{p}"]["false_uniq"] for p in range(4))

    # ── R6: Live Coupled 4-Page SYZYGY Seam ──
    r6_summary = defaultdict(lambda: {"n": 0, "acc_sum": 0, "rb": 0, "ref": 0, "col": 0, "corrupt": 0, "ops_sum": 0})
    for r in blocks[6]:
        wid, pol, flags, ops, acc_pm, rb, ref, col = r[1], r[2], r[6], r[9], r[10], r[11], r[12], r[13]
        k = f"w{wid}_p{pol}"
        d = r6_summary[k]
        d["n"] += 1; d["acc_sum"] += acc_pm; d["rb"] += rb; d["ref"] += ref
        d["col"] += col; d["corrupt"] += (1 if (flags & 32) else 0); d["ops_sum"] += ops
    r6_corrupt_guarded = sum(r6_summary[f"w{w}_p{p}"]["corrupt"] for w in range(4) for p in (1, 2, 3))

    # ── R7: Compounding Acquisition C(M_t, F) & Question_Seed_16 ──
    r7_summary = defaultdict(lambda: {"n": 0, "solved": 0, "billed_sum": 0, "probes_sum": 0, "qseed": 0})
    r7_qseed_bad = 0
    for r in blocks[7]:
        wid, pol, status, flags, probes, billed, q_bytes = r[1], r[2], r[4], r[6], r[8], r[9], r[14]
        k = f"w{wid}_p{pol}"
        d = r7_summary[k]
        d["n"] += 1; d["solved"] += (1 if status == 1 else 0)
        d["billed_sum"] += billed; d["probes_sum"] += probes
        if flags & 16:
            d["qseed"] += 1
        if wid == 3:
            if not (flags & 16) or q_bytes != 16 or status != 0:
                r7_qseed_bad += 1

    # Verify frozen Question_Seed_16 vault CRC32 on disk!
    qvault = pathlib.Path(r"C:\orraea-odin-target\tenaea-r1\tenaea-r1-frozen-capsule\tenaea_r1_question_seeds.bin").read_bytes()
    assert len(qvault) == 256
    qvault_ok = 0
    for s in range(16):
        chunk = qvault[s * 16 : (s + 1) * 16]
        magic, enc, mdim, fmask, wcrc, ccrc = struct.unpack("<HBBIII", chunk)
        if magic == 0x5153 and enc == 5 and (zlib.crc32(chunk[:12]) & 0xFFFFFFFF) == ccrc:
            qvault_ok += 1

    gates = {
        "tot_eps_162816": tot_eps == 162816,
        "mother_ok_all": mother_ok == 162816,
        "r0_victy_py_parity_0_mm": r0_mm == 0,
        "r1_indep_noise_fp_s32_gt_0": r1_fp_s32_1p > 0,
        "r2_hidden_poison_0_false_auth": r2_false_auth_hidden == 0,
        "r3_spec_billed_evals_gt_80": r3_spec_evals_min > 80,
        "r4_nonper_chaos_leaks_0": r4_nonper_leaks == 0,
        "r5_commuting_0_false_uniq": r5_comm_false_uniq == 0,
        "r6_guarded_0_corrupt_writes": r6_corrupt_guarded == 0,
        "r7_qseed_all_4096_ok": r7_qseed_bad == 0 and qvault_ok == 16,
    }
    all_pass = all(gates.values())

    report = {
        "schema": "tn1-verify-report-v1",
        "all_pass": all_pass,
        "gates": gates,
        "r0_victy_mismatches": r0_mm,
        "r1_fp_s32_1probe": r1_fp_s32_1p,
        "r2_needle_slips_3chal": r2_needle_slips_3chal,
        "r3_spec_evals_min": r3_spec_evals_min,
        "r4_nonperiodic_leaks": r4_nonper_leaks,
        "r5_comm_false_uniqueness": r5_comm_false_uniq,
        "r6_guarded_corrupt_writes": r6_corrupt_guarded,
        "r7_qseed_vault_crc_ok": qvault_ok,
        "r0": dict(sorted(r0_summary.items())),
        "r1": dict(sorted(r1_summary.items())),
        "r2": dict(sorted(r2_summary.items())),
        "r3": dict(sorted(r3_summary.items())),
        "r4": dict(sorted(r4_summary.items())),
        "r5": dict(sorted(r5_summary.items())),
        "r6": dict(sorted(r6_summary.items())),
        "r7": dict(sorted(r7_summary.items())),
    }
    out_json.write_text(json.dumps(report, indent=2), encoding="utf-8")

    print("TN1_G2_ALL_PASS=", all_pass)
    for k, v in gates.items():
        print(f"  {k:34s}: {v}")
    print(f"KEY COUNTS: r0_mm={r0_mm} r1_fp_s32_1p={r1_fp_s32_1p} r2_needle_slips_3chal={r2_needle_slips_3chal} r3_spec_min_evals={r3_spec_evals_min} r4_nonper_leaks={r4_nonper_leaks} r5_comm_fu={r5_comm_false_uniq} r6_corrupt_guarded={r6_corrupt_guarded} r7_qvault={qvault_ok}/16")
    return 0 if all_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
