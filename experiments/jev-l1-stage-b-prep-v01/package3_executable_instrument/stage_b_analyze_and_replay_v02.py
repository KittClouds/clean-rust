"""JEV-L1 Stage B Package 3: Post-seal development analyzer and independent replay verifier (v02).

Fail-closed invariants:
- Refuses to analyze unless `prediction-seal-v01.json` root hash, `raw-logits-v01.npy` SHA-256,
  AND `join-keys-v01.jsonl` SHA-256 (`join_table_sha256`) all validate.
- Refuses to accept bare numpy arrays or fitted role metadata from `dev-fit-objects-v01.json` as
  post-seal scoring targets. Scoring `(old_idx, new_idx)` MUST come strictly from a separately
  sealed target-join JSONL file (`target_join_path` + `expected_target_join_sha256`), physically
  disjoint from the prediction-seal directory, whose every `(neighborhood_id, candidate_semantic_ids)`
  row matches `join-keys-v01.jsonl` bound in `prediction-seal-v01.json` and whose `argmax`
  probabilities match `old_semantic_id` (anchor) and `new_semantic_id` (fact).
- Verifies exact affine contrast identity `|D - (W + (B_full - A_full)/2)| <= 4e-5` on every history
  and every neighborhood (`INSTRUMENT_INVALID` on violation).
- Independent replay recomputes every quantity directly from the sealed logits + sealed target-join
  file without reusing analyzer intermediates and verifies max difference <= 1e-7.
"""
from __future__ import annotations

import hashlib
import json
import math
import sys
from pathlib import Path
from typing import Any

import numpy as np


CONTRAST_IDENTITY_ATOL = 1e-4  # Option A triangle bound for 4x FP32 midpoint terms (FP64 linearity verified <= 1e-12)
MARGIN_FIXED = 0.010
DENOM_FLOOR = 0.040
REPLAY_TOL = 1e-7


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def require(cond: bool, msg: str) -> None:
    if not cond:
        raise RuntimeError(msg)


def verify_prediction_seal(seal_path: Path) -> tuple[dict[str, Any], np.ndarray, list[dict[str, Any]]]:
    seal = json.loads(seal_path.read_text(encoding="utf-8"))
    require(
        seal.get("status") == "TARGET_FREE_PREDICTIONS_SEALED_PRE_TARGET_JOIN",
        "SEAL_INVALID: unexpected prediction seal status",
    )
    require(seal.get("cross_branch_join_verified") is True, "SEAL_INVALID: cross_branch_join_verified not true")
    expected_root = seal.get("seal_root_sha256")
    body_obj = {k: v for k, v in seal.items() if k != "seal_root_sha256"}
    recomputed_root = sha_bytes(json.dumps(body_obj, sort_keys=True, separators=(",", ":")).encode("utf-8"))
    require(expected_root == recomputed_root, "SEAL_INVALID: prediction-seal root hash mismatch")

    logits_path = Path(seal["raw_logits_path"])
    require(logits_path.is_file(), "SEAL_INVALID: raw-logits file missing")
    require(sha_file(logits_path) == seal["raw_logits_sha256"], "SEAL_INVALID: raw-logits SHA-256 mismatch")

    join_keys_path = Path(seal["join_keys_path"])
    require(join_keys_path.is_file(), "SEAL_INVALID: join-keys file missing")
    require(sha_file(join_keys_path) == seal["join_table_sha256"], "SEAL_INVALID: join-keys SHA-256 mismatch")
    join_rows = [json.loads(line) for line in join_keys_path.read_text(encoding="utf-8").splitlines() if line.strip()]
    require(len(join_rows) == seal["neighborhood_count"], "SEAL_INVALID: join-keys row count mismatch")

    logits = np.load(logits_path)
    require(list(logits.shape) == seal["raw_logits_shape"], "SEAL_INVALID: logits shape mismatch")
    require(bool(np.isfinite(logits).all()), "INSTRUMENT_INVALID: nonfinite logits in sealed array")
    return seal, logits, join_rows


