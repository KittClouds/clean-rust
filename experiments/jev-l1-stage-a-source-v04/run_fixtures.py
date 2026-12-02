"""Synthetic Stage A candidate. Do not execute without Chief's scoped grant."""
from __future__ import annotations

import argparse
import ast
import hashlib
import json
import math
import os
import sys
from dataclasses import asdict
from pathlib import Path

# This is a convenience guard, not a security or resource boundary.
os.environ["CUDA_VISIBLE_DEVICES"] = ""
import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "experiments" / "jev-l1-stage-a-source-v04"))
import instrument as ins
import reference as ref
sys.path.insert(0, str(Path(__file__).resolve().parent))
import join_guard as jg

CAP = 4096
EXPECTED = 38
SEED = 20261112
PROBE_SHA = "a3049d52e1183c806c84522a617a05646eb86fbcb69af72b5bb26f4808852cb1"


def original_head_class():
    # Extract only the exact bound class: do not import model/tokenizer machinery.
    path = ROOT / "experiments" / "jev-frozen-readout-v01" / "probe.py"
    source = path.read_bytes()
    if hashlib.sha256(source).hexdigest() != PROBE_SHA:
        raise RuntimeError("probe source hash mismatch")
    tree = ast.parse(source, filename=str(path))
    classes = [n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "CompatibilityHead"]
    if len(classes) != 1:
        raise RuntimeError("original head class missing or ambiguous")
    module = ast.fix_missing_locations(ast.Module(body=classes, type_ignores=[]))
    namespace = {"nn": torch.nn, "torch": torch, "F": torch.nn.functional}
    exec(compile(module, str(path), "exec"), namespace)
    return namespace["CompatibilityHead"]


class Budget:
    def __init__(self):
        self.vectors = 0
        self.by_fixture = {}

    def call(self, fixture, fn, *args):
        if self.vectors + 1 > CAP:
            raise RuntimeError("fixture vector cap exceeded")
        self.vectors += 1
        self.by_fixture[fixture] = self.by_fixture.get(fixture, 0) + 1
        return fn(*args)


def check(condition, message):
    if not bool(condition):
        raise AssertionError(message)


def close(a, b, atol=1e-5, rtol=1e-5):
    return torch.allclose(a, b, atol=atol, rtol=rtol)


def measured(evidence, name, a, b, atol=1e-5, rtol=1e-5):
    difference = (a - b).abs()
    allowed = atol + rtol * b.abs()
    evidence["residuals"].append({"check": name, "max_abs": float(difference.max()),
                                  "max_excess": float((difference - allowed).max()),
                                  "atol": atol, "rtol": rtol})
    check(close(a, b, atol, rtol), name)


def must_raise(fn, label):
    try:
        fn()
    except (ValueError, RuntimeError):
        return
    raise AssertionError("negative fixture did not fail: " + label)


def must_reject_join(fn):
    try:
        fn()
    except ValueError as exc:
        if str(exc) == "donor/recipient join mismatch":
            return
        raise AssertionError("wrong join failure: " + str(exc)) from exc
    raise AssertionError("nonzero candidate permutation was accepted")


def alignment(a, b):
    a = a - a.mean(0); b = b - b.mean(0)
    a = a / torch.linalg.vector_norm(a, dim=0)
    b = b / torch.linalg.vector_norm(b, dim=0)
    c = a.T @ b
    diagonal = c.diagonal()
    return int((diagonal >= .8).sum()) >= 112 and int((diagonal >= c.abs().max(1).values - .05).sum()) >= 112


