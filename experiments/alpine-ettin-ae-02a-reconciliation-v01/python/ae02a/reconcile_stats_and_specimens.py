"""Reconcile AE-01 immutability attestation, statistical accounting (1,193 vs 1,200),
and specimen accounting (49 trained checkpoints vs 30 frozen confirmation configurations).
"""

from __future__ import annotations

import json
import statistics
from collections import defaultdict
from pathlib import Path
from typing import Any, Dict, List

from .common import AE01_BANK, AE01_EXPOSED_CONFIRM_PATH, AE01_ROOT, AE02A_ROOT, load_exposed_ae01_confirm, sha256_file


def build_immutability_attestation() -> Dict[str, Any]:
    """Snapshot SHA-256 digests across AE-01 manifests, receipts, contracts, src, and populations."""
    targets = (
        sorted((AE01_ROOT / "contracts").glob("*"))
        + sorted((AE01_ROOT / "manifests").glob("*.json"))
        + sorted((AE01_ROOT / "receipts").glob("*.json"))
        + sorted((AE01_ROOT / "src").rglob("*.rs"))
        + sorted((AE01_ROOT / "python" / "ae01").glob("*.py"))
        + [
            AE01_BANK / "populations" / "ae_train.jsonl",
            AE01_BANK / "populations" / "ae_dev.jsonl",
            AE01_BANK / "populations" / "ae_select.jsonl",
            AE01_BANK / "populations" / "ae_stress.jsonl",
            AE01_EXPOSED_CONFIRM_PATH,
        ]
    )
    entries = []
    for p in targets:
        if p.is_file():
            entries.append({
                "path": str(p),
                "bytes": p.stat().st_size,
                "sha256": sha256_file(p),
                "role": "EXPOSED_REGRESSION_EVIDENCE" if p == AE01_EXPOSED_CONFIRM_PATH else "IMMUTABLE_AE01_RECORD",
            })
    out = {
        "schema": "ae02a.ae01_immutability_attestation/1",
        "file_count": len(entries),
        "ae01_confirm_reclassification": "EXPOSED_REGRESSION_EVIDENCE",
        "entries": entries,
    }
    (AE02A_ROOT / "manifests" / "AE01-IMMUTABILITY-ATTESTATION.json").write_text(
        json.dumps(out, indent=2), encoding="utf-8"
    )
    return out


