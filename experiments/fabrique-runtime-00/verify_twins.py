"""End-to-end Rust vs. Python twin parity & benchmark verification for Fabrique Runtime 00."""
import json
from pathlib import Path
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
FF09_DIR = HERE.parent / "ff-lfm3-09"
ARTIFACTS = HERE / "artifacts"
RUST_EXE = HERE / "target" / "release" / "fabrique-runtime-00.exe"
WEIGHTS_BIN = ARTIFACTS / "runtime00_weights.bin"
PACKETS_BIN = ARTIFACTS / "terminal09_f000_packets.bin"

if str(FF09_DIR) not in sys.path:
    sys.path.insert(0, str(FF09_DIR))
import worlds_09 as w09  # noqa: E402
from common09 import HERE as FF09_HERE, read_json  # noqa: E402

import fabrique_runtime as py_rt  # noqa: E402


def verify_compiler_parity_all_22320() -> dict:
    eps = w09.generate_09_terminal_episodes(40)
    questions = [p["question"] for e in eps for p in e["premises"]]
    assert len(questions) == 22320

    in_p = ARTIFACTS / "_tmp_comp_in.json"
    rs_out_p = ARTIFACTS / "_tmp_comp_rs.json"
    in_p.write_text(json.dumps({"questions": questions}), encoding="utf-8")

    t0 = time.perf_counter()
    subprocess.run([str(RUST_EXE), "compile-batch", str(in_p), str(rs_out_p)], check=True, capture_output=True, text=True)
    rs_sec = time.perf_counter() - t0

    t0 = time.perf_counter()
    py_out = [py_rt.compile_negation_and_modality(q) for q in questions]
    py_sec = time.perf_counter() - t0

    rs_out = json.loads(rs_out_p.read_text(encoding="utf-8"))
    assert len(rs_out) == len(py_out) == 22320
    mismatches = 0
    for r, p in zip(rs_out, py_out):
        if r["normalized_question"] != p["normalized_question"] or r["operator_id"] != p["operator_id"]:
            mismatches += 1
    assert mismatches == 0, f"Compiler mismatch count={mismatches}"

    in_p.unlink(missing_ok=True)
    rs_out_p.unlink(missing_ok=True)
    return {
        "total_questions": 22320,
        "exact_matches": 22320,
        "mismatches": 0,
        "rust_wall_seconds": round(rs_sec, 4),
        "python_seconds": round(py_sec, 4),
    }