def test_all(budget, evidence):
    torch.set_num_threads(1)
    torch.manual_seed(SEED)
    one, half = ins.SyntheticInstrument().cpu().eval(), ins.SyntheticInstrument().cpu().eval()
    original_cls = original_head_class()
    original1, originalh = original_cls(2048, "mlp", 128).cpu().eval(), original_cls(2048, "mlp", 128).cpu().eval()
    original1.load_state_dict(one.state_dict(), strict=True)
    originalh.load_state_dict(half.state_dict(), strict=True)
    state = [torch.randn(1, 2048), torch.randn(1, 2048)]
    candidates = torch.randn(1, 4, 2048)
    keys = [[ins.JoinKey("synthetic-h0", "synthetic-n0", v, f"candidate-{i}")
             for i in range(4)] for v in ("anchor", "fact")]
    identity = torch.eye(128, dtype=torch.float64)
    # Fixed rotated orthogonal basis; known matrix is the independent expected result.
    expected_pca = identity.clone()
    expected_pca[0, 0], expected_pca[1, 1] = 0.8, 0.8
    expected_pca[0, 1], expected_pca[1, 0] = -0.6, 0.6
    covariance = expected_pca @ torch.diag(torch.arange(128, 0, -1, dtype=torch.float64)) @ expected_pca.T
    _, q = torch.linalg.eigh(covariance)
    q = q.flip(1)
    for i in range(128):
        k = int(torch.argmax(torch.abs(q[:, i])))
        if q[k, i] < 0:
            q[:, i] *= -1
    measured(evidence, "PCA basis/sign", q, expected_pca, 1e-8, 0)
    measured(evidence, "PCA orthonormal", q.T @ q, identity, 1e-8, 0)
    measured(evidence, "PCA reconstruction", q @ q.T @ covariance, covariance, 1e-8, 0)
    aligned = identity.clone()
    check(alignment(aligned, aligned), "native alignment positive")
    drift = torch.cat((torch.arange(32, 64), torch.arange(0, 32), torch.arange(64, 128)))
    check(not alignment(aligned, aligned[:, drift]), "native alignment drift negative")
    selected = tuple(range(16))
    pools = np.arange(16, 128)
    controls = [tuple(int(i) for i in np.random.Generator(np.random.PCG64(seed)).choice(pools, 16, replace=False))
                for seed in (20261112, 20261113)]
    evidence["masks"] = {"selected": list(selected), "native_control": list(controls[0]),
                         "pca_control": list(controls[1])}
    for seed, indices in zip((20261112, 20261113), controls):
        repeat = np.random.Generator(np.random.PCG64(seed)).choice(pools, 16, replace=False)
        check(tuple(int(i) for i in repeat) == indices and len(set(indices)) == 16, "random mask repeat")
    masks = [(identity, selected), (identity, controls[0]), (q, selected),
             (q, controls[1]), (identity, tuple(range(128)))]
    results = []
    with torch.inference_mode():
        for view in range(2):
            z1, zh = one.activate(state[view], candidates), half.activate(state[view], candidates)
            for key in keys[view]:
                ins.require_matched(key, key)
            intact1 = budget.call("matrix", one.score, z1)
            intacth = budget.call("matrix", half.score, zh)
            base1 = budget.call("independent-parity", ref.score, state[view], candidates, dict(one.named_parameters()))
            baseh = budget.call("independent-parity", ref.score, state[view], candidates, dict(half.named_parameters()))
            measured(evidence, f"view{view} functional parity 1x", intact1, base1)
            measured(evidence, f"view{view} functional parity half", intacth, baseh)
            raw1 = budget.call("original-head-parity", original1, state[view], candidates)
            rawh = budget.call("original-head-parity", originalh, state[view], candidates)
            measured(evidence, f"view{view} original parity 1x", intact1, raw1)
            measured(evidence, f"view{view} original parity half", intacth, rawh)
            mask_scores = []
            for basis, mask in masks:
                h_from_1 = jg.replace_candidates(zh, z1, basis, mask, keys[view], keys[view])
                one_from_h = jg.replace_candidates(z1, zh, basis, mask, keys[view], keys[view])
                mask_scores.append((budget.call("matrix", half.score, h_from_1),
                                    budget.call("matrix", one.score, one_from_h)))
            midpoint = (z1 + zh) / 2
            mh = budget.call("matrix", half.score, midpoint)
            m1 = budget.call("matrix", one.score, midpoint)
            fullh, full1 = mask_scores[-1]
            measured(evidence, f"view{view} HALF affine midpoint", mh, (intacth + fullh) / 2, 1e-5, 0)
            measured(evidence, f"view{view} 1X affine midpoint", m1, (intact1 + full1) / 2, 1e-5, 0)
            check(close(m1, m1 + 0.5e-5, 1e-5, 0), "inside tolerance fixture")
            check(not close(m1, m1 + 2e-5, 1e-5, 0), "outside tolerance fixture")
            measured(evidence, f"view{view} zero mask", jg.replace_candidates(zh, z1, identity, (), keys[view], keys[view]), zh)
            measured(evidence, f"view{view} native replacement", jg.replace_candidates(zh, z1, identity, selected, keys[view], keys[view]),
                     ref.coordinate_replace(zh, z1, selected))
            measured(evidence, f"view{view} full mask", jg.replace_candidates(zh, z1, identity, tuple(range(128)), keys[view], keys[view]), z1)
            evidence["views"].append({
                "view": ("anchor", "fact")[view],
                "recipient_keys": [asdict(k) for k in keys[view]],
                "donor_keys": [asdict(k) for k in keys[view]],
                "intact_1x": intact1.tolist(), "intact_half": intacth.tolist(),
                "full_half_from_1x": fullh.tolist(), "full_1x_from_half": full1.tolist(),
                "mid_half": mh.tolist(), "mid_1x": m1.tolist(),
                "functional_1x": base1.tolist(), "functional_half": baseh.tolist(),
                "original_1x": raw1.tolist(), "original_half": rawh.tolist(),
                "max_abs_mid_half": float((mh - (intacth + fullh) / 2).abs().max()),
                "max_abs_mid_1x": float((m1 - (intact1 + full1) / 2).abs().max()),
                "max_abs_reference_1x": float((intact1 - base1).abs().max()),
                "max_abs_reference_half": float((intacth - baseh).abs().max()),
                "max_abs_original_1x": float((intact1 - raw1).abs().max()),
                "max_abs_original_half": float((intacth - rawh).abs().max())
            })
            results.append((intact1, intacth, fullh, full1, mh, m1))
        permutation = torch.tensor([2, 0, 3, 1])
        for label, model, base in (("1x", one, results[0][0]), ("half", half, results[0][1])):
            perm = budget.call("candidate-permutation", model, state[0], candidates[:, permutation])
            measured(evidence, f"candidate permutation {label}", perm, base[:, permutation])
    def gap(t): return t[0, 1] - t[0, 0]
    diffs = [tuple(gap(v) for v in row) for row in results]
    anchor, fact = diffs
    d = (fact[1] - anchor[1]) - (fact[0] - anchor[0])
    a = (fact[2] - anchor[2]) - (fact[1] - anchor[1])
    b = (fact[3] - anchor[3]) - (fact[0] - anchor[0])
    w = (fact[4] - anchor[4]) - (fact[5] - anchor[5])
    evidence["contrast"] = {"D": float(d), "W": float(w), "A_full": float(a),
                            "B_full": float(b),
                            "absolute_identity_residual": abs(float(d - w - (b - a) / 2))}
    check(evidence["contrast"]["absolute_identity_residual"] <= 4e-5, "contrast affine identity")
    check(abs(float(d - (w + 0.01) - (b - a) / 2)) > 4e-5, "perturbed identity negative")
    invalid = ins.JoinKey("synthetic-h0", "synthetic-n0", "fact", "other")
    must_raise(lambda: ins.require_matched(keys[0][0], invalid), "join")
    swap = [0, 2, 1, 3]
    swapped_keys = [keys[1][i] for i in swap]
    must_reject_join(lambda: jg.replace_candidates(z1, zh[:, swap], identity, selected,
                                                   swapped_keys, keys[1]))
    evidence["join_negative"] = {"permutation": swap,
                                  "recipient_candidates": [k.candidate for k in keys[1]],
                                  "donor_candidates": [k.candidate for k in swapped_keys],
                                  "expected_rejection": True, "observed_rejection": True}
    must_raise(lambda: one.activate(state[0], candidates[:, :3]), "dimension")
    bad = state[0].clone(); bad[0, 0] = float("nan")
    must_raise(lambda: one.activate(bad, candidates), "nonfinite")
    bad_basis = identity.clone(); bad_basis[0, 0] = 2
    must_raise(lambda: jg.replace_candidates(z1, zh, bad_basis, selected, keys[0], keys[0]), "basis")
    must_raise(lambda: jg.replace_candidates(z1, zh, identity, (0, 0), keys[0], keys[0]), "duplicate mask")
    k = ref.interval_index(128, .9875)
    ordered_interval = ins.median_interval(list(range(128)))
    tied_interval = ins.median_interval([3.0]*128)
    positive_gate = ins.selective_gate([.1]*128, [.08]*128, [-.1]*128, [-.08]*128)
    wrong_direction_gate = ins.selective_gate([-.02]*128, [.08]*128, [-.1]*128, [-.08]*128)
    # Ranks 50 and 79 are zero-based indices 49 and 78. Calculate their
    # actual binomial coverage independently of both interval implementations.
    actual_coverage = 1.0 - 2.0 * sum(math.comb(128, i) for i in range(50)) / (2 ** 128)
    narrower_coverage = 1.0 - 2.0 * sum(math.comb(128, i) for i in range(51)) / (2 ** 128)
    check(ordered_interval == (49, 78, 49) and k == 49, "anchored exact ranks")
    check(actual_coverage >= .9875 and abs(actual_coverage - .98990986) <= 1e-8, "actual coverage")
    check(narrower_coverage < .9875, "narrowest interval coverage")
    evidence["interval_and_gate"] = {"reference_index": k, "actual_coverage": actual_coverage,
                                     "narrower_coverage": narrower_coverage, "ordered_interval": ordered_interval,
                                     "tied_interval": tied_interval, "positive_gate": positive_gate,
                                     "wrong_direction_gate": wrong_direction_gate}
    check(ordered_interval == (k, 127-k, k), "exact interval")
    check(tied_interval[:2] == (3.0, 3.0), "interval ties")
    check(positive_gate, "positive gate")
    check(not wrong_direction_gate, "wrong-direction gate")
    check(budget.vectors == EXPECTED, "vector count mismatch")
    return {"pca_and_reconstruction": "PASS", "alignment_and_drift": "PASS", "matrix_and_reference": "PASS",
            "permutation_and_negative_joins": "PASS", "affine_and_contrast": "PASS",
            "mask_and_nonfinite_negatives": "PASS", "intervals_and_gate": "PASS"}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args()
    # Parent must already be an isolated, Chief-approved scratch root.
    args.output_dir.mkdir(parents=False, exist_ok=False)
    budget = Budget()
    result = {"schema": "jev-l1-stage-a-fixtures-v04", "status": "FAIL", "seed": SEED, "evidence": {"views": [], "residuals": []}}
    try:
        result["checks"] = test_all(budget, result["evidence"])
        result["status"] = "PASS"
    except Exception as exc:
        result["error"] = f"{type(exc).__name__}: {exc}"
    result["head_vectors"] = budget.vectors
    result["vectors_by_fixture"] = budget.by_fixture
    with (args.output_dir / "fixture-results.json").open("x", encoding="utf-8") as f:
        json.dump(result, f, sort_keys=True, indent=2, allow_nan=False)
        f.write("\n")
    print(json.dumps(result, sort_keys=True, allow_nan=False))
    return 0 if result["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())




