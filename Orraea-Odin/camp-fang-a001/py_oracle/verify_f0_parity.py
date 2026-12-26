"""Clean-room frozen-python/victy parity verifier for CAMP FANG-OMEGA a001 Block F0.

Runs frozen-python/victy across ALL 16,384 F0 episodes using multiprocessing Pool(16)
and asserts 0 / 16,384 mismatches (exited, ticks, total_cost, etho_digest, final_state_h, mother_ok).
"""
from __future__ import annotations

import argparse
import json
import multiprocessing as mp
import pathlib
import struct
import sys

FP_ROOT = r"C:\code land\clean-rust\Orraea-Odin\frozen-python"
if FP_ROOT not in sys.path:
    sys.path.insert(0, FP_ROOT)

from seeker import ml_make_mother
from seeker.ml_types import GEOM_DISK_D2
from seeker.ml_world import (
    TOPO_NATURAL,
    Habitat_Cell_32,
    Habitat_Edge,
    Habitat_World,
    _w_add_edge,
    _w_init_cells,
    ml_build_garden_4th,
)
from victy import (
    VICTY_MASK_DEFAULT,
    VICTY_MASK_W0_SPINE,
    VICTY_MASK_W2_JESTER,
    VICTY_MASK_W3_CHILD,
    VICTY_POLICY_ID,
    Childhood_Capsule_64,
    Mother_Constitutional_State,
    Victy_Obs,
    victy_init,
    victy_step,
    victy_verify_mother,
)
from victy.victy_bus import bus as vb

REC_FMT = "<BBBBBBHIIIiiii4xQQQ"
assert struct.calcsize(REC_FMT) == 64

FG1_SALT_F0 = 0xFA16_0000_0001_0000
FG1_F0_COUNT = 16384
U64_MASK = 0xFFFF_FFFF_FFFF_FFFF
U32_MASK = 0xFFFF_FFFF

_MM_GLOBAL: Mother_Constitutional_State | None = None


def _init_worker() -> None:
    if FP_ROOT not in sys.path:
        sys.path.insert(0, FP_ROOT)
    global _MM_GLOBAL
    m = ml_make_mother()
    _MM_GLOBAL = Mother_Constitutional_State(
        policy_id=m.policy_id,
        mother_baseline_th=m.mother_baseline_th,
        constitutional_salt=m.constitutional_salt,
        belay_locked=m.belay_locked,
        belnap_non_cancel=m.belnap_non_cancel,
        cold_h_integrity=m.cold_h_integrity,
        mother_immutable=m.mother_immutable,
        reserved=bytes(m.reserved),
    )


def _splitmix_next(state: int) -> tuple[int, int]:
    state = (state + 0x9E37_79B9_7F4A_7C15) & U64_MASK
    z = state
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & U64_MASK
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & U64_MASK
    return state, (z ^ (z >> 31)) & U64_MASK


def _build_nullarbor_cave(seed: int) -> Habitat_World:
    w = _w_init_cells(16, GEOM_DISK_D2, TOPO_NATURAL, seed, 9)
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
    return w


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
    w = _build_nullarbor_cave(ws)
    w.habitat_id = 3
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
                w.edge_silk[u][p] = 5
                w.edges[u][p].cost_fwd = 8
                w.edges[u][p].cost_rev = 8
    _w_add_edge(w, 3, 1, 2, 4, 0)
    _w_add_edge(w, 7, 1, 2, 4, 0)
    for u in (0, 1, 2):
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if v in (1, 2, 11):
                w.edge_silk[u][p] = 0
                w.edges[u][p].cost_fwd = 1
                w.edges[u][p].delta_mrad = 0
    for p in range(w.deg[0]):
        if w.edges[0][p].to in (3, 7):
            w.edge_silk[0][p] = 5
            w.edges[0][p].cost_fwd = 8
    for u in range(3, 11):
        for p in range(w.deg[u]):
            v = w.edges[u][p].to
            if v == 1:
                w.edges[u][p].cost_fwd = 6
            elif 3 <= v <= 10:
                w.edge_silk[u][p] = 5
                w.edges[u][p].cost_fwd = 1


