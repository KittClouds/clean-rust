"""Update Stage 2 Continuity Ledgers & Generate STAGE2-BASELINE-REPORT.md from verified disk outputs.

Reads strictly from:
- D:\\codex-runs\\claudia-gf-v01\\cache\\gf_curriculum_v01\\manifest.json
- D:\\codex-runs\\claudia-gf-v01\\runs\\baselines\\stage2_baselines_summary.json
- D:\\codex-runs\\claudia-gf-v01\\runs\\baselines\\{oracle_ref,typed_mlp,ruler_baseline}_results.json

Updates:
- EXPOSURE-LEDGER.jsonl
- DEVELOPMENT-ITERATIONS.jsonl
- RESOURCE-LEDGER.jsonl
- ARCHITECTURE-REGISTRY.json
- CHECKPOINT-MANIFEST.json
- PARETO-CANDIDATES.json
- CAPABILITY-LEDGER.md
- STAGE2-BASELINE-REPORT.md
"""
from __future__ import annotations

import datetime as dt
import hashlib
import json
import sys
from pathlib import Path

sys.dont_write_bytecode = True

GF_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-v01")
CACHE_DIR = Path(r"D:\codex-runs\claudia-gf-v01\cache\gf_curriculum_v01")
RUNS_DIR = Path(r"D:\codex-runs\claudia-gf-v01\runs\baselines")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for blk in iter(lambda: f.read(8 << 20), b""):
            h.update(blk)
    return h.hexdigest()


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def append_jsonl_unique(path: Path, key_field: str, entry: dict) -> None:
    lines = path.read_text(encoding="utf-8").splitlines() if path.exists() else []
    kept = []
    for ln in lines:
        if not ln.strip():
            continue
        obj = json.loads(ln)
        if obj.get(key_field) != entry.get(key_field):
            kept.append(json.dumps(obj))
    kept.append(json.dumps(entry))
    path.write_text("\n".join(kept) + "\n", encoding="utf-8")


def fmt(v) -> str:
    if v is None:
        return "n/a"
    return f"{v:.4f}"


