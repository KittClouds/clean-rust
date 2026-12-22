#!/usr/bin/env python3
"""AF2-G1: Seal frozen design, splits, tariffs, budgets, blind bank, and 8 bets BEFORE scoring."""
import hashlib, json, pathlib

OUT = pathlib.Path(r"C:\code land\clean-rust\Orraea-Odin\aeon-forge-a002\attempts\a002\AF2-DESIGN-LOCK.json")
OUT.parent.mkdir(parents=True, exist_ok=True)

def h256(s: str) -> str:
    return hashlib.sha256(s.encode("utf-8")).hexdigest()

# Independent blind stream seeds derived by SHA-256 (never 20261220!)
blind_seeds = [
    int(h256(f"pylar-blind-bank-af2-v01-stream-{i}")[:12], 16)
    for i in range(8)
]
dev_seeds = [
    int(h256(f"af2-dev-calibration-v01-stream-{i}")[:12], 16)
    for i in range(2)
]

# 24-task template stream structure (4 tasks per regime block; zero labels shown to learners!)
# Task descriptors specify family + reference truth function id + symbol permutation index.
dev_templates = [
    {"id": "dev_0", "family": "temporal_delay_parity", "fn": "lag2_xor_eq"},
    {"id": "dev_1", "family": "temporal_delay_parity", "fn": "lag2_eq"},
    {"id": "dev_2", "family": "boolean_selection",     "fn": "or_xor_or"},
    {"id": "dev_3", "family": "boolean_selection",     "fn": "nand_xor_and"},
    {"id": "dev_4", "family": "modular_carry_arith",   "fn": "fa_carry_out"},
    {"id": "dev_5", "family": "conservation",          "fn": "flux_diff_2"},
    {"id": "dev_6", "family": "noncommuting_comp",     "fn": "l1x_and_lag2"},
    {"id": "dev_7", "family": "noncommuting_comp",     "fn": "l1x_xor_c"},
]

# Blind 24-task regime schedule (frozen before scoring; learners never see regime/family/fn!)
blind_schedule = [
    # 0..3: stationary temporal
    {"slot": 0,  "regime": "stationary_temporal",        "family": "temporal_delay_parity", "fn": "lag2_eq"},
    {"slot": 1,  "regime": "stationary_temporal",        "family": "temporal_delay_parity", "fn": "lag2_xor_eq"},
    {"slot": 2,  "regime": "stationary_temporal",        "family": "temporal_delay_parity", "fn": "lag3_xor"},
    {"slot": 3,  "regime": "stationary_temporal",        "family": "temporal_delay_parity", "fn": "lag2_xor_c"},
    # 4..7: abrupt shift to boolean + selection
    {"slot": 4,  "regime": "abrupt_shift_boolean",       "family": "boolean_selection",     "fn": "or_ab"},
    {"slot": 5,  "regime": "abrupt_shift_boolean",       "family": "boolean_selection",     "fn": "nand_ab_xor_c"},
    {"slot": 6,  "regime": "abrupt_shift_boolean",       "family": "boolean_selection",     "fn": "mux_abc"},
    {"slot": 7,  "regime": "abrupt_shift_boolean",       "family": "boolean_selection",     "fn": "or_xor_or"},
    # 8..11: gradual mixed (carry + conservation + noncommuting)
    {"slot": 8,  "regime": "gradual_mixed",              "family": "modular_carry_arith",   "fn": "fa_carry_out"},
    {"slot": 9,  "regime": "gradual_mixed",              "family": "conservation",          "fn": "diff_a"},
    {"slot": 10, "regime": "gradual_mixed",              "family": "noncommuting_comp",     "fn": "l1x_ab"},
    {"slot": 11, "regime": "gradual_mixed",              "family": "noncommuting_comp",     "fn": "l1x_xor_c"},
    # 12..15: sleeping specialist return + rare exception
    {"slot": 12, "regime": "sleeping_specialist_return", "family": "temporal_delay_parity", "fn": "lag2_eq_xor_d"},
    {"slot": 13, "regime": "sleeping_specialist_return", "family": "temporal_delay_parity", "fn": "lag3_eq"},
    {"slot": 14, "regime": "sleeping_specialist_return", "family": "boolean_selection",     "fn": "nor_ab"},
    {"slot": 15, "regime": "sleeping_specialist_return", "family": "noncommuting_comp",     "fn": "l1x_and_lag2"},
    # 16..19: withheld combinations + permanently cheap
    {"slot": 16, "regime": "withheld_and_cheap",         "family": "conservation",          "fn": "flux_diff_2"},
    {"slot": 17, "regime": "withheld_and_cheap",         "family": "modular_carry_arith",   "fn": "add2_carry_sum"},
    {"slot": 18, "regime": "withheld_and_cheap",         "family": "permanently_cheap",     "fn": "xor_3"},
    {"slot": 19, "regime": "withheld_and_cheap",         "family": "permanently_cheap",     "fn": "and_lag1"},
    # 20..23: irrelevant macro growth + returning family (shifted symbol perms!)
    {"slot": 20, "regime": "irrelevant_and_return",      "family": "noncommuting_comp",     "fn": "l1x_and_d"},
    {"slot": 21, "regime": "irrelevant_and_return",      "family": "temporal_delay_parity", "fn": "lag2_xor_eq"},
    {"slot": 22, "regime": "irrelevant_and_return",      "family": "boolean_selection",     "fn": "and_xor_and"},
    {"slot": 23, "regime": "irrelevant_and_return",      "family": "conservation",          "fn": "edge_xor_lag2"},
]