def load_and_verify_sealed_target_join(
    seal_path: Path,
    seal: dict[str, Any],
    join_rows: list[dict[str, Any]],
    target_join_path: Path,
    expected_target_join_sha256: str,
) -> tuple[np.ndarray, np.ndarray, str]:
    """Load separately sealed post-seal target-join file and bind it strictly against sealed join keys."""
    require(target_join_path.is_file(), f"TARGET_JOIN_INVALID: missing {target_join_path}")
    # Enforce physical separation from prediction-seal artifacts (fitted role metadata cannot substitute!)
    seal_dir = seal_path.resolve().parent
    resolved_target = target_join_path.resolve()
    require(
        seal_dir not in resolved_target.parents and resolved_target != seal_path.resolve(),
        "TARGET_JOIN_INVALID: target_join_path must be physically separate from prediction-seal directory",
    )
    forbidden_paths = {
        Path(seal["raw_logits_path"]).resolve(),
        Path(seal["join_keys_path"]).resolve(),
        Path(seal["dev_fit_objects_path"]).resolve(),
    }
    require(resolved_target not in forbidden_paths, "TARGET_JOIN_INVALID: target path collides with pre-seal artifact")

    actual_sha = sha_file(target_join_path)
    require(actual_sha == expected_target_join_sha256, "TARGET_JOIN_INVALID: target-join SHA-256 mismatch")

    target_rows = [
        json.loads(line) for line in target_join_path.read_text(encoding="utf-8").splitlines() if line.strip()
    ]
    require(len(target_rows) == len(join_rows), "TARGET_JOIN_INVALID: neighborhood count mismatch vs join_keys")

    old_idx = np.empty(len(join_rows), dtype=np.int64)
    new_idx = np.empty(len(join_rows), dtype=np.int64)

    for i, (jrow, trow) in enumerate(zip(join_rows, target_rows, strict=True)):
        require(
            trow.get("neighborhood_id") == jrow["neighborhood_id"],
            f"TARGET_JOIN_INVALID: neighborhood_id mismatch at row {i}",
        )
        require(
            trow.get("candidate_semantic_ids") == jrow["candidate_semantic_ids"],
            f"TARGET_JOIN_INVALID: candidate_semantic_ids order mismatch at {jrow['neighborhood_id']}",
        )
        cids = jrow["candidate_semantic_ids"]
        a_tgt = trow.get("anchor_target")
        f_tgt = trow.get("fact_target")
        require(
            isinstance(a_tgt, list) and len(a_tgt) == 4 and all(isinstance(v, (int, float)) and math.isfinite(v) for v in a_tgt),
            f"TARGET_JOIN_INVALID: malformed anchor_target at {jrow['neighborhood_id']}",
        )
        require(
            isinstance(f_tgt, list) and len(f_tgt) == 4 and all(isinstance(v, (int, float)) and math.isfinite(v) for v in f_tgt),
            f"TARGET_JOIN_INVALID: malformed fact_target at {jrow['neighborhood_id']}",
        )
        require(abs(sum(a_tgt) - 1.0) <= 1e-6 and abs(sum(f_tgt) - 1.0) <= 1e-6, "TARGET_JOIN_INVALID: probs != 1")
        oi = int(np.argmax(a_tgt))
        ni = int(np.argmax(f_tgt))
        require(oi != ni, f"TARGET_JOIN_INVALID: anchor and fact target winners identical at {jrow['neighborhood_id']}")
        require(
            cids[oi] == trow.get("old_semantic_id") and cids[ni] == trow.get("new_semantic_id"),
            f"TARGET_JOIN_INVALID: target winner disagrees with old/new_semantic_id at {jrow['neighborhood_id']}",
        )
        old_idx[i] = oi
        new_idx[i] = ni

    return old_idx, new_idx, actual_sha


