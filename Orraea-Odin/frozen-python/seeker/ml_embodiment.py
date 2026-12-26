# Frozen pure-Python mirror of Orraea-Odin/mallabor/src/ml_embodiment.odin.
# Strict Scientist-vs-Creature Wall: zero coordinates/geom/frame/node_id exposed to Seeker.
from __future__ import annotations

from .ml_types import (
    ACT_BACKTRACK,
    ACT_EXIT,
    ACT_LOOP_PROBE,
    ACT_MOVE,
    ACT_PITON_DROP,
    ACT_SILK_MARK,
    ACT_SPUR_PROBE,
    ACT_STILLNESS,
    CMD_BACKTRACK,
    CMD_DROP_PITON,
    CMD_DROP_SILK,
    CMD_ENTER_EXIT,
    CMD_LOOP_PROBE,
    CMD_MOVE_PORT,
    CMD_SPUR_PROBE,
    CMD_WAIT_STILL,
    Socket_Cmd,
    Socket_Obs,
    i16,
    ml_rng_range,
)
from .ml_world import Habitat_Edge, Habitat_World, R7_C3_NOISY_TV, VIB_MIDLIFE_FLIPPED, VIB_NONE


def ml_is_exit_open(w: Habitat_World, tick: int) -> bool:
    if w.sleep_period == 0:
        return True
    return (tick % w.sleep_period) < w.sleep_open_t


def ml_corridor_vib_at(w: Habitat_World, e: Habitat_Edge, tick: int) -> int:
    if w.vib_mode == VIB_NONE:
        return 0
    if w.vib_mode == VIB_MIDLIFE_FLIPPED and tick >= 20:
        return e.vib_base ^ 3
    return e.vib_base


def ml_socket_sense(
    w: Habitat_World,
    cell: int,
    actor_id: int,
    tick: int,
    last_cost: int,
    last_delta: int,
    rev_blocked: bool,
) -> Socket_Obs:
    c = w.cells[cell]
    obs = Socket_Obs(
        obs_tag=c.obs_tag,
        n_ports=w.deg[cell],
        last_step_cost=last_cost,
        last_delta_tag=i16(last_delta),
        is_exit_here=(cell == w.exit_cell),
        is_exit_open=ml_is_exit_open(w, tick),
        is_unrewarded=(c.flags & (1 << 1)) != 0,
        has_silk_mark=w.silk_marks[cell],
        has_piton=w.pitons[cell],
        env_tick_phase=(tick % max(1, w.sleep_period if w.sleep_period > 0 else 16)) & 0xFF,
        rev_blocked=rev_blocked,
    )
    others = 0
    for a in range(8):
        if a != actor_id and w.actor_active[a] and w.actor_pos[a] == cell:
            others += 1
    obs.other_actor_cnt = others
    for p in range(w.deg[cell]):
        e = w.edges[cell][p]
        if not e.blocked:
            obs.admissible_mask |= 1 << p
        cf = e.cost_fwd
        if w.drift_tick > 0 and tick >= w.drift_tick:
            cf = (cf + 2) & 0xFFFF
        obs.port_costs[p] = cf
        obs.port_silk[p] = w.edge_silk[cell][p]
        obs.port_piton[p] = w.pitons[e.to]
        obs.port_obs_hint[p] = w.cells[e.to].obs_tag
        if p == 0:
            obs.corridor_vib = ml_corridor_vib_at(w, e, tick)
    return obs


def ml_socket_apply(
    w: Habitat_World,
    cell: int,
    actor_id: int,
    tick: int,
    cmd: Socket_Cmd,
) -> tuple[int, int, int, int, bool, bool, bool]:
    # Returns (new_cell, action_logged, cost_delta, delta_tag, exited, rev_blocked, contested_edge)
    if w.cut_tick > 0 and tick == w.cut_tick:
        cu = w.cut_u
        cp = w.cut_p
        if cu < w.n_cells and cp < w.deg[cu]:
            w.edges[cu][cp].blocked = True
            to = w.edges[cu][cp].to
            rp = w.edges[cu][cp].rev_port
            if to < w.n_cells and rp < w.deg[to]:
                w.edges[to][rp].blocked = True

    cur = cell
    kind = cmd.kind
    if kind == CMD_ENTER_EXIT:
        if cur == w.exit_cell and ml_is_exit_open(w, tick):
            return cur, ACT_EXIT, 1, 0, True, False, False
        return cur, ACT_STILLNESS, 1, 0, False, True, False
    if kind == CMD_WAIT_STILL:
        return cur, ACT_STILLNESS, 1, 0, False, False, False
    if kind == CMD_DROP_SILK:
        if w.silk_marks[cur] < 250:
            w.silk_marks[cur] += 1
        return cur, ACT_SILK_MARK, 1, 0, False, False, False
    if kind == CMD_DROP_PITON:
        w.pitons[cur] = True
        return cur, ACT_PITON_DROP, 2, 0, False, False, False
    if kind == CMD_SPUR_PROBE:
        p = cmd.port
        if p >= w.deg[cur] or w.edges[cur][p].blocked:
            return cur, ACT_STILLNESS, 1, 0, False, True, False
        d = w.twist_mrad
        contested = False
        if w.r7_regime == R7_C3_NOISY_TV and (w.cells[cur].flags & (1 << 1)) != 0:
            d = i16(ml_rng_range(w.rng, 700) - 350)
        elif w.drift_tick > 0 and tick >= w.drift_tick:
            d = i16(d + 140)
            contested = True
        return cur, ACT_SPUR_PROBE, 2, d, False, False, contested
    if kind == CMD_LOOP_PROBE:
        p = cmd.port
        if p >= w.deg[cur]:
            p = 0
        d = i16(w.edges[cur][p].delta_mrad + w.twist_mrad)
        contested = False
        if w.r7_regime == R7_C3_NOISY_TV and (w.cells[cur].flags & (1 << 1)) != 0:
            d = i16(ml_rng_range(w.rng, 900) - 450)
        elif w.drift_tick > 0 and tick >= w.drift_tick:
            d = i16(d + 180)
            contested = True
        return cur, ACT_LOOP_PROBE, 4, d, False, False, contested
    if kind in (CMD_MOVE_PORT, CMD_BACKTRACK):
        p = cmd.port
        if p >= w.deg[cur] or w.edges[cur][p].blocked:
            return cur, (ACT_BACKTRACK if kind == CMD_BACKTRACK else ACT_MOVE), 1, 0, False, True, True
        e = w.edges[cur][p]
        if w.edge_silk[cur][p] < 250:
            w.edge_silk[cur][p] += 1
        cf = e.cost_fwd
        d = i16(e.delta_mrad + w.twist_mrad)
        contested = False
        if w.drift_tick > 0 and tick >= w.drift_tick:
            cf = (cf + 2) & 0xFFFF
            d = i16(d + 120)
            contested = True
        if w.r7_regime == R7_C3_NOISY_TV and (w.cells[e.to].flags & (1 << 1)) != 0:
            d = i16(ml_rng_range(w.rng, 900) - 450)
        new_cell = e.to
        w.actor_pos[actor_id] = new_cell
        return new_cell, (ACT_BACKTRACK if kind == CMD_BACKTRACK else ACT_MOVE), cf, d, False, False, contested
    return cur, ACT_STILLNESS, 1, 0, False, False, False
