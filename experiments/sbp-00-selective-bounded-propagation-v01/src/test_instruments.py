"""Independent unit tests for SBP-00 runtime isolation and instrumentation."""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import pathlib

from sbp_common import ROOT_DIR, configure_cpu_runtime


def test_cpu_isolation() -> None:
    rt = configure_cpu_runtime(num_threads=2)
    assert rt["cuda_available"] is False, "CUDA must be disabled"
    assert rt["torch_num_threads"] == 2, f"Expected 2 threads, got {rt['torch_num_threads']}"
    assert os.environ.get("CUDA_VISIBLE_DEVICES") in ("", "-1")


def test_no_forbidden_imports() -> None:
    src_dir = ROOT_DIR / "src"
    forbidden = ("claudia" + "-gf", "fpi" + "_runtime", "fpi" + "_harness")
    for p in src_dir.glob("*.py"):
        if p.name == "test_instruments.py":
            continue
        txt = p.read_text(encoding="utf-8").lower()
        for tok in forbidden:
            assert tok not in txt, f"Forbidden reference {tok} in {p}"


def test_exp_a_invariants() -> None:
    res_path = ROOT_DIR / "data" / "exp_a_results.json"
    if not res_path.exists():
        return
    import json

    data = json.loads(res_path.read_text(encoding="utf-8"))
    a1 = data["A1_distractor_accumulation"]["operators"]
    # Adaptive selective bounded rule should strictly beat uniform mean AND static threshold gate at N_irr=1024
    assert a1["selective_bounded_adaptive_topk_sat"][-1]["acc"] > a1["uniform_mean"][-1]["acc"] + 0.5
    assert a1["selective_bounded_adaptive_topk_sat"][-1]["acc"] > a1["selective_bounded_static_gate"][-1]["acc"] + 0.15
    # Unbounded sum norm at N_irr=1024 should explode relative to selective bounded norm
    assert a1["unbounded_sum"][-1]["mean_norm"] > 5.0 * a1["selective_bounded_adaptive_topk_sat"][-1]["mean_norm"]
    # A4 conjunctive must fail under additive pooling (<0.65) and pass under selective bounded conjunctive (>0.90)
    a4 = data["A4_anti_shortcut"]
    assert a4["unbounded_sum"]["conjunctive_acc"] < 0.65
    assert a4["selective_bounded_conjunctive"]["conjunctive_acc"] > 0.90


def test_exp_b_oracle() -> None:
    from exp_b_relational import (
        EDGE_BASE_POS,
        EDGE_COND_POS,
        EDGE_DEFEATER,
        generate_world,
        solve_oracle_3valued,
    )

    # 1. Cycle termination + TRUE reachability
    lbl, pos, defeated = solve_oracle_3valued(
        4, 0, 3, [(0, 1, EDGE_BASE_POS, -1), (1, 2, EDGE_BASE_POS, -1), (2, 1, EDGE_BASE_POS, -1), (2, 3, EDGE_BASE_POS, -1)]
    )
    assert lbl == 1 and pos[3] and not defeated[3]
    # 2. Conjunctive precondition blocked -> UNKNOWN (2)
    lbl2, _, _ = solve_oracle_3valued(
        5, 0, 2, [(0, 1, EDGE_BASE_POS, -1), (1, 2, EDGE_COND_POS, 4)]
    )
    assert lbl2 == 2
    # 3. Conjunctive precondition satisfied -> TRUE (1)
    lbl3, _, _ = solve_oracle_3valued(
        5, 0, 2, [(0, 1, EDGE_BASE_POS, -1), (0, 4, EDGE_BASE_POS, -1), (1, 2, EDGE_COND_POS, 4)]
    )
    assert lbl3 == 1
    # 4. Defeater present -> FALSE_CONFLICT (0)
    lbl4, _, _ = solve_oracle_3valued(
        5, 0, 2, [(0, 1, EDGE_BASE_POS, -1), (1, 2, EDGE_BASE_POS, -1), (1, 2, EDGE_DEFEATER, -1)]
    )
    assert lbl4 == 0
    # 5. Deterministic canonical sig check
    g1 = generate_world(10_000, 12, 4, 12)
    g2 = generate_world(10_000, 12, 4, 12)
    assert g1.sig == g2.sig


def main() -> int:
    test_cpu_isolation()
    test_no_forbidden_imports()
    test_exp_a_invariants()
    test_exp_b_oracle()
    print("TEST_INSTRUMENTS_OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
