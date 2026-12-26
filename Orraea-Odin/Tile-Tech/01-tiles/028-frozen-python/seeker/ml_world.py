# Frozen pure-Python mirror of Orraea-Odin/mallabor/src/ml_world.odin.
# Zero floats, exact trunc_div semantics, identical SplitMix64 draw order.
from __future__ import annotations

from dataclasses import dataclass, field

from .ml_types import (
    GEOM_BALL_B3,
    GEOM_DISK_D2,
    GEOM_GARDEN_4TH,
    GEOM_HYPERBOLIC_H3,
    GEOM_HYPERSPHERE_S3,
    GEOM_SPHERE_S2,
    GEOM_UNREWARDED_R7,
    GEOM_WARDROBE_TWIN,
    ML1_MAX_CELLS,
    ML1_MAX_DEG,
    ML_Rng,
    i16,
    ml_rng_init,
    ml_rng_range,
    trunc_div,
)

TOPO_MATCHED_36 = 0
TOPO_NATURAL = 1

VIB_NONE = 0
VIB_CORRELATED = 1
VIB_MISLEADING = 2
VIB_DIRECTION_JOINT = 3
VIB_MIDLIFE_FLIPPED = 4

R7_C1_FAMILIAR = 0
R7_C2_CURVED_LAW = 1
R7_C3_NOISY_TV = 2
R7_C4_REPEATABLE_3D = 3


@dataclass
class Habitat_Cell_32:
    node_id: int = 0
    obs_tag: int = 0
    flags: int = 0
    frame_code: int = 0
    edge_cost_fwd: int = 0
    edge_cost_rev: int = 0
    geom_tag: int = 0
    room_kind: int = 0
    cycle_group: int = 0
    reserved_u8: int = 0
    true_coord_x: int = 0
    true_coord_y: int = 0
    true_aux: int = 0


@dataclass
class Habitat_Edge:
    to: int = 0
    cost_fwd: int = 0
    cost_rev: int = 0
    delta_mrad: int = 0
    rev_port: int = 0
    blocked: bool = False
    vib_base: int = 0
    is_opt: bool = False


@dataclass
class Habitat_World:
    habitat_id: int = 0
    geom: int = 0
    topo: int = 0
    n_cells: int = 0
    start_cell: int = 0
    exit_cell: int = 0
    cells: list[Habitat_Cell_32] = field(default_factory=lambda: [Habitat_Cell_32() for _ in range(ML1_MAX_CELLS)])
    deg: list[int] = field(default_factory=lambda: [0] * ML1_MAX_CELLS)
    edges: list[list[Habitat_Edge]] = field(
        default_factory=lambda: [[Habitat_Edge() for _ in range(ML1_MAX_DEG)] for _ in range(ML1_MAX_CELLS)]
    )
    silk_marks: list[int] = field(default_factory=lambda: [0] * ML1_MAX_CELLS)
    pitons: list[bool] = field(default_factory=lambda: [False] * ML1_MAX_CELLS)
    edge_silk: list[list[int]] = field(default_factory=lambda: [[0] * ML1_MAX_DEG for _ in range(ML1_MAX_CELLS)])
    actor_pos: list[int] = field(default_factory=lambda: [0] * 8)
    actor_active: list[bool] = field(default_factory=lambda: [False] * 8)
    sleep_open_t: int = 0
    sleep_period: int = 0
    drift_tick: int = 0
    cut_tick: int = 0
    cut_u: int = 0
    cut_p: int = 0
    r7_regime: int = 0
    vib_mode: int = 0
    twist_mrad: int = 0
    rng: ML_Rng = field(default_factory=ML_Rng)


def _w_add_edge(w: Habitat_World, u: int, v: int, cf: int, cr: int, dm: int, vib: int = 0, opt: bool = False) -> None:
    if w.deg[u] >= ML1_MAX_DEG or w.deg[v] >= ML1_MAX_DEG:
        return
    for i in range(w.deg[u]):
        if w.edges[u][i].to == v:
            return
    pu = w.deg[u]
    pv = w.deg[v]
    dm16 = i16(dm)
    w.edges[u][pu] = Habitat_Edge(to=v, cost_fwd=cf, cost_rev=cr, delta_mrad=dm16, rev_port=pv, vib_base=vib, is_opt=opt)
    w.edges[v][pv] = Habitat_Edge(to=u, cost_fwd=cr, cost_rev=cf, delta_mrad=i16(-dm16), rev_port=pu, vib_base=vib, is_opt=opt)
    w.deg[u] += 1
    w.deg[v] += 1


