"""WTNS-008: Fixed-Menu Ablation Evaluator (WTNS-006 Frozen Proposer vs WTNS-008 Grounded Unopt & Fast).

Holds `wtns007/menu_v07.py` 100% FIXED and compares 3 proposer arms on identical fixed menus:
  1. `wtns006_frozen_k8`      — frozen WTNS-006 `obligation_ranked_k8`
  2. `wtns008_grounded_unopt` — WTNS-008 Decisions A + B (structural contradiction + 3-axis polarity)
  3. `wtns008_grounded_fast`  — WTNS-008 Decisions A + B + C (exact byte-identical semantics + precomputed single pass)

Slices (strictly separated, DEVELOPMENT material only):
  - `wtns005_primary_matched` (6 WTNS-005 families, exact incumbent actual spend per case)
  - `wtns005_primary_full`    (6 WTNS-005 families, 2,048 tokens)
  - `wtns003_full`            (5 WTNS-003 families, 2,048 tokens)
  - `wtns004_full`            (4 WTNS-004 families, 2,048 tokens)
  - `wtns005_oracle_diag`     (Oracle-menu diagnostic on all 15/15 WTNS-005 claims — verifies genuine LoopUS conflict preservation)
"""
from __future__ import annotations

from collections import Counter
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

from contract import CANDIDATE, MAX_TOKENS, arm_manifests, cases_from, digest, load, sources_for  # noqa: E402
from evaluate_v06 import (  # noqa: E402
    aggregate_slice,
    build_oracle_unlabeled_menu,
    normalize_wtns003_004_ref_record,
    score_case_arm,
    verify_with_frozen_rust_verifier,
)
from proposer_v06 import run_arm as run_proposer_v06  # noqa: E402
from menu_v07 import select_v07  # noqa: E402
from proposer_v08 import run_proposer_v08, validate_contradiction_bundle  # noqa: E402

ARMS_V08 = (
    "wtns006_frozen_k8",
    "wtns008_grounded_unopt",
    "wtns008_grounded_fast",
)
TIMING_REPEATS = 9


def verify_all_frozen_pins() -> dict:
    """Verify WTNS-004, WTNS-005, WTNS-006 proposer, AND WTNS-007 menu are 100% unchanged!"""
    pins_004_005 = {str(k): v for k, v in arm_manifests().items()}

    f06 = json.loads((ROOT_WTNS006 / "artifacts" / "wtns006_candidate_freeze_v01.json").read_text(encoding="utf-8"))
    actual_p06 = digest((ROOT_WTNS006 / "proposer_v06.py").read_bytes())
    assert actual_p06 == f06["source_files"]["proposer_v06.py"]["sha256"], "proposer_v06.py modified!"

    d07 = json.loads((ROOT_WTNS007 / "artifacts" / "wtns007_disposition_v01.json").read_text(encoding="utf-8"))
    actual_m07 = digest((ROOT_WTNS007 / "menu_v07.py").read_bytes())
    assert actual_m07 == d07["source_files"]["menu_v07.py"]["sha256"], "menu_v07.py modified!"

    return {
        "wtns004_005_pins": pins_004_005,
        "wtns006_proposer_sha256": actual_p06,
        "wtns007_menu_sha256": actual_m07,
    }


