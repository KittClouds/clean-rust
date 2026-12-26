# Lockstep bit-exact parity verifier for frozen-python/{seeker, fang, uni, victy}.
# Modeled directly on credit/a002_parity: zero floats, tick-by-tick digest/RNG/ledger checks,
# byte-exact Cold-H v2 (0x00020500) cross-verification, tamper & byte-flip refusal, determinism.
from __future__ import annotations

import hashlib
import json
import os
import shutil
import struct
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
FP_ROOT = os.path.dirname(HERE)
if FP_ROOT not in sys.path:
    sys.path.insert(0, FP_ROOT)

import fang
import seeker
import uni
import victy

FANG_ORIG_CAPSULE = r"C:\code land\clean-rust\Orraea-Odin\fang-of-victory\cold-h-capsule"
EXP_MOTHER_HEX = "e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8"
EXP_CAPSULE_HEX = "c09e55a550b36ca6a2792b0af1eda0909c23fed1f4ced63fa47dc3fd55be58a5"


def sha256_file(path: str) -> str:
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def run_uni_ep(mm_u, cap_u, w_u, actor_id: int, max_ticks: int, mem_cap: int, seed: int, mask: int = uni.UNI_MASK_DEFAULT):
    from uni.uni_bus.bus import Uni_Obs, uni_mix64
    from seeker.ml_embodiment import ml_socket_apply, ml_socket_sense
    from seeker.ml_types import Socket_Cmd

    org = uni.uni_init(mm_u, cap_u, mem_cap, seed, mask)
    cell = w_u.start_cell
    w_u.actor_pos[actor_id] = cell
    w_u.actor_active[actor_id] = True
    lc = 0
    ld = 0
    rb = False
    cont = False
    dig = 0xCBF2_9CE4_8422_2325
    exited = False
    ticks = 0
    trace = []
    for t in range(max_ticks):
        o = ml_socket_sense(w_u, cell, actor_id, t, lc, ld, rb)
        ou = Uni_Obs(
            obs_tag=o.obs_tag, n_ports=o.n_ports, admissible_mask=o.admissible_mask,
            last_step_cost=o.last_step_cost, last_delta_tag=o.last_delta_tag,
            is_exit_here=o.is_exit_here, is_exit_open=o.is_exit_open, is_unrewarded=o.is_unrewarded,
            has_silk_mark=o.has_silk_mark, has_piton=o.has_piton, other_actor_cnt=o.other_actor_cnt,
            corridor_vib=o.corridor_vib, port_costs=list(o.port_costs), port_silk=list(o.port_silk),
            port_piton=list(o.port_piton), port_obs_hint=list(o.port_obs_hint),
            env_tick_phase=o.env_tick_phase, rev_blocked=o.rev_blocked,
        )
        cu = uni.uni_step(org, t, ou, cont)
        cell, act, cd, dt, ex, r_b, c_h = ml_socket_apply(w_u, cell, actor_id, t, Socket_Cmd(cu.kind, cu.port))
        org.total_cost = (org.total_cost + cd) & 0xFFFF_FFFF_FFFF_FFFF
        lc, ld, rb, cont = cd, dt, r_b, c_h
        flags = (
            (1 if o.is_exit_open else 0)
            | (2 if o.has_silk_mark > 0 else 0)
            | (4 if o.has_piton else 0)
            | (8 if c_h else 0)
            | (16 if o.other_actor_cnt > 0 else 0)
        )
        dig = uni_mix64(dig, t | (act << 32) | (o.obs_tag << 40))
        dig = uni_mix64(dig, (dt & 0xFFFF) | (cd << 16) | (flags << 32))
        trace.append((
            t, o.obs_tag, cu.kind, cu.port, act, cd, dt, flags,
            org.t_spine.last_obs_key, org.t_spine.rng_state,
            org.t_child.capsule.bias_packed, bytes(org.t_child.capsule.skill_slots),
            org.t_child.capsule.skill_cnt, dig,
        ))
        ticks = t + 1
        if ex:
            exited = True
            break
    w_u.actor_active[actor_id] = False
    m_ok = uni.uni_verify_mother(org)
    return exited, ticks, org.total_cost, dig, m_ok, org.t_child.capsule, org.ledger, trace


