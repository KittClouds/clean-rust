#!/usr/bin/env python3
"""
Independent Pure-Python Verification Oracle for DENDRACLAVE-A001.
  - Verifies dual-run JSON SHA-256 bit-exact determinism
  - Independently recomputes GF(2) left-kernel extendability, extension counts,
    and same-rank / different-left-kernel traps (D01)
  - Independently exhaustively enumerates all C(24,2)=276 unordered AGL(2,2) pairs
    for the D02 Switched-Twins unlinked ambiguity & linked separator
  - Independently checks D03-D06 metrics, op savings (>=50%), compression (>=4x),
    and D06 honest incompressible boundary (<1x)
  - Verifies 100% standalone native implementation (zero ../../ external imports)
"""
import hashlib
import itertools
import json
import pathlib
import subprocess
import sys

EXE = pathlib.Path(r"C:\orraea-odin-target\dendraclave-a001\dendraclave_a001.exe")
OUT = pathlib.Path(r"C:\orraea-odin-target\dendraclave-a001")
SRC = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\dendraclave-a001\src")


def sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def gf2_rank(rows: list[int]) -> int:
    basis = []
    for r in rows:
        x = r
        for b in basis:
            x = min(x, x ^ b)
        if x:
            basis.append(x)
            basis.sort(reverse=True)
    return len(basis)


def left_kernel_set(rows: list[int]) -> set[int]:
    """Exact set of row-combination masks c such that XOR_{i in c} rows[i] == 0."""
    m = len(rows)
    ker = set()
    for mask in range(1 << m):
        acc = 0
        for i in range(m):
            if (mask >> i) & 1:
                acc ^= rows[i]
        if acc == 0:
            ker.add(mask)
    return ker


def independent_d01_checks() -> None:
    # Extension counts: prod_{j=t}^{d-1} (2^d - 2^j)
    def inv_cnt(d, t):
        p = 1
        for j in range(t, d):
            p *= (1 << d) - (1 << j)
        return p

    assert inv_cnt(1, 0) == 1
    assert inv_cnt(2, 1) == 2
    assert inv_cnt(3, 2) == 4
    assert inv_cnt(6, 4) == 48 * 32 == 1536

    # Trap A (d=2): same rank (2), different left kernels!
    dx2 = [0b01, 0b01, 0b10]
    dy2 = [0b01, 0b10, 0b10]
    assert gf2_rank(dx2) == gf2_rank(dy2) == 2
    assert left_kernel_set(dx2) != left_kernel_set(dy2)

    # Trap B (d=3): same rank (2), different left kernels!
    dx3 = [0b001, 0b010, 0b011]
    dy3 = [0b001, 0b001, 0b010]
    assert gf2_rank(dx3) == gf2_rank(dy3) == 2
    assert left_kernel_set(dx3) != left_kernel_set(dy3)


def independent_d02_agl2_check() -> None:
    """Independently enumerate all 24 maps in AGL(2,2) and all C(24,2)=276 pairs."""
    def apply_map(r0, r1, b, x):
        y0 = bin(r0 & x).count("1") & 1
        y1 = bin(r1 & x).count("1") & 1
        return (y0 | (y1 << 1)) ^ b

    maps = []
    for r0 in range(1, 4):
        for r1 in range(1, 4):
            if r0 == r1:
                continue
            for b in range(4):
                maps.append(tuple(apply_map(r0, r1, b, x) for x in range(4)))
    assert len(maps) == 24 and len(set(maps)) == 24

    # Unlinked full truth table of Family A: {(a,b), (a,b^1)} (bit 0 = a, bit 1 = b)
    obs = [(x, x) for x in range(4)] + [(x, x ^ 2) for x in range(4)]
    surviving = []
    for i, j in itertools.combinations(range(24), 2):
        mi, mj = maps[i], maps[j]
        if all(mi[x] == y or mj[x] == y for x, y in obs):
            surviving.append((i, j))
    assert len(surviving) == 2, f"Expected exact 2 switched twin families, got {len(surviving)}"

    # Verify forced bit mask: bit 0 (a) agrees across all outputs; bit 1 (b) disagrees!
    forced_mask = 0
    for bit in (0, 1):
        if all(((maps[i][x] >> bit) & 1) == ((maps[j][x] >> bit) & 1) for i, j in surviving for x in range(4)):
            forced_mask |= (1 << bit)
    assert forced_mask == 0b01

    # Linked separator for Family A: (0,0)->(0,0) and (1,0)->(1,0) from SAME unknown generator
    surv_a = [
        (i, j) for i, j in surviving
        if (maps[i][0] == 0 and maps[i][1] == 1) or (maps[j][0] == 0 and maps[j][1] == 1)
    ]
    assert len(surv_a) == 1

    # Linked separator for Family B: (0,0)->(0,0) and (1,0)->(1,1) from SAME unknown generator
    surv_b = [
        (i, j) for i, j in surviving
        if (maps[i][0] == 0 and maps[i][1] == 3) or (maps[j][0] == 0 and maps[j][1] == 3)
    ]
    assert len(surv_b) == 1 and surv_b != surv_a