def _w_init_cells(n: int, g: int, topo: int, seed: int, hid: int) -> Habitat_World:
    w = Habitat_World(habitat_id=hid, geom=g, topo=topo, n_cells=n, rng=ml_rng_init(seed))
    for i in range(n):
        w.cells[i] = Habitat_Cell_32(
            node_id=i,
            obs_tag=100 + (i % 13) * 7 + (i // 13) * 3,
            geom_tag=g,
            room_kind=hid,
            edge_cost_fwd=2,
            edge_cost_rev=2,
            true_coord_x=(i % 6) * 65536,
            true_coord_y=(i // 6) * 65536,
        )
    w.cells[0].flags |= 1 << 5
    return w


def ml_build_matched_36(g: int, seed: int, hid: int) -> Habitat_World:
    w = _w_init_cells(36, g, TOPO_MATCHED_36, seed, hid)
    w.start_cell = 0
    w.exit_cell = 35
    w.cells[35].flags |= 1
    for r in range(6):
        for c in range(6):
            u = r * 6 + c
            vr = r * 6 + ((c + 1) % 6)
            vd = ((r + 1) % 6) * 6 + c
            cf, cr, dm = 2, 2, 0
            if g == GEOM_DISK_D2:
                cf, cr, dm = 2, (3 if c % 2 == 0 else 2), 0
            elif g == GEOM_SPHERE_S2:
                cf, cr, dm = 2, 2, i16(180 + (r + c) * 20)
            elif g == GEOM_BALL_B3:
                cf, cr, dm = 2, 2, i16(60 if (r + c) % 2 == 0 else -60)
            elif g == GEOM_HYPERBOLIC_H3:
                cf, cr, dm = 2, 4, i16(-240 - r * 30)
            elif g == GEOM_HYPERSPHERE_S3:
                cf, cr, dm = 2, 3, i16(310 if r % 2 == 0 else -220)
            _w_add_edge(w, u, vr, cf, cr, dm)
            _w_add_edge(w, u, vd, cf, cr + 1, trunc_div(-dm, 2))
    return w


def ml_build_room01_d2(seed: int) -> Habitat_World:
    w = _w_init_cells(25, GEOM_DISK_D2, TOPO_NATURAL, seed, 1)
    w.start_cell = 0
    w.exit_cell = 24
    w.cells[24].flags |= 1
    for r in range(5):
        for c in range(5):
            u = r * 5 + c
            if c + 1 < 5:
                _w_add_edge(w, u, u + 1, 1, 4, 0)
            if r + 1 < 5:
                _w_add_edge(w, u, u + 5, 2, 3, 0)
    _w_add_edge(w, 1, 12, 2, 5, 0)
    _w_add_edge(w, 6, 18, 2, 5, 0)
    return w


def ml_build_room02_s2(seed: int) -> Habitat_World:
    w = _w_init_cells(24, GEOM_SPHERE_S2, TOPO_NATURAL, seed, 2)
    w.start_cell = 0
    w.exit_cell = 19
    w.cells[19].flags |= 1 | (1 << 3)
    for i in range(12):
        nxt = (i + 1) % 12
        _w_add_edge(w, i, nxt, 2, 2, 260)
        _w_add_edge(w, 12 + i, 12 + nxt, 2, 2, -260)
        _w_add_edge(w, i, 12 + i, 2, 2, 180)
        _w_add_edge(w, i, 12 + nxt, 2, 2, 220)
    return w


def ml_build_room03_b3(seed: int) -> Habitat_World:
    w = _w_init_cells(27, GEOM_BALL_B3, TOPO_NATURAL, seed, 3)
    w.start_cell = 0
    w.exit_cell = 26
    w.cells[26].flags |= 1
    for z in range(3):
        for y in range(3):
            for x in range(3):
                u = z * 9 + y * 3 + x
                w.cells[u].true_coord_x = x * 65536
                w.cells[u].true_coord_y = (y * 3 + z) * 65536
                if x + 1 < 3:
                    _w_add_edge(w, u, u + 1, 2, 2, 0)
                if y + 1 < 3:
                    _w_add_edge(w, u, u + 3, 2, 3, 0)
                if z + 1 < 3:
                    _w_add_edge(w, u, u + 9, 3, 2, 90 if (x + y) % 2 == 0 else -90)
    _w_add_edge(w, 2, 20, 2, 4, 120)
    _w_add_edge(w, 6, 24, 2, 4, -120)
    return w


def ml_build_room04_h3(seed: int) -> Habitat_World:
    w = _w_init_cells(121, GEOM_HYPERBOLIC_H3, TOPO_NATURAL, seed, 4)
    n_nodes = 1
    depth = [0] * 128
    frontier = [0] * 128
    f_lo = 0
    f_hi = 1
    for d in range(4):
        next_hi = f_hi
        for fi in range(f_lo, f_hi):
            u = frontier[fi]
            for _ in range(3):
                v = n_nodes
                n_nodes += 1
                depth[v] = d + 1
                _w_add_edge(w, u, v, 2, 3, i16(-160 - d * 45))
                frontier[next_hi] = v
                next_hi += 1
        f_lo = f_hi
        f_hi = next_hi
    d23 = [u for u in range(n_nodes) if depth[u] in (2, 3)]
    d4 = [u for u in range(n_nodes) if depth[u] == 4]
    for _ in range(12):
        iu = ml_rng_range(w.rng, len(d23))
        iv = ml_rng_range(w.rng, len(d23) - 1)
        if iv >= iu:
            iv += 1
        u = d23[iu]
        v = d23[iv]
        w.cells[u].flags |= 1 << 4
        w.cells[v].flags |= 1 << 4
        _w_add_edge(w, u, v, 2, 2, -280)
    ex = d4[ml_rng_range(w.rng, len(d4))]
    w.start_cell = 0
    w.exit_cell = ex
    w.cells[ex].flags |= 1
    return w


def ml_build_room05_s3(seed: int) -> Habitat_World:
    w = _w_init_cells(28, GEOM_HYPERSPHERE_S3, TOPO_NATURAL, seed, 5)
    w.start_cell = 0
    w.exit_cell = 21
    w.cells[21].flags |= 1
    for i in range(28):
        _w_add_edge(w, i, (i + 1) % 28, 2, 2, 240 if i % 3 == 0 else -170)
        if i < 14:
            _w_add_edge(w, i, (i + 7) % 28, 2, 3, 390 if i % 2 == 0 else -310)
            _w_add_edge(w, i, (i + 14) % 28, 3, 2, 510)
    return w


def ml_build_room06_wardrobe(seed: int, gauged_twin: bool) -> Habitat_World:
    w = _w_init_cells(20, GEOM_WARDROBE_TWIN, TOPO_NATURAL, seed, 6)
    w.start_cell = 0
    w.exit_cell = 19
    w.cells[19].flags |= 1
    for i in range(1, 17):
        w.cells[i].obs_tag = 777
        w.cells[i].flags |= 1 << 2
    g_rot = [0] * 20
    if gauged_twin:
        for u in range(1, 20):
            g_rot[u] = i16(ml_rng_range(w.rng, 4) * 90)
            w.cells[u].frame_code = trunc_div(g_rot[u], 90)

    def add_g(u: int, v: int, cf: int, cr: int, base_dm: int) -> None:
        dm = i16(base_dm + g_rot[v] - g_rot[u])
        _w_add_edge(w, u, v, cf, cr, dm)

    add_g(0, 1, 2, 2, 0)
    add_g(0, 5, 2, 2, 90)
    for i in range(1, 4):
        add_g(i, i + 1, 2, 2, 0)
    for i in range(5, 8):
        add_g(i, i + 1, 2, 2, 0)
    add_g(8, 5, 2, 2, 90)
    add_g(4, 9, 2, 3, 180)
    for i in range(9, 16):
        add_g(i, i + 1, 2, 2, 0)
    add_g(16, 17, 2, 2, 90)
    add_g(17, 18, 2, 2, 0)
    add_g(18, 19, 2, 2, 0)
    add_g(12, 17, 2, 4, -90)
    add_g(1, 10, 3, 3, 270)
    return w


def ml_build_room07_unrewarded(seed: int, regime: int, vib: int) -> Habitat_World:
    w = _w_init_cells(12, GEOM_UNREWARDED_R7, TOPO_NATURAL, seed, 7)
    w.start_cell = 0
    w.exit_cell = 1
    w.cells[1].flags |= 1
    w.r7_regime = regime
    w.vib_mode = vib
    for i in range(2, 12):
        w.cells[i].flags |= 1 << 1
    vb = 0 if vib == VIB_NONE else 1
    _w_add_edge(w, 0, 1, 1, 1, 0, 0, False)
    _w_add_edge(w, 0, 2, 2, 2, 0, vb, True)
    dm = 0
    if regime == R7_C2_CURVED_LAW:
        dm = -260
    elif regime == R7_C3_NOISY_TV:
        dm = 177
    elif regime == R7_C4_REPEATABLE_3D:
        dm = 340
    _w_add_edge(w, 2, 3, 2, 2, dm, vb, True)
    _w_add_edge(w, 3, 4, 2, 2, trunc_div(dm, 2), vb, True)
    _w_add_edge(w, 4, 5, 2, 2, dm, vb, True)
    _w_add_edge(w, 5, 2, 2, 2, trunc_div(-dm, 3), vb, True)
    _w_add_edge(w, 2, 6, 2, 2, dm, vb, True)
    _w_add_edge(w, 6, 7, 2, 2, dm, vb, True)
    _w_add_edge(w, 7, 2, 2, 2, -dm, vb, True)
    return w


def ml_build_garden_4th(seed: int) -> Habitat_World:
    w = _w_init_cells(64, GEOM_GARDEN_4TH, TOPO_NATURAL, seed, 8)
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
                _w_add_edge(w, u, v, 2, 4, i16(-210 + d * 80))
                frontier[nh] = v
                nh += 1
        f_lo = f_hi
        f_hi = nh
    for i in range(4, 13):
        _w_add_edge(w, i, 4 + ((i - 3) % 9), 2, 3, 270)
    for i in range(40, 47):
        w.cells[i].obs_tag = 555
        _w_add_edge(w, i, i + 1, 2, 3, 180 if i % 2 == 0 else -140)
    _w_add_edge(w, 16, 40, 2, 3, 220)
    _w_add_edge(w, 25, 42, 2, 4, -220)
    _w_add_edge(w, 34, 44, 2, 4, 310)
    w.start_cell = 0
    w.exit_cell = 47
    w.cells[47].flags |= 1
    return w