def run_victy_ep(mm_v, cap_v, w_v, actor_id: int, max_ticks: int, mem_cap: int, use_ph: bool, seed: int, mask: int = victy.VICTY_MASK_DEFAULT):
    from victy.victy_bus import bus as vb

    org = victy.victy_init(mm_v, cap_v, mem_cap, use_ph, seed, mask)
    cell = w_v.start_cell
    lc = 0
    ld = 0
    rb = False
    cont = False
    dig = 0xCBF2_9CE4_8422_2325
    exited = False
    ticks = 0
    trace = []
    for t in range(max_ticks):
        w_v.visits[cell] += 1
        if w_v.cut_after_vis > 0 and (not w_v.did_hub_cut) and cell == w_v.cut_all_hub and w_v.visits[cell] >= w_v.cut_after_vis:
            w_v.did_hub_cut = True
            for p in range(w_v.deg[cell]):
                w_v.edges[cell][p].blocked = True
                to = w_v.edges[cell][p].to
                rp = w_v.edges[cell][p].rev_port
                w_v.edges[to][rp].blocked = True
        obs = vb.Victy_Obs(
            obs_tag=w_v.obs_tags[cell], n_ports=w_v.deg[cell], last_cost=lc, last_delta=ld,
            is_exit=(cell == w_v.exit_cell), has_silk=w_v.silk_marks[cell], has_piton=w_v.pitons[cell],
            rev_blocked=rb, use_tags=w_v.use_tags, actor_id=actor_id,
        )
        for p in range(w_v.deg[cell]):
            e = w_v.edges[cell][p]
            if not e.blocked:
                obs.adm_mask |= 1 << p
            obs.port_costs[p] = e.cost_fwd
            obs.port_silk[p] = w_v.edge_silk[cell][p]
            obs.port_piton[p] = w_v.pitons[e.to]
            obs.port_pit_own[p] = w_v.piton_owner[e.to]
            obs.port_obs[p] = w_v.obs_tags[e.to]
        cmd = victy.victy_step(org, t, obs, cont)
        ac, cd, dt, r_b, c_h = cmd.kind, 1, 0, False, False
        if cmd.kind == vb.ACT_EXIT:
            exited = True
            ac, cd = 9, 1
        elif cmd.kind == vb.ACT_PITON_DROP:
            w_v.pitons[cell] = True
            if w_v.use_tags:
                w_v.piton_owner[cell] = actor_id
            ac, cd = 6, 2
        elif cmd.kind == vb.ACT_SILK_MARK:
            if w_v.silk_marks[cell] < 250:
                w_v.silk_marks[cell] += 1
            ac, cd = 5, 1
        elif cmd.kind == vb.ACT_STILLNESS:
            ac, cd, r_b, c_h = 2, 1, True, True
        elif cmd.kind == vb.ACT_MOVE:
            e = w_v.edges[cell][cmd.port]
            if w_v.edge_silk[cell][cmd.port] < 250:
                w_v.edge_silk[cell][cmd.port] += 1
            cd, dt = e.cost_fwd, e.delta_mrad
            cell = e.to
            ac = 0
        org.total_cost = (org.total_cost + cd) & 0xFFFF_FFFF_FFFF_FFFF
        lc, ld, rb, cont = cd, dt, r_b, c_h
        dig = vb.victy_mix64(dig, t | (ac << 32) | (obs.obs_tag << 40))
        dig = vb.victy_mix64(dig, (dt & 0xFFFF) | (cd << 16))
        trace.append((
            t, obs.obs_tag, ac, cmd.port, cd, dt,
            org.t_spine.last_obs_key, org.t_spine.rng_state,
            org.t_child.capsule.bias_packed, bytes(org.t_child.capsule.skill_slots),
            org.t_child.capsule.skill_cnt, org.t_spine.local_step_hist,
            1 if org.prev_internal_contra else 0, dig,
        ))
        ticks = t + 1
        if exited:
            break
    m_ok = victy.victy_verify_mother(org)
    return exited, ticks, org.total_cost, dig, m_ok, org.t_child.capsule, org.ledger, trace


