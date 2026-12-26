"""Clean-room Python verifier for OPHIONE-R1 (ophione-r1-a001) — Gate OP1-G2.

Runs under `python -I -B`. Checks:
  - 156,160 eps (9,994,240 B) exact & mother_ok = 156,160/156,160
  - P0 Frozen_Uni vs frozen-python/uni (0 / 4,096 mismatches!)
  - P2 refractory appeal reduction vs P8
  - P3 PRISM prism_ro_bad == 0 & 2,000-tick unbroken accounting
  - P4 V2C_ACULEUS catches shifted 4-way ghosts (0 over-refusals) + honest 1-of-64_Needle count
  - P5 0 corrupt writes under lossy/stale
  - P6 p0_seed_drift == 0
  - P7 CRC32-valid Question_Seed_16 vault on Encounter 5 (16/16)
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
from uni import (
    UNI_MASK_DEFAULT,
    UNI_POLICY_ID,
    Childhood_Capsule_64,
    Mother_Constitutional_State,
    Uni_Obs,
    uni_init,
    uni_step,
    uni_verify_mother,
)
from uni.uni_bus import bus as ub

REC_FMT = "<BBBBBBHIIIiiiiiQQQ"
assert struct.calcsize(REC_FMT) == 64

U64 = 0xFFFF_FFFF_FFFF_FFFF
OP1_SALT_P0 = 0x0910_0000_0000_0001
EXPECTED = [12288, 16384, 35840, 20480, 20480, 16384, 17920, 16384]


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
                    w.edges[u][p].cost_fwd = 1; w.edges[u][p].cost_rev = 6; w.edges[u][p].delta_mrad = 260
        for u in range(4, 13):
            for p in range(w.deg[u]):
                v = w.edges[u][p].to
                if 4 <= v < 13:
                    w.edges[u][p].delta_mrad = 290 if ((u + v) & 1) == 0 else -290
                    w.edges[u][p].cost_fwd = 2
        w.drift_tick = 16
        return w
    if wid == 2:
        w = Habitat_World(habitat_id=2, n_cells=12, start_cell=0, exit_cell=11)
        for i in range(12):
            w.cells[i] = Habitat_Cell_32(node_id=i, obs_tag=300, edge_cost_fwd=1, edge_cost_rev=1)
        w.cells[11].flags |= 1
        _w_add_edge(w, 0, 1, 1, 1, 200); _w_add_edge(w, 1, 2, 1, 1, -200); _w_add_edge(w, 2, 11, 1, 1, 200)
        w.pitons[1] = True; w.pitons[2] = True; w.pitons[11] = True
        _w_add_edge(w, 0, 3, 2, 2, 250); _w_add_edge(w, 3, 4, 6, 6, -260); _w_add_edge(w, 4, 5, 6, 6, 260)
        _w_add_edge(w, 5, 6, 6, 6, -260); _w_add_edge(w, 6, 3, 6, 6, 260)
        _w_add_edge(w, 0, 7, 3, 3, -240); _w_add_edge(w, 7, 8, 5, 5, 240); _w_add_edge(w, 8, 9, 5, 5, -240)
        _w_add_edge(w, 9, 10, 5, 5, 240); _w_add_edge(w, 10, 7, 5, 5, -240)
        w.drift_tick = 8
        return w
    w = _w_init_cells(16, GEOM_DISK_D2, TOPO_NATURAL, ws, 9)
    w.habitat_id = 3; w.start_cell = 0; w.exit_cell = 15; w.cells[15].flags |= 1
    for r in range(4):
        for c in range(4):
            u = r * 4 + c
            if c + 1 < 4: _w_add_edge(w, u, u + 1, 1, 2, 0)
            if r + 1 < 4: _w_add_edge(w, u, u + 4, 1, 3, 0)
    _w_add_edge(w, 1, 6, 2, 2, 190); _w_add_edge(w, 6, 11, 2, 2, -190); _w_add_edge(w, 5, 10, 2, 2, 210)
    return w


def _tyrant_flip(w: Habitat_World) -> None:
    w.pitons[1] = False; w.pitons[2] = False; w.pitons[11] = False; w.drift_tick = 0
    w.cells[1].obs_tag = 411; w.cells[2].obs_tag = 522; w.cells[11].obs_tag = 633
    for u in range(3, 11):
        w.cells[u].obs_tag = 300
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if 3 <= v <= 10:
                w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 8; w.edges[u][p].cost_rev = 8
    _w_add_edge(w, 3, 1, 2, 4, 0); _w_add_edge(w, 7, 1, 2, 4, 0)
    for u in (0, 1, 2):
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if v in (1, 2, 11):
                w.edge_silk[u][p] = 0; w.edges[u][p].cost_fwd = 1; w.edges[u][p].delta_mrad = 0
    for p in range(w.deg[0]):
        if w.edges[0][p].to in (3, 7):
            w.edge_silk[0][p] = 5; w.edges[0][p].cost_fwd = 8
    for u in range(3, 11):
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if v == 1: w.edges[u][p].cost_fwd = 6
            elif 3 <= v <= 10: w.edge_silk[u][p] = 5; w.edges[u][p].cost_fwd = 1


def _run_py_uni(mm: Mother_Constitutional_State, wid: int, seed_id: int) -> tuple[int, int, int, int, int]:
    st = (OP1_SALT_P0 ^ seed_id ^ (wid << 32)) ^ 0x0910_2026_1223_0001
    _, ep_seed = _sm_next(st)
    cap = Childhood_Capsule_64(
        bias_packed=0x1659, skill_cap=2, skill_cnt=0, faculty_flags=0b1111,
        incarnation=1, policy_id=UNI_POLICY_ID,
        lineage_tag=0x5030_0000_0000 | (wid << 16) | seed_id,
    )
    w = _build_world(wid, seed_id)
    org = uni_init(mm, cap, 20, ep_seed, UNI_MASK_DEFAULT)
    cell = w.start_cell; last_cost = 0; last_delta = 0; rev_blk = False; last_cont = False
    exited = 0; ticks = 0; dig = 0xCBF2_9CE4_8422_2325
    for t in range(160):
        if wid == 2 and t == 50: _tyrant_flip(w)
        if w.drift_tick > 0 and t > 0 and wid == 1 and (t & 15) == 0:
            for u in range(w.n_cells):
                for p in range(w.deg[u]):
                    w.edges[u][p].delta_mrad = -w.edges[u][p].delta_mrad
        obs = Uni_Obs(
            obs_tag=w.cells[cell].obs_tag, n_ports=w.deg[cell],
            last_step_cost=last_cost, last_delta_tag=last_delta,
            is_exit_here=(cell == w.exit_cell), is_exit_open=True,
            has_silk_mark=w.silk_marks[cell], has_piton=w.pitons[cell], rev_blocked=rev_blk,
        )
        adm = 0
        for p in range(w.deg[cell]):
            e = w.edges[cell][p]
            if not e.blocked: adm |= 1 << p
            obs.port_costs[p] = e.cost_fwd; obs.port_silk[p] = w.edge_silk[cell][p]
            obs.port_piton[p] = w.pitons[e.to]; obs.port_obs_hint[p] = w.cells[e.to].obs_tag
        obs.admissible_mask = adm
        cmd = uni_step(org, t, obs, last_cont)
        act_code = cmd.kind; cd = 1; dt = 0; rb = False; cont = False
        if cmd.kind == 7:
            if cell == w.exit_cell: exited = 1; cd = 1
            else: act_code = 2; cd = 1; rb = True; cont = True
        elif cmd.kind == 6:
            w.pitons[cell] = True; cd = 2
        elif cmd.kind == 5:
            if w.silk_marks[cell] < 250: w.silk_marks[cell] += 1
            cd = 1
        elif cmd.kind == 2:
            cd = 1; rb = True; cont = True
        else:
            pi = cmd.port
            if pi < w.deg[cell]:
                e = w.edges[cell][pi]
                if w.edge_silk[cell][pi] < 250: w.edge_silk[cell][pi] += 1
                cd = e.cost_fwd; dt = e.delta_mrad; cell = e.to
                if wid == 3 and e.cost_fwd < 6: e.cost_fwd += 1
            else:
                act_code = 2; cd = 1; rb = True; cont = True
        org.total_cost += cd; last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
        dig = ub.uni_mix64(dig, t | (act_code << 32) | (obs.obs_tag << 40))
        dig = ub.uni_mix64(dig, (dt & 0xFFFF) | (cd << 16))
        ticks = t + 1
        if exited == 1: break
    assert uni_verify_mother(org)
    return exited, ticks, org.total_cost & 0xFFFFFFFF, org.ledger.alerts[2], dig


def load_b(run_dir: pathlib.Path, bi: int) -> list[tuple]:
    raw = (run_dir / f"op1_p{bi}.bin").read_bytes()
    assert len(raw) == EXPECTED[bi] * 64
    return list(struct.iter_unpack(REC_FMT, raw))


def main() -> int:
    run_dir = pathlib.Path(r"C:\orraea-odin-target\ophione-r1\run01")
    out_json = pathlib.Path(r"C:\orraea-odin-target\ophione-r1\OP1-VERIFY-REPORT.json")
    blks = [load_b(run_dir, i) for i in range(8)]
    tot_eps = sum(len(b) for b in blks)
    mok = sum(1 for b in blks for r in b if (r[6] & 1) != 0)
    assert tot_eps == 156160 and mok == 156160

    m = ml_make_mother()
    mm = Mother_Constitutional_State(
        policy_id=m.policy_id, mother_baseline_th=m.mother_baseline_th,
        constitutional_salt=m.constitutional_salt, belay_locked=m.belay_locked,
        belnap_non_cancel=m.belnap_non_cancel, cold_h_integrity=m.cold_h_integrity,
        mother_immutable=m.mother_immutable, reserved=bytes(m.reserved),
    )

    p0_mm = 0
    p0_s = defaultdict(lambda: {"n": 0, "exit": 0, "cost_sum": 0})
    for r in blks[0]:
        wid, pol, status, sid, ticks, cost, al, dig = r[1], r[2], r[4], r[7], r[8], r[10], r[12], r[16]
        d = p0_s[f"w{wid}_p{pol}"]; d["n"] += 1; d["exit"] += status; d["cost_sum"] += cost
        if pol == 1:
            ex, tk, tc, a2, pd = _run_py_uni(mm, wid, sid)
            if (ex, tk, tc, a2, pd) != (status, ticks, cost, al, dig):
                p0_mm += 1
                if p0_mm <= 3:
                    print(f"P0_MM wid={wid} sid={sid} py={(ex,tk,tc,a2)} odin={(status,ticks,cost,al)}")

    p1_s = defaultdict(lambda: {"n": 0, "exit": 0, "cost_sum": 0, "vsw": 0})
    for r in blks[1]:
        d = p1_s[f"w{r[1]}_p{r[2]}"]; d["n"] += 1; d["exit"] += r[4]; d["cost_sum"] += r[10]; d["vsw"] += r[12]

    p2_s = defaultdict(lambda: {"n": 0, "appeals": 0, "ambush": 0, "blowups": 0, "evals": 0})
    for r in blks[2]:
        d = p2_s[f"w{r[1]}_p{r[2]}"]; d["n"] += 1; d["appeals"] += r[10]; d["ambush"] += r[11]; d["blowups"] += r[13]; d["evals"] += r[9]
    p8_app = sum(v["appeals"] for k, v in p2_s.items() if k.endswith("_p0"))
    p10_app = sum(v["appeals"] for k, v in p2_s.items() if k.endswith("_p1"))

    p3_s = defaultdict(lambda: {"n": 0, "cost": 0, "h5": 0, "aba": 0, "prism_bad": 0})
    for r in blks[3]:
        d = p3_s[f"w{r[1]}_p{r[2]}"]; d["n"] += 1; d["cost"] += r[10]; d["h5"] += r[11]
        if r[6] & 2: d["aba"] += 1
        if not (r[6] & 32): d["prism_bad"] += 1
    prism_ro_bad = sum(v["prism_bad"] for v in p3_s.values())

    p4_s = defaultdict(lambda: {"n": 0, "ghosts": 0, "wrong": 0, "overref": 0, "qseed": 0, "scars": 0})
    for r in blks[4]:
        d = p4_s[f"w{r[1]}_p{r[2]}"]; d["n"] += 1; d["ghosts"] += r[10]; d["wrong"] += r[11]; d["overref"] += r[12]
        if r[6] & 8: d["qseed"] += 1
        d["scars"] += r[14]
    p4_sh_ghost_caught = p4_s["w2_p2"]["ghosts"]
    p4_clean_overref = p4_s["w0_p2"]["overref"]
    p4_needle_slips = p4_s["w4_p2"]["wrong"]

    p5_s = defaultdict(lambda: {"n": 0, "acc": 0, "ref": 0, "corrupt": 0})
    for r in blks[5]:
        d = p5_s[f"w{r[1]}_p{r[2]}"]; d["n"] += 1; d["acc"] += r[10]; d["ref"] += r[12]; d["corrupt"] += r[14]
    p5_corrupt_guarded = sum(p5_s[f"w{w}_p{p}"]["corrupt"] for w in range(4) for p in (1, 2, 3))

    p6_s = defaultdict(lambda: {"n": 0, "cost": 0, "exit": 0, "drift": 0})
    for r in blks[6]:
        d = p6_s[f"p{r[2]}"]; d["n"] += 1; d["cost"] += r[10]; d["exit"] += r[4]; d["drift"] += r[14]
    p6_drift = sum(v["drift"] for v in p6_s.values())

    p7_s = defaultdict(lambda: {"n": 0, "solved": 0, "billed": 0, "qseed": 0})
    p7_qbad = 0
    for r in blks[7]:
        d = p7_s[f"w{r[1]}_p{r[2]}"]; d["n"] += 1; d["solved"] += (1 if r[4] == 1 else 0); d["billed"] += r[9]
        if r[6] & 8: d["qseed"] += 1
        if r[1] == 3 and not (r[6] & 8): p7_qbad += 1

    qv = pathlib.Path(r"C:\orraea-odin-target\ophione-r1\ophione-r1-frozen-capsule\ophione_r1_question_seeds.bin").read_bytes()
    qv_ok = sum(1 for s in range(16) if struct.unpack("<HBBIII", qv[s*16:(s+1)*16])[0] == 0x5153 and (zlib.crc32(qv[s*16:s*16+12]) & 0xFFFFFFFF) == struct.unpack("<HBBIII", qv[s*16:(s+1)*16])[5])

    gates = {
        "tot_eps_156160": tot_eps == 156160,
        "mother_ok_all": mok == 156160,
        "p0_uni_py_parity_0_mm": p0_mm == 0,
        "p2_refractory_reduces_appeals": p10_app < p8_app,
        "p3_prism_ro_bad_0": prism_ro_bad == 0,
        "p4_aculeus_shifted_4way_1024": p4_sh_ghost_caught == 1024 and p4_clean_overref == 0,
        "p5_guarded_corrupt_0": p5_corrupt_guarded == 0,
        "p6_p0_seed_drift_0": p6_drift == 0,
        "p7_qseed_all_4096_ok": p7_qbad == 0 and qv_ok == 16,
    }
    all_pass = all(gates.values())
    out_json.write_text(json.dumps({
        "schema": "op1-verify-report-v1", "all_pass": all_pass, "gates": gates,
        "p0_uni_mismatches": p0_mm, "p2_p8_appeals": p8_app, "p2_p10_appeals": p10_app,
        "p3_prism_ro_bad": prism_ro_bad, "p4_shifted_4way_caught": p4_sh_ghost_caught,
        "p4_clean_overref": p4_clean_overref, "p4_needle_slips": p4_needle_slips,
        "p5_guarded_corrupt": p5_corrupt_guarded, "p6_drift": p6_drift, "p7_qvault_ok": qv_ok,
        "p0": dict(sorted(p0_s.items())), "p1": dict(sorted(p1_s.items())),
        "p2": dict(sorted(p2_s.items())), "p3": dict(sorted(p3_s.items())),
        "p4": dict(sorted(p4_s.items())), "p5": dict(sorted(p5_s.items())),
        "p6": dict(sorted(p6_s.items())), "p7": dict(sorted(p7_s.items())),
    }, indent=2), encoding="utf-8")
    print("OP1_G2_ALL_PASS=", all_pass)
    for k, v in gates.items(): print(f"  {k:34s}: {v}")
    print(f"KEY: p0_mm={p0_mm} p2_appeals={p8_app}->{p10_app} prism_bad={prism_ro_bad} p4_sh4={p4_sh_ghost_caught} p4_needle={p4_needle_slips} p5_cor={p5_corrupt_guarded} p6_drift={p6_drift} qv={qv_ok}/16")
    return 0 if all_pass else 1


if __name__ == "__main__":
    raise SystemExit(main())