def reconcile_statistical_accounting() -> Dict[str, Any]:
    """Reconcile 1,193 vs 1,200 scored AE-CONFIRM episodes + pooled vs individual seed reporting."""
    eps = load_exposed_ae01_confirm()
    craw = json.loads((AE01_ROOT / "manifests" / "CONFIRMATION-EVALUATION-RAW.json").read_text(encoding="utf-8"))

    # Exact partition of all 1,200 AE-CONFIRM episodes
    no_world_eps = []
    exec_total = 0
    exec_with_world = 0
    exec_conflict = 0
    rel_total = 0
    rel_with_world = 0
    rel_conflict = 0
    by_level_counts: Dict[str, Dict[str, int]] = defaultdict(lambda: defaultdict(int))

    for e in eps:
        ev = e["evaluator_only"]
        lvl = e["level"]
        qk = e["query"]["query_kind"]
        has_w = bool(ev.get("expected_world_states"))
        by_level_counts[lvl]["n_episodes"] += 1
        if has_w:
            by_level_counts[lvl]["n_world_episodes"] += 1
        else:
            by_level_counts[lvl]["n_empty_world_conflict"] += 1
            no_world_eps.append({
                "episode_id": e["episode_id"],
                "level": lvl,
                "stratum": e.get("stratum"),
                "query_kind": qk,
                "expected_relational_label": ev.get("expected_relational_label"),
                "support_authorities": [s.get("source_authority") for s in e["support_events"]],
            })
        if qk == "EXECUTION":
            exec_total += 1
            if has_w:
                exec_with_world += 1
            else:
                exec_conflict += 1
        else:
            rel_total += 1
            by_level_counts[lvl]["n_rel_episodes"] += 1
            if has_w:
                rel_with_world += 1
            else:
                rel_conflict += 1

    # Inspect frozen rows & verify denominator arithmetic against CONFIRMATION-EVALUATION-RAW.json
    individual_seed_rows = []
    grouped_primary: Dict[str, List[Dict[str, Any]]] = defaultdict(list)
    for row in craw["rows"]:
        ov = row["overall"]
        n_ep = int(ov["n_episodes"])
        n_w = int(ov["n_world_episodes"])
        n_rel = int(ov["n_rel_episodes"])
        w_acc = float(ov["world_exact_match"])
        exact_world_hits = round(w_acc * n_w)
        # Reconstruct integer numerator accuracy on n=1193
        reconstructed_rate = exact_world_hits / float(n_w)
        diff_from_stored = abs(reconstructed_rate - w_acc)

        rec = {
            "run_id": row["run_id"],
            "family": row["family"],
            "control": row["control"],
            "seed": row["seed"],
            "structural_mode": row["structural_mode"],
            "diagnostic_mode": row["diagnostic_mode"],
            "n_episodes_total": n_ep,
            "n_world_episodes": n_w,
            "n_rel_episodes": n_rel,
            "world_exact_hits_on_1193": exact_world_hits,
            "world_exact_match_1193": w_acc,
            "integer_ratio_reconstruction_diff": diff_from_stored,
            "lower_bound_rate_if_all_7_conflict_counted_wrong_on_1200": exact_world_hits / float(n_ep),
            "upper_bound_rate_if_all_7_conflict_abstained_correctly_on_1200": (exact_world_hits + len(no_world_eps)) / float(n_ep),
            "L0_n143_exact": row["by_level"]["L0"]["world_exact_match"],
            "L1_n250_exact": row["by_level"]["L1"]["world_exact_match"],
            "L2_n800_exact": row["by_level"]["L2"]["world_exact_match"],
            "rel_tristate_acc_548": ov["rel_tristate_acc"],
            "clipped_nll": ov["clipped_nll"],
            "abstain_auroc": ov["abstain_auroc"],
        }
        individual_seed_rows.append(rec)
        if row["structural_mode"] == "none" and row["diagnostic_mode"] == "D0_RAW":
            grouped_primary[f"{row['family']}__{row['control']}"].append(rec)

    pooled_primary = []
    for k, grp in sorted(grouped_primary.items()):
        vals = [g["world_exact_match_1193"] for g in grp]
        nlls = [g["clipped_nll"] for g in grp]
        rels = [g["rel_tristate_acc_548"] for g in grp]
        pooled_primary.append({
            "config_key": k,
            "seeds": [g["seed"] for g in grp],
            "world_exact_match_1193_individual": vals,
            "world_exact_match_1193_mean": statistics.mean(vals),
            "world_exact_match_1193_std": statistics.stdev(vals) if len(vals) > 1 else 0.0,
            "clipped_nll_mean": statistics.mean(nlls),
            "rel_tristate_acc_548_mean": statistics.mean(rels),
        })

    # Reconcile paired bootstrap exact_vec length 1200 vs n_world_episodes 1193
    s4_slots_boot = craw["paired_bootstrap_vs_s1_gru_s0"][
        "S4_PLASTIC_CTM__S4-GUARDED__W64_T4__soft_sink__typed_role_slots__D0_RAW__s20261207__minus__S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207"
    ]
    s4_row = next(r for r in craw["rows"] if "S4_PLASTIC_CTM__S4-GUARDED" in r["run_id"] and r["structural_mode"] == "typed_role_slots")
    gru_row = next(r for r in craw["rows"] if r["run_id"] == "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207")
    diff_on_1193 = s4_row["overall"]["world_exact_match"] - gru_row["overall"]["world_exact_match"]

    out = {
        "schema": "ae02a.statistical_accounting_reconciliation/1",
        "ae_confirm_population_partition": {
            "total_episodes": len(eps),
            "non_empty_world_episodes": exec_with_world + rel_with_world,
            "empty_world_conflict_episodes": len(no_world_eps),
            "execution_total": exec_total,
            "execution_non_empty_world": exec_with_world,
            "execution_conflict_empty_world": exec_conflict,
            "relational_total": rel_total,
            "relational_non_empty_world": rel_with_world,
            "relational_conflict_empty_world": rel_conflict,
            "by_level": {k: dict(v) for k, v in sorted(by_level_counts.items())},
            "excluded_7_episodes": no_world_eps,
        },
        "root_cause_of_1193_vs_1200_discrepancy": [
            "1. Neural `world_exact_match` in `metrics_and_train.py` computes `np.mean([exact_vec[i] for i in range(B) if has_world[i] > 0.5])`, giving denominator n=1,193 (143 in L0 + 250 in L1 + 800 in L2; 233 in heldout_mappings) by excluding 7 L0 CONFLICT episodes whose `expected_world_states` is `[]`.",
            "2. Meanwhile `ExactS0` (`ae01_cli.rs:162`) evaluates `pred.expected_world_states == ep.evaluator_only.expected_world_states` across all n=1,200 episodes (scoring `[] == []` as exact match on the 7 CONFLICT episodes -> 1,200/1,200).",
            "3. Additionally, neural `paired_episode_bootstrap` (`n_episodes=1200`) used `exact_vec` of length 1,200: 1,193 entries checked `world_exact`, 3 CONFLICT RELATIONAL entries checked `rel_pred == UNKNOWN`, and the 4 CONFLICT EXECUTION entries (`target_has_world=0, target_has_rel=0`) silently received hardcoded `ep_ok=0.0` regardless of `abstain` confidence.",
            "4. Therefore, neural `S4+typed_role_slots - S1_GRU` difference on the 1,193 world-scored episodes is +0.03269 (+3.27 pp: 0.34786 - 0.31517), whereas the 1,200-entry `exact_vec` bootstrap reported mean_delta=+0.03333 (+3.33 pp) because the 3 CONFLICT RELATIONAL episodes differed by +1 hit between those two checkpoints while all 4 CONFLICT EXECUTION episodes stayed constant 0.0."
        ],
        "s4_slots_vs_s1_gru_reconciliation": {
            "n1193_world_exact_diff": diff_on_1193,
            "n1200_reported_bootstrap": s4_slots_boot,
        },
        "max_integer_numerator_reconstruction_error": max(r["integer_ratio_reconstruction_diff"] for r in individual_seed_rows),
        "pooled_3seed_primary_summary": pooled_primary,
        "all_30_frozen_individual_seed_rows": individual_seed_rows,
    }
    (AE02A_ROOT / "manifests" / "STATISTICAL-ACCOUNTING-RECONCILIATION.json").write_text(
        json.dumps(out, indent=2), encoding="utf-8"
    )
    return out


