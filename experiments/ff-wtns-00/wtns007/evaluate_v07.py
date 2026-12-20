"""WTNS-007: Menu Admission Repair Ablation Evaluator & Verifier Boundary Check.

Evaluates 4 menu arms while keeping the frozen WTNS-006 proposer (`obligation_ranked_k8`
in `wtns006/proposer_v06.py`) 100% FIXED and UNCHANGED:
  1. `wtns005_baseline`     — unchanged frozen WTNS-005 contextual menu
  2. `r1_header_decouple`   — R1 only (decoupled/deduplicated heading budget + table body cap)
  3. `r1_r2_anti_occlusion` — R1 + R2 (exact-budget interval subsumption + gentler length norm)
  4. `wtns007_full_repairs` — R1 + R2 + R3 (+ strictly bounded cross-heading windows)

Slices (strictly separated, DEVELOPMENT material only):
  - `wtns005_primary_matched` (6 WTNS-005 families, capped at exact incumbent actual spend/case)
  - `wtns005_primary_full`    (6 WTNS-005 families, 2,048 tokens)
  - `wtns003_full`            (5 WTNS-003 families, 2,048 tokens)
  - `wtns004_full`            (4 WTNS-004 families, 2,048 tokens)
"""
from __future__ import annotations

from collections import Counter
import importlib
import json
import math
from pathlib import Path
from statistics import median
import subprocess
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

from contract import CANDIDATE, MAX_TOKENS, arm_manifests, cases_from, covers, digest, load, sources_for  # noqa: E402
from evaluate_v06 import (  # noqa: E402
    FROZEN_VERIFIER_EXE,
    normalize_wtns003_004_ref_record,
    score_case_arm,
    verify_with_frozen_rust_verifier,
)
from proposer_v06 import run_arm  # noqa: E402
from menu_v07 import select_v07  # noqa: E402

ARMS_V07 = (
    "wtns005_baseline",
    "r1_header_decouple",
    "r1_r2_anti_occlusion",
    "wtns007_full_repairs",
)
FROZEN_PROPOSER_ARM = "obligation_ranked_k8"
TIMING_REPEATS = 9


def verify_frozen_pins() -> dict:
    """Verify unchanged WTNS-005 archive pins AND unchanged WTNS-006 frozen proposer pin."""
    wtns005_pins = arm_manifests()
    wtns006_freeze_path = ROOT_WTNS006 / "artifacts" / "wtns006_candidate_freeze_v01.json"
    freeze_doc = json.loads(wtns006_freeze_path.read_text(encoding="utf-8"))
    proposer_path = ROOT_WTNS006 / "proposer_v06.py"
    actual_sha = digest(proposer_path.read_bytes())
    expected_sha = freeze_doc["source_files"]["proposer_v06.py"]["sha256"]
    if actual_sha != expected_sha:
        raise RuntimeError(
            f"WTNS-006 frozen proposer tampered! expected={expected_sha} actual={actual_sha}"
        )
    return {
        "wtns005_pins": {str(k): v for k, v in wtns005_pins.items()},
        "wtns006_freeze_manifest_sha256": digest(wtns006_freeze_path.read_bytes()),
        "wtns006_proposer_sha256": actual_sha,
        "frozen_proposer_arm": FROZEN_PROPOSER_ARM,
    }


def load_frozen_wtns005(temp_dir: Path):
    with ZipFile(CANDIDATE / "source.zip") as zf:
        for name in ("incumbent_propose.py", "evidence_menu.py"):
            (temp_dir / name).write_bytes(zf.read(name))
    sys.path.insert(0, str(temp_dir))
    return importlib.import_module("incumbent_propose"), importlib.import_module("evidence_menu")


