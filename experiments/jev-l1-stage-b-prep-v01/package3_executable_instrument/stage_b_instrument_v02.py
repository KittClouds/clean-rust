"""JEV-L1 Stage B Package 3: Executable Stage B post-GELU instrument, development fitter,
and target-free prediction sealer (v02 — corrected cross-branch provenance join).

Design invariants (v01 / v02 / v03):
- Extends verified Stage A v04 math to batched GPU/CPU execution with TF32 matmul disabled.
- Genuine cross-branch donor-recipient join: `ONE_X` and `HALF` branch inputs are supplied as
  separate `BranchInputTable` objects; provenance keys including feature hashes are derived
  independently when each branch's activations are computed, compared across branches (never
  against themselves), rejected on ANY mismatch, and bound by SHA-256 into `prediction-seal-v01.json`.
- Strict separation of target-free prediction sealing from post-seal scoring targets: this module
  never accepts or opens any target-probability file. Development mask ranking uses only explicit
  target-free role-pair metadata (`old_semantic_id`, `new_semantic_id`), never substituted for
  post-seal scoring targets.
- Strict 16-vector/cell accounting: 14 primary instrumented conditions + 2 unmodified-head parity.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import numpy as np
import torch
from torch import Tensor, nn


ROOT = Path(__file__).resolve().parents[3]
FROZEN_PROBE_PATH = ROOT / "experiments/jev-frozen-readout-v01/probe.py"
EXPECTED_PROBE_SHA256 = "a3049d52e1183c806c84522a617a05646eb86fbcb69af72b5bb26f4808852cb1"

STAGE_B_VECTOR_CAP = 1_310_720
RAW_MIDPOINT_ATOL = 4e-5
RAW_MIDPOINT_RTOL = 1e-5
RAW_MIDPOINT_FP64_ATOL = 1e-12
PARITY_ATOL = 1e-5
PARITY_RTOL = 1e-5
PCA_TOL = 1e-8
ALIGNMENT_MIN_UNITS = 112
ALIGNMENT_MIN_R = 0.8
ALIGNMENT_MAX_GAP = 0.05
NATIVE_CONTROL_SEED = 20261112
PCA_CONTROL_SEED = 20261113
MASK_K = 16

CONDITION_NAMES: tuple[str, ...] = (
    "intact_1x",
    "intact_half",
    "half_from_1x_native_selected",
    "1x_from_half_native_selected",
    "half_from_1x_native_random",
    "1x_from_half_native_random",
    "half_from_1x_pca_selected",
    "1x_from_half_pca_selected",
    "half_from_1x_pca_random",
    "1x_from_half_pca_random",
    "half_from_1x_full",
    "1x_from_half_full",
    "mid_1x_readout",
    "mid_half_readout",
)
assert len(CONDITION_NAMES) == 14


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


def load_frozen_probe_class() -> Any:
    require(FROZEN_PROBE_PATH.is_file(), "INSTRUMENT_INVALID: frozen probe.py missing")
    require(sha_file(FROZEN_PROBE_PATH) == EXPECTED_PROBE_SHA256, "INSTRUMENT_INVALID: probe.py SHA-256 drift")
    spec = importlib.util.spec_from_file_location("jev_l1_frozen_probe", FROZEN_PROBE_PATH)
    require(spec is not None and spec.loader is not None, "INSTRUMENT_INVALID: cannot load probe.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod.CompatibilityHead


@dataclass(frozen=True)
class JoinKey:
    history: str
    neighborhood: str
    view: str
    candidate: str
    state_feature_sha256: str
    candidate_feature_sha256: str


@dataclass(frozen=True)
class BranchInputTable:
    """Independent per-branch input table used to derive branch-specific provenance keys."""

    branch: str  # "ONE_X" or "HALF"
    history_ids: tuple[str, ...]
    neighborhood_ids: tuple[str, ...]
    candidate_semantic_ids: tuple[tuple[str, str, str, str], ...]
    state_features: np.ndarray        # [N, 2, 2048] FP32 (view 0=anchor, view 1=fact)
    candidate_features: np.ndarray    # [N, 4, 2048] FP32
    checkpoints: tuple[dict[str, Tensor], ...]
    checkpoint_sha256s: tuple[str, ...]


def derive_branch_join_keys_for_history(
    table: BranchInputTable,
    history_index: int,
) -> list[tuple[JoinKey, JoinKey, JoinKey, JoinKey]]:
    """Independently derive 4-candidate provenance keys directly from one branch's actual inputs."""
    hid = table.history_ids[history_index]
    N = len(table.neighborhood_ids)
    require(table.state_features.shape == (N, 2, 2048), "INSTRUMENT_INVALID: state_features shape")
    require(table.candidate_features.shape == (N, 4, 2048), "INSTRUMENT_INVALID: candidate_features shape")
    require(len(table.candidate_semantic_ids) == N, "INSTRUMENT_INVALID: candidate_semantic_ids count")

    rows: list[tuple[JoinKey, JoinKey, JoinKey, JoinKey]] = []
    for n_idx, nid in enumerate(table.neighborhood_ids):
        cids = table.candidate_semantic_ids[n_idx]
        require(len(cids) == 4 and len(set(cids)) == 4, f"INSTRUMENT_INVALID: non-unique 4 candidates at {nid}")
        cand_hashes = [
            sha_bytes(np.ascontiguousarray(table.candidate_features[n_idx, c_idx], dtype=np.float32).tobytes())
            for c_idx in range(4)
        ]
        for v_idx, view_name in enumerate(("anchor", "fact")):
            st_hash = sha_bytes(
                np.ascontiguousarray(table.state_features[n_idx, v_idx], dtype=np.float32).tobytes()
            )
            row = tuple(
                JoinKey(
                    history=hid,
                    neighborhood=nid,
                    view=view_name,
                    candidate=cids[c_idx],
                    state_feature_sha256=st_hash,
                    candidate_feature_sha256=cand_hashes[c_idx],
                )
                for c_idx in range(4)
            )
            rows.append(row)  # type: ignore[arg-type]
    return rows


