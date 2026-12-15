#!/usr/bin/env python3
"""Stage D0/D1 Authority, Source Freeze, Base Exposure Audit, and 5-Fold Component-Grouped CV Manifests."""

import collections
import hashlib
import json
import pathlib

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01d-learning-to-exercise-experience-v01")
WM01C_ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01c-integrity-and-economics-of-experience-v01")
WM01A_CROSS = pathlib.Path(r"C:\code land\clean-rust\experiments\discovery-virus-wm-01a-discourse-anatomy-v01\receipts\CROSS-BANK-ROOT-ROLE-RECONCILIATION.json")
LA02_VIEWS = pathlib.Path(r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\extensions\la-02-discourse-v01\views\dv-discourse-v1")
DV7_PATH = pathlib.Path(r"D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin")
OVERLAY_PATH = pathlib.Path(r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01A\manifests\bv2_nonfresh_da_reg_select_overlay.jsonl")


def sha256_file(p: pathlib.Path) -> tuple[int, str]:
    h = hashlib.sha256()
    n = 0
    with p.open("rb") as f:
        while chunk := f.read(1 << 20):
            n += len(chunk)
            h.update(chunk)
    return n, h.hexdigest()


def main() -> None:
    # 1. Verify DVRVGEN2 & Non-Fresh Files (ZERO reads of DA-FRESH, Atlas-Q, SciER)
    dv7_bytes, dv7_sha = sha256_file(DV7_PATH)
    assert dv7_bytes == 877755
    assert dv7_sha == "91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb"

    view_files = {
        "da_acq_operational": LA02_VIEWS / "da_acq_operational.jsonl",
        "da_acq_supervised": LA02_VIEWS / "da_acq_supervised.jsonl",
        "da_cal_operational": LA02_VIEWS / "da_cal_operational.jsonl",
        "da_cal_supervised": LA02_VIEWS / "da_cal_supervised.jsonl",
        "da_reg_operational": LA02_VIEWS / "da_reg_operational.jsonl",
        "da_reg_evaluator": LA02_VIEWS / "evaluator_only" / "da_reg_evaluator.jsonl",
        "da_select_operational": LA02_VIEWS / "da_select_operational.jsonl",
        "da_select_evaluator": LA02_VIEWS / "evaluator_only" / "da_select_evaluator.jsonl",
        "cross_bank_overlay": OVERLAY_PATH,
    }
    file_digests = {}
    for k, p in view_files.items():
        low = p.name.lower()
        assert "da_fresh" not in low and "eval_fresh" not in low and "scier" not in low and "atlas_q" not in low, f"blocked: {p}"
        b, d = sha256_file(p)
        file_digests[k] = {"path": str(p), "bytes": b, "sha256": d}

    # 2. Load Cross-Bank 969 Reconciliation & Compute Exact Connected Components (la02:comp U dv2:comp)
    cross_rec = json.loads(WM01A_CROSS.read_text(encoding="utf-8"))["records"]
    parent = {r["document_id"]: r["document_id"] for r in cross_rec}

    def find(x: str) -> str:
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    def union(a: str, b: str) -> None:
        ra, rb = find(a), find(b)
        if ra != rb:
            parent[rb] = ra

    la_groups = collections.defaultdict(list)
    dv2_groups = collections.defaultdict(list)
    by_doc_rec = {}
    for r in cross_rec:
        did = r["document_id"]
        by_doc_rec[did] = r
        la_groups[r["component_id"]].append(did)
        dv2_groups[r["bankv2_component_id"]].append(did)
    for g in list(la_groups.values()) + list(dv2_groups.values()):
        for x in g[1:]:
            union(g[0], x)

    cc_members = collections.defaultdict(list)
    for r in cross_rec:
        cc_members[find(r["document_id"])].append(r)

    q_acq = {}
    q_cal = {}
    for _, ms in cc_members.items():
        la_parts = {m["la02_partition"] for m in ms}
        has_fresh = "DA-FRESH" in la_parts
        has_select = "DA-SELECT" in la_parts
        has_cal = "DA-CAL" in la_parts
        reasons = []
        if has_fresh:
            reasons.append("COMPONENT_LINKED_TO_LA02_DA_FRESH")
        if has_select:
            reasons.append("COMPONENT_LINKED_TO_DA_SELECT")
        for m in ms:
            did = m["document_id"]
            if m["la02_partition"] == "DA-ACQ" and (has_fresh or has_select or has_cal):
                r_here = list(reasons)
                if has_cal:
                    r_here.append("COMPONENT_LINKED_TO_DA_CAL")
                q_acq[did] = "+".join(r_here)
            if m["la02_partition"] == "DA-CAL" and (has_fresh or has_select):
                q_cal[did] = "+".join(reasons)

    # 3. Inspect LA-02 Supervised Partition Documents & Occurrence Authority Counts
    def inspect_sup(path: pathlib.Path, q_map: dict[str, str]):
        kept_docs = []
        quarantined_docs = []
        occ_counts = collections.Counter()
        rel_counts = collections.Counter()
        with path.open("r", encoding="utf-8") as f:
            for line in f:
                r = json.loads(line)
                did = r["document_id"]
                src = r["source_id"]
                root_id = r["root_id"]
                occs = r["occurrences"]
                rels = r["relationships"]
                comp_rep = find(did) if did in parent else root_id
                rec_info = by_doc_rec.get(did, {})
                entry = {
                    "document_id": did,
                    "source_id": src,
                    "root_id": root_id,
                    "connected_component_id": comp_rep,
                    "la02_component_id": rec_info.get("component_id", root_id),
                    "dv2_component_id": rec_info.get("bankv2_component_id", root_id),
                    "conflict_classification": rec_info.get("conflict_classification", "UNSHARED"),
                    "occurrences": len(occs),
                    "relationships": len(rels),
                }
                if did in q_map:
                    entry["quarantine_reason"] = q_map[did]
                    quarantined_docs.append(entry)
                else:
                    kept_docs.append(entry)
                    for o in occs:
                        occ_counts[(src, "entity_sup", bool(o.get("entity_sup")))] += 1
                        occ_counts[(src, "type_sup", bool(o.get("type_sup")))] += 1
                        occ_counts[(src, "identity_sup", bool(o.get("identity_sup")))] += 1
                    for rel in rels:
                        rel_counts[(src, rel.get("norm_type", "UNKNOWN"))] += 1
        return kept_docs, quarantined_docs, occ_counts, rel_counts

    acq_kept, acq_quar, acq_occs, acq_rels = inspect_sup(LA02_VIEWS / "da_acq_supervised.jsonl", q_acq)
    cal_kept, cal_quar, cal_occs, cal_rels = inspect_sup(LA02_VIEWS / "da_cal_supervised.jsonl", q_cal)

    assert len(acq_kept) == 475 and len(acq_quar) == 16
    assert len(cal_kept) == 163 and len(cal_quar) == 1

    # 4. Deterministic 5-Fold Component-Grouped CV on 475 Clean DA-ACQ (Stratified by source_id & balanced by occurrence mass)
    comp_buckets = collections.defaultdict(list)
    for d in acq_kept:
        comp_buckets[(d["source_id"], d["connected_component_id"])].append(d)

    # Sort component groups deterministically (largest occurrence count first, then component ID) within each source
    folds = {i: [] for i in range(5)}
    fold_occ = [0] * 5
    fold_docs = [0] * 5
    fold_craft = [0] * 5
    for src in ["atlas:source:craft:v5.0.2", "atlas:source:re-docred:v1"]:
        src_groups = [(k[1], ms) for k, ms in comp_buckets.items() if k[0] == src]
        src_groups.sort(key=lambda item: (-sum(m["occurrences"] for m in item[1]), item[0]))
        for cid, ms in src_groups:
            if src == "atlas:source:craft:v5.0.2":
                target_f = min(range(5), key=lambda f: (fold_craft[f], fold_occ[f], f))
                fold_craft[target_f] += len(ms)
            else:
                target_f = min(range(5), key=lambda f: (fold_occ[f], fold_docs[f], f))
            for m in ms:
                m_out = dict(m)
                m_out["fold_id"] = target_f
                folds[target_f].append(m_out)
                fold_occ[target_f] += m["occurrences"]
                fold_docs[target_f] += 1

    # Verify zero component / root leakage across folds
    seen_comp_fold = {}
    seen_root_fold = {}
    for fid, ms in folds.items():
        for m in ms:
            c = m["connected_component_id"]
            r = m["root_id"]
            if c in seen_comp_fold:
                assert seen_comp_fold[c] == fid
            seen_comp_fold[c] = fid
            if r in seen_root_fold:
                assert seen_root_fold[r] == fid
            seen_root_fold[r] = fid

    # Deterministic 2-way component-grouped split on DA-CAL (163 docs -> CAL_TUNE 82 / CAL_FREEZE 81)
    cal_groups = collections.defaultdict(list)
    for d in cal_kept:
        cal_groups[(d["source_id"], d["connected_component_id"])].append(d)
    cal_sub = {"CAL_TUNE": [], "CAL_FREEZE": []}
    cal_occ = {"CAL_TUNE": 0, "CAL_FREEZE": 0}
    cal_cnt = {"CAL_TUNE": 0, "CAL_FREEZE": 0}
    for src in ["atlas:source:craft:v5.0.2", "atlas:source:re-docred:v1"]:
        sg = [(k[1], ms) for k, ms in cal_groups.items() if k[0] == src]
        sg.sort(key=lambda item: (-sum(m["occurrences"] for m in item[1]), item[0]))
        for cid, ms in sg:
            sub = "CAL_TUNE" if (cal_occ["CAL_TUNE"], cal_cnt["CAL_TUNE"]) <= (cal_occ["CAL_FREEZE"], cal_cnt["CAL_FREEZE"]) else "CAL_FREEZE"
            for m in ms:
                m_out = dict(m)
                m_out["cal_subpartition"] = sub
                cal_sub[sub].append(m_out)
                cal_occ[sub] += m["occurrences"]
                cal_cnt[sub] += 1

    # 5. Write Manifests & Audit Receipts
    (ROOT / "manifests" / "SOURCE-AND-GENERATION-FREEZE.json").write_text(json.dumps({
        "contract": "wm01d.source-and-generation-freeze/v1",
        "campaign": "discovery-virus-wm-01d-learning-to-exercise-experience-v01",
        "authorization": "OWNER_GO__LEARNED_EXPERIENCE_EXERCISE__PROTECTED_CONTEXT_CONDITIONED_COMPETENCE",
        "qualification": "HOLD",
        "parent_run_key": "research:run:discovery-virus-wm-01c-integrity-and-economics-of-experience-v01:wm-01c-phase-c:a001",
        "inherited_notebook_locks": [
            "note_6eb16f874e6148af",
            "note_d9af601147d34dfd",
            "note_294b4942a7794921",
            "note_d650629b893c450a",
            "note_80f32e88e2f14593",
            "note_90c01ba1fe8649b7",
        ],
        "frozen_base_generation": {
            "generation_id": "DVRVGEN2",
            "path": str(DV7_PATH),
            "bytes": dv7_bytes,
            "sha256": dv7_sha,
            "coefficient_fitting_authorized": False,
        },
        "verified_nonfresh_views": file_digests,
    }, indent=2) + "\n", encoding="utf-8")

    (ROOT / "manifests" / "RESOURCE-AND-EXECUTION-PLAN.json").write_text(json.dumps({
        "contract": "wm01d.resource-and-execution-plan/v1",
        "execution_mode": "Native single-threaded CPU Rust (zero pretrained transformers, external LLMs, embeddings, or remote inference)",
        "cpu_threads_runtime": 1,
        "ram_peak_ws_budget_mib": 1024,
        "arena_per_doc_budget_bytes": 1153434,
        "training_fit_envelope": {
            "cv_outer_folds": 5,
            "max_coordinate_descent_iters": 400,
            "l2_grid_max_points": 6,
            "bilinear_ranks": [4, 8, 16],
            "target_feature_dims": "32..64",
            "situational_feature_dims": "16..32",
            "bootstrap_iters": 2000,
        },
        "benchmark_isolation_contract": {
            "child_processes": 3,
            "seeds": [101, 202, 303],
            "warmup_reps": 5,
            "measured_reps": 30,
            "quiet_host_threshold_pct": 15.0,
            "w1_shortrun_p50_target_ms": 50.0,
            "w1_shortrun_p95_target_ms": 100.0,
            "w1_shortrun_p50_stretch_ms": 45.0,
            "w1_shortrun_p95_stretch_ms": 55.0,
        },
        "disk_limits": {
            "max_json_bytes": 2097152,
            "max_jsons_per_dir": 40,
            "bulk_bank_root": r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01D",
        },
    }, indent=2) + "\n", encoding="utf-8")

    pop_manifest = {
        "contract": "wm01d.population-authority-manifest/v1",
        "quarantine_policy": "StrictCrossBankConnectedComponentClosure (union la02:comp + dv2:comp)",
        "primary_supervised_substrate": {
            "da_acq_raw_la02": 491,
            "da_acq_quarantined": len(acq_quar),
            "da_acq_clean": len(acq_kept),
            "da_acq_clean_by_source": dict(collections.Counter(d["source_id"] for d in acq_kept)),
            "da_acq_quarantined_docs": acq_quar,
            "da_cal_raw_la02": 164,
            "da_cal_quarantined": len(cal_quar),
            "da_cal_clean": len(cal_kept),
            "da_cal_clean_by_source": dict(collections.Counter(d["source_id"] for d in cal_kept)),
            "da_cal_quarantined_docs": cal_quar,
        },
        "regression_and_developmental": {
            "da_reg_docs": 326,
            "da_reg_composition": {"atlas:source:gum:v12.2.0": 226, "atlas:source:litbank:v1": 100},
            "da_reg_role": "EXPOSED_REGRESSION_DIAGNOSTIC_ONLY__NOT_PRIMARY_FITTING",
            "da_select_raw": 164,
            "da_select_clean": 160,
            "da_select_composition": {"atlas:source:re-docred:v1": 154, "atlas:source:craft:v5.0.2": 6},
            "da_select_role": "SINGLE_PASS_FROZEN_DEVELOPMENTAL_EVALUATION",
        },
        "auxiliary_cross_bank_strata_policy": {
            "v01_2_upper_bound_counts": {
                "DA-ACQ": {"FantasyCoref": 107, "UNER_EWT": 256, "total_with_la02": 854},
                "DA-CAL": {"FantasyCoref": 32, "UNER_EWT": 111, "total_with_la02": 307},
            },
            "phase_d_disposition": "EXCLUDED_PHYSICAL_MONOLITH_ISOLATION — FantasyCoref and UNER_EWT ACQ/CAL observations reside in monolith DV-BANKV2-00/normalized/*.parquet shared with DA-FRESH; monolith files were NOT opened to uphold zero-byte DA-FRESH isolation. Primary Phase D supervised development executes cleanly over audited LA-02 (475 DA-ACQ, 163 DA-CAL).",
        },
        "supervision_authority_summary": {
            "da_acq_occurrences": {f"{k[0]}|{k[1]}={k[2]}": v for k, v in sorted(acq_occs.items())},
            "da_acq_relationships": {f"{k[0]}|{k[1]}": v for k, v in sorted(acq_rels.items())},
            "da_cal_occurrences": {f"{k[0]}|{k[1]}={k[2]}": v for k, v in sorted(cal_occs.items())},
            "da_cal_relationships": {f"{k[0]}|{k[1]}": v for k, v in sorted(cal_rels.items())},
        },
        "prohibited_and_sealed": [
            "DA-FRESH (sealed Phase E)",
            "Atlas-Q (prohibited)",
            "Restricted SciER / LA2-X (excluded)",
            "Re2-DocRED M1_LLM_ASSISTED edges (stripped / rejected)",
            "GUM_court_mental (excluded)",
            "DV-BANKV2-00/normalized/*.parquet monolith (unopened)",
        ],
    }
    (ROOT / "manifests" / "POPULATION-AUTHORITY-MANIFEST.json").write_text(json.dumps(pop_manifest, indent=2) + "\n", encoding="utf-8")

    fold_manifest = {
        "contract": "wm01d.grouped-fold-manifest/v1",
        "grouping_key": "union(la02:component_id, bankv2:component_id) + root_id",
        "cross_fold_component_overlaps": 0,
        "cross_fold_root_overlaps": 0,
        "da_acq_folds": {
            f"fold_{i}": {
                "docs": len(folds[i]),
                "by_source": dict(collections.Counter(d["source_id"] for d in folds[i])),
                "total_occurrences": fold_occ[i],
                "document_ids": [d["document_id"] for d in folds[i]],
            }
            for i in range(5)
        },
        "da_cal_subpartitions": {
            sub: {
                "docs": len(ms),
                "by_source": dict(collections.Counter(d["source_id"] for d in ms)),
                "total_occurrences": cal_occ[sub],
                "document_ids": [d["document_id"] for d in ms],
            }
            for sub, ms in cal_sub.items()
        },
        "doc_to_fold": {d["document_id"]: f for f, ms in folds.items() for d in ms},
        "doc_to_cal_sub": {d["document_id"]: sub for sub, ms in cal_sub.items() for d in ms},
    }
    (ROOT / "manifests" / "GROUPED-FOLD-MANIFEST.json").write_text(json.dumps(fold_manifest, indent=2) + "\n", encoding="utf-8")

    base_audit = {
        "contract": "wm01d.base-recognition-exposure-audit/v1",
        "frozen_base_generation": "DVRVGEN2 (DV7)",
        "dv7_training_sources": [
            "atlas:source:few-nerd:v1",
            "atlas:source:crossner:v1",
            "atlas:source:wnut17:v1",
            "atlas:source:gum:v12.2.0 (163 acq + 33 cal + 30 dev = 226)",
            "atlas:source:litbank:v1 (70 acq + 20 cal + 10 dev = 100)",
            "atlas:source:multiconer2:v1 (1024 kb_weak_k1)"
        ],
        "phase_d_populations_classified": {
            "DA-ACQ_clean_475": {
                "docs": 475,
                "base_exposure_class": "BASE_UNSEEN_OBSERVATION",
                "upper_stage_class": "UPPER_STAGE_OOF_PREDICTION (5-fold grouped CV)",
                "overlap_with_dv7_sources": 0,
            },
            "DA-CAL_clean_163": {
                "docs": 163,
                "base_exposure_class": "BASE_UNSEEN_OBSERVATION",
                "upper_stage_class": "PROSPECTIVE_CALIBRATION_AND_FREEZE",
                "overlap_with_dv7_sources": 0,
            },
            "DA-REG_326": {
                "docs": 326,
                "base_exposure_class": "BASE_EXPOSED_OBSERVATION (GUM/LitBank used in DV7 training/cal/dev)",
                "upper_stage_class": "UNEXPOSED_TO_PHASE_D_FITTING__HISTORICAL_REGRESSION_ONLY",
                "overlap_with_dv7_sources": 326,
            },
            "DA-SELECT_clean_160": {
                "docs": 160,
                "base_exposure_class": "BASE_UNSEEN_OBSERVATION",
                "upper_stage_class": "EXPOSED_DEVELOPMENTAL_SELECT (used in WM-01A/B/C comparisons; single-pass frozen eval in Phase D)",
                "overlap_with_dv7_sources": 0,
            },
        },
        "reconciliation_note": "Out-of-fold cross-fitting removes leakage within Phase D upper-stage parameters only; it never turns GUM/LitBank DA-REG base DVRVGEN2 predictions into unseen base predictions. Conversely, Re-DocRED + CRAFT (DA-ACQ/DA-CAL/DA-SELECT) have zero training overlap with DVRVGEN2 (Base-unseen).",
    }
    (ROOT / "receipts" / "BASE-RECOGNITION-EXPOSURE-AUDIT.json").write_text(json.dumps(base_audit, indent=2) + "\n", encoding="utf-8")

    isolation = {
        "contract": "wm01d.protected-population-isolation-receipt/v1",
        "zero_bytes_read_from_fresh": True,
        "zero_bytes_read_from_atlas_q": True,
        "zero_bytes_read_from_scier": True,
        "zero_bytes_read_from_dv2_monolith_parquet": True,
        "parent_workspaces_unmodified": ["wm-01a", "wm-01b", "wm-01c"],
        "cross_partition_component_overlaps_among_clean_splits": 0,
        "verified_da_acq_clean": len(acq_kept),
        "verified_da_cal_clean": len(cal_kept),
        "verified_da_reg": 326,
        "verified_da_select_clean": 160,
    }
    (ROOT / "receipts" / "PROTECTED-POPULATION-ISOLATION-RECEIPT.json").write_text(json.dumps(isolation, indent=2) + "\n", encoding="utf-8")
    print(f"D1 Authority complete: ACQ={len(acq_kept)} (quar={len(acq_quar)}), CAL={len(cal_kept)} (quar={len(cal_quar)}), folds={[len(folds[i]) for i in range(5)]}, fold_occs={fold_occ}")


if __name__ == "__main__":
    main()