def reconcile_specimen_accounting() -> Dict[str, Any]:
    """Produce exact 1-to-1 ledger separating 49 trained checkpoints, 30 frozen confirmation configs, and 1 ExactS0."""
    pri = json.loads((AE01_ROOT / "manifests" / "MATRIX-RESULTS-PRIMARY.json").read_text(encoding="utf-8"))
    ctl = json.loads((AE01_ROOT / "manifests" / "MATRIX-RESULTS-CONTROLS.json").read_text(encoding="utf-8"))
    frz = json.loads((AE01_ROOT / "manifests" / "SPECIMEN-FREEZE-MANIFEST.json").read_text(encoding="utf-8"))
    craw = json.loads((AE01_ROOT / "manifests" / "CONFIRMATION-EVALUATION-RAW.json").read_text(encoding="utf-8"))

    ckpt_files = sorted((AE01_BANK / "checkpoints").glob("*.meta.json"))
    ckpt_ids_disk = {p.name[:-10] for p in ckpt_files}
    pri_map = {r["run_id"]: r for r in pri["records"]}
    ctl_map = {r["run_id"]: r for r in ctl["records"]}
    frz_ids = set(frz["frozen_run_ids"])
    craw_ids = {r["run_id"] for r in craw["rows"]}

    assert ckpt_ids_disk == (set(pri_map) | set(ctl_map)), "Disk checkpoints must match Primary U Controls"
    assert len(set(pri_map) & set(ctl_map)) == 0, "Primary and Controls must be disjoint"
    assert frz_ids == craw_ids, "Frozen IDs must match Confirmation rows"
    assert frz_ids <= ckpt_ids_disk, "Frozen IDs must be subset of 49 checkpoints"

    frz_sha_map = {e["run_id"]: e["checkpoint_sha256"] for e in frz["frozen_entries"]}
    ledger = []
    sha_verified_count = 0
    for rid in sorted(ckpt_ids_disk):
        src_phase = "PRIMARY_3SEED" if rid in pri_map else "CONTROLS_DIAGNOSTICS"
        rec = pri_map.get(rid) or ctl_map[rid]
        pt_path = Path(rec["checkpoint_pt"])
        pt_sha = sha256_file(pt_path)
        is_frozen = rid in frz_ids
        if is_frozen:
            assert pt_sha == frz_sha_map[rid], f"Checkpoint SHA mismatch for {rid}"
            sha_verified_count += 1
        ledger.append({
            "run_id": rid,
            "matrix_origin": src_phase,
            "matrix_group": rec.get("group"),
            "family": rec["family"],
            "control": rec["control"],
            "width": rec["width"],
            "T_ticks": rec["T_ticks"],
            "sink_mode": rec["sink_mode"],
            "structural_mode": rec["structural_mode"],
            "diagnostic_mode": rec["diagnostic_mode"],
            "seed": rec["seed"],
            "frozen_for_ae_confirm": is_frozen,
            "evaluated_on_splits": (
                ["AE-SELECT", "AE-DEV", "AE-CONFIRM_EXPOSED"] if is_frozen else ["AE-SELECT"]
            ),
            "checkpoint_pt_sha256": pt_sha,
        })

    out = {
        "schema": "ae02a.specimen_accounting_reconciliation/1",
        "counts": {
            "total_trained_neural_checkpoints": len(ckpt_ids_disk),
            "primary_3seed_checkpoints": len(pri_map),
            "control_and_structural_checkpoints": len(ctl_map),
            "frozen_confirmation_neural_configs": len(frz_ids),
            "frozen_from_primary": len(set(pri_map) & frz_ids),
            "frozen_from_controls": len(set(ctl_map) & frz_ids),
            "unfrozen_exploratory_neural_configs": len(ckpt_ids_disk - frz_ids),
            "algorithmic_exact_reference_specimens": 1,
            "total_ae_confirm_evaluated_entries": len(craw_ids) + 1,
            "frozen_checkpoint_sha256_verified": sha_verified_count,
        },
        "reconciliation_note": (
            "AE-01 trained 49 neural PyTorch checkpoints on GPU (24 in MATRIX-RESULTS-PRIMARY + 25 in MATRIX-RESULTS-CONTROLS). "
            "Of those 49, exactly 30 were locked into SPECIMEN-FREEZE-MANIFEST.json and evaluated on AE-CONFIRM (all 24 primary 3-seed runs + 4 typed_role_slots + 2 D3_TYPED_AST). "
            "The remaining 19 neural checkpoints (W32 ablations, T=1/T=8 tick sweeps, S2-FIXED/MDISABLED/explicit_noop, bilinear_interaction, tp_binding, S3-FIXED/ZERO, S4-FIXED/NOSYNC) were NEVER frozen for AE-CONFIRM and served strictly as AE-SELECT / A3 exploratory & mechanistic controls. "
            "ExactS0Machine is 1 deterministic algorithmic Rust specimen (0 trained weights), yielding 30 neural + 1 ExactS0 = 31 confirmation rows."
        ),
        "complete_49_checkpoint_ledger": ledger,
    }
    (AE02A_ROOT / "manifests" / "SPECIMEN-ACCOUNTING-RECONCILIATION.json").write_text(
        json.dumps(out, indent=2), encoding="utf-8"
    )
    return out


def main() -> None:
    att = build_immutability_attestation()
    stat = reconcile_statistical_accounting()
    spec = reconcile_specimen_accounting()
    print("Immutability attested files:", att["file_count"])
    print("Confirm partition:", json.dumps(stat["ae_confirm_population_partition"], indent=2))
    print("Specimen counts:", json.dumps(spec["counts"], indent=2))


if __name__ == "__main__":
    main()
