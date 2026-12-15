"""WTNS-008: Decision C Measured Runtime Scaling Benchmark (N = 4, 8, 12, 16, 20, 24).

Compares THREE proposers on identical controlled exact-N menus and identical bounded-24
`menu_v07.py` menus (proving semantic equivalence AND measuring real speedup without guesswork):
  1. `wtns006_frozen_k8`      — frozen WTNS-006 `obligation_ranked_k8`
  2. `wtns008_grounded_unopt` — WTNS-008 Decisions A + B (unoptimized two-pass conflict check)
  3. `wtns008_grounded_fast`  — WTNS-008 Decisions A + B + C (precomputed single pass, exact == unopt)
"""
from __future__ import annotations

import importlib
import json
import math
from pathlib import Path
from statistics import median
import sys
from tempfile import TemporaryDirectory
from time import perf_counter_ns
import tracemalloc
from zipfile import ZipFile

ROOT_WTNS005_QUAL = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")
ROOT_WTNS006 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006")
ROOT_WTNS007 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns007")
ROOT_WTNS008 = Path(r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns008")
sys.path.insert(0, str(ROOT_WTNS005_QUAL))
sys.path.insert(0, str(ROOT_WTNS006))
sys.path.insert(0, str(ROOT_WTNS007))
sys.path.insert(0, str(ROOT_WTNS008))

from contract import CANDIDATE, MAX_TOKENS, cases_from, sources_for  # noqa: E402
from evaluate_v07 import p95_nearest_rank  # noqa: E402
from benchmark_scaling_v07 import build_exact_n_real_menu  # noqa: E402
from evaluate_v08 import verify_all_frozen_pins  # noqa: E402
import menu_v07  # noqa: E402
from proposer_v06 import run_arm as run_proposer_v06  # noqa: E402
from proposer_v08 import run_proposer_v08  # noqa: E402

REGION_SWEEP = (4, 8, 12, 16, 20, 24)
TIMING_REPEATS = 9


def main():
    pins = verify_all_frozen_pins()
    out_dir = ROOT_WTNS008 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns008-bench-") as tmp:
        with ZipFile(CANDIDATE / "source.zip") as zf:
            for name in ("incumbent_propose.py", "evidence_menu.py"):
                (Path(tmp) / name).write_bytes(zf.read(name))
        sys.path.insert(0, tmp)
        incumbent_mod = importlib.import_module("incumbent_propose")
        menu_mod = importlib.import_module("evidence_menu")

        p005 = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
        cases005 = cases_from(p005)
        raw005 = {cid: sources_for(c, p005.parent.resolve()) for cid, c in cases005.items()}

        controlled_curve = []
        for n in REGION_SWEEP:
            t_v06, t_unopt, t_fast = [], [], []
            pk_v06 = pk_fast = 0
            for cid, case in cases005.items():
                raw = raw005[cid]
                exact_menu = build_exact_n_real_menu(case, raw, incumbent_mod, n)

                # Warmup + exact semantic equivalence check at every N
                run_proposer_v06("obligation_ranked_k8", case, raw, exact_menu, incumbent_mod, menu_mod)
                o_unopt = run_proposer_v08("wtns008_grounded_unopt", case, raw, exact_menu)
                o_fast = run_proposer_v08("wtns008_grounded_fast", case, raw, exact_menu)
                assert o_fast["proposals"] == o_unopt["proposals"]
                assert o_fast["obligation_inventory"] == o_unopt["obligation_inventory"]

                for _ in range(TIMING_REPEATS):
                    t0 = perf_counter_ns()
                    run_proposer_v06("obligation_ranked_k8", case, raw, exact_menu, incumbent_mod, menu_mod)
                    t_v06.append((perf_counter_ns() - t0) / 1e6)

                    t1 = perf_counter_ns()
                    run_proposer_v08("wtns008_grounded_unopt", case, raw, exact_menu)
                    t_unopt.append((perf_counter_ns() - t1) / 1e6)

                    t2 = perf_counter_ns()
                    run_proposer_v08("wtns008_grounded_fast", case, raw, exact_menu)
                    t_fast.append((perf_counter_ns() - t2) / 1e6)

                tracemalloc.start()
                run_proposer_v06("obligation_ranked_k8", case, raw, exact_menu, incumbent_mod, menu_mod)
                _, p0 = tracemalloc.get_traced_memory()
                tracemalloc.stop()
                pk_v06 = max(pk_v06, p0)

                tracemalloc.start()
                run_proposer_v08("wtns008_grounded_fast", case, raw, exact_menu)
                _, p1 = tracemalloc.get_traced_memory()
                tracemalloc.stop()
                pk_fast = max(pk_fast, p1)

            m_v06, m_unopt, m_fast = median(t_v06), median(t_unopt), median(t_fast)
            controlled_curve.append({
                "target_regions_n": n,
                "wtns006_frozen_k8_p50_ms": round(m_v06, 3),
                "wtns006_frozen_k8_p95_ms": round(p95_nearest_rank(t_v06), 3),
                "wtns008_unopt_p50_ms": round(m_unopt, 3),
                "wtns008_unopt_p95_ms": round(p95_nearest_rank(t_unopt), 3),
                "wtns008_fast_p50_ms": round(m_fast, 3),
                "wtns008_fast_p95_ms": round(p95_nearest_rank(t_fast), 3),
                "speedup_fast_vs_v06_p50": round(m_v06 / max(1e-6, m_fast), 2),
                "speedup_fast_vs_unopt_p50": round(m_unopt / max(1e-6, m_fast), 2),
                "v06_peak_traced_bytes": pk_v06,
                "v08_fast_peak_traced_bytes": pk_fast,
            })

        alpha_v06 = round(
            math.log(controlled_curve[-1]["wtns006_frozen_k8_p50_ms"] / controlled_curve[0]["wtns006_frozen_k8_p50_ms"]) / math.log(6.0),
            3,
        )
        alpha_v08_fast = round(
            math.log(controlled_curve[-1]["wtns008_fast_p50_ms"] / controlled_curve[0]["wtns008_fast_p50_ms"]) / math.log(6.0),
            3,
        )

        # Bounded-24 E2E benchmark (menu_v07 + wtns006_frozen_k8 vs menu_v07 + wtns008_grounded_fast)
        m_times, p06_times, p08_times, e06_times, e08_times = [], [], [], [], []
        for cid, case in cases005.items():
            raw = raw005[cid]
            rows, _ = menu_v07.select_v07(case, raw, incumbent_mod, MAX_TOKENS, True, True, True)
            run_proposer_v06("obligation_ranked_k8", case, raw, rows, incumbent_mod, menu_mod)
            run_proposer_v08("wtns008_grounded_fast", case, raw, rows)
            for _ in range(TIMING_REPEATS):
                t0 = perf_counter_ns()
                r2, _ = menu_v07.select_v07(case, raw, incumbent_mod, MAX_TOKENS, True, True, True)
                t1 = perf_counter_ns()
                run_proposer_v06("obligation_ranked_k8", case, raw, r2, incumbent_mod, menu_mod)
                t2 = perf_counter_ns()
                run_proposer_v08("wtns008_grounded_fast", case, raw, r2)
                t3 = perf_counter_ns()
                dm = (t1 - t0) / 1e6
                d06 = (t2 - t1) / 1e6
                d08 = (t3 - t2) / 1e6
                m_times.append(dm)
                p06_times.append(d06)
                p08_times.append(d08)
                e06_times.append(dm + d06)
                e08_times.append(dm + d08)

        e2e_summary = {
            "menu_v07_p50_ms": round(median(m_times), 3),
            "menu_v07_p95_ms": round(p95_nearest_rank(m_times), 3),
            "v06_proposer_p50_ms": round(median(p06_times), 3),
            "v06_proposer_p95_ms": round(p95_nearest_rank(p06_times), 3),
            "v08_fast_proposer_p50_ms": round(median(p08_times), 3),
            "v08_fast_proposer_p95_ms": round(p95_nearest_rank(p08_times), 3),
            "e2e_v06_p50_ms": round(median(e06_times), 3),
            "e2e_v06_p95_ms": round(p95_nearest_rank(e06_times), 3),
            "e2e_v08_fast_p50_ms": round(median(e08_times), 3),
            "e2e_v08_fast_p95_ms": round(p95_nearest_rank(e08_times), 3),
            "proposer_speedup_bounded24_p50": round(median(p06_times) / max(1e-6, median(p08_times)), 2),
        }

        report = {
            "schema": "wtns008.runtime_scaling.v1",
            "pins": pins,
            "controlled_exact_n_scaling": controlled_curve,
            "empirical_alpha_v06": alpha_v06,
            "empirical_alpha_v08_fast": alpha_v08_fast,
            "bounded_24_e2e_comparison": e2e_summary,
        }

        out_path = out_dir / "runtime_scaling_v08.json"
        out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

        print("\n=== Controlled Exact-N Proposer Scaling (WTNS-006 Frozen vs WTNS-008 Unopt & Fast) ===")
        print(f"{'N':>3s} | {'v06 p50':>8s} | {'v06 p95':>8s} | {'unopt50':>8s} | {'fast50':>8s} | {'fast95':>8s} | {'v06/fast':>8s} | {'un/fast':>8s}")
        print("-" * 74)
        for r in controlled_curve:
            print(
                f"{r['target_regions_n']:3d} | {r['wtns006_frozen_k8_p50_ms']:8.2f} | {r['wtns006_frozen_k8_p95_ms']:8.2f} | "
                f"{r['wtns008_unopt_p50_ms']:8.2f} | {r['wtns008_fast_p50_ms']:8.2f} | {r['wtns008_fast_p95_ms']:8.2f} | "
                f"{r['speedup_fast_vs_v06_p50']:7.2f}x | {r['speedup_fast_vs_unopt_p50']:7.2f}x"
            )
        print(f"Empirical scaling exponent (N=4->24): v06 alpha={alpha_v06} -> v08_fast alpha={alpha_v08_fast}")
        print(f"\nBounded-24 E2E summary: {json.dumps(e2e_summary, indent=2)}")
        print(f"Saved: {out_path}")


if __name__ == "__main__":
    main()