def _run_chunk(idx_range: tuple[int, int]) -> list[tuple]:
    lo, hi = idx_range
    mm = _MM_GLOBAL
    assert mm is not None
    masks = (
        VICTY_MASK_W0_SPINE,
        VICTY_MASK_W0_SPINE | VICTY_MASK_W3_CHILD,
        VICTY_MASK_W0_SPINE | VICTY_MASK_W2_JESTER | VICTY_MASK_W3_CHILD,
        VICTY_MASK_DEFAULT,
    )
    out = []
    for idx in range(lo, hi):
        cfg_idx = idx & 3
        t1 = idx >> 2
        wid = t1 & 3
        seed_id = t1 >> 2
        _, ep_seed = _splitmix_next((FG1_SALT_F0 ^ seed_id ^ (wid << 32)) ^ 0xFA16_2026_1222_0001)
        cap = Childhood_Capsule_64(
            bias_packed=0x1659,
            skill_slots=[0, 0, 0, 0],
            skill_cap=2,
            skill_cnt=0,
            faculty_flags=0b1111,
            incarnation=1,
            policy_id=VICTY_POLICY_ID,
            lineage_tag=0x4630_0000_0000 | (wid << 16) | seed_id,
        )
        w = _build_world(wid, seed_id)
        org = victy_init(mm, cap, 20, False, ep_seed, masks[cfg_idx])
        cell = w.start_cell
        last_cost = 0; last_delta = 0; rev_blk = False; last_cont = False
        exited = 0; ticks = 0
        dig = 0xCBF2_9CE4_8422_2325
        for t in range(160):
            if wid == 2 and t == 50:
                _tyrant_flip(w)
            if w.drift_tick > 0 and t > 0 and (t % w.drift_tick) == 0 and wid != 2:
                for u in range(w.n_cells):
                    for p in range(w.deg[u]):
                        w.edges[u][p].delta_mrad = vb.i16(-w.edges[u][p].delta_mrad)
            deg = w.deg[cell]
            adm = 0
            pc = [0] * 8; ps = [0] * 8; pp = [False] * 8; ppo = [-1] * 8; po = [0] * 8
            for p in range(deg):
                e = w.edges[cell][p]
                if not e.blocked:
                    adm |= 1 << p
                pc[p] = e.cost_fwd
                ps[p] = w.edge_silk[cell][p]
                pp[p] = w.pitons[e.to]
                po[p] = w.cells[e.to].obs_tag
            obs = Victy_Obs(
                obs_tag=w.cells[cell].obs_tag, n_ports=deg, adm_mask=adm,
                last_cost=last_cost, last_delta=last_delta,
                is_exit=(cell == w.exit_cell), has_silk=w.silk_marks[cell],
                has_piton=w.pitons[cell], rev_blocked=rev_blk,
                use_tags=False, port_costs=pc, port_silk=ps, port_piton=pp,
                port_pit_own=ppo, port_obs=po, actor_id=0,
            )
            cmd = victy_step(org, t, obs, last_cont)
            act_code = cmd.kind; cd = 1; dt = 0; rb = False; cont = False
            if cmd.kind == vb.ACT_EXIT:
                exited = 1; act_code = 9; cd = 1
            elif cmd.kind == vb.ACT_PITON_DROP:
                w.pitons[cell] = True; act_code = 6; cd = 2
            elif cmd.kind == vb.ACT_SILK_MARK:
                if w.silk_marks[cell] < 250:
                    w.silk_marks[cell] += 1
                act_code = 5; cd = 1
            elif cmd.kind == vb.ACT_STILLNESS:
                act_code = 2; cd = 1; rb = True; cont = True
            else:
                e = w.edges[cell][cmd.port]
                if w.edge_silk[cell][cmd.port] < 250:
                    w.edge_silk[cell][cmd.port] += 1
                cd = e.cost_fwd; dt = e.delta_mrad
                cell = e.to
                act_code = 0
                if wid == 3 and e.cost_fwd < 6:
                    e.cost_fwd += 1
            org.total_cost += cd; last_cost = cd; last_delta = dt; rev_blk = rb; last_cont = cont
            dig = vb.victy_mix64(dig, t | (act_code << 32) | (obs.obs_tag << 40))
            dig = vb.victy_mix64(dig, (dt & 0xFFFF) | (cd << 16))
            ticks = t + 1
            if exited:
                break
        m_ok = victy_verify_mother(org)
        fsh = vb.victy_mix64(
            (org.t_child.capsule.bias_packed & U32_MASK) | ((org.t_child.capsule.skill_cnt & U32_MASK) << 32),
            org.t_spine.mem_used | (org.t_spine.piton_drops << 16) | (org.t_spine.silk_drops << 32),
        )
        fsh = vb.victy_mix64(
            fsh,
            cell | (org.t_child.capsule.molts << 16) | (org.t_spine.contested_events << 32),
        )
        out.append((idx, exited, ticks, org.total_cost & U32_MASK, org.ledger.alerts[2], org.t_spine.contested_events, dig, fsh, m_ok))
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--bin", required=True)
    ap.add_argument("--out-json", required=True)
    args = ap.parse_args()

    odin_recs = list(struct.iter_unpack(REC_FMT, pathlib.Path(args.bin).read_bytes()))
    assert len(odin_recs) == FG1_F0_COUNT

    step = FG1_F0_COUNT // 16
    ranges = [(i * step, (i + 1) * step if i < 15 else FG1_F0_COUNT) for i in range(16)]
    with mp.Pool(16, initializer=_init_worker) as pool:
        chunks = pool.map(_run_chunk, ranges)

    mm = 0
    first_bad = None
    for ch in chunks:
        for idx, ex, tk, tc, al, cc, dg, fsh, mok in ch:
            r = odin_recs[idx]
            ok = (
                r[4] == ex and r[8] == tk and r[9] == tc
                and r[12] == al and r[13] == cc
                and r[15] == dg and r[16] == fsh
                and bool(r[6] & 1) == mok and mok
            )
            if not ok:
                mm += 1
                if first_bad is None:
                    first_bad = {
                        "idx": idx, "wid": r[1], "cfg": r[2], "seed_id": r[7],
                        "odin": [r[4], r[8], r[9], r[12], r[13], hex(r[15]), hex(r[16]), bool(r[6] & 1)],
                        "py":   [ex, tk, tc, al, cc, hex(dg), hex(fsh), mok],
                    }

    rep = {
        "schema": "fg1-f0-parity-v1",
        "episodes_checked": FG1_F0_COUNT,
        "mismatches": mm,
        "first_bad": first_bad,
        "pass": mm == 0,
    }
    pathlib.Path(args.out_json).write_text(json.dumps(rep, indent=2) + "\n", encoding="utf-8")
    print(f"F0_PARITY checked={FG1_F0_COUNT} mismatches={mm} pass={mm == 0}")
    if mm:
        print("FIRST_BAD:", first_bad)
        raise SystemExit(2)


if __name__ == "__main__":
    main()