def main():
    pins = verify_all_frozen_pins()
    out_dir = ROOT_WTNS008 / "artifacts"
    out_dir.mkdir(parents=True, exist_ok=True)

    with TemporaryDirectory(prefix="wtns008-eval-") as tmp:
        with ZipFile(CANDIDATE / "source.zip") as zf:
            for name in ("incumbent_propose.py", "evidence_menu.py"):
                (Path(tmp) / name).write_bytes(zf.read(name))
        sys.path.insert(0, tmp)
        incumbent_mod = importlib.import_module("incumbent_propose")
        menu_mod = importlib.import_module("evidence_menu")

        p005 = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
        r005 = load(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json"))["cases"]
        pred005 = load(Path(r"D:\wtns005-qualification\run-v01\predictions.json"))["cases"]
        cases005 = cases_from(p005)
        raw005 = {cid: sources_for(c, p005.parent.resolve()) for cid, c in cases005.items()}
        matched_budgets005 = {cid: int(pred005[cid]["incumbent"]["trace"]["token_charge"]) for cid in cases005}

        p003 = Path(r"D:\wtns004\opened-input\packet.json")
        cases003 = {c["id"]: c for c in json.loads(p003.read_bytes())["cases"]}
        raw003 = {cid: menu_mod.read_sources(c, p003.parent.resolve()) for cid, c in cases003.items()}
        r003 = {cid: normalize_wtns003_004_ref_record(c, raw003[cid]) for cid, c in cases003.items()}

        p004 = Path(r"D:\wtns004\fresh\packet.json")
        cases004 = {c["id"]: c for c in json.loads(p004.read_bytes())["cases"]}
        raw004 = {cid: menu_mod.read_sources(c, p004.parent.resolve()) for cid, c in cases004.items()}
        r004 = {cid: normalize_wtns003_004_ref_record(c, raw004[cid]) for cid, c in cases004.items()}

        # Build FIXED WTNS-007 menus once per slice (held 100% identical across all proposer arms!)
        menus_by_slice = {
            "wtns005_primary_matched": (
                cases005, raw005, r005, p005.parent.resolve(),
                {cid: select_v07(cases005[cid], raw005[cid], incumbent_mod, matched_budgets005[cid], True, True, True)[0] for cid in cases005},
            ),
            "wtns005_primary_full": (
                cases005, raw005, r005, p005.parent.resolve(),
                {cid: select_v07(cases005[cid], raw005[cid], incumbent_mod, MAX_TOKENS, True, True, True)[0] for cid in cases005},
            ),
            "wtns003_full": (
                cases003, raw003, r003, p003.parent.resolve(),
                {cid: select_v07(cases003[cid], raw003[cid], incumbent_mod, MAX_TOKENS, True, True, True)[0] for cid in cases003},
            ),
            "wtns004_full": (
                cases004, raw004, r004, p004.parent.resolve(),
                {cid: select_v07(cases004[cid], raw004[cid], incumbent_mod, MAX_TOKENS, True, True, True)[0] for cid in cases004},
            ),
            "wtns005_oracle_diag": (
                cases005, raw005, r005, p005.parent.resolve(),
                {cid: build_oracle_unlabeled_menu(cases005[cid], raw005[cid], r005[cid], menu_mod, incumbent_mod) for cid in cases005},
            ),
        }

        report = {
            "schema": "wtns008.ablation_results.v1",
            "pins": pins,
            "fast_vs_unopt_exact_equivalence": True,
            "contradiction_contract_invariant_violations": 0,
            "slices": {},
            "verifier_boundary_checks": {},
        }

        for slice_name, (s_cases, s_raw, s_refs, s_root, s_menus) in menus_by_slice.items():
            slice_res = {"arms": {}, "case_details": {}, "contradiction_audit": {}}
            unopt_outputs = {}

            for arm in ARMS_V08:
                case_scores = {}
                timings = []
                peak_mem = 0
                contradiction_count = 0
                grounded_contradiction_count = 0

                for cid, case in s_cases.items():
                    menu_rows = s_menus[cid]
                    raw = s_raw[cid]

                    def _exec():
                        if arm == "wtns006_frozen_k8":
                            return run_proposer_v06("obligation_ranked_k8", case, raw, menu_rows, incumbent_mod, menu_mod)
                        return run_proposer_v08(arm, case, raw, menu_rows)

                    first_out = _exec()
                    for _ in range(TIMING_REPEATS):
                        t0 = perf_counter_ns()
                        rep = _exec()
                        timings.append((perf_counter_ns() - t0) / 1e6)
                        assert rep == first_out, f"non-deterministic on {slice_name}/{arm}/{cid}"

                    tracemalloc.start()
                    _exec()
                    _, pk = tracemalloc.get_traced_memory()
                    tracemalloc.stop()
                    peak_mem = max(peak_mem, pk)

                    # Check exact semantic equivalence between unopt and fast!
                    if arm == "wtns008_grounded_unopt":
                        unopt_outputs[cid] = first_out
                    elif arm == "wtns008_grounded_fast":
                        assert first_out["proposals"] == unopt_outputs[cid]["proposals"], (
                            f"fast != unopt proposals on {slice_name}/{cid}!"
                        )
                        assert first_out["obligation_inventory"] == unopt_outputs[cid]["obligation_inventory"], (
                            f"fast != unopt inventory on {slice_name}/{cid}!"
                        )

                    # Audit contradiction grounding invariant on EVERY emitted proposal!
                    for prop in first_out["proposals"]:
                        if prop["role"] == "contradiction" or prop.get("extended_polarity") == "conflicted":
                            contradiction_count += 1
                            ok, _, _ = validate_contradiction_bundle(prop["evidence_bundle"])
                            if ok:
                                grounded_contradiction_count += 1
                            elif arm.startswith("wtns008"):
                                report["contradiction_contract_invariant_violations"] += 1
                                raise AssertionError(f"WTNS-008 emitted ungrounded contradiction on {slice_name}/{cid}!")

                    case_scores[cid] = score_case_arm(case, raw, s_refs[cid], menu_rows, first_out)

                    # Verify ALL WTNS-008 proposals through frozen Rust verifier on primary_matched, primary_full, oracle_diag!
                    if slice_name in ("wtns005_primary_matched", "wtns005_primary_full", "wtns005_oracle_diag") and arm == "wtns008_grounded_fast":
                        v_check = verify_with_frozen_rust_verifier(case, s_root, first_out)
                        assert v_check["rejected_proposals"] == 0, f"verifier rejected on {slice_name}/{cid}"
                        assert v_check["all_proposals_state3_proposed"]
                        assert v_check["zero_state4_documentary_promotions"]
                        assert v_check["zero_state5_governing_promotions"]
                        report["verifier_boundary_checks"].setdefault(slice_name, {})[cid] = v_check

                slice_res["arms"][arm] = aggregate_slice(case_scores, timings, peak_mem)
                slice_res["case_details"][arm] = case_scores
                slice_res["contradiction_audit"][arm] = {
                    "emitted_contradiction_proposals": contradiction_count,
                    "structurally_grounded_contradictions": grounded_contradiction_count,
                    "ungrounded_contradictions": contradiction_count - grounded_contradiction_count,
                }

            report["slices"][slice_name] = slice_res

    out_path = out_dir / "wtns008_ablation_results_v01.json"
    out_path.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    for s_name, s_data in report["slices"].items():
        print(f"\n==================== SLICE: {s_name} ====================")
        hdr = (
            f"{'Arm':24s} | {'Wit(T)':6s} | {'Ex(R/T/Tot)':11s} | {'Adv(R/T/Tot)':12s} | "
            f"{'Cnf(R/T/M)':10s} | {'Clm(T/Tot)':10s} | {'IoU':5s} | {'Prec':5s} | {'Tight':5s} | "
            f"{'UngrCnf':7s} | {'p50ms':6s}"
        )
        print(hdr)
        print("-" * len(hdr))
        for arm in ARMS_V08:
            a = s_data["arms"][arm]
            ca = s_data["contradiction_audit"][arm]
            wit = f"{a['witness_typed_cited']}/{a['cases']}"
            ex = f"{a['excerpts_raw_cited']}/{a['excerpts_typed_cited']}/{a['excerpts_total']}"
            adv = f"{a['adverse_raw_cited']}/{a['adverse_typed_cited']}/{a['adverse_total']}"
            cnf = f"{a['conflict_raw_cited']}/{a['conflict_typed_cited']}/{a['conflict_menu_admitted']}(/{a['conflict_total']})"
            clm = f"{a['claims_typed_cited']}/{a['claims_total']}"
            tight = f"{a['span_tightness_vs_covered_gold']:.2f}" if a["span_tightness_vs_covered_gold"] is not None else "N/A"
            print(
                f"{arm:24s} | {wit:6s} | {ex:11s} | {adv:12s} | {cnf:10s} | {clm:10s} | "
                f"{a['span_iou']:5.3f} | {a['byte_precision']:5.3f} | {tight:5s} | "
                f"{ca['ungrounded_contradictions']:7d} | {a['median_ms']:6.2f}"
            )

    print("\nExact equivalence (wtns008_grounded_fast == wtns008_grounded_unopt): VERIFIED")
    print("Contradiction contract invariant violations on WTNS-008: 0")
    print("Frozen Rust Verifier Boundary Checks: ALL PASSED (0 rejected, 100% State 3, 0 State 4/5 promotions)")
    print(f"Saved: {out_path}")


if __name__ == "__main__":
    main()