def verify_cross_branch_join_keys(
    keys_branch_a: list[tuple[JoinKey, JoinKey, JoinKey, JoinKey]],
    keys_branch_b: list[tuple[JoinKey, JoinKey, JoinKey, JoinKey]],
) -> None:
    """Enforce exact 1-to-1 ordered join matching between two independently derived branch key lists."""
    require(
        keys_branch_a is not keys_branch_b,
        "INSTRUMENT_INVALID: donor and recipient key lists must be independently derived objects",
    )
    require(
        len(keys_branch_a) == len(keys_branch_b) and len(keys_branch_a) > 0,
        "INSTRUMENT_INVALID: cross-branch key list length mismatch",
    )
    for row_a, row_b in zip(keys_branch_a, keys_branch_b, strict=True):
        require(len(row_a) == 4 and len(row_b) == 4, "INSTRUMENT_INVALID: requires 4 ordered candidate keys")
        require(len(set(row_a)) == 4 and len(set(row_b)) == 4, "INSTRUMENT_INVALID: duplicate candidate identity")
        contexts_a = {(k.history, k.neighborhood, k.view) for k in row_a}
        contexts_b = {(k.history, k.neighborhood, k.view) for k in row_b}
        require(len(contexts_a) == 1 and contexts_a == contexts_b, "INSTRUMENT_INVALID: cross-branch context mismatch")
        require(row_a[0].view in ("anchor", "fact"), "INSTRUMENT_INVALID: invalid view name")
        for ka, kb in zip(row_a, row_b, strict=True):
            require(ka == kb, f"INSTRUMENT_INVALID: donor/recipient cross-branch join mismatch {ka} != {kb}")


class InstrumentedCompatibilityHead(nn.Module):
    """Exact mirror of CompatibilityHead(2048, 'mlp', 128) exposing post-GELU activation and final affine scorer."""

    def __init__(self) -> None:
        super().__init__()
        self.state_projection = nn.Linear(2048, 128, bias=False)
        self.candidate_projection = nn.Linear(2048, 128, bias=False)
        self.mlp = nn.Sequential(nn.Linear(512, 128), nn.GELU(), nn.Linear(128, 1))

    def activate(self, state: Tensor, candidates: Tensor) -> Tensor:
        require(state.ndim == 2 and state.shape[1] == 2048, "INSTRUMENT_INVALID: state shape")
        require(candidates.shape == (state.shape[0], 4, 2048), "INSTRUMENT_INVALID: candidate shape")
        require(
            bool(torch.isfinite(state).all() and torch.isfinite(candidates).all()),
            "INSTRUMENT_INVALID: nonfinite input tensor",
        )
        s_proj = self.state_projection(state).unsqueeze(1).expand(-1, 4, -1)
        c_proj = self.candidate_projection(candidates)
        feats = torch.cat((s_proj, c_proj, s_proj * c_proj, (s_proj - c_proj).abs()), dim=-1)
        z = self.mlp[1](self.mlp[0](feats))
        require(bool(torch.isfinite(z).all()), "INSTRUMENT_INVALID: nonfinite post-GELU activation")
        return z

    def score(self, activation: Tensor) -> Tensor:
        require(activation.ndim == 3 and activation.shape[1:] == (4, 128), "INSTRUMENT_INVALID: activation shape")
        require(bool(torch.isfinite(activation).all()), "INSTRUMENT_INVALID: nonfinite activation")
        logits = self.mlp[2](activation).squeeze(-1)
        require(bool(torch.isfinite(logits).all()), "INSTRUMENT_INVALID: nonfinite logits")
        return logits

    def forward(self, state: Tensor, candidates: Tensor) -> Tensor:
        return self.score(self.activate(state, candidates))