def main() -> int:
    if len(sys.argv) < 4:
        print("usage: verify_parity.py <fixtures_dir> <cold_dir> <out_dir>", file=sys.stderr)
        return 1
    fx_dir, cold_dir, out_dir = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(out_dir, exist_ok=True)
    os.makedirs(cold_dir, exist_ok=True)

    # ── Verify frozen Fang Cold-H capsule copy matches fang-of-victory byte-for-byte ──
    fang_copy_dir = os.path.join(FP_ROOT, "fang", "cold-h-capsule")
    cap_copy_match = (
        sha256_file(os.path.join(fang_copy_dir, "gen_0000.cold_H.bin"))
        == sha256_file(os.path.join(FANG_ORIG_CAPSULE, "gen_0000.cold_H.bin"))
        and sha256_file(os.path.join(fang_copy_dir, "MANIFEST.active"))
        == sha256_file(os.path.join(FANG_ORIG_CAPSULE, "MANIFEST.active"))
    )
    assert cap_copy_match, "fang/cold-h-capsule copy drifted!"

    # ── PART 1: Seeker + Uni (38 episodes, tick-by-tick lockstep vs Odin fixture) ──
    su_path = os.path.join(fx_dir, "seeker_uni_fixture.bin")
    su_sha = sha256_file(su_path)
    with open(su_path, "rb") as f:
        su = f.read()
    pos = 0
    assert su[pos : pos + 8] == b"SUFIX001"
    pos += 8
    (n_su,) = struct.unpack_from("<I", su, pos)
    pos += 4
    exp_mom_sha = su[pos : pos + 32].hex()
    pos += 32
    assert n_su == 38 and exp_mom_sha == EXP_MOTHER_HEX

    mm_s = seeker.ml_make_mother()
    mm_u = uni.uni_make_mother()
    assert seeker.ml_mother_sha256(mm_s).hex() == EXP_MOTHER_HEX
    assert uni.uni_mother_sha256(mm_u).hex() == EXP_MOTHER_HEX

    c_esh = seeker.ml_make_base_capsule(1, 0x4D4C_0E54_0001)
    for ek in (0, 1, 2):
        seeker.ml_apply_childhood_env(c_esh, ek)
    c_hse = seeker.ml_make_base_capsule(2, 0x4D4C_045E_0002)
    for ek in (2, 1, 0):
        seeker.ml_apply_childhood_env(c_hse, ek)
    c_vir = seeker.ml_make_base_capsule(3, 0x4D4C_7196_0003)
    c_frz = seeker.ml_make_base_capsule(4, 0x4D4C_F202_0004)
    c_frz.faculty_flags = 0b1010
    c_kno = seeker.ml_make_base_capsule(5, 0x4D4C_B007_0005)
    c_kno.skill_slots = list(c_esh.skill_slots)
    c_kno.skill_cnt = c_esh.skill_cnt
    c_kno.faculty_flags = 0b0010
    c_mac = seeker.ml_make_base_capsule(6, 0x4D4C_7AC4_0006)
    c_mac.bias_packed = c_esh.bias_packed
    c_mac.skill_cnt = 0
    c_mac.faculty_flags = 0b1101

    su_cases = []
    for i in range(5):
        sd = 101001 + i * 1001
        su_cases.append((lambda g=i, s=sd, h=i + 1: seeker.ml_build_matched_36(g, s, h), c_esh, 0, 220, sd))
    nat_mt = [220, 220, 220, 420, 220, 220, 220]
    nat_sd = [101001, 102002, 103003, 104004, 105005, 106006, 106006]
    nat_builders = [
        lambda s: seeker.ml_build_room01_d2(s),
        lambda s: seeker.ml_build_room02_s2(s),
        lambda s: seeker.ml_build_room03_b3(s),
        lambda s: seeker.ml_build_room04_h3(s),
        lambda s: seeker.ml_build_room05_s3(s),
        lambda s: seeker.ml_build_room06_wardrobe(s, False),
        lambda s: seeker.ml_build_room06_wardrobe(s, True),
    ]
    for i in range(7):
        su_cases.append((lambda b=nat_builders[i], s=nat_sd[i]: b(s), c_esh, 0, nat_mt[i], nat_sd[i]))
    rk = 0
    for ri in range(4):
        for vi in range(5):
            sd = 107007 + rk * 37
            su_cases.append((lambda s=sd, r=ri, v=vi: seeker.ml_build_room07_unrewarded(s, r, v), c_esh, 0, 80, sd))
            rk += 1
    for i, cc in enumerate([c_esh, c_hse, c_vir, c_frz, c_kno, c_mac]):
        su_cases.append((lambda: seeker.ml_build_garden_4th(208008), cc, i, 220, 208008 + i * 17))

    t0 = time.perf_counter_ns()
    s_ep_ok = 0
    u_ep_ok = 0
    s_tick_tot = 0
    s_tick_mm = 0
    u_tick_mm = 0
    u_calls = [0, 0, 0, 0]
    u_cost = [0, 0, 0, 0]
    u_alerts = 0
    for ei, (mkw, cap, aid, mt, sd) in enumerate(su_cases):
        ex_f, tk_f, tc_f, dg_f, bp_f, ss_f, sc_f, uniq_f, pit_f, slk_f, ev_f, mlt_f, con_f = struct.unpack_from(
            "<BIQQI4sBHHHHHH", su, pos
        )
        pos += struct.calcsize("<BIQQI4sBHHHHHH")
        lc_f = struct.unpack_from("<4Q", su, pos)
        pos += 32
        lb_f = struct.unpack_from("<4Q", su, pos)
        pos += 32
        (al_f,) = struct.unpack_from("<Q", su, pos)
        pos += 8

        se, _ = seeker.ml_run_episode(mm_s, cap, mkw(), aid, mt, 20, sd, record_trace=True)
        cap_u = uni.Childhood_Capsule_64.from_bytes(cap.to_bytes())
        u_ex, u_tk, u_tc, u_dg, u_mo, u_oc, u_led, u_tr = run_uni_ep(mm_u, cap_u, mkw(), aid, mt, 20, sd)

        s_match = (
            int(se.exited) == ex_f and se.ticks == tk_f and se.total_cost == tc_f and se.etho_digest == dg_f
            and se.bias_packed == bp_f and bytes(se.skill_slots) == ss_f and se.skill_cnt == sc_f
            and se.unique_chambers == uniq_f and se.piton_drops == pit_f and se.silk_drops == slk_f
            and se.evictions == ev_f and se.molts == mlt_f and se.contested_events == con_f and se.mother_ok
        )
        u_match = (
            int(u_ex) == ex_f and u_tk == tk_f and u_tc == tc_f and u_dg == dg_f
            and u_oc.bias_packed == bp_f and bytes(u_oc.skill_slots) == ss_f and u_oc.skill_cnt == sc_f
            and tuple(u_led.calls[:4]) == lc_f and tuple(u_led.cost_billed[:4]) == lb_f and u_led.alerts[2] == al_f and u_mo
        )
        for ti in range(tk_f):
            fx_row = struct.unpack_from("<IHBBBHhHIQI4sBQ", su, pos)
            pos += struct.calcsize("<IHBBBHhHIQI4sBQ")
            s_tick_tot += 1
            st_r = se.trace[ti]
            s_row = (
                st_r.tick, st_r.obs_tag, st_r.cmd_kind, st_r.cmd_port, st_r.act_logged,
                st_r.cost_delta, st_r.delta_tag, st_r.flags, st_r.obs_key, st_r.rng_state,
                st_r.bias_packed, bytes(st_r.skill_slots), st_r.skill_cnt, st_r.etho_digest,
            )
            if s_row != fx_row:
                s_tick_mm += 1
            if u_tr[ti] != fx_row:
                u_tick_mm += 1
        if s_match:
            s_ep_ok += 1
        if u_match:
            u_ep_ok += 1
        for k in range(4):
            u_calls[k] += u_led.calls[k]
            u_cost[k] += u_led.cost_billed[k]
        u_alerts += u_led.alerts[2]

    su_abl_costs, su_abl_ticks, su_abl_ex, su_abl_mm = [], [], [], 0
    for sub in range(8):
        ex_f, tk_f, tc_f, dg_f = struct.unpack_from("<BIQQ", su, pos)
        pos += 21
        mask = uni.UNI_MASK_W0_SPINE
        if sub & 1:
            mask |= uni.UNI_MASK_W3_CHILD
        if sub & 2:
            mask |= uni.UNI_MASK_W1_BROOD
        if sub & 4:
            mask |= uni.UNI_MASK_W2_JESTER
        cap_u = uni.Childhood_Capsule_64.from_bytes(c_esh.to_bytes())
        u_ex, u_tk, u_tc, u_dg, u_mo, _, _, _ = run_uni_ep(mm_u, cap_u, seeker.ml_build_garden_4th(208008), 0, 220, 20, 208008, mask)
        if not (int(u_ex) == ex_f and u_tk == tk_f and u_tc == tc_f and u_dg == dg_f and u_mo):
            su_abl_mm += 1
        su_abl_costs.append(u_tc)
        su_abl_ticks.append(u_tk)
        su_abl_ex.append(u_ex)
    assert pos == len(su), f"su trailing bytes: {pos} != {len(su)}"
    su_mobius = su_abl_costs[3] - su_abl_costs[1] - su_abl_costs[2] + su_abl_costs[0]
    su_ns = time.perf_counter_ns() - t0

    # ── PART 2: Fang + Victy (30 episodes, tick-by-tick lockstep vs Odin fixture) ──
    fv_path = os.path.join(fx_dir, "fang_victy_fixture.bin")
    fv_sha = sha256_file(fv_path)
    with open(fv_path, "rb") as f:
        fv = f.read()
    pos = 0
    assert fv[pos : pos + 8] == b"FVFIX001"
    pos += 8
    (n_fv,) = struct.unpack_from("<I", fv, pos)
    pos += 4
    f_exp_mom = fv[pos : pos + 32].hex()
    pos += 32
    f_exp_cap = fv[pos : pos + 32].hex()
    pos += 32
    assert n_fv == 30 and f_exp_mom == EXP_MOTHER_HEX and f_exp_cap == EXP_CAPSULE_HEX

    # Awaken Fang & Victy directly read-only from fang-of-victory/cold-h-capsule/
    f_ok_l, f_abi, f_mom, f_cap, f_mhex, f_chex, f_rb, f_sc, f_hl = fang.ml2_cold_load(FANG_ORIG_CAPSULE)
    v_ok_l, v_abi, v_mom, v_cap, v_mhex, v_chex, v_rb, v_sc, v_hl = victy.w3_cold_load(FANG_ORIG_CAPSULE)
    assert f_ok_l and v_ok_l and f_mhex == EXP_MOTHER_HEX and f_chex == EXP_CAPSULE_HEX
    assert v_mhex == EXP_MOTHER_HEX and v_chex == EXP_CAPSULE_HEX and f_rb == 0 and f_sc == 0 and f_hl == 0

    mm2 = fang.ml_make_mother()
    c2_esh = fang.ml2_make_base_cap(1, 0x4D4C_0E54_0001)
    for ek in (0, 1, 2):
        fang.ml2_apply_env(c2_esh, ek)
    c2_hse = fang.ml2_make_base_cap(2, 0x4D4C_045E_0002)
    for ek in (2, 1, 0):
        fang.ml2_apply_env(c2_hse, ek)
    c2_vir = fang.ml2_make_base_cap(3, 0x4D4C_7196_0003)
    c2_frz = fang.ml2_make_base_cap(4, 0x4D4C_F202_0004)
    c2_frz.faculty_flags = 0b1010
    c2_kno = fang.ml2_make_base_cap(5, 0x4D4C_B007_0005)
    c2_kno.skill_slots = list(c2_esh.skill_slots)
    c2_kno.skill_cnt = c2_esh.skill_cnt
    c2_kno.faculty_flags = 0b0010
    c2_mac = fang.ml2_make_base_cap(6, 0x4D4C_7AC4_0006)
    c2_mac.bias_packed = c2_esh.bias_packed
    c2_mac.faculty_flags = 0b1101
    c2_esh_d = c2_esh.copy()
    fang.ml2_apply_env(c2_esh_d, 0)
    c2_hse_d = c2_hse.copy()
    fang.ml2_apply_env(c2_hse_d, 0)

    fv_cases = []
    for i, cc in enumerate([c2_esh, c2_hse, c2_vir, c2_frz, c2_kno, c2_mac]):
        fv_cases.append((lambda: fang.hw_build_garden_4th(208008), mm2, cc, victy.Childhood_Capsule_64.from_bytes(cc.to_bytes()), i, 220, False, 208008 + i * 17))
    for p, cc in enumerate([c2_esh_d, c2_hse_d]):
        fv_cases.append((lambda: fang.hw_build_garden_4th(606006), mm2, cc, victy.Childhood_Capsule_64.from_bytes(cc.to_bytes()), p, 220, False, 606006))
    for i, cc in enumerate([c2_esh_d, c2_hse_d, c2_vir]):
        fv_cases.append((lambda: fang.hw_build_flat_cave(606006), mm2, cc, victy.Childhood_Capsule_64.from_bytes(cc.to_bytes()), i, 120, False, 606006))
    for sd in (705501, 705502, 705503, 705504):
        for ci, cc in enumerate([c2_esh, c2_hse, c2_kno, c2_vir]):
            fv_cases.append((lambda s=sd: fang.hw_build_garden_4th(s), mm2, cc, victy.Childhood_Capsule_64.from_bytes(cc.to_bytes()), ci, 220, False, sd + ci + 1))
    for tg in (0, 1):
        fv_cases.append((lambda t=tg: fang.hw_build_cathedral_h3(808008, t == 1), mm2, c2_esh, victy.Childhood_Capsule_64.from_bytes(c2_esh.to_bytes()), 0, 220, True, 808008))
    fv_cases.append((lambda: fang.hw_build_garden_4th(309009), v_mom, c2_esh, v_cap, 0, 220, False, 309009))

    t1 = time.perf_counter_ns()
    f_ep_ok = 0
    v_ep_ok = 0
    fv_tick_tot = 0
    f_tick_mm = 0
    v_tick_mm = 0
    v_calls = [0, 0, 0, 0]
    v_cost = [0, 0, 0, 0]
    v_alerts = 0
    for ei, (mkw, mom_v, cap_f, cap_v, aid, mt, uph, sd) in enumerate(fv_cases):
        ex_f, tk_f, tc_f, dg_f, bp_f, ss_f, sc_f, uniq_f, pit_f, slk_f, ev_f, mlt_f, con_f = struct.unpack_from(
            "<BIQQI4sBHHHHHH", fv, pos
        )
        pos += struct.calcsize("<BIQQI4sBHHHHHH")
        lc_f = struct.unpack_from("<4Q", fv, pos)
        pos += 32
        lb_f = struct.unpack_from("<4Q", fv, pos)
        pos += 32
        (al_f,) = struct.unpack_from("<Q", fv, pos)
        pos += 8

        ef = fang.ml2_seeker_episode(mm2, cap_f, mkw(), aid, mt, 20, uph, sd, record_trace=True)
        v_ex, v_tk, v_tc, v_dg, v_mo, v_oc, v_led, v_tr = run_victy_ep(mom_v, cap_v, mkw(), aid, mt, 20, uph, sd)

        f_match = (
            int(ef.exited) == ex_f and ef.ticks == tk_f and ef.cost == tc_f and ef.etho_digest == dg_f
            and ef.bias_packed == bp_f and bytes(ef.skills) == ss_f and ef.skill_cnt == sc_f
            and ef.uniq == uniq_f and ef.pitons == pit_f and ef.silk == slk_f
            and ef.evictions == ev_f and ef.molts == mlt_f and ef.contested == con_f and ef.mother_ok
        )
        v_match = (
            int(v_ex) == ex_f and v_tk == tk_f and v_tc == tc_f and v_dg == dg_f
            and v_oc.bias_packed == bp_f and bytes(v_oc.skill_slots) == ss_f and v_oc.skill_cnt == sc_f
            and tuple(v_led.calls[:4]) == lc_f and tuple(v_led.cost_billed[:4]) == lb_f and v_led.alerts[2] == al_f and v_mo
        )
        for ti in range(tk_f):
            fx_row = struct.unpack_from("<IHBBHhIQI4sBIBQ", fv, pos)
            pos += struct.calcsize("<IHBBHhIQI4sBIBQ")
            fv_tick_tot += 1
            fr = ef.trace[ti]
            # Fang does not track prev_internal_contra, so mask index 12 from Fang comparison
            f_row = (
                fr.tick, fr.obs_tag, fr.act_code, fr.port, fr.cost_delta, fr.delta_tag,
                fr.obs_key, fr.rng_state, fr.bias_packed, bytes(fr.skill_slots),
                fr.skill_cnt, fr.local_step_hist, fx_row[12], fr.etho_digest,
            )
            if f_row != fx_row:
                f_tick_mm += 1
            if v_tr[ti] != fx_row:
                v_tick_mm += 1
        if f_match:
            f_ep_ok += 1
        if v_match:
            v_ep_ok += 1
        for k in range(4):
            v_calls[k] += v_led.calls[k]
            v_cost[k] += v_led.cost_billed[k]
        v_alerts += v_led.alerts[2]

    fv_abl_costs, fv_abl_ticks, fv_abl_ex, fv_abl_alerts, fv_abl_mm = [], [], [], [], 0
    for sub in range(8):
        ex_f, tk_f, tc_f, al_f, dg_f = struct.unpack_from("<BIQQQ", fv, pos)
        pos += 29
        mask = victy.VICTY_MASK_W0_SPINE
        if sub & 1:
            mask |= victy.VICTY_MASK_W3_CHILD
        if sub & 2:
            mask |= victy.VICTY_MASK_W1_BROOD
        if sub & 4:
            mask |= victy.VICTY_MASK_W2_JESTER
        v_ex, v_tk, v_tc, v_dg, v_mo, _, v_led, _ = run_victy_ep(v_mom, v_cap, fang.hw_build_garden_4th(208008), 0, 220, 20, False, 208008, mask)
        if not (int(v_ex) == ex_f and v_tk == tk_f and v_tc == tc_f and v_led.alerts[2] == al_f and v_dg == dg_f and v_mo):
            fv_abl_mm += 1
        fv_abl_costs.append(v_tc)
        fv_abl_ticks.append(v_tk)
        fv_abl_ex.append(v_ex)
        fv_abl_alerts.append(v_led.alerts[2])
    assert pos == len(fv), f"fv trailing bytes: {pos} != {len(fv)}"
    fv_mobius = fv_abl_costs[3] - fv_abl_costs[1] - fv_abl_costs[2] + fv_abl_costs[0]
    fv_ns = time.perf_counter_ns() - t1

    # ── PART 3: Byte-exact Cold-H v2 (0x00020500) cross-language check + tamper + byte-flip ──
    u_py_cold = os.path.join(cold_dir, "uni_py_cold")
    u_od_cold = os.path.join(cold_dir, "uni_odin_cold")
    v_py_cold = os.path.join(cold_dir, "victy_py_cold")
    v_od_cold = os.path.join(cold_dir, "victy_odin_cold")

    u_cap_w = uni.Childhood_Capsule_64.from_bytes(c_esh.to_bytes())
    u_img_py, u_man_py, u_abi_py, u_dig_py = uni.w3_cold_write(u_py_cold, mm_u, u_cap_w)
    v_img_py, v_man_py, v_abi_py, v_dig_py = victy.w3_cold_write(v_py_cold, v_mom, v_cap)

    u_cold_byte_exact = (
        sha256_file(os.path.join(u_py_cold, "gen_0000.cold_H.bin")) == sha256_file(os.path.join(u_od_cold, "gen_0000.cold_H.bin"))
        and sha256_file(os.path.join(u_py_cold, "MANIFEST.active")) == sha256_file(os.path.join(u_od_cold, "MANIFEST.active"))
    )
    v_cold_byte_exact = (
        sha256_file(os.path.join(v_py_cold, "gen_0000.cold_H.bin")) == sha256_file(os.path.join(v_od_cold, "gen_0000.cold_H.bin"))
        and sha256_file(os.path.join(v_py_cold, "MANIFEST.active")) == sha256_file(os.path.join(v_od_cold, "MANIFEST.active"))
        and sha256_file(os.path.join(v_py_cold, "gen_0000.cold_H.bin")) == sha256_file(os.path.join(FANG_ORIG_CAPSULE, "gen_0000.cold_H.bin"))
        and sha256_file(os.path.join(v_py_cold, "MANIFEST.active")) == sha256_file(os.path.join(FANG_ORIG_CAPSULE, "MANIFEST.active"))
    )
    # Python verifies Odin-written Cold-H images
    u_ver_od = uni.w3_cold_verify(u_od_cold, mm_u, u_cap_w)
    # Tamper check (flip lineage tag)
    bad_cap = u_cap_w.copy()
    bad_cap.lineage_tag ^= 0xDEAD_BEEF
    u_tamper_caught = not uni.w3_cold_verify(u_od_cold, mm_u, bad_cap)[0]
    # Byte-flip refusal in Python
    cor_dir = os.path.join(cold_dir, "victy_py_corrupt")
    if os.path.exists(cor_dir):
        shutil.rmtree(cor_dir)
    shutil.copytree(v_py_cold, cor_dir)
    bp = os.path.join(cor_dir, "gen_0000.cold_H.bin")
    raw = bytearray(open(bp, "rb").read())
    raw[-17] ^= 0x55
    open(bp, "wb").write(raw)
    py_byteflip_refused = False
    try:
        victy.w3_cold_load(cor_dir)
    except ValueError:
        py_byteflip_refused = True

    # Also test Seeker cold write/verify parity
    s_py_cold = os.path.join(cold_dir, "seeker_py_cold")
    seeker.ml_cold_write(s_py_cold, mm_s, c_esh)
    s_cold_byte_exact = sha256_file(os.path.join(s_py_cold, "gen_0000.cold_H.bin")) == sha256_file(os.path.join(u_od_cold, "gen_0000.cold_H.bin"))
    s_ver_ok = seeker.ml_cold_verify(s_py_cold, mm_s)[0]

    # Also test Fang cold write == fang-of-victory capsule byte-for-byte
    f_py_cold = os.path.join(cold_dir, "fang_py_cold")
    fang.ml2_cold_write(f_py_cold, f_mom, f_cap)
    f_cold_byte_exact = sha256_file(os.path.join(f_py_cold, "gen_0000.cold_H.bin")) == sha256_file(os.path.join(FANG_ORIG_CAPSULE, "gen_0000.cold_H.bin"))

    receipt = {
        "schema": "frozen-python-parity-receipt-v1",
        "campaign": "ginger-kitsune-odin-lab-v01",
        "run": "frozen-python-seeker-uni-fang-victy-a001",
        "authority": "proposed",
        "scientific_qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "zero_float": True,
        "ocellus_slots_used": 0,
        "mother_sha256": EXP_MOTHER_HEX,
        "fang_capsule_sha256": EXP_CAPSULE_HEX,
        "fixtures": {
            "seeker_uni_sha256": su_sha,
            "seeker_uni_bytes": len(su),
            "fang_victy_sha256": fv_sha,
            "fang_victy_bytes": len(fv),
        },
        "seeker_a001": {
            "episodes_matched": s_ep_ok,
            "episodes_total": 38,
            "ticks_checked": s_tick_tot,
            "tick_mismatches": s_tick_mm,
            "exact_1to1": s_ep_ok == 38 and s_tick_mm == 0,
        },
        "uni_a001": {
            "episodes_matched": u_ep_ok,
            "episodes_total": 38,
            "ticks_checked": s_tick_tot,
            "tick_mismatches": u_tick_mm,
            "golden_ledger_calls_w0_w3": u_calls,
            "golden_ledger_cost_w0_w3": u_cost,
            "jester_alerts": u_alerts,
            "ablation_costs": su_abl_costs,
            "ablation_ticks": su_abl_ticks,
            "ablation_exited": su_abl_ex,
            "ablation_mismatches": su_abl_mm,
            "mobius_I_w3_w1": su_mobius,
            "exact_1to1": u_ep_ok == 38 and u_tick_mm == 0 and su_abl_mm == 0,
        },
        "fang_of_victory": {
            "capsule_copy_byte_exact": cap_copy_match,
            "episodes_matched": f_ep_ok,
            "episodes_total": 30,
            "ticks_checked": fv_tick_tot,
            "tick_mismatches": f_tick_mm,
            "exact_1to1": cap_copy_match and f_ep_ok == 30 and f_tick_mm == 0,
        },
        "victy_a001": {
            "episodes_matched": v_ep_ok,
            "episodes_total": 30,
            "ticks_checked": fv_tick_tot,
            "tick_mismatches": v_tick_mm,
            "golden_ledger_calls_w0_w3": v_calls,
            "golden_ledger_cost_w0_w3": v_cost,
            "jester_echo_alerts": v_alerts,
            "ablation_costs": fv_abl_costs,
            "ablation_ticks": fv_abl_ticks,
            "ablation_exited": fv_abl_ex,
            "ablation_alerts_w2": fv_abl_alerts,
            "ablation_mismatches": fv_abl_mm,
            "mobius_I_w3_w1": fv_mobius,
            "exact_1to1": v_ep_ok == 30 and v_tick_mm == 0 and fv_abl_mm == 0,
        },
        "cold_h_abi_0x00020500": {
            "seeker_byte_exact_vs_odin": s_cold_byte_exact and s_ver_ok,
            "uni_byte_exact_vs_odin": u_cold_byte_exact and u_ver_od[0],
            "fang_byte_exact_vs_frozen_capsule": f_cold_byte_exact,
            "victy_byte_exact_vs_odin_and_frozen_capsule": v_cold_byte_exact,
            "uni_capsule_sha256": u_dig_py,
            "victy_capsule_sha256": v_dig_py,
            "reopen_payload_bytes": 0,
            "reopen_payload_sha_checks": 0,
            "max_live_handles": 0,
            "tamper_caught": u_tamper_caught,
            "python_byteflip_refused": py_byteflip_refused,
        },
    }
    rec_path = os.path.join(out_dir, "FROZEN-PY-PARITY-RECEIPT.json")
    with open(rec_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(receipt, f, indent=2)
        f.write("\n")

    bench_path = os.path.join(out_dir, "FROZEN-PY-BENCH.csv")
    with open(bench_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("suite,elapsed_ns\n")
        f.write(f"seeker_uni_38eps_plus_abl,{su_ns}\n")
        f.write(f"fang_victy_30eps_plus_abl,{fv_ns}\n")

    all_ok = (
        receipt["seeker_a001"]["exact_1to1"]
        and receipt["uni_a001"]["exact_1to1"]
        and receipt["fang_of_victory"]["exact_1to1"]
        and receipt["victy_a001"]["exact_1to1"]
        and s_cold_byte_exact and s_ver_ok
        and u_cold_byte_exact and u_ver_od[0]
        and f_cold_byte_exact and v_cold_byte_exact
        and u_tamper_caught and py_byteflip_refused
    )
    print(
        f"FROZEN_PY_PARITY ok={all_ok} "
        f"seeker={s_ep_ok}/38(mm={s_tick_mm}/{s_tick_tot}) "
        f"uni={u_ep_ok}/38(mm={u_tick_mm}/{s_tick_tot},abl_mm={su_abl_mm},I={su_mobius}) "
        f"fang={f_ep_ok}/30(mm={f_tick_mm}/{fv_tick_tot}) "
        f"victy={v_ep_ok}/30(mm={v_tick_mm}/{fv_tick_tot},abl_mm={fv_abl_mm},alerts={v_alerts},I={fv_mobius}) "
        f"cold_exact=({s_cold_byte_exact},{u_cold_byte_exact},{f_cold_byte_exact},{v_cold_byte_exact}) "
        f"tamper={u_tamper_caught} byteflip={py_byteflip_refused}"
    )
    return 0 if all_ok else 5


if __name__ == "__main__":
    raise SystemExit(main())