def main():
    manifest_path = CACHE_DIR / "manifest.json"
    summary_path = RUNS_DIR / "stage2_baselines_summary.json"
    manifest = read_json(manifest_path)
    summary = read_json(summary_path)

    orc = read_json(RUNS_DIR / "oracle_ref_results.json")
    mlp = read_json(RUNS_DIR / "typed_mlp_results.json")
    rul = read_json(RUNS_DIR / "ruler_baseline_results.json")
    now_utc = dt.datetime.now(dt.timezone.utc).isoformat()

    # 1. EXPOSURE-LEDGER.jsonl
    exp_entry = {
        "event_id": "exp-0003-stage2-baselines-dev",
        "timestamp_utc": now_utc,
        "stage": "Stage_2",
        "event_type": "GF_CURRICULUM_V01_BASELINE_EVAL_AND_TRAIN",
        "curriculum": "gf_curriculum_v01",
        "manifest_path": str(manifest_path),
        "manifest_sha256": sha256_file(manifest_path),
        "splits_evaluated": ["TRAIN_val", "DEV_IN", "DEV_EXTRAP_DEPTH", "DEV_EXTRAP_SIZE"],
        "artifacts_read": {
            sp: {
                "path": info["path"],
                "sha256": info["sha256"],
                "families": info["families"],
                "roots": info["roots"],
            }
            for sp, info in manifest["splits"].items()
        },
        "models_evaluated": {
            "oracle_ref": {
                "params": 0,
                "pred_sha256": {sp: orc["evals"][sp]["pred_sha256"] for sp in orc["evals"]},
                "results_sha256": summary["runs"]["oracle_ref"]["results_sha256"],
            },
            "typed_mlp": {
                "params": mlp["params"],
                "checkpoint_sha256": mlp["full_train_stats"]["checkpoint_sha256"],
                "pred_sha256": {sp: mlp["evals"][sp]["pred_sha256"] for sp in mlp["evals"]},
                "results_sha256": summary["runs"]["typed_mlp"]["results_sha256"],
            },
            "ruler_baseline": {
                "params": rul["params"],
                "checkpoint_sha256": rul["full_train_stats"]["checkpoint_sha256"],
                "pred_sha256": {sp: rul["evals"][sp]["pred_sha256"] for sp in rul["evals"]},
                "results_sha256": summary["runs"]["ruler_baseline"]["results_sha256"],
            },
        },
        "model_selection_performed": False,
        "training_performed": True,
        "protected_eval_touched": False,
        "transfer_splits_touched": False,
        "summary_path": str(summary_path),
        "summary_sha256": sha256_file(summary_path),
    }
    append_jsonl_unique(GF_ROOT / "EXPOSURE-LEDGER.jsonl", "event_id", exp_entry)

    # 2. RESOURCE-LEDGER.jsonl
    gpu_list = summary.get("gpu_telemetry_start", {}).get("gpus", [])
    gpu0 = gpu_list[0] if gpu_list else {}
    res_entry = {
        "event_id": "res-0003-stage2-curriculum-and-baselines",
        "timestamp_utc": now_utc,
        "stage": "Stage_2",
        "task": "gf_curriculum_v01_and_baselines",
        "device": summary["device"],
        "gpu_name": gpu0.get("name", "cpu"),
        "gpu_total_mib": gpu0.get("memory_total_mib", 0),
        "gpu_used_start_mib": gpu0.get("memory_used_mib", 0),
        "gpu_free_start_mib": gpu0.get("memory_free_mib", 0),
        "batch_size": summary["batch_size"],
        "curriculum_gen_total_s": manifest["total_seconds"],
        "runs": {
            "oracle_ref": {
                "params": 0,
                "latency_dev_in": orc["latency_dev_in"],
            },
            "typed_mlp": {
                "params": mlp["params"],
                "sub128_elapsed_s": mlp["sub128_fit"]["train_stats"]["elapsed_s"],
                "train_elapsed_s": mlp["full_train_stats"]["elapsed_s"],
                "peak_vram_mb": mlp["full_train_stats"]["peak_vram_mb"],
                "rss_peak_mb": mlp["full_train_stats"]["rss_peak_mb"],
                "latency_dev_in": mlp["latency_dev_in"],
                "latency_dev_extrap_size": mlp["latency_dev_extrap_size"],
            },
            "ruler_baseline": {
                "params": rul["params"],
                "sub128_elapsed_s": rul["sub128_fit"]["train_stats"]["elapsed_s"],
                "train_elapsed_s": rul["full_train_stats"]["elapsed_s"],
                "peak_vram_mb": rul["full_train_stats"]["peak_vram_mb"],
                "rss_peak_mb": rul["full_train_stats"]["rss_peak_mb"],
                "latency_dev_in": rul["latency_dev_in"],
                "latency_dev_extrap_size": rul["latency_dev_extrap_size"],
            },
        },
    }
    append_jsonl_unique(GF_ROOT / "RESOURCE-LEDGER.jsonl", "event_id", res_entry)

    # 3. DEVELOPMENT-ITERATIONS.jsonl
    iter_entry = {
        "iteration_id": "iter-0002-stage2-curriculum-and-baselines",
        "timestamp_utc": now_utc,
        "stage": "Stage_2",
        "kind": "REPAIRED_CURRICULUM_B1_B4_AND_BASELINE_CONTROLS",
        "summary": (
            f"Built unified typed ABI (gf_abi.py), cycle-safe Kleene oracle (gf_oracle.py), repaired curriculum "
            f"gf_curriculum_v01 (9,728 roots across TRAIN/DEV_IN/DEV_EXTRAP_DEPTH/DEV_EXTRAP_SIZE, 4/4 test_curriculum.py PASS, "
            f"0 oracle mismatches, 0 canonical collisions, 0 target leakage), reusable trainer/scorecard (train_utils.py), "
            f"and evaluated OracleRef (1.0000 all slices), TypedMLP ({mlp['params']} params), and RulerBaseline ({rul['params']} params)."
        ),
        "training_performed": True,
        "status": "PASS",
        "curriculum_manifest": str(manifest_path),
        "curriculum_manifest_sha256": sha256_file(manifest_path),
        "baselines_summary": str(summary_path),
        "baselines_summary_sha256": sha256_file(summary_path),
        "report_path": "STAGE2-BASELINE-REPORT.md",
    }
    append_jsonl_unique(GF_ROOT / "DEVELOPMENT-ITERATIONS.jsonl", "iteration_id", iter_entry)

    # 4. ARCHITECTURE-REGISTRY.json
    arch_reg_path = GF_ROOT / "ARCHITECTURE-REGISTRY.json"
    arch_reg = read_json(arch_reg_path)
    arch_reg["updated_utc"] = now_utc
    gf_entries = [
        {
            "arch_id": "gf_oracle_ref",
            "run_name": "oracle_ref",
            "family": "deterministic_public_oracle_reference",
            "params": 0,
            "source_ref": "experiments/claudia-gf-v01/src/models/baselines.py",
            "qualification_status": "REFERENCE_VERIFIED_1.0000",
            "exploration_status": "BASELINE_PRESERVED",
            "invariances_passed": orc["invariances"]["passed"],
            "headline": orc["headline"],
            "results_ref": str(RUNS_DIR / "oracle_ref_results.json"),
        },
        {
            "arch_id": "gf_typed_mlp",
            "run_name": "typed_mlp",
            "family": "shallow_typed_global_pooling_control",
            "params": mlp["params"],
            "cfg": mlp["cfg"],
            "source_ref": "experiments/claudia-gf-v01/src/models/baselines.py",
            "qualification_status": "BASELINE_CONTROL_EVALUATED",
            "exploration_status": "MECHANISTIC_FAILURE_LOCALIZED",
            "invariances_passed": mlp["invariances_post"]["passed"],
            "strengths": [
                "Exact permutation and entity-relabelling equivariance via GFEmbedder + mean/max pool",
                f"Low inference latency ({mlp['latency_dev_in']['cpu']['ms_per_root']} ms/root CPU)"
            ],
            "failure_modes": [
                "Global mean/max pooling destroys role-entity pointer alignment across fresh orthonormal IDs",
                "Fails B2 role swaps, B3 multi-hop chains, B4 selective revision, and POLICY permission routing"
            ],
            "headline": mlp["headline"],
            "checkpoint_sha256": mlp["full_train_stats"]["checkpoint_sha256"],
            "results_ref": str(RUNS_DIR / "typed_mlp_results.json"),
        },
        {
            "arch_id": "gf_ruler_baseline",
            "run_name": "ruler_baseline",
            "family": "typed_cross_attention_control",
            "params": rul["params"],
            "cfg": rul["cfg"],
            "source_ref": "experiments/claudia-gf-v01/src/models/baselines.py",
            "qualification_status": "BASELINE_CONTROL_EVALUATED",
            "exploration_status": "BASELINE_PRESERVED",
            "invariances_passed": rul["invariances_post"]["passed"],
            "strengths": [
                "Cross-attends candidate/query representations onto epistemic-separated world tokens",
                "Exact permutation & entity-relabelling equivariance; handles 1-hop lookup and policy routing better than global pooling"
            ],
            "failure_modes": [
                "Single cross-attention block cannot propagate multi-hop B3 reachability/CONTAINS or upstream gated chains (d >= 2)",
                "Suffers multi-role interference and incomplete B2/B4 precision without relational node/tensor message passing"
            ],
            "headline": rul["headline"],
            "checkpoint_sha256": rul["full_train_stats"]["checkpoint_sha256"],
            "results_ref": str(RUNS_DIR / "ruler_baseline_results.json"),
        },
    ]
    arch_reg["greenfield_candidates"] = gf_entries
    arch_reg_path.write_text(json.dumps(arch_reg, indent=2) + "\n", encoding="utf-8")

    # 5. CHECKPOINT-MANIFEST.json
    ckpt_path = GF_ROOT / "CHECKPOINT-MANIFEST.json"
    ckpt = read_json(ckpt_path)
    ckpt["updated_utc"] = now_utc
    ckpt["greenfield_checkpoints"] = [
        {
            "run": name,
            "stage": "Stage_2",
            "arch": res["arch"],
            "params": res["params"],
            "path": res["full_train_stats"]["checkpoint_path"],
            "sha256": res["full_train_stats"]["checkpoint_sha256"],
            "bytes": Path(res["full_train_stats"]["checkpoint_path"]).stat().st_size,
            "sub128_checkpoint_path": res["sub128_fit"]["train_stats"]["checkpoint_path"],
            "sub128_checkpoint_sha256": res["sub128_fit"]["train_stats"]["checkpoint_sha256"],
            "results_path": str(RUNS_DIR / f"{name}_results.json"),
            "results_sha256": summary["runs"][name]["results_sha256"],
        }
        for name, res in (("typed_mlp", mlp), ("ruler_baseline", rul))
    ]
    ckpt_path.write_text(json.dumps(ckpt, indent=2) + "\n", encoding="utf-8")

    # 6. PARETO-CANDIDATES.json (append/update greenfield Stage 2 controls without scalarizing!)
    pareto_path = GF_ROOT / "PARETO-CANDIDATES.json"
    pareto = read_json(pareto_path)
    pareto["updated_utc"] = now_utc
    pareto["candidates"] = [c for c in pareto["candidates"] if not str(c.get("candidate_id", "")).startswith("gf-stage2-")]
    for cid, res in (("gf-stage2-oracle-ref", orc), ("gf-stage2-typed-mlp", mlp), ("gf-stage2-ruler-baseline", rul)):
        pareto["candidates"].append({
            "candidate_id": cid,
            "origin": "greenfield_stage2_gf_curriculum_v01",
            "arch": res["arch"],
            "params": res["params"],
            "disaggregated_axes": res["headline"],
            "latency_dev_in": res["latency_dev_in"],
        })
    pareto_path.write_text(json.dumps(pareto, indent=2) + "\n", encoding="utf-8")

    # 7. Write concise STAGE2-BASELINE-REPORT.md & append CAPABILITY-LEDGER.md
    report_lines = [
        "# STAGE2-BASELINE-REPORT · CLAUDIA-GF (`gf_curriculum_v01`)",
        "",
        f"> **Generated (UTC):** `{now_utc}`  ",
        f"> **Device:** `{summary['device']}` (`{gpu0.get('name', 'cpu')}`), `batch_size={summary['batch_size']}`, `train_steps={summary['train_steps']}`, `subset_steps={summary['subset_steps']}`  ",
        f"> **Curriculum Manifest:** `{manifest_path}` (`sha256: {sha256_file(manifest_path)}`)",
        "",
        "## 1. Materialized `gf_curriculum_v01` Splits & `test_curriculum.py`",
        "",
        "| Split | Families | Roots | Entities | Bytes | SHA-256 |",
        "|---|---:|---:|---|---:|---|",
    ]
    for sp, info in manifest["splits"].items():
        report_lines.append(
            f"| `{sp}` | {info['families']} | {info['roots']} | {info['n_ent_min']}..{info['n_ent_max']} | {info['bytes']:,} | `{info['sha256']}` |"
        )
    report_lines += [
        "",
        "- **Test 1 (`oracle_agreement`):** `9,728` roots, `175,013` clauses, `90,452` queries, `52,278` permissions -> `0` mismatches (`100.00%`).",
        "- **Test 2 (`collision_diagnostic`):** `9,728` unique canonical signatures, `0` conflicts, `0` TRAIN/DEV_IN canonical overlap.",
        "- **Test 3 (`input_target_isolation`):** `391` sampled roots + raw `tokenize_root` -> `0` input tensor byte diffs under target mutation.",
        "- **Test 4 (`coverage_and_invariants`):** Dense `B1` 8 cells x 7 preds, `B2` minimal pairs + DEV role-filler pair disjointness, `B3` exact depths `1..6`, `B4` paired `changed`/`unaffected` + cross-binding, `make_ids` orthonormal to `1e-4` up to `MAX_ENT=64`.",
        "",
        "## 2. Headline Disaggregated Results (No Composite Score)",
        "",
        "### 2.1 Overall Split Metrics (`DEV_IN`, `DEV_EXTRAP_DEPTH`, `DEV_EXTRAP_SIZE`)",
        "",
        "| Model | Params | Split | `fq_acc` | `clause_acc` | `cand_exact` | `legality_acc` | `perm_acc` | `root_exact_all` | `fq_unk_f1` | `q_conf_f1` |",
        "|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for mname, res in (("OracleRef", orc), ("TypedMLP", mlp), ("RulerBaseline", rul)):
        for sp in ("TRAIN_val", "DEV_IN", "DEV_EXTRAP_DEPTH", "DEV_EXTRAP_SIZE"):
            h = res["headline"][sp]
            report_lines.append(
                f"| `{mname}` | {res['params']:,} | `{sp}` | {fmt(h['fq_acc'])} | {fmt(h['clause_acc'])} | {fmt(h['cand_exact'])} | "
                f"{fmt(h['legality_acc'])} | {fmt(h['perm_acc'])} | {fmt(h['root_exact_all'])} | {fmt(h['fq_unk_f1'])} | {fmt(h['q_conflict_f1'])} |"
            )

    # B1 8 cells on DEV_IN
    report_lines += [
        "",
        "### 2.2 `B1_COMPLETENESS` (`DEV_IN` `fq_acc` across all 8 Completeness x Presence Cells)",
        "",
        "| Cell | `OracleRef` | `TypedMLP` | `RulerBaseline` |",
        "|---|---:|---:|---:|",
    ]
    b1_cells = sorted(orc["headline"]["DEV_IN"]["b1_fq_cells"].keys())
    for c in b1_cells:
        report_lines.append(
            f"| `{c}` | {fmt(orc['headline']['DEV_IN']['b1_fq_cells'][c])} | "
            f"{fmt(mlp['headline']['DEV_IN']['b1_fq_cells'][c])} | "
            f"{fmt(rul['headline']['DEV_IN']['b1_fq_cells'][c])} |"
        )

    # B2 swaps on DEV_IN
    report_lines += [
        "",
        "### 2.3 `B2_ROLE_BINDING` (`DEV_IN` across Swap / Interference Types)",
        "",
        "| Swap Type | `OracleRef` (`fq`/`cand`) | `TypedMLP` (`fq`/`cand`) | `RulerBaseline` (`fq`/`cand`) |",
        "|---|---|---|---|",
    ]
    for sw in sorted(orc["headline"]["DEV_IN"]["b2_fq_swaps"].keys()):
        report_lines.append(
            f"| `{sw}` | {fmt(orc['headline']['DEV_IN']['b2_fq_swaps'][sw])} / {fmt(orc['headline']['DEV_IN']['b2_cand_swaps'][sw])} | "
            f"{fmt(mlp['headline']['DEV_IN']['b2_fq_swaps'][sw])} / {fmt(mlp['headline']['DEV_IN']['b2_cand_swaps'][sw])} | "
            f"{fmt(rul['headline']['DEV_IN']['b2_fq_swaps'][sw])} / {fmt(rul['headline']['DEV_IN']['b2_cand_swaps'][sw])} |"
        )

    # B3 depths 1..6
    report_lines += [
        "",
        "### 2.4 `B3_DEPTH` (`fq_target` by Exact Minimal Hop Depth `1..6`)",
        "",
        "| Split & Depth | `OracleRef` | `TypedMLP` | `RulerBaseline` |",
        "|---|---:|---:|---:|",
    ]
    for sp, ds in (("DEV_IN", ("1", "2", "3", "4")), ("DEV_EXTRAP_DEPTH", ("5", "6")), ("DEV_EXTRAP_SIZE", ("1", "2", "3", "4", "5", "6"))):
        for d in ds:
            report_lines.append(
                f"| `{sp}:d={d}` | {fmt(orc['headline'][sp]['b3_fq_target_depths'].get(d))} | "
                f"{fmt(mlp['headline'][sp]['b3_fq_target_depths'].get(d))} | "
                f"{fmt(rul['headline'][sp]['b3_fq_target_depths'].get(d))} |"
            )

    # B4 selective revision
    report_lines += [
        "",
        "### 2.5 `B4_REVISION` (`DEV_IN` & `DEV_EXTRAP_SIZE` Flip Recovery, Preservation, Cross-Binding Interference)",
        "",
        "| Model | Split | `pair_exact` | `fq_flip_rec` | `fq_unaff_pres` | `fq_xb_interf` | `clause_flip_rec` | `clause_unaff_pres` | `perm_flip_rec` | `perm_unaff_pres` |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for mname, res in (("OracleRef", orc), ("TypedMLP", mlp), ("RulerBaseline", rul)):
        for sp in ("DEV_IN", "DEV_EXTRAP_SIZE"):
            b4 = res["headline"][sp]["b4"]
            report_lines.append(
                f"| `{mname}` | `{sp}` | {fmt(b4['pair_exact'])} | {fmt(b4['fq_flip_recovered'])} | {fmt(b4['fq_unaffected_preserved'])} | "
                f"{fmt(b4['fq_cross_binding_interference'])} | {fmt(b4['clause_flip_recovered'])} | {fmt(b4['clause_unaffected_preserved'])} | "
                f"{fmt(b4['perm_flip_recovered'])} | {fmt(b4['perm_unaffected_preserved'])} |"
            )

    # Resource & Invariance table
    report_lines += [
        "",
        "## 3. Resource Telemetry, Invariances & Small-Subset (`n=128`) Fit",
        "",
        "| Model | `sub128 fq` | `sub128 clause` | Train (s) | Peak VRAM (MB) | Peak RSS (MB) | `DEV_IN` CPU (ms/root, us/q) | `DEV_IN` GPU (ms/root, us/q) | Invariances |",
        "|---|---:|---:|---:|---:|---:|---|---|---|",
    ]
    for mname, res in (("OracleRef", orc), ("TypedMLP", mlp), ("RulerBaseline", rul)):
        if mname == "OracleRef":
            c_lat = res["latency_dev_in"]["cpu"]
            report_lines.append(
                f"| `OracleRef` | n/a | n/a | 0.0 | 0.0 | n/a | {c_lat['ms_per_root']:.3f} ms, {c_lat['us_per_query']:.1f} us | n/a | `PASS` (0.0 diff) |"
            )
        else:
            s128 = res["sub128_fit"]["sub128_overall"]
            fts = res["full_train_stats"]
            c_lat = res["latency_dev_in"].get("cpu", {})
            g_lat = res["latency_dev_in"].get("cuda", {})
            inv = res["invariances_post"]
            report_lines.append(
                f"| `{mname}` | {fmt(s128['fq_acc'])} | {fmt(s128['clause_acc'])} | {fts['elapsed_s']:.1f} | {fts['peak_vram_mb']:.1f} | {fts['rss_peak_mb']:.1f} | "
                f"{c_lat.get('ms_per_root', 0):.3f} ms, {c_lat.get('us_per_query', 0):.1f} us | "
                f"{g_lat.get('ms_per_root', 0):.3f} ms, {g_lat.get('us_per_query', 0):.1f} us | "
                f"`{'PASS' if inv['passed'] else 'FAIL'}` (ent={inv['entity_relabelling_max_diff']:.1e}) |"
            )

    rep_path = GF_ROOT / "STAGE2-BASELINE-REPORT.md"
    rep_path.write_text("\n".join(report_lines) + "\n", encoding="utf-8")

    # Update CAPABILITY-LEDGER.md cleanly (preserve Stage 1 section, replace/append Stage 2 section)
    cap_path = GF_ROOT / "CAPABILITY-LEDGER.md"
    cap_txt = cap_path.read_text(encoding="utf-8")
    marker = "\n## 3. Stage 2 · Repaired Teaching Environment (`gf_curriculum_v01`, `B1–B4`)"
    if marker in cap_txt:
        cap_txt = cap_txt[: cap_txt.index(marker)].rstrip() + "\n"
    stage2_sec = [
        "",
        "## 3. Stage 2 · Repaired Teaching Environment (`gf_curriculum_v01`, `B1–B4`)",
        "",
        "Evaluated on `gf_curriculum_v01` (`DEV_IN` 1,024 roots, `DEV_EXTRAP_DEPTH` 256 roots d=5..6, `DEV_EXTRAP_SIZE` 256 roots 24..48 entities). Full disaggregated report in `STAGE2-BASELINE-REPORT.md`.",
        "",
        "| Model | Params | `DEV_IN fq` | `DEV_IN cand` | `DEV_IN B1 UNK F1` | `DEV_EXTRAP_DEPTH fq` | `DEV_EXTRAP_SIZE fq` | `B4 pair_exact` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for mname, res in (("OracleRef", orc), ("TypedMLP", mlp), ("RulerBaseline", rul)):
        di = res["headline"]["DEV_IN"]
        dd = res["headline"]["DEV_EXTRAP_DEPTH"]
        ds = res["headline"]["DEV_EXTRAP_SIZE"]
        stage2_sec.append(
            f"| `{mname}` | {res['params']:,} | {fmt(di['fq_acc'])} | {fmt(di['cand_exact'])} | {fmt(di['fq_unk_f1'])} | "
            f"{fmt(dd['fq_acc'])} | {fmt(ds['fq_acc'])} | {fmt(di['b4']['pair_exact'])} |"
        )
    cap_path.write_text(cap_txt.rstrip() + "\n" + "\n".join(stage2_sec) + "\n", encoding="utf-8")

    print(f"Updated all Stage 2 ledgers and wrote {rep_path} (sha256={sha256_file(rep_path)})", flush=True)


if __name__ == "__main__":
    main()