def run_menu_arm(
    arm: str,
    case: dict,
    raw: dict[str, bytes],
    budget: int,
    incumbent_mod,
    menu_mod,
) -> tuple[list[dict], dict]:
    if arm == "wtns005_baseline":
        return menu_mod.select(case, raw, "context", budget)
    if arm == "r1_header_decouple":
        return select_v07(
            case, raw, incumbent_mod,
            token_limit=budget,
            decouple_headers=True,
            anti_occlusion=False,
            cross_heading=False,
        )
    if arm == "r1_r2_anti_occlusion":
        return select_v07(
            case, raw, incumbent_mod,
            token_limit=budget,
            decouple_headers=True,
            anti_occlusion=True,
            cross_heading=False,
        )
    if arm == "wtns007_full_repairs":
        return select_v07(
            case, raw, incumbent_mod,
            token_limit=budget,
            decouple_headers=True,
            anti_occlusion=True,
            cross_heading=True,
        )
    raise ValueError(f"unknown WTNS-007 arm: {arm}")


def p95_nearest_rank(values: list[float]) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    return ordered[math.ceil(len(ordered) * 0.95) - 1]


def aggregate_v07_slice(
    case_scores: dict[str, dict],
    menu_traces: dict[str, dict],
    menu_timings_ms: list[float],
    proposer_timings_ms: list[float],
    e2e_timings_ms: list[float],
    menu_peak_bytes: int,
    proposer_peak_bytes: int,
) -> dict:
    sums = Counter()
    for sc in case_scores.values():
        sums.update(sc["counts"])

    total_menu_tokens = sum(tr["token_charge"] for tr in menu_traces.values())
    total_menu_regions = sum(sum(tr["regions_by_side"].values()) for tr in menu_traces.values())
    total_menu_deferred = sum(len(tr["deferred_structural_units"]) for tr in menu_traces.values())
    total_ctx_overhead = sum(tr.get("contextual_overhead_tokens", 0) for tr in menu_traces.values())

    cited_b = sums["cited_unique_bytes"]
    inter_b = sums["intersection_bytes"]
    union_b = sums["union_bytes"]
    gold_cov_b = sums["gold_covered_bytes"]
    ext_b = sums["extraneous_bytes"]
    nh_spans = sums["non_header_spans"]
    ov_spans = sums["spans_overlapping_ref"]

    return {
        **dict(sums),
        "menu_token_charge_total": total_menu_tokens,
        "menu_contextual_overhead_total": total_ctx_overhead,
        "menu_regions_total": total_menu_regions,
        "menu_deferred_total": total_menu_deferred,
        "span_iou": round(inter_b / max(1, union_b), 4),
        "byte_precision": round(inter_b / max(1, cited_b), 4),
        "extraneous_byte_rate": round(ext_b / max(1, cited_b), 4),
        "span_tightness_vs_covered_gold": round(cited_b / max(1, gold_cov_b), 2) if gold_cov_b > 0 else None,
        "non_header_span_precision": round(ov_spans / max(1, nh_spans), 4),
        "menu_median_ms": round(median(menu_timings_ms), 3) if menu_timings_ms else 0.0,
        "menu_p95_ms": round(p95_nearest_rank(menu_timings_ms), 3),
        "proposer_median_ms": round(median(proposer_timings_ms), 3) if proposer_timings_ms else 0.0,
        "proposer_p95_ms": round(p95_nearest_rank(proposer_timings_ms), 3),
        "e2e_median_ms": round(median(e2e_timings_ms), 3) if e2e_timings_ms else 0.0,
        "e2e_p95_ms": round(p95_nearest_rank(e2e_timings_ms), 3),
        "menu_peak_python_traced_bytes": menu_peak_bytes,
        "proposer_peak_python_traced_bytes": proposer_peak_bytes,
    }