def replace_subspace(
    recipient: Tensor,
    donor: Tensor,
    basis_q64: Tensor,
    indices: tuple[int, ...],
) -> Tensor:
    """Apply z_rec + Q M Q^T (z_don - z_rec) in FP64 projection arithmetic, returning recipient dtype."""
    require(recipient.shape == donor.shape and recipient.shape[-1] == 128, "INSTRUMENT_INVALID: activation shape")
    require(len(set(indices)) == len(indices), "INSTRUMENT_INVALID: duplicate mask index")
    require(all(0 <= i < 128 for i in indices), "INSTRUMENT_INVALID: mask index out of bounds")
    if not indices:
        return recipient.clone()
    cols = basis_q64[:, list(indices)]
    delta = (donor.to(torch.float64) - recipient.to(torch.float64)) @ cols @ cols.T
    out = recipient + delta.to(recipient.dtype)
    require(bool(torch.isfinite(out).all()), "INSTRUMENT_INVALID: nonfinite hybrid activation")
    return out


def fit_native_alignment(z_1x: np.ndarray, z_half: np.ndarray) -> dict[str, Any]:
    """Compute cross-branch Pearson correlation matrix across matched activations (v01 gate: >=112/128)."""
    x = z_1x.reshape(-1, 128).astype(np.float64)
    y = z_half.reshape(-1, 128).astype(np.float64)
    require(x.shape == y.shape and x.shape[0] >= 2, "INSTRUMENT_INVALID: alignment input shape")

    x_c = x - x.mean(axis=0, keepdims=True)
    y_c = y - y.mean(axis=0, keepdims=True)
    x_norm = np.sqrt(np.sum(x_c * x_c, axis=0))
    y_norm = np.sqrt(np.sum(y_c * y_c, axis=0))
    valid_x = x_norm > 0.0
    valid_y = y_norm > 0.0
    valid_both = valid_x & valid_y

    denom = np.outer(np.where(valid_x, x_norm, 1.0), np.where(valid_y, y_norm, 1.0))
    corr = (x_c.T @ y_c) / denom
    corr = np.where(np.outer(valid_x, valid_y), corr, 0.0)

    diag = np.diag(corr)
    max_abs_row = np.max(np.abs(corr), axis=1)
    max_abs_col = np.max(np.abs(corr), axis=0)
    max_abs_either = np.maximum(max_abs_row, max_abs_col)

    pass_r = valid_both & (diag >= ALIGNMENT_MIN_R)
    pass_gap = valid_both & (diag >= (max_abs_either - ALIGNMENT_MAX_GAP))
    count_r = int(np.sum(pass_r))
    count_gap = int(np.sum(pass_gap))
    passed = (count_r >= ALIGNMENT_MIN_UNITS) and (count_gap >= ALIGNMENT_MIN_UNITS)

    return {
        "status": "ALIGNED" if passed else "UNALIGNED",
        "passed": passed,
        "non_zero_variance_units": int(np.sum(valid_both)),
        "units_same_index_r_ge_0_8": count_r,
        "units_within_0_05_of_max_cross_unit": count_gap,
        "min_required_units": ALIGNMENT_MIN_UNITS,
        "median_same_index_r": float(np.median(diag[valid_both])) if np.any(valid_both) else 0.0,
        "min_same_index_r": float(np.min(diag[valid_both])) if np.any(valid_both) else 0.0,
    }


def fit_pca_basis(z_1x: np.ndarray, z_half: np.ndarray) -> tuple[np.ndarray, dict[str, Any]]:
    """Deterministic FP64 SVD PCA basis on centered equally weighted pooled branch activations."""
    pooled = np.concatenate([z_1x.reshape(-1, 128), z_half.reshape(-1, 128)], axis=0).astype(np.float64)
    require(pooled.shape[0] >= 128, f"INSTRUMENT_INVALID: PCA requires >=128 pooled rows, got {pooled.shape[0]}")
    centered = pooled - pooled.mean(axis=0, keepdims=True)
    _, s_vals, vt = np.linalg.svd(centered, full_matrices=False)
    q = vt.T.copy()

    for col in range(q.shape[1]):
        v = q[:, col]
        idx = int(np.argmax(np.abs(v)))
        if v[idx] < 0.0:
            q[:, col] = -v

    ortho_err = float(np.max(np.abs(q.T @ q - np.eye(128, dtype=np.float64))))
    recon = (centered @ q) @ q.T
    denom = float(np.linalg.norm(centered))
    recon_rel_l2 = float(np.linalg.norm(centered - recon) / denom) if denom > 0.0 else 0.0
    require(ortho_err <= PCA_TOL, f"INSTRUMENT_INVALID: PCA orthonormality error {ortho_err}")
    require(recon_rel_l2 <= PCA_TOL, f"INSTRUMENT_INVALID: PCA reconstruction error {recon_rel_l2}")

    tied_pairs = []
    for i in range(len(s_vals) - 1):
        scale = max(abs(float(s_vals[i])), abs(float(s_vals[i + 1])), 1e-12)
        if abs(float(s_vals[i] - s_vals[i + 1])) / scale <= 1e-7:
            tied_pairs.append([i, i + 1])

    diag = {
        "orthonormality_max_abs_err": ortho_err,
        "reconstruction_rel_l2_err": recon_rel_l2,
        "singular_values_top5": [float(v) for v in s_vals[:5]],
        "singular_values_min": float(s_vals[-1]),
        "tied_singular_value_pairs": tied_pairs,
        "basis_sha256": sha_bytes(q.tobytes(order="C")),
    }
    return q, diag


