"""Comprehensive unit & safety test suite for BANK-06 v1.3 (zero terminal partition disk writes)."""
from __future__ import annotations

import pathlib
import random
import subprocess
import sys
import tempfile

import numpy as np
import torch

from .analytical_bayes import (
    compute_belief_from_history,
    discrete_quantiles,
    exact_counterfactual_targets,
)
from .features import FirewallViolationError, encode_public_features
from .generate_terminal_splits import generate_dev_dryrun_splits
from .metrics import (
    exact_mcnemar_one_sided_p,
    pinball_loss_expected,
    spearman_corr,
    spearman_corr_naive_reference,
    spearman_corr_v1_2_legacy,
)
from .models import (
    ConvexLinearActionCond,
    FactorizedPred,
    FlatActionMLP,
    exact_expected_pinball_loss,
)
from .policies import FROZEN_CONTINUATION_POLICIES
from .run_terminal_qualification import run_qualification
from .score_terminal_gates import score_all_gates
from .simulator import ActionChoice, export_public_state_dict, initial_sim_state, step_deterministic_transition
from .world_spec import (
    EVAL_SPEC_PROFILES,
    TERMINAL_EVALUATION_AUTHORIZED,
    TERMINAL_PARTITIONS,
    TerminalExecutionNotAuthorizedError,
    apply_p2a_surface_transform,
    apply_p2b_presentation_shift,
    generate_authorized_split,
    generate_terminal_partition,
    generate_twin_a_pairs,
    generate_twin_b_pairs,
    twin_b_regime_counts,
)


def test_terminal_custody_guards() -> None:
    assert TERMINAL_EVALUATION_AUTHORIZED is False
    for part in TERMINAL_PARTITIONS:
        blocked = False
        try:
            if part == "TWIN_A_TERMINAL":
                generate_twin_a_pairs(part, 2, confirm_owner_terminal_go=False)
            elif part == "TWIN_B_TERMINAL":
                generate_twin_b_pairs(part, 2, confirm_owner_terminal_go=False)
            else:
                generate_terminal_partition(part, 4, confirm_owner_terminal_go=False)
        except TerminalExecutionNotAuthorizedError:
            blocked = True
        assert blocked, f"Failed to block unauthorized {part}!"

    pkg_root = pathlib.Path(__file__).resolve().parent.parent
    r1 = subprocess.run(
        [sys.executable, "-m", "bank06_impl_v1_3.generate_terminal_splits"],
        cwd=str(pkg_root),
        capture_output=True,
        text=True,
    )
    assert r1.returncode != 0 and "TERMINAL_EXECUTION_NOT_AUTHORIZED" in r1.stderr

    r2 = subprocess.run(
        [sys.executable, "-m", "bank06_impl_v1_3.run_terminal_qualification", "--mode", "terminal", "--out-json", "ignored.json"],
        cwd=str(pkg_root),
        capture_output=True,
        text=True,
    )
    assert r2.returncode != 0 and "TERMINAL_EXECUTION_NOT_AUTHORIZED" in r2.stderr
    assert not (pkg_root / "ignored.json").exists()
    print("[PASS] test_terminal_custody_guards")