def compute_paired_family_deltas(cases: dict, base_details: dict, cand_details: dict) -> dict:
    """Compute paired question & family improvements (WTNS-005 PROTOCOL.md rule)."""
    by_family: dict[str, list[dict]] = {}
    for cid, case in cases.items():
        fam = case.get("family", cid)
        b = base_details[cid]["counts"]
        c = cand_details[cid]["counts"]
        by_family.setdefault(fam, []).append({
            "case_id": cid,
            "delta_witness_menu": c["witness_menu_complete"] - b["witness_menu_complete"],
            "delta_witness_typed": c["witness_typed_cited"] - b["witness_typed_cited"],
            "delta_excerpts_menu": c["excerpts_menu_admitted"] - b["excerpts_menu_admitted"],
            "delta_excerpts_typed": c["excerpts_typed_cited"] - b["excerpts_typed_cited"],
            "delta_adverse_menu": c["adverse_menu_admitted"] - b["adverse_menu_admitted"],
            "delta_adverse_typed": c["adverse_typed_cited"] - b["adverse_typed_cited"],
            "delta_conflict_typed": c["conflict_typed_cited"] - b["conflict_typed_cited"],
            "delta_claims_typed": c["claims_typed_cited"] - b["claims_typed_cited"],
        })

    fam_summary = {}
    for fam, rows in sorted(by_family.items()):
        fam_summary[fam] = {
            k: round(sum(r[k] for r in rows) / len(rows), 4)
            for k in rows[0] if k != "case_id"
        }

    def tally(metric: str) -> dict:
        vals = [f[metric] for f in fam_summary.values()]
        return {
            "family_mean": round(sum(vals) / max(1, len(vals)), 4),
            "gains": sum(1 for v in vals if v > 0),
            "regressions": sum(1 for v in vals if v < 0),
            "ties": sum(1 for v in vals if v == 0),
        }

    return {
        "by_family": fam_summary,
        "summary": {
            m: tally(m)
            for m in (
                "delta_witness_menu",
                "delta_witness_typed",
                "delta_excerpts_menu",
                "delta_excerpts_typed",
                "delta_adverse_menu",
                "delta_adverse_typed",
                "delta_conflict_typed",
                "delta_claims_typed",
            )
        },
    }


