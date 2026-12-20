"""WTNS-007: Runtime Ceiling & Region-Count Scaling Benchmark (N = 4, 8, 12, 16, 20, 24).

Measures TWO complementary scaling curves without modifying frozen `proposer_v06.py` or `menu_v07.py`:
  1. `controlled_proposer_scaling`: feeds exact-cardinality menus of size N ∈ {4, 8, 12, 16, 20, 24}
     (built from real top-N ranked candidate windows per WTNS-005 case) into frozen `obligation_ranked_k8`
     and frozen `frozen_lexical`, measuring p50, p95, peak tracemalloc, and empirical scaling exponent.
  2. `e2e_region_cap_scaling`: sweeps the menu region cap `REGION_LIMIT ∈ {4, 8, 12, 16, 20, 24}`
     (with unchanged `TOKEN_LIMIT = 2048`) across all 6 WTNS-005 primary cases, measuring menu,
     frozen proposer, and end-to-end p50/p95 latency + memory + token spend.
  3. Checks explicit operational runtime ceilings for a bounded 24-region menu:
       - WTNS-007 menu p50 <= 100 ms, p95 <= 200 ms
       - Frozen `obligation_ranked_k8` proposer (at exact N=24) p50 <= 150 ms, p95 <= 300 ms
       - End-to-end (menu + frozen proposer, bounded 24-region menu) p50 <= 200 ms, p95 <= 400 ms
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
sys.path.insert(0, str(ROOT_WTNS005_QUAL))
sys.path.insert(0, str(ROOT_WTNS006))
sys.path.insert(0, str(ROOT_WTNS007))

from contract import CANDIDATE, MAX_TOKENS, cases_from, sources_for  # noqa: E402
from evaluate_v07 import FROZEN_PROPOSER_ARM, p95_nearest_rank, verify_frozen_pins  # noqa: E402
import menu_v07  # noqa: E402
from proposer_v06 import run_arm  # noqa: E402

REGION_SWEEP = (4, 8, 12, 16, 20, 24)
TIMING_REPEATS = 9

RUNTIME_CEILINGS_MS = {
    "menu_p50_ms_max": 100.0,
    "menu_p95_ms_max": 200.0,
    "proposer_exact_n24_p50_ms_max": 150.0,
    "proposer_exact_n24_p95_ms_max": 300.0,
    "e2e_bounded_24_p50_ms_max": 200.0,
    "e2e_bounded_24_p95_ms_max": 400.0,
}


def build_exact_n_real_menu(case: dict, raw: dict[str, bytes], incumbent_mod, n: int) -> list[dict]:
    """Select exact `n` non-overlapping real candidate windows (half before, half after) for clean N-scaling."""
    per_side = n // 2
    out: list[dict] = []
    for side in ("before", "after"):
        cands, _ = menu_v07.generate_windows(raw[side], case[side], side, incumbent_mod, decouple_headers=True)
        # Prefer diverse non-overlapping single-block or multi-block windows sorted deterministically by byte_start
        # so we can always reach exact N=24 (12 per side) on real documents!
        q_terms = incumbent_mod.terms(case["question"])
        s_terms = incumbent_mod.terms(case["subject"])
        for c in cands:
            hits = incumbent_mod.terms(c["text"])
            h_hits = q_terms & incumbent_mod.terms(c["heading"])
            c["score"] = 4 * len(q_terms & hits) + 2 * len(h_hits) + len(s_terms & hits)
            c["facet"] = c["heading"][:80] or "documentary scope"
        # Pick smallest distinct blocks first if needed to guarantee 12 non-overlapping regions per side
        single_blks = [c for c in cands if c["block_count"] == 1]
        single_blks.sort(key=lambda c: (-c["score"], c["evidence"]["byte_start"]))
        chosen = []
        for c in single_blks:
            lo, hi = c["evidence"]["byte_start"], c["evidence"]["byte_end"]
            if any(lo < x["evidence"]["byte_end"] and x["evidence"]["byte_start"] < hi for x in chosen):
                continue
            chosen.append(c)
            if len(chosen) == per_side:
                break
        # If document has fewer than per_side distinct blocks (e.g. r03 or r06), pad from multi-block windows
        if len(chosen) < per_side:
            for c in sorted(cands, key=lambda x: (-x["score"], x["evidence"]["byte_start"])):
                if c not in chosen:
                    chosen.append(c)
                    if len(chosen) == per_side:
                        break
        out.extend(chosen[:per_side])
    return out


def main():
    pins = verify_frozen_pins()
    out_dir = ROOT_WTNS007 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns007-bench-") as tmp:
        with ZipFile(CANDIDATE / "source.zip") as zf:
            for name in ("incumbent_propose.py", "evidence_menu.py"):
                (Path(tmp) / name).write_bytes(zf.read(name))
        sys.path.insert(0, tmp)
        incumbent_mod = importlib.import_module("incumbent_propose")
        menu_mod = importlib.import_module("evidence_menu")

        p005 = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
        cases005 = cases_from(p005)
        raw005 = {cid: sources_for(c, p005.parent.resolve()) for cid, c in cases005.items()}

        # 1. Controlled exact-N proposer scaling (N = 4, 8, 12, 16, 20, 24)
        controlled_curve = []
        for n in REGION_SWEEP:
            k8_times = []
            lex_times = []
            k8_peak = 0
            actual_counts = []
            for cid, case in cases005.items():
                raw = raw005[cid]
                exact_menu = build_exact_n_real_menu(case, raw, incumbent_mod, n)
                actual_counts.append(len(exact_menu))

                # Warmup
                run_arm(FROZEN_PROPOSER_ARM, case, raw, exact_menu, incumbent_mod, menu_mod)
                run_arm("frozen_lexical", case, raw, exact_menu, incumbent_mod, menu_mod)

                for _ in range(TIMING_REPEATS):
                    t0 = perf_counter_ns()
                    run_arm(FROZEN_PROPOSER_ARM, case, raw, exact_menu, incumbent_mod, menu_mod)
                    k8_times.append((perf_counter_ns() - t0) / 1e6)

                    t1 = perf_counter_ns()
                    run_arm("frozen_lexical", case, raw, exact_menu, incumbent_mod, menu_mod)
                    lex_times.append((perf_counter_ns() - t1) / 1e6)

                tracemalloc.start()
                run_arm(FROZEN_PROPOSER_ARM, case, raw, exact_menu, incumbent_mod, menu_mod)
                _, pk = tracemalloc.get_traced_memory()
                tracemalloc.stop()
                k8_peak = max(k8_peak, pk)

            controlled_curve.append({
                "target_regions_n": n,
                "actual_regions_min": min(actual_counts),
                "actual_regions_max": max(actual_counts),
                "obligation_ranked_k8_p50_ms": round(median(k8_times), 3),
                "obligation_ranked_k8_p95_ms": round(p95_nearest_rank(k8_times), 3),
                "frozen_lexical_p50_ms": round(median(lex_times), 3),
                "frozen_lexical_p95_ms": round(p95_nearest_rank(lex_times), 3),
                "k8_vs_lexical_ratio_p50": round(median(k8_times) / max(1e-6, median(lex_times)), 1),
                "k8_peak_traced_bytes": k8_peak,
            })

        # Fit empirical scaling exponent alpha from N=4 to N=24: t(24)/t(4) = (24/4)^alpha
        t4 = controlled_curve[0]["obligation_ranked_k8_p50_ms"]
        t24 = controlled_curve[-1]["obligation_ranked_k8_p50_ms"]
        empirical_alpha = round(math.log(max(1e-6, t24) / max(1e-6, t4)) / math.log(24.0 / 4.0), 3)

        # 2. End-to-end WTNS-007 (menu + frozen proposer) scaling across REGION_LIMIT sweep
        e2e_curve = []
        orig_limit = menu_v07.REGION_LIMIT
        try:
            for n in REGION_SWEEP:
                menu_v07.REGION_LIMIT = n
                m_times, p_times, e_times = [], [], []
                m_peak, p_peak = 0, 0
                reg_counts = []
                tok_charges = []
                for cid, case in cases005.items():
                    raw = raw005[cid]
                    rows, tr = menu_v07.select_v07(case, raw, incumbent_mod, MAX_TOKENS, True, True, True)
                    run_arm(FROZEN_PROPOSER_ARM, case, raw, rows, incumbent_mod, menu_mod)
                    reg_counts.append(len(rows))
                    tok_charges.append(tr["token_charge"])

                    for _ in range(TIMING_REPEATS):
                        t0 = perf_counter_ns()
                        r2, _ = menu_v07.select_v07(case, raw, incumbent_mod, MAX_TOKENS, True, True, True)
                        t1 = perf_counter_ns()
                        run_arm(FROZEN_PROPOSER_ARM, case, raw, r2, incumbent_mod, menu_mod)
                        t2 = perf_counter_ns()
                        m_times.append((t1 - t0) / 1e6)
                        p_times.append((t2 - t1) / 1e6)
                        e_times.append((t2 - t0) / 1e6)

                    tracemalloc.start()
                    menu_v07.select_v07(case, raw, incumbent_mod, MAX_TOKENS, True, True, True)
                    _, mp = tracemalloc.get_traced_memory()
                    tracemalloc.stop()
                    m_peak = max(m_peak, mp)

                    tracemalloc.start()
                    run_arm(FROZEN_PROPOSER_ARM, case, raw, rows, incumbent_mod, menu_mod)
                    _, pp = tracemalloc.get_traced_memory()
                    tracemalloc.stop()
                    p_peak = max(p_peak, pp)

                e2e_curve.append({
                    "region_cap_n": n,
                    "actual_regions_mean": round(sum(reg_counts) / len(reg_counts), 2),
                    "actual_regions_max": max(reg_counts),
                    "mean_token_charge": round(sum(tok_charges) / len(tok_charges), 1),
                    "menu_p50_ms": round(median(m_times), 3),
                    "menu_p95_ms": round(p95_nearest_rank(m_times), 3),
                    "proposer_p50_ms": round(median(p_times), 3),
                    "proposer_p95_ms": round(p95_nearest_rank(p_times), 3),
                    "e2e_p50_ms": round(median(e_times), 3),
                    "e2e_p95_ms": round(p95_nearest_rank(e_times), 3),
                    "menu_peak_traced_bytes": m_peak,
                    "proposer_peak_traced_bytes": p_peak,
                })
        finally:
            menu_v07.REGION_LIMIT = orig_limit

        n24_ctrl = controlled_curve[-1]
        n24_e2e = e2e_curve[-1]
        ceiling_checks = {
            "menu_p50_pass": n24_e2e["menu_p50_ms"] <= RUNTIME_CEILINGS_MS["menu_p50_ms_max"],
            "menu_p95_pass": n24_e2e["menu_p95_ms"] <= RUNTIME_CEILINGS_MS["menu_p95_ms_max"],
            "proposer_exact_n24_p50_pass": n24_ctrl["obligation_ranked_k8_p50_ms"] <= RUNTIME_CEILINGS_MS["proposer_exact_n24_p50_ms_max"],
            "proposer_exact_n24_p95_pass": n24_ctrl["obligation_ranked_k8_p95_ms"] <= RUNTIME_CEILINGS_MS["proposer_exact_n24_p95_ms_max"],
            "e2e_bounded_24_p50_pass": n24_e2e["e2e_p50_ms"] <= RUNTIME_CEILINGS_MS["e2e_bounded_24_p50_ms_max"],
            "e2e_bounded_24_p95_pass": n24_e2e["e2e_p95_ms"] <= RUNTIME_CEILINGS_MS["e2e_bounded_24_p95_ms_max"],
        }
        ceiling_checks["all_ceilings_passed"] = all(ceiling_checks.values())

        report = {
            "schema": "wtns007.runtime_scaling.v1",
            "pins": pins,
            "operational_runtime_ceilings_ms": RUNTIME_CEILINGS_MS,
            "controlled_exact_n_proposer_scaling": controlled_curve,
            "empirical_proposer_scaling_exponent_n4_to_n24": empirical_alpha,
            "e2e_region_cap_scaling": e2e_curve,
            "ceiling_checks": ceiling_checks,
        }

        out_path = out_dir / "runtime_scaling_v07.json"
        out_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

        print("\n=== Controlled Exact-N Frozen Proposer Scaling (WTNS-005 primary 6 cases) ===")
        print(f"{'N':>3s} | {'Act':>5s} | {'k8 p50ms':>8s} | {'k8 p95ms':>8s} | {'lex p50ms':>9s} | {'k8/lex':>7s} | {'k8 PeakKB':>9s}")
        print("-" * 66)
        for r in controlled_curve:
            print(
                f"{r['target_regions_n']:3d} | {r['actual_regions_min']:2d}-{r['actual_regions_max']:2d} | "
                f"{r['obligation_ranked_k8_p50_ms']:8.2f} | {r['obligation_ranked_k8_p95_ms']:8.2f} | "
                f"{r['frozen_lexical_p50_ms']:9.2f} | {r['k8_vs_lexical_ratio_p50']:6.1f}x | "
                f"{r['k8_peak_traced_bytes']/1024:9.1f}"
            )
        print(f"Empirical frozen obligation_ranked_k8 scaling exponent (N=4->24): alpha = {empirical_alpha}")

        print("\n=== End-to-End Bounded Menu + Frozen Proposer Scaling (TOKEN_LIMIT=2048) ===")
        print(f"{'Cap':>3s} | {'MeanR':>5s} | {'MaxR':>4s} | {'MeanTok':>7s} | {'Menu p50':>8s} | {'Menu p95':>8s} | {'Prop p50':>8s} | {'E2E p50':>8s} | {'E2E p95':>8s}")
        print("-" * 82)
        for r in e2e_curve:
            print(
                f"{r['region_cap_n']:3d} | {r['actual_regions_mean']:5.2f} | {r['actual_regions_max']:4d} | "
                f"{r['mean_token_charge']:7.1f} | {r['menu_p50_ms']:8.2f} | {r['menu_p95_ms']:8.2f} | "
                f"{r['proposer_p50_ms']:8.2f} | {r['e2e_p50_ms']:8.2f} | {r['e2e_p95_ms']:8.2f}"
            )

        print(f"\nCeiling Checks: {json.dumps(ceiling_checks, indent=2)}")
        print(f"Saved: {out_path}")


if __name__ == "__main__":
    main()