def test_firewall_and_lossless_history() -> None:
    bad_obj = {"operational_state_S_t": {"oracle_disposition": "Supported"}}
    caught = False
    try:
        encode_public_features(bad_obj, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
    except FirewallViolationError:
        caught = True
    assert caught

    worlds = generate_authorized_split("UNIT_TEST", 4)
    s0 = initial_sim_state(worlds[0])
    s1a = step_deterministic_transition(s0, ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables"), "none_found")
    s1b = step_deterministic_transition(s0, ActionChoice("A3_ResolveSemanticIdentity", "cross_harness"), "identity_exact")
    fa = encode_public_features(export_public_state_dict(s1a), ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
    fb = encode_public_features(export_public_state_dict(s1b), ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"))
    assert np.linalg.norm(fa - fb) > 0.5
    print("[PASS] test_firewall_and_lossless_history")


def test_defect01_spearman_exact_ties() -> None:
    rng = np.random.default_rng(2026)
    # 1. Untied monotonic & noisy
    x1 = np.array([1.0, 2.0, 3.0, 4.0, 5.0])
    assert abs(spearman_corr(x1, x1 * 2.0 + 1.0) - 1.0) < 1e-12
    assert abs(spearman_corr(x1, -x1) + 1.0) < 1e-12

    # 2. Constant vector -> strictly None
    assert spearman_corr(np.ones(20), rng.normal(size=20)) is None
    assert spearman_corr(rng.normal(size=20), np.full(20, 0.0)) is None

    # 3. Heavy exact ties (~90% zeros) vs O(N^2) naive reference + permutation invariance
    x_heavy = np.concatenate([np.zeros(90), np.linspace(0.05, 0.50, 10)])
    y_heavy = np.concatenate([np.zeros(85), np.array([0.01, 0.02, 0.0, 0.0, 0.0]), np.linspace(0.04, 0.45, 10)])
    # Also simulate neural jitter around 0 on predicted x_pred while y_heavy has exact zeros:
    x_pred_jitter = np.concatenate([rng.normal(0.0, 1e-5, size=90), np.linspace(0.05, 0.50, 10)])
    # Demonstrate DEFECT-01: legacy double-argsort is NOT invariant to order within exact ties!
    rev_perm = np.concatenate([np.arange(84, -1, -1), np.arange(85, 100)])
    legacy_orig = spearman_corr_v1_2_legacy(x_pred_jitter, y_heavy)
    legacy_perm = spearman_corr_v1_2_legacy(x_pred_jitter[rev_perm], y_heavy[rev_perm])
    exact_orig = spearman_corr(x_pred_jitter, y_heavy)
    exact_perm = spearman_corr(x_pred_jitter[rev_perm], y_heavy[rev_perm])
    naive_orig = spearman_corr_naive_reference(x_pred_jitter, y_heavy)
    assert exact_orig is not None and naive_orig is not None and exact_perm is not None
    assert abs(exact_orig - naive_orig) < 1e-12
    assert abs(exact_orig - exact_perm) < 1e-12, "Exact average-rank Spearman must be permutation invariant!"
    assert abs(legacy_orig - legacy_perm) > 0.05, "Expected legacy argsort to depend spuriously on index order of ties"

    for _ in range(10):
        perm = rng.permutation(len(x_heavy))
        a = x_heavy[perm]
        b = y_heavy[rng.permutation(len(y_heavy))]
        r_fast = spearman_corr(a, b)
        r_ref = spearman_corr_naive_reference(a, b)
        assert abs(r_fast - r_ref) < 1e-12
    print("[PASS] test_defect01_spearman_exact_ties")


def test_defect02_noncrossing_quantiles_and_pinball() -> None:
    q05, q50, q95 = discrete_quantiles([-0.2, 0.1, 0.4], [0.2, 0.5, 0.3])
    assert abs(q05 - (-0.2)) < 1e-12 and abs(q50 - 0.1) < 1e-12 and abs(q95 - 0.4) < 1e-12

    torch.manual_seed(0)
    x = torch.randn(32, 110)
    # Mark last 8 rows as A7/A8 terminal actions
    x[-8:, 88:96] = 0.0
    x[-8:, 88 + 6] = 1.0  # A7_Abstain one-hot at act_s + 6 (act_s = 24+48+16 = 88)
    with torch.no_grad():
        for cls in (ConvexLinearActionCond, FlatActionMLP, FactorizedPred):
            mdl = cls()
            out = mdl(x)
            q = out["dh_quant"]
            assert q.shape == (32, 3)
            assert torch.all(q[:, 0] <= q[:, 1] + 1e-7)
            assert torch.all(q[:, 1] <= q[:, 2] + 1e-7)
            assert float(torch.max(torch.abs(q[-8:]))) == 0.0

    # Expected pinball loss non-negativity & numpy parity
    dh_v = torch.tensor([[0.1, -0.2, 0.3, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]])
    dh_p = torch.tensor([[0.5, 0.3, 0.2, 0.0, 0.0, 0.0], [1.0, 0.0, 0.0, 0.0, 0.0, 0.0]])
    q_p = torch.tensor([[-0.1, 0.1, 0.25], [0.0, 0.0, 0.0]])
    t_loss = float(exact_expected_pinball_loss(q_p, dh_v, dh_p).item())
    n_loss = float(np.mean(pinball_loss_expected(q_p.numpy(), dh_v.numpy(), dh_p.numpy())))
    assert abs(t_loss - n_loss) < 1e-6 and t_loss >= 0.0
    print("[PASS] test_defect02_noncrossing_quantiles_and_pinball")


def test_twin_b_regime_stratification() -> None:
    pairs_256 = generate_twin_b_pairs("DEV_TWIN_B", 256)
    cnt_256 = twin_b_regime_counts(pairs_256)
    assert cnt_256["canon_defeat"] == cnt_256["perm_defeat"]
    assert sum(cnt_256["canon_defeat"].values()) == 128

    pairs_512 = generate_twin_b_pairs("UNIT_TEST", 512)
    cnt_512 = twin_b_regime_counts(pairs_512)
    assert cnt_512["canon_defeat"] == cnt_512["perm_defeat"]
    assert cnt_512["canon_defeat"] == {"R1_CleanTight": 87, "R2_HighDefectOrAlias": 87, "R3_BudgetTradeoff_Rich": 82}

    for w0, w1 in pairs_512:
        assert w0.latent_x.defeater_present != w1.latent_x.defeater_present
        assert w0.public_cues.alias_surface_tokens != w1.public_cues.alias_surface_tokens
        d0 = {**w0.public_cues.__dict__, "alias_surface_tokens": None}
        d1 = {**w1.public_cues.__dict__, "alias_surface_tokens": None}
        assert d0 == d1
    print("[PASS] test_twin_b_regime_stratification")


def test_p2a_p2b_in_memory_unit_test_worlds() -> None:
    base_worlds = generate_authorized_split("UNIT_TEST", 8)
    for w in base_worlds:
        wp2a = apply_p2a_surface_transform(w, w.spec_profile)
        assert wp2a.public_cues.alias_surface_tokens != w.public_cues.alias_surface_tokens
        assert wp2a.latent_x == w.latent_x
        assert wp2a.isomorphic_parent_cluster_id == w.source_cluster_id

        wp2b = apply_p2b_presentation_shift(w, EVAL_SPEC_PROFILES["P2b_PRES_SHIFT"])
        assert wp2b.latent_x == w.latent_x
        assert wp2b.public_cues.uninformative_heading_count >= w.public_cues.uninformative_heading_count
        assert wp2b.public_cues.known_total_tokens > w.public_cues.known_total_tokens
    print("[PASS] test_p2a_p2b_in_memory_unit_test_worlds")


def test_mcnemar_and_pipeline_dryrun() -> None:
    p_val = exact_mcnemar_one_sided_p(17, 0)
    assert abs(p_val - (0.5 ** 17)) < 1e-12

    # Test end-to-end DEV dryrun split gen + temp model weights + terminal runner + 9-gate scorer
    pkg_dir = pathlib.Path(__file__).resolve().parent
    sap_path = pkg_dir.parent / "schemas" / "bank_06_sap_v1.3.json"
    import json
    sap = json.loads(sap_path.read_text(encoding="utf-8"))

    with tempfile.TemporaryDirectory() as tmp:
        tmp_p = pathlib.Path(tmp)
        dry_manifest = generate_dev_dryrun_splits(tmp_p / "dry_splits")
        assert dry_manifest["terminal_splits_generated"] is False

        w_dir = tmp_p / "tmp_weights"
        w_dir.mkdir(parents=True, exist_ok=True)
        builders = {
            "F_SimpleActionCond": lambda: ConvexLinearActionCond(),
            "G_FlatActionMLP": lambda: FlatActionMLP(hidden_dim=128, depth=2, dropout=0.05),
            "G_FactorizedPred": lambda: FactorizedPred(hidden_dim=128, depth=2, dropout=0.05),
            "Ab1_StateOnly": lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05),
            "Ab2_ActionOnly": lambda: FactorizedPred(hidden_dim=64, depth=2, dropout=0.05),
            "Ab3_Markov_S_Only": lambda: FactorizedPred(hidden_dim=128, depth=2, dropout=0.05),
            "Ab4_UnsignedEntropyOnly": lambda: FactorizedPred(hidden_dim=128, depth=2, dropout=0.05),
        }
        for name, fn in builders.items():
            torch.save(fn().state_dict(), w_dir / f"{name}.pt")

        res = run_qualification(mode="dev_dry_run", weights_dir=w_dir, B_boot=50, dryrun_max_clusters=16)
        assert res["dry_run_mode"] is True and res["terminal_splits_opened"] is False
        scored = score_all_gates(res, sap)
        assert len(scored["gates"]) == 9
    print("[PASS] test_mcnemar_and_pipeline_dryrun")


def main() -> int:
    test_terminal_custody_guards()
    test_firewall_and_lossless_history()
    test_defect01_spearman_exact_ties()
    test_defect02_noncrossing_quantiles_and_pinball()
    test_twin_b_regime_stratification()
    test_p2a_p2b_in_memory_unit_test_worlds()
    test_mcnemar_and_pipeline_dryrun()
    print("ALL_V1_3_UNIT_TESTS_PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