def main():
    pins = verify_frozen_pins()
    out_dir = ROOT_WTNS007 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns007-eval-") as tmp:
        incumbent_mod, menu_mod = load_frozen_wtns005(Path(tmp))

        # Load all 3 opened DEVELOPMENT packets (never opening any fresh packet!)
        p005 = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
        r005 = load(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json"))["cases"]
        pred005 = load(Path(r"D:\wtns005-qualification\run-v01\predictions.json"))["cases"]
        cases005 = cases_from(p005)
        raw005 = {cid: sources_for(c, p005.parent.resolve()) for cid, c in cases005.items()}
        matched_budgets005 = {
            cid: int(pred005[cid]["incumbent"]["trace"]["token_charge"])
            for cid in cases005
        }

        p003 = Path(r"D:\wtns004\opened-input\packet.json")
        cases003 = {c["id"]: c for c in json.loads(p003.read_bytes())["cases"]}
        raw003 = {cid: menu_mod.read_sources(c, p003.parent.resolve()) for cid, c in cases003.items()}
        r003 = {cid: normalize_wtns003_004_ref_record(c, raw003[cid]) for cid, c in cases003.items()}

        p004 = Path(r"D:\wtns004\fresh\packet.json")
        cases004 = {c["id"]: c for c in json.loads(p004.read_bytes())["cases"]}
        raw004 = {cid: menu_mod.read_sources(c, p004.parent.resolve()) for cid, c in cases004.items()}
        r004 = {cid: normalize_wtns003_004_ref_record(c, raw004[cid]) for cid, c in cases004.items()}

        slices = {
            "wtns005_primary_matched": (cases005, raw005, r005, p005.parent.resolve(), matched_budgets005),
            "wtns005_primary_full": (cases005, raw005, r005, p005.parent.resolve(), {cid: MAX_TOKENS for cid in cases005}),
            "wtns003_full": (cases003, raw003, r003, p003.parent.resolve(), {cid: MAX_TOKENS for cid in cases003}),
            "wtns004_full": (cases004, raw004, r004, p004.parent.resolve(), {cid: MAX_TOKENS for cid in cases004}),
        }

        report = {
            "schema": "wtns007.ablation_results.v1",
            "pins": pins,
            "matched_budgets_wtns005": matched_budgets005,
            "slices": {},
            "paired_family_comparisons": {},
            "verifier_boundary_checks": {},
        }

        for slice_name, (s_cases, s_raw, s_refs, s_root, s_budgets) in slices.items():
            slice_out = {"arms": {}, "case_details": {}, "menu_traces": {}}
            for arm in ARMS_V07:
                case_scores = {}
                menu_traces = {}
                menu_timings = []
                proposer_timings = []
                e2e_timings = []
                menu_peak = 0
                proposer_peak = 0

                for cid, case in s_cases.items():
                    raw = s_raw[cid]
                    budget = s_budgets[cid]

                    # Determinism & timing
                    first_rows, first_trace = run_menu_arm(arm, case, raw, budget, incumbent_mod, menu_mod)
                    first_prop = run_arm(FROZEN_PROPOSER_ARM, case, raw, first_rows, incumbent_mod, menu_mod)

                    # Verify budget invariants strictly!
                    assert first_trace["token_charge"] <= budget, (
                        f"token budget exceeded on {slice_name}/{arm}/{cid}: {first_trace['token_charge']} > {budget}"
                    )
                    assert len(first_rows) <= 24, f"region limit exceeded on {slice_name}/{arm}/{cid}"

                    for _ in range(TIMING_REPEATS):
                        t0 = perf_counter_ns()
                        r_rows, r_trace = run_menu_arm(arm, case, raw, budget, incumbent_mod, menu_mod)
                        t1 = perf_counter_ns()
                        r_prop = run_arm(FROZEN_PROPOSER_ARM, case, raw, r_rows, incumbent_mod, menu_mod)
                        t2 = perf_counter_ns()

                        menu_timings.append((t1 - t0) / 1e6)
                        proposer_timings.append((t2 - t1) / 1e6)
                        e2e_timings.append((t2 - t0) / 1e6)

                        assert r_rows == first_rows, f"non-deterministic menu on {slice_name}/{arm}/{cid}"
                        assert r_prop == first_prop, f"non-deterministic proposer on {slice_name}/{arm}/{cid}"

                    tracemalloc.start()
                    run_menu_arm(arm, case, raw, budget, incumbent_mod, menu_mod)
                    _, m_pk = tracemalloc.get_traced_memory()
                    tracemalloc.stop()
                    menu_peak = max(menu_peak, m_pk)

                    tracemalloc.start()
                    run_arm(FROZEN_PROPOSER_ARM, case, raw, first_rows, incumbent_mod, menu_mod)
                    _, p_pk = tracemalloc.get_traced_memory()
                    tracemalloc.stop()
                    proposer_peak = max(proposer_peak, p_pk)

                    # Compute contextual overhead tokens accurately for baseline & v07
                    if arm == "wtns005_baseline":
                        ctx_ov = sum(
                            sum(menu_mod.tokens(raw[r["side"]][c["byte_start"]:c["byte_end"]].decode("utf-8"))
                                for c in r.get("context", []))
                            for r in first_rows
                        )
                    else:
                        ctx_ov = sum(r.get("contextual_overhead", 0) for r in first_rows)

                    first_trace = dict(first_trace)
                    first_trace["contextual_overhead_tokens"] = ctx_ov
                    first_trace["budget_limit"] = budget
                    first_trace["underfill_tokens"] = budget - first_trace["token_charge"]
                    first_trace["cross_heading_regions"] = sum(1 for r in first_rows if r.get("cross_heading"))
                    menu_traces[cid] = first_trace

                    sc = score_case_arm(case, raw, s_refs[cid], first_rows, first_prop)
                    # Record exact menu-admitted excerpt IDs for fine-grained repair attribution
                    menu_iv = {"before": [], "after": []}
                    for r in first_rows:
                        s = r["side"]
                        menu_iv[s].append((r["evidence"]["byte_start"], r["evidence"]["byte_end"]))
                        for c in r.get("context", []):
                            menu_iv[s].append((c["byte_start"], c["byte_end"]))
                    sc["menu_admitted_ids"] = sorted(
                        e["id"] for e in s_refs[cid]["excerpts"]
                        if covers(raw[e["side"]], menu_iv[e["side"]], e["start"], e["end"])
                    )
                    case_scores[cid] = sc

                    # Run unchanged frozen Rust verifier on primary_matched & primary_full for all arms
                    if slice_name in ("wtns005_primary_matched", "wtns005_primary_full"):
                        v_check = verify_with_frozen_rust_verifier(case, s_root, first_prop)
                        assert v_check["rejected_proposals"] == 0, f"verifier rejected on {slice_name}/{arm}/{cid}"
                        assert v_check["all_proposals_state3_proposed"]
                        assert v_check["zero_state4_documentary_promotions"]
                        assert v_check["zero_state5_governing_promotions"]
                        report["verifier_boundary_checks"].setdefault(slice_name, {}).setdefault(arm, {})[cid] = v_check

                slice_out["arms"][arm] = aggregate_v07_slice(
                    case_scores, menu_traces, menu_timings, proposer_timings, e2e_timings, menu_peak, proposer_peak
                )
                slice_out["case_details"][arm] = case_scores
                slice_out["menu_traces"][arm] = menu_traces

            report["slices"][slice_name] = slice_out
            report["paired_family_comparisons"][slice_name] = compute_paired_family_deltas(
                s_cases,
                slice_out["case_details"]["wtns005_baseline"],
                slice_out["case_details"]["wtns007_full_repairs"],
            )

    out_path = out_dir / "wtns007_ablation_results_v01.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    # Print crisp ablation tables
    for s_name, s_data in report["slices"].items():
        print(f"\n==================== SLICE: {s_name} ====================")
        hdr = (
            f"{'Arm':22s} | {'Wit(M/T)':8s} | {'Ex(M/T/Tot)':11s} | {'Adv(M/T/Tot)':12s} | "
            f"{'Cnf(M/T)':8s} | {'Clm(M/T/Tot)':12s} | {'IoU':5s} | {'Prec':5s} | {'Tight':5s} | "
            f"{'MTok':5s} | {'MenuMs':6s} | {'PropMs':6s}"
        )
        print(hdr)
        print("-" * len(hdr))
        for arm in ARMS_V07:
            a = s_data["arms"][arm]
            wit = f"{a['witness_menu_complete']}/{a['witness_typed_cited']}/{a['cases']}"
            ex = f"{a['excerpts_menu_admitted']}/{a['excerpts_typed_cited']}/{a['excerpts_total']}"
            adv = f"{a['adverse_menu_admitted']}/{a['adverse_typed_cited']}/{a['adverse_total']}"
            cnf = f"{a['conflict_menu_admitted']}/{a['conflict_typed_cited']}/{a['conflict_total']}"
            clm = f"{a['claims_menu_admitted']}/{a['claims_typed_cited']}/{a['claims_total']}"
            tight = f"{a['span_tightness_vs_covered_gold']:.2f}" if a["span_tightness_vs_covered_gold"] is not None else "N/A"
            print(
                f"{arm:22s} | {wit:8s} | {ex:11s} | {adv:12s} | {cnf:8s} | {clm:12s} | "
                f"{a['span_iou']:5.3f} | {a['byte_precision']:5.3f} | {tight:5s} | "
                f"{a['menu_token_charge_total']:5d} | {a['menu_median_ms']:6.2f} | {a['proposer_median_ms']:6.2f}"
            )

    # Print per-case excerpt recovery matrix on primary_matched & primary_full
    for s_name in ("wtns005_primary_matched", "wtns005_primary_full"):
        print(f"\n--- Per-case recovery ({s_name}) ---")
        for cid in sorted(report["slices"][s_name]["case_details"]["wtns005_baseline"]):
            parts = []
            for arm, tag in (
                ("wtns005_baseline", "B"),
                ("r1_header_decouple", "R1"),
                ("r1_r2_anti_occlusion", "R12"),
                ("wtns007_full_repairs", "ALL"),
            ):
                d = report["slices"][s_name]["case_details"][arm][cid]
                tr = report["slices"][s_name]["menu_traces"][arm][cid]
                parts.append(
                    f"{tag}:M={d['menu_admitted_ids']} T={d['typed_cited_ids']} (tok={tr['token_charge']}/{tr['budget_limit']})"
                )
            print(f"  {cid}:")
            for p in parts:
                print(f"    {p}")

    print("\nFrozen Rust Verifier Boundary Checks: ALL PASSED (0 rejected, 100% State 3, 0 State 4/5 promotions)")
    print(f"Saved: {out_path}")


if __name__ == "__main__":
    main()