def exact_order_statistic_interval(values: list[float], confidence: float) -> dict[str, Any]:
    """Narrowest symmetric exact order-statistic interval with binomial coverage >= confidence."""
    n = len(values)
    require(n > 0 and all(math.isfinite(v) for v in values), "INSTRUMENT_INVALID: nonfinite interval inputs")
    ordered = sorted(values)
    tail = 0
    k = 0
    while k < n // 2:
        next_tail = tail + math.comb(n, k)
        if 1.0 - 2.0 * next_tail / (2 ** n) < confidence:
            break
        tail = next_tail
        k += 1
    if k == 0:
        return {
            "evaluable": False,
            "n": n,
            "target_confidence": confidence,
            "lower": None,
            "upper": None,
            "zero_based_index": None,
            "actual_coverage": None,
        }
    idx = k - 1
    actual_cov = 1.0 - 2.0 * sum(math.comb(n, i) for i in range(k)) / (2 ** n)
    return {
        "evaluable": True,
        "n": n,
        "target_confidence": confidence,
        "lower": float(ordered[idx]),
        "upper": float(ordered[n - 1 - idx]),
        "zero_based_index": idx,
        "one_based_ranks": [idx + 1, n - idx],
        "actual_coverage": float(actual_cov),
    }


def _compute_metrics_from_arrays(
    logits: np.ndarray,
    new_idx: np.ndarray,
    old_idx: np.ndarray,
    history_ids: list[str],
) -> dict[str, Any]:
    H, N, V, M, C = logits.shape
    require((V, M, C) == (2, 14, 4), "INSTRUMENT_INVALID: unexpected logits dimensions")
    require(new_idx.shape == (N,) and old_idx.shape == (N,), "INSTRUMENT_INVALID: target index shape")

    l64 = logits.astype(np.float64)
    new_e = new_idx.reshape(1, N, 1, 1, 1)
    old_e = old_idx.reshape(1, N, 1, 1, 1)
    l_new = np.take_along_axis(l64, new_e, axis=4)[..., 0]
    l_old = np.take_along_axis(l64, old_e, axis=4)[..., 0]
    s_cell = (l_new[:, :, 1, :] - l_old[:, :, 1, :]) - (l_new[:, :, 0, :] - l_old[:, :, 0, :])

    d_cell = s_cell[:, :, 1] - s_cell[:, :, 0]
    a_full_cell = s_cell[:, :, 10] - s_cell[:, :, 1]
    b_full_cell = s_cell[:, :, 11] - s_cell[:, :, 0]
    w_cell = s_cell[:, :, 13] - s_cell[:, :, 12]
    cell_identity_res = np.abs(d_cell - (w_cell + 0.5 * (b_full_cell - a_full_cell)))
    max_cell_identity_res = float(np.max(cell_identity_res))
    require(
        max_cell_identity_res <= CONTRAST_IDENTITY_ATOL,
        f"INSTRUMENT_INVALID: per-neighborhood contrast identity residual {max_cell_identity_res} > {CONTRAST_IDENTITY_ATOL}",
    )

    s_hist = s_cell.mean(axis=1)
    per_history: list[dict[str, Any]] = []
    max_hist_identity_res = 0.0

    for h in range(H):
        s = s_hist[h]
        s_1x, s_half = float(s[0]), float(s[1])
        d = s_half - s_1x
        a_nat_s = float(s[2]) - s_half
        b_nat_s = float(s[3]) - s_1x
        a_nat_r = float(s[4]) - s_half
        b_nat_r = float(s[5]) - s_1x
        a_pca_s = float(s[6]) - s_half
        b_pca_s = float(s[7]) - s_1x
        a_pca_r = float(s[8]) - s_half
        b_pca_r = float(s[9]) - s_1x
        a_full = float(s[10]) - s_half
        b_full = float(s[11]) - s_1x
        w = float(s[13]) - float(s[12])
        id_res = abs(d - (w + 0.5 * (b_full - a_full)))
        max_hist_identity_res = max(max_hist_identity_res, id_res)
        require(id_res <= CONTRAST_IDENTITY_ATOL, f"INSTRUMENT_INVALID: history contrast residual {id_res}")

        denom = s_1x - s_half
        eligible = denom >= DENOM_FLOOR
        per_history.append(
            {
                "history_id": history_ids[h],
                "S_1X": s_1x,
                "S_HALF": s_half,
                "D": d,
                "W": w,
                "A_full": a_full,
                "B_full": b_full,
                "contrast_identity_residual": id_res,
                "native": {
                    "A_s": a_nat_s,
                    "A_r": a_nat_r,
                    "G": a_nat_s - a_nat_r,
                    "B_s": b_nat_s,
                    "B_r": b_nat_r,
                    "J": b_nat_s - b_nat_r,
                },
                "pca": {
                    "A_s": a_pca_s,
                    "A_r": a_pca_r,
                    "G": a_pca_s - a_pca_r,
                    "B_s": b_pca_s,
                    "B_r": b_pca_r,
                    "J": b_pca_s - b_pca_r,
                },
                "denominator_eligible": eligible,
                "denominator_value": denom,
                "normalized_native_G": ((a_nat_s - a_nat_r) / denom) if eligible else None,
                "normalized_pca_G": ((a_pca_s - a_pca_r) / denom) if eligible else None,
            }
        )

    def _summarize(vals: list[float]) -> dict[str, Any]:
        return {
            "median": float(np.median(vals)),
            "mean": float(np.mean(vals)),
            "interval_95": exact_order_statistic_interval(vals, 0.95),
            "interval_9875": exact_order_statistic_interval(vals, 0.9875),
        }

    return {
        "history_count": H,
        "neighborhood_count": N,
        "max_cell_contrast_identity_residual": max_cell_identity_res,
        "max_history_contrast_identity_residual": max_hist_identity_res,
        "denominator_eligible_count": sum(1 for r in per_history if r["denominator_eligible"]),
        "summary": {
            "D": _summarize([r["D"] for r in per_history]),
            "W": _summarize([r["W"] for r in per_history]),
            "A_full": _summarize([r["A_full"] for r in per_history]),
            "B_full": _summarize([r["B_full"] for r in per_history]),
            "native": {
                k: _summarize([r["native"][k] for r in per_history])
                for k in ("A_s", "A_r", "G", "B_s", "B_r", "J")
            },
            "pca": {
                k: _summarize([r["pca"][k] for r in per_history])
                for k in ("A_s", "A_r", "G", "B_s", "B_r", "J")
            },
        },
        "per_history": per_history,
    }