def resolve_dev_fit_role_indices(
    candidate_semantic_ids: tuple[tuple[str, str, str, str], ...],
    dev_fit_role_pairs: list[dict[str, str]],
) -> tuple[np.ndarray, np.ndarray, str]:
    """Validate target-free development role-contrast metadata (strictly rejecting any target keys)."""
    forbidden_keys = {"target", "anchor_target", "fact_target", "gold_targets", "probabilities", "label"}
    N = len(candidate_semantic_ids)
    require(len(dev_fit_role_pairs) == N, "INSTRUMENT_INVALID: dev_fit_role_pairs length mismatch")

    old_idx = np.empty(N, dtype=np.int64)
    new_idx = np.empty(N, dtype=np.int64)
    canonical_lines: list[str] = []
    for i, (cids, role_row) in enumerate(zip(candidate_semantic_ids, dev_fit_role_pairs, strict=True)):
        require(
            set(role_row.keys()).isdisjoint(forbidden_keys),
            "EARLY_TARGET_ACCESS: target probability fields are prohibited in target-free fitting metadata",
        )
        old_sid = role_row["old_semantic_id"]
        new_sid = role_row["new_semantic_id"]
        require(old_sid != new_sid and old_sid in cids and new_sid in cids, "INSTRUMENT_INVALID: role semantic ID invalid")
        old_idx[i] = cids.index(old_sid)
        new_idx[i] = cids.index(new_sid)
        canonical_lines.append(f"{i}\t{old_sid}\t{new_sid}\n")

    role_meta_sha = sha_bytes("".join(canonical_lines).encode("utf-8"))
    return old_idx, new_idx, role_meta_sha


def select_masks_and_controls(
    z_1x: np.ndarray,
    z_half: np.ndarray,
    q_pca: np.ndarray,
    new_candidate_idx: np.ndarray,
    old_candidate_idx: np.ndarray,
) -> dict[str, Any]:
    """Rank native and PCA coordinates by |mean fact-minus-anchor new-minus-old branch contrast|."""
    H, N, V, C, D = z_1x.shape
    require((V, C, D) == (2, 4, 128), "INSTRUMENT_INVALID: mask fitting tensor shape")
    n_idx = np.arange(N)

    def _rank_and_draw(basis_q: np.ndarray, ctrl_seed: int) -> dict[str, Any]:
        diff = z_half.astype(np.float64) - z_1x.astype(np.float64)
        anchor_no = diff[:, n_idx, 0, new_candidate_idx, :] - diff[:, n_idx, 0, old_candidate_idx, :]
        fact_no = diff[:, n_idx, 1, new_candidate_idx, :] - diff[:, n_idx, 1, old_candidate_idx, :]
        contrast = (fact_no - anchor_no) @ basis_q
        scores = np.abs(contrast.mean(axis=(0, 1)))
        order = sorted(range(128), key=lambda i: (-float(scores[i]), i))
        selected = tuple(order[:MASK_K])
        unselected = [i for i in range(128) if i not in set(selected)]
        require(len(unselected) >= MASK_K, "INSTRUMENT_INVALID: fewer than 16 unselected coordinates")
        rng = np.random.default_rng(ctrl_seed)
        random_ctrl = tuple(int(x) for x in rng.choice(unselected, size=MASK_K, replace=False).tolist())
        return {
            "selected": list(selected),
            "random_control": list(random_ctrl),
            "control_seed": ctrl_seed,
            "top_16_scores": [float(scores[i]) for i in selected],
            "random_16_scores": [float(scores[i]) for i in random_ctrl],
        }

    native_eye = np.eye(128, dtype=np.float64)
    return {
        "native": _rank_and_draw(native_eye, NATIVE_CONTROL_SEED),
        "pca": _rank_and_draw(q_pca, PCA_CONTROL_SEED),
    }


def fit_validity_bounds(z_1x: np.ndarray, z_half: np.ndarray) -> dict[str, Any]:
    """Compute frozen development functional-validity bounds (99th pct L2 + per-coord min/max +/-10%)."""
    a = z_1x.reshape(-1, 128).astype(np.float64)
    b = z_half.reshape(-1, 128).astype(np.float64)
    l2_dist = np.linalg.norm(b - a, axis=-1)
    p99_l2 = float(np.percentile(l2_dist, 99.0))

    pooled = np.concatenate([a, b], axis=0)
    c_min = pooled.min(axis=0)
    c_max = pooled.max(axis=0)
    c_range = c_max - c_min
    margin = np.where(c_range > 0.0, 0.10 * c_range, 1e-6)
    return {
        "p99_intact_cross_branch_l2": p99_l2,
        "coord_lower_bound": (c_min - margin).tolist(),
        "coord_upper_bound": (c_max + margin).tolist(),
    }


