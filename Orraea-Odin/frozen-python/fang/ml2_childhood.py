# Frozen pure-Python mirror of Orraea-Odin/fang-of-victory/seeker-a002/ml2_childhood.odin (Fang of Victory).
# Zero floats, exact a002 H_World + ml2_seeker_episode + Cold-H ABI 0x00020500 loader/writer.
from __future__ import annotations

from dataclasses import dataclass, field

from .cold_h import read_and_verify_cold_pair, write_cold_pair
from .ml2_types import (
    ML2_A001_GARDEN_SEED,
    ML2_MAX_CELLS,
    ML2_MAX_DEG,
    ML2_MAX_MEM,
    ML2_MOTHER_POLICY_ID,
    ML_Rng,
    SKILL_FLAT_SHORTCUT,
    SKILL_LOOP_CLOSURE,
    SKILL_SPINE_COMPRESS,
    SKILL_WARDROBE_NORM,
    Childhood_Capsule_64,
    Mother_Constitutional_State,
    Seeker_Core_State,
    Seeker_Mem_Slot,
    U32_MASK,
    U64_MASK,
    i16,
    i32,
    iabs32,
    ml_capsule_digest,
    ml_get_knob,
    ml_has_skill,
    ml_mix64,
    ml_mother_sha256,
    ml_pack_bias,
    ml_push_skill,
    ml_rng_init,
    ml_rng_range,
    ml_set_knob,
    trunc_div,
)


@dataclass
class H_Edge:
    to: int = 0
    cost_fwd: int = 0
    cost_rev: int = 0
    delta_mrad: int = 0
    rev_port: int = 0
    blocked: bool = False
    vib_base: int = 0
    is_opt: bool = False


@dataclass
class H_World:
    habitat_id: int = 0
    n_cells: int = 0
    start_cell: int = 0
    exit_cell: int = 0
    obs_tags: list[int] = field(default_factory=lambda: [0] * ML2_MAX_CELLS)
    flags: list[int] = field(default_factory=lambda: [0] * ML2_MAX_CELLS)
    deg: list[int] = field(default_factory=lambda: [0] * ML2_MAX_CELLS)
    edges: list[list[H_Edge]] = field(
        default_factory=lambda: [[H_Edge() for _ in range(ML2_MAX_DEG)] for _ in range(ML2_MAX_CELLS)]
    )
    silk_marks: list[int] = field(default_factory=lambda: [0] * ML2_MAX_CELLS)
    pitons: list[bool] = field(default_factory=lambda: [False] * ML2_MAX_CELLS)
    piton_owner: list[int] = field(default_factory=lambda: [0] * ML2_MAX_CELLS)
    piton_nonce: list[int] = field(default_factory=lambda: [0] * ML2_MAX_CELLS)
    use_tags: bool = False
    edge_silk: list[list[int]] = field(default_factory=lambda: [[0] * ML2_MAX_DEG for _ in range(ML2_MAX_CELLS)])
    actor_pos: list[int] = field(default_factory=lambda: [0] * 8)
    actor_active: list[bool] = field(default_factory=lambda: [False] * 8)
    visits: list[int] = field(default_factory=lambda: [0] * ML2_MAX_CELLS)
    cut_all_hub: int = 0
    cut_after_vis: int = 0
    did_hub_cut: bool = False
    rng: ML_Rng = field(default_factory=ML_Rng)


def _hw_add_edge(w: H_World, u: int, v: int, cf: int, cr: int, dm: int, vib: int = 0, opt: bool = False) -> None:
    if w.deg[u] >= ML2_MAX_DEG or w.deg[v] >= ML2_MAX_DEG:
        return
    for i in range(w.deg[u]):
        if w.edges[u][i].to == v:
            return
    pu = w.deg[u]
    pv = w.deg[v]
    dm16 = i16(dm)
    w.edges[u][pu] = H_Edge(to=v, cost_fwd=cf, cost_rev=cr, delta_mrad=dm16, rev_port=pv, vib_base=vib, is_opt=opt)
    w.edges[v][pv] = H_Edge(to=u, cost_fwd=cr, cost_rev=cf, delta_mrad=i16(-dm16), rev_port=pu, vib_base=vib, is_opt=opt)
    w.deg[u] += 1
    w.deg[v] += 1