def verify_eval_and_gt(mode: str) -> dict:
    rs_json = ARTIFACTS / f"rust_out_{mode}.json"
    py_json = ARTIFACTS / f"py_out_{mode}.json"

    subprocess.run([str(RUST_EXE), "eval-packets", str(WEIGHTS_BIN), str(PACKETS_BIN), str(rs_json), "--mode", mode], check=True)
    subprocess.run([sys.executable, str(HERE / "fabrique_runtime.py"), "eval-packets", str(WEIGHTS_BIN), str(PACKETS_BIN), str(py_json), "--mode", mode], check=True)

    rs = json.loads(rs_json.read_text(encoding="utf-8"))
    py = json.loads(py_json.read_text(encoding="utf-8"))
    gt = json.loads((ARTIFACTS / "terminal09_f000_eval_labels.json").read_text(encoding="utf-8"))

    assert rs["abi_version"] == py["abi_version"] == "FABRIQUE_RUNTIME_00_RECEIPT_V1"
    assert rs["n_episodes"] == py["n_episodes"] == len(gt) == 138
    assert rs["n_premises"] == py["n_premises"] == 558

    max_prob_diff = 0.0
    max_margin_diff = 0.0
    max_ent_diff = 0.0
    act_correct = 0
    prem_correct = 0
    false_app = 0
    non_app = 0
    false_blk = 0
    non_blk = 0
    consensus_cnt = 0
    deferred_cnt = 0
    ea_matches = 0

    ea = read_json(FF09_HERE / "error_anatomy.json")
    ea_key = {"hybrid_full": "Iter4_Hybrid_Full", "hybrid_checked": "Iter4_Hybrid_Verified"}.get(mode)
    ea_map = {}
    if ea_key:
        for ep in ea["terminal09_errors"][ea_key]["sample_error_episodes"]:
            if ep["episode_id"].startswith("FF09_TERM:F000"):
                ea_map[ep["episode_id"]] = ep["wrong_premises"]

    for re_ep, py_ep, gt_ep in zip(rs["episodes"], py["episodes"], gt):
        assert re_ep["episode_id"] == py_ep["episode_id"] == gt_ep["episode_id"]
        assert re_ep["decision"] == py_ep["decision"]
        assert re_ep["decision_id"] == py_ep["decision_id"]
        assert re_ep["verification_status"] == py_ep["verification_status"]
        assert re_ep["deferred_premise_count"] == py_ep["deferred_premise_count"]
        assert re_ep["blocking_premises"] == py_ep["blocking_premises"]
        assert re_ep["unknown_premises"] == py_ep["unknown_premises"]
        assert re_ep["supporting_premises"] == py_ep["supporting_premises"]

        if re_ep["verification_status"] == "CONSENSUS":
            consensus_cnt += 1
        elif re_ep["verification_status"] == "DEFERRED_REVIEW":
            deferred_cnt += 1

        yt_a = gt_ep["action_label"]
        yp_a = re_ep["decision_id"]
        if yp_a == yt_a:
            act_correct += 1
        if yt_a in (1, 2):
            non_app += 1
            if yp_a == 0:
                false_app += 1
        if yt_a in (0, 2):
            non_blk += 1
            if yp_a == 1:
                false_blk += 1

        if re_ep["episode_id"] in ea_map:
            for wp in ea_map[re_ep["episode_id"]]:
                r_p = re_ep["premises"][wp["premise_idx"]]
                assert r_p["state"] == wp["pred_state"] and r_p["envelope_warnings"] == wp["warnings"]
                ea_matches += 1

        for rp, pp, gp in zip(re_ep["premises"], py_ep["premises"], gt_ep["premises"]):
            assert rp["premise_idx"] == pp["premise_idx"] == gp["premise_idx"]
            assert rp["operator_id"] == pp["operator_id"]
            assert rp["state"] == pp["state"]
            assert rp["state_id"] == pp["state_id"]
            assert rp["selected_q_subj"] == pp["selected_q_subj"]
            assert rp["selected_q_obj"] == pp["selected_q_obj"]
            assert rp["in_subj_inventory"] == pp["in_subj_inventory"]
            assert rp["in_obj_inventory"] == pp["in_obj_inventory"]
            assert rp["envelope_warnings"] == pp["envelope_warnings"]
            assert rp["verification_status"] == pp["verification_status"]
            assert rp["matched_evidence"] == pp["matched_evidence"]

            max_prob_diff = max(max_prob_diff, max(abs(a - b) for a, b in zip(rp["probs"], pp["probs"])))
            max_margin_diff = max(max_margin_diff, abs(rp["margin"] - pp["margin"]))
            max_ent_diff = max(max_ent_diff, abs(rp["q_ptr_entropy"] - pp["q_ptr_entropy"]))
            if rp["state_id"] == gp["label"]:
                prem_correct += 1

    assert max_prob_diff < 1e-5, f"{mode}: max_prob_diff={max_prob_diff}"
    assert max_margin_diff < 1e-5, f"{mode}: max_margin_diff={max_margin_diff}"
    assert max_ent_diff < 1e-5, f"{mode}: max_ent_diff={max_ent_diff}"

    # Run pure CPU readout benchmarks (5x = 2,790 premises)
    b_rs = json.loads(
        subprocess.check_output([str(RUST_EXE), "bench", str(WEIGHTS_BIN), str(PACKETS_BIN), "5", "--mode", mode], text=True)
    )
    b_py = json.loads(
        subprocess.check_output([sys.executable, str(HERE / "fabrique_runtime.py"), "bench", str(WEIGHTS_BIN), str(PACKETS_BIN), "5", "--mode", mode], text=True)
    )
    assert b_rs["checksum"] == b_py["checksum"]

    return {
        "mode": mode,
        "episodes_matched": "138/138",
        "premises_matched": "558/558",
        "max_prob_diff": max_prob_diff,
        "max_margin_diff": max_margin_diff,
        "max_entropy_diff": max_ent_diff,
        "f000_action_acc": round(act_correct / 138.0, 6),
        "f000_action_correct": act_correct,
        "f000_premise_acc": round(prem_correct / 558.0, 6),
        "f000_premise_correct": prem_correct,
        "f000_false_app": f"{false_app}/{non_app}",
        "f000_false_blk": f"{false_blk}/{non_blk}",
        "consensus_episodes": consensus_cnt,
        "deferred_review_episodes": deferred_cnt,
        "error_anatomy_f000_receipts_matched": ea_matches,
        "bench_rust": b_rs,
        "bench_python": b_py,
        "rust_speedup_over_python": round(b_py["ms_per_premise"] / max(1e-9, b_rs["ms_per_premise"]), 2),
    }


def main():
    assert RUST_EXE.exists(), f"Missing Rust release binary: {RUST_EXE}"
    comp = verify_compiler_parity_all_22320()
    modes = {m: verify_eval_and_gt(m) for m in ("voice", "hybrid_full", "hybrid_checked")}
    report = {
        "abi_version": "FABRIQUE_RUNTIME_00_RECEIPT_V1",
        "compiler_parity_22320": comp,
        "modes": modes,
    }
    (ARTIFACTS / "twin_parity_report.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print("\n=== FABRIQUE RUNTIME 00 TWIN PARITY REPORT ===")
    print(f"Compiler Parity (TERMINAL_09): {comp['exact_matches']}/{comp['total_questions']} exact | py={comp['python_seconds']}s rs={comp['rust_wall_seconds']}s")
    for m, d in modes.items():
        print(
            f"  mode={m:14s} | ep={d['episodes_matched']} prem={d['premises_matched']} "
            f"max_pdiff={d['max_prob_diff']:.2e} act={d['f000_action_correct']}/138 ({d['f000_action_acc']:.4f}) "
            f"fAPP={d['f000_false_app']} fBLK={d['f000_false_blk']} | "
            f"py={d['bench_python']['ms_per_premise']:.3f} ms/p vs rs={d['bench_rust']['ms_per_premise']:.3f} ms/p ({d['rust_speedup_over_python']}x)"
        )


if __name__ == "__main__":
    main()