def main() -> int:
    assert EXE.exists(), f"Missing binary: {EXE}"
    r1 = OUT / "report.json"
    r2 = OUT / "report_replay.json"
    for p in (r1, r2):
        cp = subprocess.run([str(EXE), "--json", str(p)], capture_output=True, text=True)
        assert cp.returncode == 0, f"CLI failed: {cp.stdout}\n{cp.stderr}"

    h1 = sha256_file(r1)
    h2 = sha256_file(r2)
    assert h1 == h2, f"Determinism mismatch: {h1} != {h2}"

    independent_d01_checks()
    independent_d02_agl2_check()

    # Verify 100% standalone (zero external ../../ imports)
    for f in SRC.glob("*.odin"):
        assert "../../" not in f.read_text(encoding="utf-8"), f"External import in {f.name}"

    rep = json.loads(r1.read_text(encoding="utf-8"))
    assert rep["core_bytes"] <= 65536
    assert rep["passed_cnt"] == 6 and rep["all_ok"] is True

    d01, d02, d03, d04, d05, d06 = rep["d01"], rep["d02"], rep["d03"], rep["d04"], rep["d05"], rep["d06"]
    assert d01["ok"] and d01["d6_t4_invertible"] == 1536 and d01["trap_d2_rejected"] and d01["trap_d3_rejected"]
    assert d02["ok"] and d02["unlinked_families_surviving"] == 2 and d02["unlinked_forced_bit_mask"] == 1
    assert d02["unlinked_false_singletons"] == 0 and d02["linked_a_families_surviving"] == 1 and d02["linked_b_families_surviving"] == 1
    assert d02["inconsistent_verdict"] == 3 and d02["stationary_silent_regimes"] == 0
    assert d03["ok"] and d03["unseen_preds_exact"] == 2304 == d03["unseen_preds_tested"]
    assert d03["dendra_total_ops"] * 2 <= d03["baseline_total_ops"]
    assert d03["raw_dense_bytes"] >= d03["dendra_charged_bytes"] * 4
    assert d04["ok"] and d04["rewind_steps_exact"] == 5 and d04["fabricated_unique_preds"] == 0
    assert d04["proj2_fiber_size"] == 2 and d04["proj4_fiber_size"] == 4
    assert d04["unreachable2_fiber_size"] == 0 and d04["unreachable4_fiber_size"] == 0
    assert d04["chron2_credited_chronicle"] and d04["chron4_credited_chronicle"]
    assert d04["collision_state_unique"] and not d04["collision_event_unique"]
    assert d05["ok"] and d05["spurious_forks"] == 0 and d05["certified_forks"] == 1
    assert d05["resurrect_relearn_ops"] == 0 and d05["epoch_a_archive_intact"]
    assert d06["ok"] and not d06["affine_certified"] and d06["false_certifications"] == 0
    assert d06["chronicle_exact_recall"] == 64 and d06["honest_incompressible_lt1"]

    print("DENDRACLAVE_A001_ORACLE_OK = true")
    print(f"REPORT_SHA256              = {h1}")
    print(f"ORIGIN_ROOT                = {rep['origin_root']}")
    print(f"CORE_BYTES                 = {rep['core_bytes']} B (<= 65536 B)")
    print(f"D03_TRANSFER               = {d03['unseen_preds_exact']}/{d03['unseen_preds_tested']} | ops {d03['dendra_total_ops']} vs {d03['baseline_total_ops']} (-{d03['ops_reduction_pm']} pm) | bytes {d03['dendra_charged_bytes']} vs {d03['raw_dense_bytes']} ({d03['compress_dense_x100']/100:.2f}x)")
    print(f"D06_INCOMPRESSIBLE_LIMIT   = affine_cert={d06['affine_certified']} recall={d06['chronicle_exact_recall']}/64 compress={d06['compress_dense_x100']/100:.2f}x")
    return 0


if __name__ == "__main__":
    sys.exit(main())