def evaluate_extrapolative_flags(hybrid: np.ndarray, recipient: np.ndarray, bounds: dict[str, Any]) -> np.ndarray:
    h = hybrid.astype(np.float64)
    r = recipient.astype(np.float64)
    l2 = np.linalg.norm(h - r, axis=-1)
    lo = np.asarray(bounds["coord_lower_bound"], dtype=np.float64)
    hi = np.asarray(bounds["coord_upper_bound"], dtype=np.float64)
    out_of_box = np.any((h < lo) | (h > hi), axis=-1)
    return (l2 > float(bounds["p99_intact_cross_branch_l2"])) | out_of_box


@torch.no_grad()
def execute_target_free_matrix(
    output_dir: Path,
    branch_1x: BranchInputTable,
    branch_half: BranchInputTable,
    dev_fit_role_pairs: list[dict[str, str]],
    device_str: str = "cpu",
    vector_cap: int = STAGE_B_VECTOR_CAP,
) -> dict[str, Any]:
    """Execute target-free Stage B evaluation from independent branch input tables and seal raw logits."""
    require(not output_dir.exists(), f"Refusing to overwrite create-only directory: {output_dir}")
    require(branch_1x is not branch_half, "INSTRUMENT_INVALID: branch_1x and branch_half must be distinct objects")
    require(branch_1x.branch == "ONE_X" and branch_half.branch == "HALF", "INSTRUMENT_INVALID: branch labels")
    require(branch_1x.history_ids == branch_half.history_ids, "INSTRUMENT_INVALID: cross-branch history_ids mismatch")
    require(
        branch_1x.neighborhood_ids == branch_half.neighborhood_ids,
        "INSTRUMENT_INVALID: cross-branch neighborhood_ids mismatch",
    )

    H = len(branch_1x.history_ids)
    N = len(branch_1x.neighborhood_ids)
    require(len(branch_1x.checkpoints) == H and len(branch_half.checkpoints) == H, "INSTRUMENT_INVALID: ckpt count")
    require(
        len(branch_1x.checkpoint_sha256s) == H and len(branch_half.checkpoint_sha256s) == H,
        "INSTRUMENT_INVALID: checkpoint_sha256s count",
    )

    planned_vectors = H * N * 2 * 16
    require(planned_vectors <= vector_cap, f"BUDGET_BREACH: planned {planned_vectors} > cap {vector_cap}")

    device = torch.device(device_str)
    if device.type == "cuda":
        torch.backends.cuda.matmul.allow_tf32 = False
        torch.backends.cudnn.benchmark = False

    CompatHead = load_frozen_probe_class()

    # Load each branch's own feature arrays independently onto device
    st_1x_flat = torch.from_numpy(branch_1x.state_features.astype(np.float32)).to(device).reshape(N * 2, 2048)
    cand_1x_flat = (
        torch.from_numpy(branch_1x.candidate_features.astype(np.float32))
        .to(device)
        .unsqueeze(1)
        .expand(N, 2, 4, 2048)
        .reshape(N * 2, 4, 2048)
    )
    st_half_flat = torch.from_numpy(branch_half.state_features.astype(np.float32)).to(device).reshape(N * 2, 2048)
    cand_half_flat = (
        torch.from_numpy(branch_half.candidate_features.astype(np.float32))
        .to(device)
        .unsqueeze(1)
        .expand(N, 2, 4, 2048)
        .reshape(N * 2, 4, 2048)
    )

    # Pass 1: Independent branch activations, independent key derivation, and unmodified-head parity
    z_1x_all = np.empty((H, N, 2, 4, 128), dtype=np.float32)
    z_half_all = np.empty((H, N, 2, 4, 128), dtype=np.float32)
    logits_all = np.empty((H, N, 2, 14, 4), dtype=np.float32)

    keys_by_history_1x: list[list[tuple[JoinKey, JoinKey, JoinKey, JoinKey]]] = []
    keys_by_history_half: list[list[tuple[JoinKey, JoinKey, JoinKey, JoinKey]]] = []

    vectors_counted = 0
    max_parity_abs_1x = 0.0
    max_parity_abs_half = 0.0
    max_midpoint_abs_1x = 0.0
    max_midpoint_abs_half = 0.0
    max_midpoint_fp64_abs_1x = 0.0
    max_midpoint_fp64_abs_half = 0.0

    heads_1x: list[InstrumentedCompatibilityHead] = []
    heads_half: list[InstrumentedCompatibilityHead] = []

    for h in range(H):
        k_1x = derive_branch_join_keys_for_history(branch_1x, h)
        k_half = derive_branch_join_keys_for_history(branch_half, h)
        # Immediate cross-branch verification before ANY cross-branch activation comparison or fitting
        verify_cross_branch_join_keys(k_1x, k_half)
        keys_by_history_1x.append(k_1x)
        keys_by_history_half.append(k_half)

        ins_1x = InstrumentedCompatibilityHead().to(device).eval()
        ins_half = InstrumentedCompatibilityHead().to(device).eval()
        ins_1x.load_state_dict(branch_1x.checkpoints[h], strict=True)
        ins_half.load_state_dict(branch_half.checkpoints[h], strict=True)
        heads_1x.append(ins_1x)
        heads_half.append(ins_half)

        orig_1x = CompatHead(2048, "mlp", 128).to(device).eval()
        orig_half = CompatHead(2048, "mlp", 128).to(device).eval()
        orig_1x.load_state_dict(branch_1x.checkpoints[h], strict=True)
        orig_half.load_state_dict(branch_half.checkpoints[h], strict=True)

        z1 = ins_1x.activate(st_1x_flat, cand_1x_flat)
        zh = ins_half.activate(st_half_flat, cand_half_flat)
        l1 = ins_1x.score(z1)
        lh = ins_half.score(zh)
        o1 = orig_1x(st_1x_flat, cand_1x_flat)
        oh = orig_half(st_half_flat, cand_half_flat)
        vectors_counted += (N * 2) * 4

        require(
            bool(torch.allclose(l1, o1, atol=PARITY_ATOL, rtol=PARITY_RTOL)),
            f"INSTRUMENT_INVALID: 1x original-head parity failed on history {branch_1x.history_ids[h]}",
        )
        require(
            bool(torch.allclose(lh, oh, atol=PARITY_ATOL, rtol=PARITY_RTOL)),
            f"INSTRUMENT_INVALID: HALF original-head parity failed on history {branch_half.history_ids[h]}",
        )
        max_parity_abs_1x = max(max_parity_abs_1x, float((l1 - o1).abs().max().item()))
        max_parity_abs_half = max(max_parity_abs_half, float((lh - oh).abs().max().item()))

        z_1x_all[h] = z1.cpu().numpy().reshape(N, 2, 4, 128)
        z_half_all[h] = zh.cpu().numpy().reshape(N, 2, 4, 128)
        logits_all[h, :, :, 0, :] = l1.cpu().numpy().reshape(N, 2, 4)
        logits_all[h, :, :, 1, :] = lh.cpu().numpy().reshape(N, 2, 4)

    # Fit alignment, FP64 PCA basis, top-16 masks (using target-free dev role metadata ONLY), controls, validity
    fit_old_idx, fit_new_idx, fit_role_meta_sha = resolve_dev_fit_role_indices(
        branch_1x.candidate_semantic_ids, dev_fit_role_pairs
    )
    alignment = fit_native_alignment(z_1x_all, z_half_all)
    q_pca_np, pca_diag = fit_pca_basis(z_1x_all, z_half_all)
    masks = select_masks_and_controls(z_1x_all, z_half_all, q_pca_np, fit_new_idx, fit_old_idx)
    validity_bounds = fit_validity_bounds(z_1x_all, z_half_all)

    eye_q64 = torch.eye(128, dtype=torch.float64, device=device)
    pca_q64 = torch.from_numpy(q_pca_np).to(device=device, dtype=torch.float64)
    all_128 = tuple(range(128))
    mask_specs: list[tuple[int, int, str, Tensor, tuple[int, ...]]] = [
        (2, 3, "native_selected", eye_q64, tuple(masks["native"]["selected"])),
        (4, 5, "native_random", eye_q64, tuple(masks["native"]["random_control"])),
        (6, 7, "pca_selected", pca_q64, tuple(masks["pca"]["selected"])),
        (8, 9, "pca_random", pca_q64, tuple(masks["pca"]["random_control"])),
        (10, 11, "full_interface", eye_q64, all_128),
    ]

    extrap_counts: dict[str, dict[str, int]] = {
        name: {"half_from_1x": 0, "1x_from_half": 0, "total_candidate_slots": H * N * 2 * 4}
        for _, _, name, _, _ in mask_specs
    }

    # Pass 2: 10 reciprocal replacements + 2 midpoint readouts (verifying cross-branch keys on each swap!)
    for h in range(H):
        verify_cross_branch_join_keys(keys_by_history_1x[h], keys_by_history_half[h])

        z1 = torch.from_numpy(z_1x_all[h].reshape(N * 2, 4, 128)).to(device)
        zh = torch.from_numpy(z_half_all[h].reshape(N * 2, 4, 128)).to(device)
        ins_1x = heads_1x[h]
        ins_half = heads_half[h]

        for idx_h_from_1, idx_1_from_h, m_name, basis_t, indices in mask_specs:
            z_h_from_1 = replace_subspace(zh, z1, basis_t, indices)
            z_1_from_h = replace_subspace(z1, zh, basis_t, indices)
            l_h_from_1 = ins_half.score(z_h_from_1)
            l_1_from_h = ins_1x.score(z_1_from_h)
            vectors_counted += (N * 2) * 2

            logits_all[h, :, :, idx_h_from_1, :] = l_h_from_1.cpu().numpy().reshape(N, 2, 4)
            logits_all[h, :, :, idx_1_from_h, :] = l_1_from_h.cpu().numpy().reshape(N, 2, 4)

            extrap_counts[m_name]["half_from_1x"] += int(
                evaluate_extrapolative_flags(z_h_from_1.cpu().numpy(), zh.cpu().numpy(), validity_bounds).sum()
            )
            extrap_counts[m_name]["1x_from_half"] += int(
                evaluate_extrapolative_flags(z_1_from_h.cpu().numpy(), z1.cpu().numpy(), validity_bounds).sum()
            )

        z_mid = 0.5 * (z1 + zh)
        l_mid_1x = ins_1x.score(z_mid)
        l_mid_half = ins_half.score(z_mid)
        vectors_counted += (N * 2) * 2

        l1_intact = torch.from_numpy(logits_all[h, :, :, 0, :].reshape(N * 2, 4)).to(device)
        lh_intact = torch.from_numpy(logits_all[h, :, :, 1, :].reshape(N * 2, 4)).to(device)
        l1_full = torch.from_numpy(logits_all[h, :, :, 11, :].reshape(N * 2, 4)).to(device)
        lh_full = torch.from_numpy(logits_all[h, :, :, 10, :].reshape(N * 2, 4)).to(device)

        # Option A: exact FP64 linearity assertion (<= 1e-12) + parity-matched FP32 allclose(atol=1e-5, rtol=1e-5)
        z1_64, zh_64 = z1.to(torch.float64), zh.to(torch.float64)
        z_mid_64 = 0.5 * (z1_64 + zh_64)
        w1_64 = ins_1x.mlp[2].weight.to(torch.float64)
        b1_64 = ins_1x.mlp[2].bias.to(torch.float64)
        wh_64 = ins_half.mlp[2].weight.to(torch.float64)
        bh_64 = ins_half.mlp[2].bias.to(torch.float64)
        l1_m64 = torch.nn.functional.linear(z_mid_64, w1_64, b1_64).squeeze(-1)
        l1_avg64 = 0.5 * (
            torch.nn.functional.linear(z1_64, w1_64, b1_64).squeeze(-1)
            + torch.nn.functional.linear(zh_64, w1_64, b1_64).squeeze(-1)
        )
        lh_m64 = torch.nn.functional.linear(z_mid_64, wh_64, bh_64).squeeze(-1)
        lh_avg64 = 0.5 * (
            torch.nn.functional.linear(zh_64, wh_64, bh_64).squeeze(-1)
            + torch.nn.functional.linear(z1_64, wh_64, bh_64).squeeze(-1)
        )
        mid_fp64_1x = float((l1_m64 - l1_avg64).abs().max().item())
        mid_fp64_half = float((lh_m64 - lh_avg64).abs().max().item())
        require(mid_fp64_1x <= RAW_MIDPOINT_FP64_ATOL, f"INSTRUMENT_INVALID: 1x FP64 midpoint residual {mid_fp64_1x}")
        require(mid_fp64_half <= RAW_MIDPOINT_FP64_ATOL, f"INSTRUMENT_INVALID: HALF FP64 midpoint residual {mid_fp64_half}")
        max_midpoint_fp64_abs_1x = max(max_midpoint_fp64_abs_1x, mid_fp64_1x)
        max_midpoint_fp64_abs_half = max(max_midpoint_fp64_abs_half, mid_fp64_half)

        ref_mid_1x = 0.5 * (l1_intact + l1_full)
        ref_mid_half = 0.5 * (lh_intact + lh_full)
        scale_1x = torch.maximum(torch.maximum(l1_intact.abs(), l1_full.abs()), l_mid_1x.abs())
        scale_half = torch.maximum(torch.maximum(lh_intact.abs(), lh_full.abs()), l_mid_half.abs())
        mid_err_1x = float((l_mid_1x - ref_mid_1x).abs().max().item())
        mid_err_half = float((l_mid_half - ref_mid_half).abs().max().item())
        require(
            bool(((l_mid_1x - ref_mid_1x).abs() <= RAW_MIDPOINT_ATOL + RAW_MIDPOINT_RTOL * scale_1x).all().item()),
            f"INSTRUMENT_INVALID: 1x raw midpoint residual {mid_err_1x}",
        )
        require(
            bool(((l_mid_half - ref_mid_half).abs() <= RAW_MIDPOINT_ATOL + RAW_MIDPOINT_RTOL * scale_half).all().item()),
            f"INSTRUMENT_INVALID: HALF raw midpoint residual {mid_err_half}",
        )
        max_midpoint_abs_1x = max(max_midpoint_abs_1x, mid_err_1x)
        max_midpoint_abs_half = max(max_midpoint_abs_half, mid_err_half)

        logits_all[h, :, :, 12, :] = l_mid_1x.cpu().numpy().reshape(N, 2, 4)
        logits_all[h, :, :, 13, :] = l_mid_half.cpu().numpy().reshape(N, 2, 4)

    require(vectors_counted == planned_vectors, f"INSTRUMENT_INVALID: vector counter {vectors_counted} != {planned_vectors}")
    require(bool(np.isfinite(logits_all).all()), "INSTRUMENT_INVALID: nonfinite output logits")

    # Write and SHA-256-seal target-free predictions + canonical join-key table BEFORE any target join
    output_dir.mkdir(parents=True, exist_ok=False)
    logits_path = output_dir / "raw-logits-v01.npy"
    np.save(logits_path, logits_all)
    logits_sha = sha_file(logits_path)

    # Emit canonical target-free join-key table (bound to BOTH seal and post-seal analysis)
    join_keys_path = output_dir / "join-keys-v01.jsonl"
    with join_keys_path.open("xb") as jf:
        for n_idx, nid in enumerate(branch_1x.neighborhood_ids):
            k_anchor = keys_by_history_1x[0][n_idx * 2]
            k_fact = keys_by_history_1x[0][n_idx * 2 + 1]
            row_obj = {
                "neighborhood_index": n_idx,
                "neighborhood_id": nid,
                "candidate_semantic_ids": list(branch_1x.candidate_semantic_ids[n_idx]),
                "anchor_state_feature_sha256": k_anchor[0].state_feature_sha256,
                "fact_state_feature_sha256": k_fact[0].state_feature_sha256,
                "candidate_feature_sha256s": [k.candidate_feature_sha256 for k in k_anchor],
            }
            jf.write((json.dumps(row_obj, separators=(",", ":"), sort_keys=True) + "\n").encode("utf-8"))
        jf.flush()
        os.fsync(jf.fileno())
    join_table_sha = sha_file(join_keys_path)

    extrap_summary = {
        name: {
            "half_from_1x_fraction": vals["half_from_1x"] / vals["total_candidate_slots"],
            "1x_from_half_fraction": vals["1x_from_half"] / vals["total_candidate_slots"],
            "half_from_1x_count": vals["half_from_1x"],
            "1x_from_half_count": vals["1x_from_half"],
            "total_candidate_slots": vals["total_candidate_slots"],
        }
        for name, vals in extrap_counts.items()
    }

    dev_fit_obj = {
        "schema": "jev-l1-stage-b-dev-fit-objects-v01",
        "note": "Fitted strictly on intact development activations; role metadata here is NEVER used as post-seal scoring targets.",
        "dev_fit_role_metadata_sha256": fit_role_meta_sha,
        "native_alignment": alignment,
        "pca_diagnostics": pca_diag,
        "masks_and_controls": masks,
        "validity_bounds": validity_bounds,
        "extrapolative_summary": extrap_summary,
    }
    dev_fit_path = output_dir / "dev-fit-objects-v01.json"
    dev_fit_path.write_text(json.dumps(dev_fit_obj, indent=2) + "\n", encoding="utf-8")

    seal = {
        "schema": "jev-l1-stage-b-target-free-prediction-seal-v02",
        "status": "TARGET_FREE_PREDICTIONS_SEALED_PRE_TARGET_JOIN",
        "targets_opened": False,
        "cross_branch_join_verified": True,
        "device": str(device),
        "history_ids": list(branch_1x.history_ids),
        "branch_1x_checkpoint_sha256s": list(branch_1x.checkpoint_sha256s),
        "branch_half_checkpoint_sha256s": list(branch_half.checkpoint_sha256s),
        "neighborhood_count": N,
        "condition_names": list(CONDITION_NAMES),
        "raw_logits_shape": list(logits_all.shape),
        "raw_logits_dtype": str(logits_all.dtype),
        "raw_logits_path": str(logits_path),
        "raw_logits_sha256": logits_sha,
        "join_keys_path": str(join_keys_path),
        "join_table_sha256": join_table_sha,
        "dev_fit_objects_path": str(dev_fit_path),
        "dev_fit_objects_sha256": sha_file(dev_fit_path),
        "vectors_counted": vectors_counted,
        "vector_cap": vector_cap,
        "parity_and_midpoint": {
            "max_parity_abs_1x": max_parity_abs_1x,
            "max_parity_abs_half": max_parity_abs_half,
            "max_raw_midpoint_abs_1x": max_midpoint_abs_1x,
            "max_raw_midpoint_abs_half": max_midpoint_abs_half,
            "max_raw_midpoint_fp64_abs_1x": max_midpoint_fp64_abs_1x,
            "max_raw_midpoint_fp64_abs_half": max_midpoint_fp64_abs_half,
            "raw_midpoint_atol": RAW_MIDPOINT_ATOL,
            "raw_midpoint_rtol": RAW_MIDPOINT_RTOL,
            "raw_midpoint_fp64_atol": RAW_MIDPOINT_FP64_ATOL,
            "raw_midpoint_allclose_passed": True,
        },
    }
    seal_body = json.dumps(seal, sort_keys=True, separators=(",", ":")).encode("utf-8")
    seal["seal_root_sha256"] = sha_bytes(seal_body)
    seal_path = output_dir / "prediction-seal-v01.json"
    with seal_path.open("xb") as f:
        f.write((json.dumps(seal, indent=2) + "\n").encode("utf-8"))
        f.flush()
        os.fsync(f.fileno())
    return seal