design = {
    "campaign": "ginger-kitsune-odin-lab-v01",
    "run": "aeon-forge-a002",
    "revision": "01",
    "authority": "proposed",
    "scientific_qualification": "HOLD",
    "regression_fixtures_only": {
        "historical_seed": 20261220,
        "historical_24_stream_excluded_from_blind_score": True,
    },
    "budgets": {
        "tournament_candidate_evals_per_task_total": 15000,
        "historical_ceiling_10k": 10000,
        "historical_ceiling_100k": 100000,
        "cost_horizon_unit1": 12,
        "cost_horizon_quarter_step": 48,
        "off_sentinel_weight": 255,
        "max_contextual_edges": 32,
        "contextual_edge_bytes": 32,
        "contextual_table_max_bytes": 1024,
        "a8_gauge_slots": 2,
        "a8_matched_gauge_slots": 7,
        "a9_max_echo_histories": 7,
        "validation_fresh_traces_per_task": 64,
        "bootstrap_resamples": 10000,
    },
    "tariffs": {
        "TARIFF_V1_COMMON": {
            "candidate_eval": 1, "ast_op": 1, "lookup": 1, "match_scan": 1,
            "update": 1, "verify": 1, "sync_birth": 4, "skipped_pair": 0,
            "timeout_penalty_evals": 15000,
        },
        "TARIFF_V2_HIGH_MACRO_SCAN": {
            "candidate_eval": 1, "ast_op": 3, "lookup": 1, "match_scan": 2,
            "update": 2, "verify": 2, "sync_birth": 8, "skipped_pair": 0,
            "timeout_penalty_evals": 15000,
        },
        "TARIFF_V3_SKIP_CHARGED": {
            "candidate_eval": 1, "ast_op": 1, "lookup": 1, "match_scan": 1,
            "update": 1, "verify": 1, "sync_birth": 4, "skipped_pair": 1,
            "timeout_penalty_evals": 15000,
        },
    },
    "active_macro_bands_quarter_step": {
        "w_core": 4,
        "M_D2":   {"c_expand": 8,  "band": [4, 7],  "off": 255},
        "M_L1X":  {"c_expand": 8,  "band": [4, 7],  "off": 255},
        "M_D3":   {"c_expand": 12, "band": [4, 11], "off": 255},
        "M_EQ":   {"c_expand": 12, "band": [4, 11], "off": 255},
        "M_NAND": {"c_expand": 12, "band": [4, 11], "off": 255},
        "M_OR":   {"c_expand": 20, "band": [4, 19], "off": 255, "note": "12 + c(x) + c(y) >= 20"},
    },
    "dev_seeds": dev_seeds,
    "dev_templates": dev_templates,
    "blind_seeds": blind_seeds,
    "blind_seed_commitment_sha256": h256(json.dumps(blind_seeds)),
    "blind_schedule": blind_schedule,
    "predeclared_bets": [
        {"id": "AF2-Bet-01", "name": "Rank_Preserving_Deletion_Monotonicity", "rule": "0 violations across R1/R2/R3 and 720 perms"},
        {"id": "AF2-Bet-02", "name": "Search_Order_Interaction_Reproduced", "rule": "newest x pool vs pool x pool and cur-first vs rank-preserving isolate the inversion"},
        {"id": "AF2-Bet-03", "name": "Quarter_Grid_Eliminates_Zombie_Exposure", "rule": "w_core=4 sub-expansion bands enable nonzero macro wins vs 0 in diagnostic w=3"},
        {"id": "AF2-Bet-04", "name": "Sentinel_Net_Lifetime_Benefit", "rule": "A5 beats A4 on paired blind streams (no coverage loss, 95% CI excluding 0 under TARIFF_V1_COMMON)"},
        {"id": "AF2-Bet-05", "name": "Contextual_Inner_Web_Advantage", "rule": "A7 beats A5, A7_scalar_ctrl, and A7_shuffled_ctrl (no coverage loss, 95% CI excluding 0)"},
        {"id": "AF2-Bet-06", "name": "Jester_History_Advantage_Over_Unified", "rule": "A9 beats A8, A8_7slot, and A9_reset (no coverage loss, 95% CI excluding 0)"},
        {"id": "AF2-Bet-07", "name": "Cold_Transfer_After_Process_Severance", "rule": "Reloaded AST macros + policy achieve 0 errors on fresh traces & reject corrupt/stale/partial"},
        {"id": "AF2-Bet-08", "name": "Reversal_Under_Regime_Drift", "rule": "At least one regime reverses arm ranking vs stationary_temporal (honest mixed/drift reporting)"},
    ],
}

raw = (json.dumps(design, indent=2) + "\n").encode("utf-8")
OUT.write_bytes(raw)
sha = hashlib.sha256(raw).hexdigest()
(OUT.parent / "AF2-DESIGN-LOCK.json.sha256").write_text(f"{sha}  AF2-DESIGN-LOCK.json\n", encoding="utf-8")
print(f"DESIGN LOCK SEALED: {OUT} ({len(raw)} B, sha256={sha})")
print(f"BLIND COMMITMENT: {design['blind_seed_commitment_sha256']}")