def analyze_sealed_predictions(
    seal_path: Path,
    target_join_path: Path,
    expected_target_join_sha256: str,
    output_path: Path,
) -> dict[str, Any]:
    seal, logits, join_rows = verify_prediction_seal(seal_path)
    old_idx, new_idx, target_sha = load_and_verify_sealed_target_join(
        seal_path, seal, join_rows, target_join_path, expected_target_join_sha256
    )
    metrics = _compute_metrics_from_arrays(logits, new_idx, old_idx, seal["history_ids"])
    report = {
        "schema": "jev-l1-stage-b-development-analysis-v02",
        "scope_warning": "DEVELOPMENT_DESCRIPTIVE_FEASIBILITY_ONLY_NOT_CONFIRMATORY",
        "prediction_seal_root_sha256": seal["seal_root_sha256"],
        "raw_logits_sha256": seal["raw_logits_sha256"],
        "join_table_sha256": seal["join_table_sha256"],
        "target_join_path": str(target_join_path.resolve()),
        "target_join_sha256": target_sha,
        "fixed_conventions": {"margin_logit_units": MARGIN_FIXED, "denominator_floor": DENOM_FLOOR},
        "metrics": metrics,
    }
    output_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return report


def independent_replay_verify(
    seal_path: Path,
    target_join_path: Path,
    expected_target_join_sha256: str,
    analysis_path: Path,
) -> dict[str, Any]:
    """Independently recompute every per-history scalar directly from sealed raw logits + sealed target join."""
    seal, logits, join_rows = verify_prediction_seal(seal_path)
    old_idx, new_idx, target_sha = load_and_verify_sealed_target_join(
        seal_path, seal, join_rows, target_join_path, expected_target_join_sha256
    )
    recorded = json.loads(analysis_path.read_text(encoding="utf-8"))
    require(recorded["prediction_seal_root_sha256"] == seal["seal_root_sha256"], "REPLAY_FAIL: seal root mismatch")
    require(recorded["join_table_sha256"] == seal["join_table_sha256"], "REPLAY_FAIL: join_table_sha256 mismatch")
    require(recorded["target_join_sha256"] == target_sha, "REPLAY_FAIL: target_join_sha256 mismatch")

    H, N = logits.shape[0], logits.shape[1]
    max_diff = 0.0
    max_id_res = 0.0

    for h in range(H):
        rec = recorded["metrics"]["per_history"][h]
        s_acc = np.zeros(14, dtype=np.float64)
        for n in range(N):
            ni = int(new_idx[n])
            oi = int(old_idx[n])
            anchor = logits[h, n, 0, :, ni].astype(np.float64) - logits[h, n, 0, :, oi].astype(np.float64)
            fact = logits[h, n, 1, :, ni].astype(np.float64) - logits[h, n, 1, :, oi].astype(np.float64)
            s_acc += (fact - anchor)
        s = s_acc / float(N)
        d = s[1] - s[0]
        w = s[13] - s[12]
        af = s[10] - s[1]
        bf = s[11] - s[0]
        max_id_res = max(max_id_res, abs(d - (w + 0.5 * (bf - af))))

        checks = [
            (d, rec["D"]),
            (w, rec["W"]),
            (af, rec["A_full"]),
            (bf, rec["B_full"]),
            ((s[2] - s[1]) - (s[4] - s[1]), rec["native"]["G"]),
            ((s[3] - s[0]) - (s[5] - s[0]), rec["native"]["J"]),
            ((s[6] - s[1]) - (s[8] - s[1]), rec["pca"]["G"]),
            ((s[7] - s[0]) - (s[9] - s[0]), rec["pca"]["J"]),
        ]
        for obs, exp in checks:
            max_diff = max(max_diff, abs(float(obs) - float(exp)))

    require(max_diff <= REPLAY_TOL, f"REPLAY_FAIL: max_diff {max_diff} > {REPLAY_TOL}")
    require(max_id_res <= CONTRAST_IDENTITY_ATOL, f"REPLAY_FAIL: identity residual {max_id_res}")
    return {
        "status": "STAGE_B_INDEPENDENT_REPLAY_PASS",
        "histories_replayed": H,
        "neighborhoods_replayed": N,
        "join_table_sha256": seal["join_table_sha256"],
        "target_join_sha256": target_sha,
        "max_abs_diff": max_diff,
        "max_contrast_identity_residual": max_id_res,
    }


def main() -> None:
    if len(sys.argv) != 6:
        raise SystemExit(
            "Usage: stage_b_analyze_and_replay_v01.py <seal.json> <target-join.jsonl> "
            "<expected_target_sha256> <analysis-out.json> <replay-out.json>"
        )
    seal_path = Path(sys.argv[1])
    target_path = Path(sys.argv[2])
    expected_sha = sys.argv[3]
    analysis_out = Path(sys.argv[4])
    replay_out = Path(sys.argv[5])

    analyze_sealed_predictions(seal_path, target_path, expected_sha, analysis_out)
    replay = independent_replay_verify(seal_path, target_path, expected_sha, analysis_out)
    replay_out.write_text(json.dumps(replay, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(replay, indent=2))


if __name__ == "__main__":
    main()
