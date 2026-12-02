"""Unit tests locking BANK-06 invariants: firewall, Twin-A parity, history encoding, Bayes laws, guard."""
from __future__ import annotations

import copy
import random
import unittest

import numpy as np

from .analytical_bayes import (
    belief_uncertainty_metrics,
    compute_belief_from_history,
    exact_counterfactual_targets,
    update_belief_one_step,
)
from .features import D_HIST, D_NUM, D_SURF, FirewallViolationError, encode_public_features
from .metrics import balanced_tie_auc
from .models import FactorizedPred, set_deterministic_cpu
from .policies import pi1_greedy_obligation, pi2_conservative_twostep
from .simulator import ActionChoice, capture_snapshot, export_public_state_dict, initial_sim_state, step_deterministic_transition
from .world_spec import (
    TERMINAL_PARTITIONS,
    TRAIN_SPEC_PROFILE,
    LatentStateX,
    PublicContextCues,
    TerminalExecutionNotAuthorizedError,
    WorldInstance,
    WorldSpecProfile,
    apply_p2a_surface_transform,
    enumerate_latent_prior,
    generate_authorized_split,
    generate_twin_a_pairs,
)


class TestBank06Invariants(unittest.TestCase):
    def test_terminal_guard_blocks_all_sealed_partitions(self):
        for p in TERMINAL_PARTITIONS:
            with self.assertRaises(TerminalExecutionNotAuthorizedError):
                generate_authorized_split(p, 4)

    def test_public_firewall_rejects_privileged_and_bayes_keys(self):
        w = generate_authorized_split("UNIT_TEST", 1)[0]
        s = initial_sim_state(w)
        pub = export_public_state_dict(s)
        # Valid passes
        vec = encode_public_features(pub, ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables"))
        self.assertEqual(vec.shape[0], 110)

        for bad_key in ("true_defeater_present", "oracle_disposition", "H_post_disp", "EIG_disp"):
            bad = copy.deepcopy(pub)
            bad["operational_state_S_t"][bad_key] = 0.5
            with self.assertRaises(FirewallViolationError):
                encode_public_features(bad, ActionChoice("A7_Abstain", "Unresolved"))

    def test_twin_a_byte_identical_zero_diff_and_exact_auc_05(self):
        set_deterministic_cpu(7)
        model = FactorizedPred(hidden_dim=64, depth=2, dropout=0.0)
        model.eval()
        pairs = generate_twin_a_pairs("UNIT_TEST", 24)
        scores = []
        labels = []
        for w0, w1 in pairs:
            p0 = export_public_state_dict(initial_sim_state(w0))
            p1 = export_public_state_dict(initial_sim_state(w1))
            self.assertEqual(p0["canonical_input_digest"], p1["canonical_input_digest"])
            act = ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
            x0 = encode_public_features(p0, act)
            x1 = encode_public_features(p1, act)
            self.assertEqual(float(np.max(np.abs(x0 - x1))), 0.0)

            import torch
            with torch.no_grad():
                o0 = model(torch.from_numpy(x0[None, :]))["out_logits"].numpy()
                o1 = model(torch.from_numpy(x1[None, :]))["out_logits"].numpy()
            self.assertEqual(float(np.max(np.abs(o0 - o1))), 0.0)
            scores.extend([float(o0[0, 0]), float(o1[0, 0])])
            labels.extend([0, 1])
        self.assertAlmostEqual(balanced_tie_auc(np.array(scores), np.array(labels)), 0.5, places=9)

    def test_p2a_non_vacuous_surface_feature_change(self):
        w = generate_authorized_split("UNIT_TEST", 2)[1]
        w_p2a = apply_p2a_surface_transform(w)
        p0 = export_public_state_dict(initial_sim_state(w))
        p1 = export_public_state_dict(initial_sim_state(w_p2a))
        x0 = encode_public_features(p0, ActionChoice("A7_Abstain", "Unresolved"))
        x1 = encode_public_features(p1, ActionChoice("A7_Abstain", "Unresolved"))
        surf0 = x0[D_NUM + D_HIST : D_NUM + D_HIST + D_SURF]
        surf1 = x1[D_NUM + D_HIST : D_NUM + D_HIST + D_SURF]
        self.assertGreater(float(np.linalg.norm(surf0 - surf1)), 0.1)

    def test_lossless_4step_history_distinctness(self):
        w = generate_authorized_split("UNIT_TEST", 1)[0]
        s0 = initial_sim_state(w)
        s_a1 = step_deterministic_transition(s0, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"), "pos_verified")
        s_a1_a2 = step_deterministic_transition(s_a1, ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables"), "none_found")

        s_a2 = step_deterministic_transition(s0, ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables"), "none_found")
        s_a2_a1 = step_deterministic_transition(s_a2, ActionChoice("A1_AcquirePositiveEvidence", "slot_primary"), "pos_verified")

        v_12 = encode_public_features(export_public_state_dict(s_a1_a2), ActionChoice("A7_Abstain", "Unresolved"))
        v_21 = encode_public_features(export_public_state_dict(s_a2_a1), ActionChoice("A7_Abstain", "Unresolved"))
        h_12 = v_12[D_NUM : D_NUM + D_HIST]
        h_21 = v_21[D_NUM : D_NUM + D_HIST]
        self.assertGreater(float(np.linalg.norm(h_12 - h_21)), 0.5)

    def test_analytical_bayes_sum1_eig_nonneg_and_positive_delta_h_real(self):
        # Construct skewed clean prior where A2 discovering partial cue raises posterior entropy (DeltaH_real > 0!)
        cues = PublicContextCues(
            requires_cross_revision_check=False,
            requires_identity_binding=False,
            doc_length_tier="short",
            headers_total=4,
            tables_total=0,
            uninformative_heading_count=0,
            candidate_operation_count=1,
            observed_revision_gap=0,
            initial_tokens_budget=2,
            initial_verif_units=1,
            channel_initially_available=True,
            pos_initially_complete=True,
            alias_surface_tokens=("op_sync_alpha", "harness_primary", "rev_curr"),
            known_total_tokens=500,
        )
        prior = enumerate_latent_prior(cues, TRAIN_SPEC_PROFILE)
        dummy_w = WorldInstance(
            source_cluster_id="unit_0",
            representation_variant_id="canon",
            partition_id="UNIT_TEST",
            canon_struct_hash="abc",
            mechanism_composition_tag="M1",
            regime_tag="R1",
            public_cues=cues,
            latent_x=prior[0][0],
            spec_profile=TRAIN_SPEC_PROFILE,
            exogenous_seed=1,
        )
        s0 = initial_sim_state(dummy_w)
        act_a2 = ActionChoice("A2_SearchPotentialDefeaters", "tail_and_tables")
        t_out = exact_counterfactual_targets(prior, s0, act_a2, pi2_conservative_twostep, 3, TRAIN_SPEC_PROFILE)
        self.assertAlmostEqual(sum(t_out["mu_Y"]), 1.0, places=6)
        self.assertGreaterEqual(t_out["EIG_disp"], 0.0)
        self.assertGreaterEqual(t_out["EIG_joint_Z"], 0.0)

        h_before = belief_uncertainty_metrics(prior)["H_post_disp"]
        post_cue, _ = update_belief_one_step(prior, s0, act_a2, "partial_cue_ambiguity", TRAIN_SPEC_PROFILE)
        h_after = belief_uncertainty_metrics(post_cue)["H_post_disp"]
        # Partial cue on skewed 4%-defect prior creates genuine uncertainty increase!
        self.assertGreater(h_after - h_before, 0.10)
        self.assertGreater(t_out["p_entropy_increase"], 0.0)
        self.assertGreater(t_out["expected_pos_entropy_shock"], 0.0)

    def test_snapshot_reset_replay_determinism(self):
        w = generate_authorized_split("UNIT_TEST", 3)[2]
        s0 = initial_sim_state(w)
        snap = capture_snapshot(w, s0)
        act = ActionChoice("A1_AcquirePositiveEvidence", "slot_primary")
        s1a = step_deterministic_transition(copy.deepcopy(snap["state"]), act, "pos_verified")
        s1b = step_deterministic_transition(copy.deepcopy(snap["state"]), act, "pos_verified")
        self.assertEqual(
            export_public_state_dict(s1a)["canonical_input_digest"],
            export_public_state_dict(s1b)["canonical_input_digest"],
        )

    def test_evalspec_dominates_trainspec_under_shifted_prior(self):
        import math
        shift_profile = WorldSpecProfile(
            profile_name="E_PubBayes_EvalSpec_Shift",
            defeater_base_mult=2.5,
            channel_fail_prob=0.25,
            omission_table_penalty=0.10,
        )
        shifted_worlds = generate_authorized_split("UNIT_TEST", 64, profile=shift_profile)
        nll_eval = []
        nll_train = []
        for w in shifted_worlds:
            prior_eval = enumerate_latent_prior(w.public_cues, shift_profile)
            prior_train = enumerate_latent_prior(w.public_cues, TRAIN_SPEC_PROFILE)
            true_d = w.latent_x.oracle_disposition
            pe = sum(p for x, p in prior_eval if x.oracle_disposition == true_d)
            pt = sum(p for x, p in prior_train if x.oracle_disposition == true_d)
            nll_eval.append(-math.log(max(1e-12, pe)))
            nll_train.append(-math.log(max(1e-12, pt)))
        self.assertLess(float(np.mean(nll_eval)), float(np.mean(nll_train)))

    def test_priv_oracle_dominates_public_bayes(self):
        from .analytical_bayes import exact_pubbayes_best_action, priv_oracle_best_action
        from .policies import rollout_closed_loop_episode
        from .simulator import episode_utility
        ws = generate_authorized_split("UNIT_TEST", 48)
        u_pub = []
        u_ora = []
        for w in ws:
            o_p, r_p, _ = rollout_closed_loop_episode(
                w,
                lambda ww, ss, rr: exact_pubbayes_best_action(
                    compute_belief_from_history(ww.public_cues, ss.history, TRAIN_SPEC_PROFILE, initial_sim_state(ww)),
                    ss,
                    TRAIN_SPEC_PROFILE,
                ),
            )
            o_o, r_o, _ = rollout_closed_loop_episode(w, lambda ww, ss, rr: priv_oracle_best_action(ww.latent_x, ss))
            u_pub.append(episode_utility(o_p, r_p))
            u_ora.append(episode_utility(o_o, r_o))
        self.assertGreaterEqual(float(np.mean(u_ora)), float(np.mean(u_pub)))


if __name__ == "__main__":
    unittest.main()
