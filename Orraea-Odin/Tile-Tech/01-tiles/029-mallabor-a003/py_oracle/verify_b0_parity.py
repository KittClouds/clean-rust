# Clean-room Block B0 cross-language parity checker for MALLABOR-a003.
# Imports strictly read-only frozen-python/{seeker, uni, fang, victy} with python -I -B.
# Uses multiprocessing.Pool(16) across all 32,768 episodes and compares
# (exited, ticks, total_cost, bells_alarm, etho_digest) bit-for-bit against Odin ml3_b0.bin.
from __future__ import annotations

import argparse
import hashlib
import json
import multiprocessing as mp
import os
import struct
import sys
import time

REC_FMT = "<BBBBBBHIIIIHHHHHHHHiiQQ"
assert struct.calcsize(REC_FMT) == 64

ML3_SALT_B0 = 0x4D4C_3000_B000_0001
ML3_B0_SEEDS = 1024
MASK64 = 0xFFFF_FFFF_FFFF_FFFF


def _splitmix_next(state: int) -> tuple[int, int]:
    state = (state + 0x9E37_79B9_7F4A_7C15) & MASK64
    z = state
    z = ((z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9) & MASK64
    z = ((z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB) & MASK64
    return (z ^ (z >> 31)) & MASK64, state


def _init_worker(fp_root: str) -> None:
    if fp_root not in sys.path:
        sys.path.insert(0, fp_root)
    global _SEEKER, _UNI, _FANG, _VICTY
    global _MM_ML, _MM_U, _MM_2, _MM_V, _C_ML, _C_2
    import fang as _FANG_M
    import seeker as _SEEKER_M
    import uni as _UNI_M
    import victy as _VICTY_M

    _SEEKER = _SEEKER_M
    _UNI = _UNI_M
    _FANG = _FANG_M
    _VICTY = _VICTY_M

    _MM_ML = _SEEKER.ml_make_mother()
    _MM_U = _UNI.uni_make_mother()
    _MM_2 = _FANG.ml_make_mother()
    _MM_V = _VICTY.victy_bus.bus.Mother_Constitutional_State(
        policy_id=_MM_2.policy_id,
        mother_baseline_th=_MM_2.mother_baseline_th,
        constitutional_salt=_MM_2.constitutional_salt,
        belay_locked=_MM_2.belay_locked,
        belnap_non_cancel=_MM_2.belnap_non_cancel,
        cold_h_integrity=_MM_2.cold_h_integrity,
        mother_immutable=_MM_2.mother_immutable,
        reserved=bytes(_MM_2.reserved),
    )

    _C_ML = _SEEKER.ml_make_base_capsule(1, 0x4D4C_0E54_0001)
    _SEEKER.ml_apply_childhood_env(_C_ML, 0)
    _SEEKER.ml_apply_childhood_env(_C_ML, 1)
    _SEEKER.ml_apply_childhood_env(_C_ML, 2)

    _C_2 = _FANG.ml2_make_base_cap(1, 0x4D4C_0E54_0001)
    _FANG.ml2_apply_env(_C_2, 0)
    _FANG.ml2_apply_env(_C_2, 1)
    _FANG.ml2_apply_env(_C_2, 2)


def _clone_cap_ml(c):
    from seeker.ml_types import Childhood_Capsule_64
    return Childhood_Capsule_64(
        bias_packed=c.bias_packed, skill_slots=bytes(c.skill_slots), skill_cap=c.skill_cap,
        skill_cnt=c.skill_cnt, faculty_flags=c.faculty_flags, incarnation=c.incarnation,
        policy_id=c.policy_id, molts=c.molts, ticks_trained=c.ticks_trained,
        etho_events=c.etho_events, lineage_tag=c.lineage_tag, childhood_seq=c.childhood_seq,
        pad_u32=c.pad_u32, env_history_mask=c.env_history_mask, reserved=bytes(c.reserved),
    )


def _clone_cap_u(c):
    from uni.uni_bus.bus import Childhood_Capsule_64
    return Childhood_Capsule_64(
        bias_packed=c.bias_packed, skill_slots=list(c.skill_slots), skill_cap=c.skill_cap,
        skill_cnt=c.skill_cnt, faculty_flags=c.faculty_flags, incarnation=c.incarnation,
        policy_id=c.policy_id, molts=c.molts, ticks_trained=c.ticks_trained,
        etho_events=c.etho_events, lineage_tag=c.lineage_tag, childhood_seq=c.childhood_seq,
        pad_u32=c.pad_u32, env_history_mask=c.env_history_mask, reserved=bytes(c.reserved),
    )


def _clone_cap_2(c):
    from fang.ml2_types import Childhood_Capsule_64
    return Childhood_Capsule_64(
        bias_packed=c.bias_packed, skill_slots=bytes(c.skill_slots), skill_cap=c.skill_cap,
        skill_cnt=c.skill_cnt, faculty_flags=c.faculty_flags, incarnation=c.incarnation,
        policy_id=c.policy_id, molts=c.molts, ticks_trained=c.ticks_trained,
        etho_events=c.etho_events, lineage_tag=c.lineage_tag, childhood_seq=c.childhood_seq,
        pad_u32=c.pad_u32, env_history_mask=c.env_history_mask, reserved=bytes(c.reserved),
    )


def _clone_cap_v(c):
    from victy.victy_bus.bus import Childhood_Capsule_64
    return Childhood_Capsule_64(
        bias_packed=c.bias_packed, skill_slots=list(c.skill_slots), skill_cap=c.skill_cap,
        skill_cnt=c.skill_cnt, faculty_flags=c.faculty_flags, incarnation=c.incarnation,
        policy_id=c.policy_id, molts=c.molts, ticks_trained=c.ticks_trained,
        etho_events=c.etho_events, lineage_tag=c.lineage_tag, childhood_seq=c.childhood_seq,
        pad_u32=c.pad_u32, env_history_mask=c.env_history_mask, reserved=bytes(c.reserved),
    )


def _run_chunk(task: tuple[int, int]) -> list[tuple[int, int, int, int, int, int, int]]:
    lo, hi = task
    from seeker.ml_embodiment import ml_socket_apply, ml_socket_sense
    from seeker.ml_types import Socket_Cmd
    from uni.uni_bus.bus import Uni_Obs, uni_mix64
    from victy.victy_bus import bus as vb

    out: list[tuple[int, int, int, int, int, int, int]] = []
    for idx in range(lo, hi):
        mask_bits = idx & 7
        tmp = idx >> 3
        seed_id = tmp % ML3_B0_SEEDS
        spider = tmp // ML3_B0_SEEDS

        ep_seed, _ = _splitmix_next((ML3_SALT_B0 ^ seed_id) ^ 0x9E37_79B9_7F4A_7C15)
        world_seed = 208008 + seed_id
        w1_on = (mask_bits & 1) != 0
        w2_on = (mask_bits & 2) != 0
        w3_on = (mask_bits & 4) != 0

        if spider == 0:
            cm = _clone_cap_ml(_C_ML)
            if not w3_on:
                cm.bias_packed = _MM_ML.mother_baseline_th
                cm.skill_slots = b"\x00\x00\x00\x00"
                cm.skill_cnt = 0
                cm.faculty_flags = 0
            elif not w1_on:
                cm.bias_packed = _MM_ML.mother_baseline_th
            w = _SEEKER.ml_build_garden_4th(world_seed)
            so, _ = _SEEKER.ml_run_episode(_MM_ML, cm, w, 0, 220, 20, ep_seed)
            out.append((idx, 1 if so.exited else 0, so.ticks, so.total_cost & 0xFFFF_FFFF, 0, so.etho_digest & MASK64, 1 if so.mother_ok else 0))

        elif spider == 1:
            am = _UNI.UNI_MASK_W0_SPINE
            if w1_on:
                am |= _UNI.UNI_MASK_W1_BROOD
            if w2_on:
                am |= _UNI.UNI_MASK_W2_JESTER
            if w3_on:
                am |= _UNI.UNI_MASK_W3_CHILD
            cu = _clone_cap_u(_C_ML)
            w = _SEEKER.ml_build_garden_4th(world_seed)
            org = _UNI.uni_init(_MM_U, cu, 20, ep_seed, am)
            cell = w.start_cell
            w.actor_pos[0] = cell
            w.actor_active[0] = True
            lc = 0
            ld = 0
            rb = False
            cont = False
            dig = 0xCBF2_9CE4_8422_2325
            exited = 0
            ticks = 0
            for t in range(220):
                o = ml_socket_sense(w, cell, 0, t, lc, ld, rb)
                ou = Uni_Obs(
                    obs_tag=o.obs_tag, n_ports=o.n_ports, admissible_mask=o.admissible_mask,
                    last_step_cost=o.last_step_cost, last_delta_tag=o.last_delta_tag,
                    is_exit_here=o.is_exit_here, is_exit_open=o.is_exit_open, is_unrewarded=o.is_unrewarded,
                    has_silk_mark=o.has_silk_mark, has_piton=o.has_piton, other_actor_cnt=o.other_actor_cnt,
                    corridor_vib=o.corridor_vib, port_costs=list(o.port_costs), port_silk=list(o.port_silk),
                    port_piton=list(o.port_piton), port_obs_hint=list(o.port_obs_hint),
                    env_tick_phase=o.env_tick_phase, rev_blocked=o.rev_blocked,
                )
                cmd_u = _UNI.uni_step(org, t, ou, cont)
                cell, act, cd, dt, ex, r_b, c_h = ml_socket_apply(w, cell, 0, t, Socket_Cmd(cmd_u.kind, cmd_u.port))
                org.total_cost = (org.total_cost + cd) & MASK64
                lc, ld, rb, cont = cd, dt, r_b, c_h
                fl = (
                    (1 if o.is_exit_open else 0)
                    | (2 if o.has_silk_mark > 0 else 0)
                    | (4 if o.has_piton else 0)
                    | (8 if c_h else 0)
                    | (16 if o.other_actor_cnt > 0 else 0)
                )
                dig = uni_mix64(dig, t | (act << 32) | (o.obs_tag << 40))
                dig = uni_mix64(dig, (dt & 0xFFFF) | (cd << 16) | (fl << 32))
                ticks = t + 1
                if ex:
                    exited = 1
                    break
            w.actor_active[0] = False
            mok = 1 if _UNI.uni_verify_mother(org) else 0
            out.append((idx, exited, ticks, org.total_cost & 0xFFFF_FFFF, org.ledger.alerts[2] & 0xFFFF, dig & MASK64, mok))

        elif spider == 2:
            c2 = _clone_cap_2(_C_2)
            if not w3_on:
                c2.bias_packed = _MM_2.mother_baseline_th
                c2.skill_slots = b"\x00\x00\x00\x00"
                c2.skill_cnt = 0
                c2.faculty_flags = 0
            elif not w1_on:
                c2.bias_packed = _MM_2.mother_baseline_th
            w = _FANG.hw_build_garden_4th(world_seed)
            eo = _FANG.ml2_seeker_episode(_MM_2, c2, w, 0, 220, 20, False, ep_seed)
            out.append((idx, 1 if eo.exited else 0, eo.ticks, eo.cost & 0xFFFF_FFFF, 0, eo.etho_digest & MASK64, 1 if eo.mother_ok else 0))

        else:
            am = _VICTY.VICTY_MASK_W0_SPINE
            if w1_on:
                am |= _VICTY.VICTY_MASK_W1_BROOD
            if w2_on:
                am |= _VICTY.VICTY_MASK_W2_JESTER
            if w3_on:
                am |= _VICTY.VICTY_MASK_W3_CHILD
            cv = _clone_cap_v(_C_2)
            w = _FANG.hw_build_garden_4th(world_seed)
            org = _VICTY.victy_init(_MM_V, cv, 20, False, ep_seed, am)
            cell = w.start_cell
            lc = 0
            ld = 0
            rb = False
            cont = False
            dig = 0xCBF2_9CE4_8422_2325
            exited = 0
            ticks = 0
            for t in range(220):
                w.visits[cell] += 1
                obs = vb.Victy_Obs(
                    obs_tag=w.obs_tags[cell], n_ports=w.deg[cell], last_cost=lc, last_delta=ld,
                    is_exit=(cell == w.exit_cell), has_silk=w.silk_marks[cell], has_piton=w.pitons[cell],
                    rev_blocked=rb, use_tags=w.use_tags, actor_id=0,
                )
                for p in range(w.deg[cell]):
                    e = w.edges[cell][p]
                    if not e.blocked:
                        obs.adm_mask |= 1 << p
                    obs.port_costs[p] = e.cost_fwd
                    obs.port_silk[p] = w.edge_silk[cell][p]
                    obs.port_piton[p] = w.pitons[e.to]
                    obs.port_pit_own[p] = w.piton_owner[e.to]
                    obs.port_obs[p] = w.obs_tags[e.to]
                cmd = _VICTY.victy_step(org, t, obs, cont)
                act_code = cmd.kind
                cd = 1
                dt = 0
                r_b = False
                c_h = False
                if cmd.kind == vb.ACT_EXIT:
                    exited = 1
                    act_code = 9
                    cd = 1
                elif cmd.kind == vb.ACT_PITON_DROP:
                    w.pitons[cell] = True
                    if w.use_tags:
                        w.piton_owner[cell] = 0
                    act_code = 6
                    cd = 2
                elif cmd.kind == vb.ACT_SILK_MARK:
                    if w.silk_marks[cell] < 250:
                        w.silk_marks[cell] += 1
                    act_code = 5
                    cd = 1
                elif cmd.kind == vb.ACT_STILLNESS:
                    act_code = 2
                    cd = 1
                    r_b = True
                    c_h = True
                else:
                    e = w.edges[cell][cmd.port]
                    if w.edge_silk[cell][cmd.port] < 250:
                        w.edge_silk[cell][cmd.port] += 1
                    cd = e.cost_fwd
                    dt = e.delta_mrad
                    cell = e.to
                    act_code = 0
                org.total_cost = (org.total_cost + cd) & MASK64
                lc, ld, rb, cont = cd, dt, r_b, c_h
                dig = vb.victy_mix64(dig, t | (act_code << 32) | (obs.obs_tag << 40))
                dig = vb.victy_mix64(dig, (dt & 0xFFFF) | (cd << 16))
                ticks = t + 1
                if exited:
                    break
            mok = 1 if _VICTY.victy_verify_mother(org) else 0
            out.append((idx, exited, ticks, org.total_cost & 0xFFFF_FFFF, org.ledger.alerts[2] & 0xFFFF, dig & MASK64, mok))
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--frozen-py-root", required=True)
    ap.add_argument("--odin-bin", required=True)
    ap.add_argument("--out-json", required=True)
    ap.add_argument("--workers", type=int, default=16)
    args = ap.parse_args()

    t0 = time.perf_counter()
    raw = open(args.odin_bin, "rb").read()
    n_recs = len(raw) // 64
    assert len(raw) == 32768 * 64, f"Expected 32768 records, got {n_recs} ({len(raw)} bytes)"
    odin_sha = hashlib.sha256(raw).hexdigest()

    chunks = []
    step = 512
    for lo in range(0, n_recs, step):
        chunks.append((lo, min(n_recs, lo + step)))

    mismatches = 0
    mother_bad = 0
    per_spider_mm = [0, 0, 0, 0]
    first_mm = None

    with mp.Pool(processes=args.workers, initializer=_init_worker, initargs=(args.frozen_py_root,)) as pool:
        for res in pool.imap_unordered(_run_chunk, chunks):
            for idx, ex, tk, tc, ba, dg, mok in res:
                o = struct.unpack_from(REC_FMT, raw, idx * 64)
                o_ex, o_fl, o_tk, o_tc, o_ba, o_dg = o[5], o[6], o[9], o[10], o[14], o[21]
                if mok != 1 or (o_fl & 1) != 1:
                    mother_bad += 1
                if (ex, tk, tc, ba, dg) != (o_ex, o_tk, o_tc, o_ba, o_dg):
                    mismatches += 1
                    per_spider_mm[idx // (ML3_B0_SEEDS * 8)] += 1
                    if first_mm is None:
                        first_mm = {
                            "idx": idx,
                            "spider": idx // (ML3_B0_SEEDS * 8),
                            "py": [ex, tk, tc, ba, f"{dg:016x}"],
                            "odin": [o_ex, o_tk, o_tc, o_ba, f"{o_dg:016x}"],
                        }

    elapsed_ms = int((time.perf_counter() - t0) * 1000)
    report = {
        "schema": "ml3-b0-py-odin-parity-v1",
        "workers": args.workers,
        "total_episodes": n_recs,
        "odin_bin_sha256": odin_sha,
        "mismatches": mismatches,
        "per_spider_mismatches": {
            "Seeker": per_spider_mm[0],
            "Uni": per_spider_mm[1],
            "Fang": per_spider_mm[2],
            "Victy": per_spider_mm[3],
        },
        "mother_bad": mother_bad,
        "elapsed_ms": elapsed_ms,
        "first_mismatch": first_mm,
        "pass": (mismatches == 0 and mother_bad == 0),
    }
    os.makedirs(os.path.dirname(args.out_json), exist_ok=True)
    with open(args.out_json, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2)
    print(f"B0_PY_ODIN_PARITY mismatches={mismatches}/{n_recs} per_spider={per_spider_mm} mother_bad={mother_bad} elapsed_ms={elapsed_ms}")
    return 0 if (mismatches == 0 and mother_bad == 0) else 1


if __name__ == "__main__":
    raise SystemExit(main())