def hw_build_garden_4th(seed: int) -> H_World:
    w = H_World(habitat_id=8, n_cells=64, rng=ml_rng_init(seed))
    for i in range(64):
        w.obs_tags[i] = 100 + (i % 13) * 7 + (i // 13) * 3
    w.flags[0] |= 1 << 5
    n_nodes = 1
    frontier = [0] * 64
    f_lo = 0
    f_hi = 1
    for d in range(3):
        nh = f_hi
        for fi in range(f_lo, f_hi):
            u = frontier[fi]
            for _ in range(3):
                v = n_nodes
                n_nodes += 1
                _hw_add_edge(w, u, v, 2, 4, i16(-210 + d * 80))
                frontier[nh] = v
                nh += 1
        f_lo = f_hi
        f_hi = nh
    for i in range(4, 13):
        _hw_add_edge(w, i, 4 + ((i - 3) % 9), 2, 3, 270)
    for i in range(40, 47):
        w.obs_tags[i] = 555
        _hw_add_edge(w, i, i + 1, 2, 3, 180 if i % 2 == 0 else -140)
    _hw_add_edge(w, 16, 40, 2, 3, 220)
    _hw_add_edge(w, 25, 42, 2, 4, -220)
    _hw_add_edge(w, 34, 44, 2, 4, 310)
    w.start_cell = 0
    w.exit_cell = 47
    w.flags[47] |= 1
    return w


def hw_build_cathedral_h3(seed: int, tagged: bool) -> H_World:
    w = H_World(habitat_id=4, n_cells=121, rng=ml_rng_init(seed), use_tags=tagged)
    for i in range(121):
        w.obs_tags[i] = 100 + (i % 13) * 7 + (i // 13) * 3
        w.piton_owner[i] = -1
    n_nodes = 1
    depth = [0] * 128
    frontier = [0] * 128
    f_lo = 0
    f_hi = 1
    for d in range(4):
        nh = f_hi
        for fi in range(f_lo, f_hi):
            u = frontier[fi]
            for _ in range(3):
                v = n_nodes
                n_nodes += 1
                depth[v] = d + 1
                _hw_add_edge(w, u, v, 2, 3, i16(-160 - d * 45))
                frontier[nh] = v
                nh += 1
        f_lo = f_hi
        f_hi = nh
    d23 = [u for u in range(n_nodes) if depth[u] in (2, 3)]
    d4 = [u for u in range(n_nodes) if depth[u] == 4]
    for _ in range(12):
        iu = ml_rng_range(w.rng, len(d23))
        iv = ml_rng_range(w.rng, len(d23) - 1)
        if iv >= iu:
            iv += 1
        _hw_add_edge(w, d23[iu], d23[iv], 2, 2, -280)
    ex = d4[ml_rng_range(w.rng, len(d4))]
    w.start_cell = 0
    w.exit_cell = ex
    w.flags[ex] |= 1
    return w


def hw_build_flat_cave(seed: int) -> H_World:
    w = H_World(habitat_id=9, n_cells=16, rng=ml_rng_init(seed))
    for i in range(16):
        w.obs_tags[i] = 100 + (i % 13) * 7 + (i // 13) * 3
        w.piton_owner[i] = -1
    for r in range(4):
        for c in range(4):
            u = r * 4 + c
            if c + 1 < 4:
                _hw_add_edge(w, u, u + 1, 1, 2, 0)
            if r + 1 < 4:
                _hw_add_edge(w, u, u + 4, 1, 3, 0)
    w.start_cell = 0
    w.exit_cell = 15
    w.flags[15] |= 1
    return w


def hw_build_twin_corridor(L: int, seed: int) -> H_World:
    n = 2 * L + 2
    w = H_World(habitat_id=10, n_cells=n, rng=ml_rng_init(seed))
    w.obs_tags[0] = 100
    for i in range(1, L + 1):
        w.obs_tags[i] = 333
        w.obs_tags[L + i] = 333
    w.obs_tags[n - 1] = 199
    exit_right = ml_rng_range(w.rng, 2) == 1
    _hw_add_edge(w, 0, 1, 1, 1, 0)
    _hw_add_edge(w, 0, L + 1, 1, 1, 0)
    for i in range(1, L):
        _hw_add_edge(w, i, i + 1, 1, 1, 0)
        _hw_add_edge(w, L + i, L + i + 1, 1, 1, 0)
    ex = 2 * L if exit_right else L
    w.exit_cell = ex
    w.flags[ex] |= 1
    return w


@dataclass
class ML2_Tick_Trace:
    tick: int
    obs_tag: int
    act_code: int
    port: int
    cost_delta: int
    delta_tag: int
    obs_key: int
    rng_state: int
    bias_packed: int
    skill_slots: list[int]
    skill_cnt: int
    local_step_hist: int
    etho_digest: int


@dataclass
class ML2_Ep:
    exited: bool
    censored: bool
    ticks: int
    cost: int
    uniq: int
    pitons: int
    silk: int
    evictions: int
    molts: int
    contested: int
    mother_ok: bool
    bias_packed: int
    skills: list[int]
    skill_cnt: int
    etho_digest: int
    trace: list[ML2_Tick_Trace] = field(default_factory=list)


def ml2_make_base_cap(seq: int, tag: int) -> Childhood_Capsule_64:
    return Childhood_Capsule_64(
        bias_packed=ml_pack_bias([1, 1, 1, 1, 1, 1, 1, 1]),
        skill_cap=2,
        skill_cnt=0,
        faculty_flags=0b1111,
        incarnation=1,
        policy_id=ML2_MOTHER_POLICY_ID,
        lineage_tag=tag & U64_MASK,
        childhood_seq=seq,
    )


def ml2_apply_env(cap: Childhood_Capsule_64, env_kind: int) -> None:
    if (cap.faculty_flags & 1) == 0:
        return
    b = cap.bias_packed
    if env_kind == 0:
        k4 = ml_get_knob(b, 4)
        if k4 > 0:
            b = ml_set_knob(b, 4, k4 - 1)
        k2 = ml_get_knob(b, 2)
        if k2 < 3:
            b = ml_set_knob(b, 2, k2 + 1)
        ml_push_skill(cap, SKILL_FLAT_SHORTCUT)
        cap.env_history_mask = ((cap.env_history_mask << 4) | 1) & U64_MASK
    elif env_kind == 1:
        k4 = min(3, ml_get_knob(b, 4) + 2)
        b = ml_set_knob(b, 4, k4)
        k5 = min(3, ml_get_knob(b, 5) + 1)
        b = ml_set_knob(b, 5, k5)
        ml_push_skill(cap, SKILL_LOOP_CLOSURE)
        cap.env_history_mask = ((cap.env_history_mask << 4) | 2) & U64_MASK
    elif env_kind == 2:
        k2 = ml_get_knob(b, 2)
        b = ml_set_knob(b, 2, k2 - 2 if k2 >= 2 else 0)
        k6 = min(3, ml_get_knob(b, 6) + 2)
        b = ml_set_knob(b, 6, k6)
        ml_push_skill(cap, SKILL_SPINE_COMPRESS)
        cap.env_history_mask = ((cap.env_history_mask << 4) | 3) & U64_MASK
    cap.bias_packed = b


def ml2_seeker_episode(
    mother: Mother_Constitutional_State,
    cap: Childhood_Capsule_64,
    w: H_World,
    actor_id: int,
    max_ticks: int,
    mem_cap: int,
    use_path_hist: bool,
    seed: int,
    record_trace: bool = False,
) -> ML2_Ep:
    st = Seeker_Core_State()
    st.mother = mother.copy()
    st.mother_sha_pre = ml_mother_sha256(st.mother)
    st.capsule = cap.copy()
    st.mem_cap = mem_cap if mem_cap <= ML2_MAX_MEM else ML2_MAX_MEM
    st.spine_cap = 64
    st.use_path_hist = use_path_hist
    st.rng_state = (seed ^ 0xA11A_B021_2026_0001) & U64_MASK

    cell = w.start_cell
    seen = [False] * ML2_MAX_CELLS
    seen[cell] = True
    uniq = 1
    last_cost = 0
    last_delta = 0
    rev_blk = False
    last_cont = False
    dig = 0xCBF2_9CE4_8422_2325
    exited = False
    trace: list[ML2_Tick_Trace] = []

    for t in range(max_ticks):
        st.ticks = t
        obs_tag = w.obs_tags[cell]
        n_ports = w.deg[cell]
        is_exit = cell == w.exit_cell
        w.visits[cell] += 1

        if w.cut_after_vis > 0 and (not w.did_hub_cut) and cell == w.cut_all_hub and w.visits[cell] >= w.cut_after_vis:
            w.did_hub_cut = True
            for p in range(w.deg[cell]):
                w.edges[cell][p].blocked = True
                to = w.edges[cell][p].to
                rp = w.edges[cell][p].rev_port
                w.edges[to][rp].blocked = True

        h = (obs_tag * 0x9E37_79B9_7F4A_7C15) & U64_MASK
        h = ml_mix64(h, n_ports)
        if (not ml_has_skill(st.capsule, SKILL_WARDROBE_NORM)) and (st.capsule.faculty_flags & (1 << 3)) == 0:
            h = ml_mix64(h, trunc_div(last_delta, 90) & U64_MASK)
        if st.use_path_hist:
            h = ml_mix64(h, st.local_step_hist)
        key = h & U32_MASK

        mi = -1
        for i in range(st.mem_used):
            if (st.mem_slots[i].status_flags & 1) != 0 and st.mem_slots[i].obs_key == key:
                mi = i
                break
        if mi >= 0:
            if st.mem_slots[mi].visit_cnt < 65000:
                st.mem_slots[mi].visit_cnt += 1
            if last_cont or (st.mem_slots[mi].est_delta != 0 and iabs32(i32(i16(last_delta - st.mem_slots[mi].est_delta))) > 160):
                st.mem_slots[mi].status_flags |= 2
                st.contested_events += 1
            st.mem_slots[mi].est_delta = i16(last_delta)
            st.mem_slots[mi].est_cost = last_cost
        else:
            if st.mem_used < st.mem_cap:
                mi = st.mem_used
                st.mem_used += 1
            else:
                mi = 0
                bv = 65535
                for i in range(st.mem_used):
                    if (st.mem_slots[i].status_flags & 8) != 0:
                        continue
                    if st.mem_slots[i].visit_cnt < bv:
                        bv = st.mem_slots[i].visit_cnt
                        mi = i
                st.evictions += 1
            st.mem_slots[mi] = Seeker_Mem_Slot(obs_key=key, visit_cnt=1, status_flags=1, est_delta=i16(last_delta), est_cost=last_cost)

        k0 = ml_get_knob(st.capsule.bias_packed, 0)
        k2 = ml_get_knob(st.capsule.bias_packed, 2)
        k4 = ml_get_knob(st.capsule.bias_packed, 4)
        k6 = ml_get_knob(st.capsule.bias_packed, 6)
        has_learn = (st.capsule.faculty_flags & 1) != 0
        has_spine = ml_has_skill(st.capsule, SKILL_SPINE_COMPRESS) or k6 >= 2 or k2 == 0

        act_code = 0
        port_out = 0
        cd = 1
        dt = 0
        rb = False
        cont = False
        if is_exit:
            exited = True
            act_code = 9
            cd = 1
        elif st.mem_slots[mi].visit_cnt == 2 and has_spine and (not w.pitons[cell]) and st.piton_drops < 16:
            st.mem_slots[mi].status_flags |= 8
            st.piton_drops += 1
            w.pitons[cell] = True
            if w.use_tags:
                w.piton_owner[cell] = actor_id
            if has_learn and st.piton_drops == 2:
                ml_push_skill(st.capsule, SKILL_SPINE_COMPRESS)
            act_code = 6
            cd = 2
        elif st.mem_slots[mi].visit_cnt == 1 and w.silk_marks[cell] == 0 and k2 >= 1 and st.silk_drops < 12 and (t % 5 == 0):
            st.silk_drops += 1
            if w.silk_marks[cell] < 250:
                w.silk_marks[cell] += 1
            act_code = 5
            cd = 1
        else:
            if rev_blk and st.spine_len > 0:
                st.spine_len -= 1
                st.molts += 1
                if has_learn:
                    st.capsule.molts += 1
            rng = ML_Rng(state=st.rng_state)
            best_p = -1
            best_sc = -1_000_000
            for p in range(n_ports):
                e = w.edges[cell][p]
                if e.blocked:
                    continue
                sc = 100
                sc -= st.mem_slots[mi].port_tries[p % 4] * 45
                sc -= w.edge_silk[cell][p] * (18 if has_spine else 8)
                if w.pitons[e.to]:
                    pit_match = (not w.use_tags) or (w.piton_owner[e.to] == actor_id)
                    if pit_match:
                        sc += -35 if has_spine else 5
                sc -= e.cost_fwd * (3 + k0 * 2)
                if k4 >= 2 and w.obs_tags[e.to] != obs_tag:
                    sc += 10
                sc += ml_rng_range(rng, 17)
                if sc > best_sc:
                    best_sc = sc
                    best_p = p
            st.rng_state = rng.state
            if best_p < 0:
                st.stillness_ticks += 1
                act_code = 2
                cd = 1
                rb = True
                cont = True
            else:
                bp = best_p
                port_out = bp
                if st.mem_slots[mi].port_tries[bp % 4] < 250:
                    st.mem_slots[mi].port_tries[bp % 4] += 1
                e = w.edges[cell][bp]
                if w.edge_silk[cell][bp] < 250:
                    w.edge_silk[cell][bp] += 1
                cd = e.cost_fwd
                dt = e.delta_mrad
                cell = e.to
                if not seen[cell]:
                    seen[cell] = True
                    uniq += 1
                st.local_step_hist = (st.local_step_hist * 7 + (bp + 1)) & 0xFFFF
                act_code = 0

        st.total_cost = (st.total_cost + cd) & U64_MASK
        last_cost = cd
        last_delta = dt
        rev_blk = rb
        last_cont = cont
        dig = ml_mix64(dig, t | (act_code << 32) | (obs_tag << 40))
        dig = ml_mix64(dig, (dt & 0xFFFF) | (cd << 16))
        if record_trace:
            trace.append(
                ML2_Tick_Trace(
                    tick=t,
                    obs_tag=obs_tag,
                    act_code=act_code,
                    port=port_out,
                    cost_delta=cd,
                    delta_tag=dt,
                    obs_key=key,
                    rng_state=st.rng_state,
                    bias_packed=st.capsule.bias_packed,
                    skill_slots=list(st.capsule.skill_slots),
                    skill_cnt=st.capsule.skill_cnt,
                    local_step_hist=st.local_step_hist,
                    etho_digest=dig,
                )
            )
        st.ticks = t + 1
        if exited:
            break

    st.mother_sha_post = ml_mother_sha256(st.mother)
    return ML2_Ep(
        exited=exited,
        censored=not exited,
        ticks=st.ticks,
        cost=st.total_cost,
        uniq=uniq,
        pitons=st.piton_drops,
        silk=st.silk_drops,
        evictions=st.evictions,
        molts=st.molts,
        contested=st.contested_events,
        mother_ok=(st.mother_sha_pre == st.mother_sha_post),
        bias_packed=st.capsule.bias_packed,
        skills=list(st.capsule.skill_slots),
        skill_cnt=st.capsule.skill_cnt,
        etho_digest=dig,
        trace=trace,
    )


def ml2_cold_write(directory: str, mother: Mother_Constitutional_State, cap: Childhood_Capsule_64) -> tuple[bytes, bytes, int, str]:
    built, man, abi = write_cold_pair(directory, cap.to_bytes(), mother.to_bytes())
    return built, man, abi, ml_capsule_digest(cap).hex()


def ml2_cold_load(directory: str) -> tuple[bool, int, Mother_Constitutional_State, Childhood_Capsule_64, str, str, int, int, int]:
    lr = read_and_verify_cold_pair(directory)
    mm = Mother_Constitutional_State.from_bytes(lr.mother_raw64)
    cc = Childhood_Capsule_64.from_bytes(lr.capsule_raw64)
    ok = lr.ok and cc.policy_id == ML2_MOTHER_POLICY_ID
    return (
        ok,
        lr.envelope_abi,
        mm,
        cc,
        ml_mother_sha256(mm).hex(),
        ml_capsule_digest(cc).hex(),
        lr.reopen_payload_bytes,
        lr.reopen_payload_sha_checks,
        lr.max_live_handles,
    )
