#!/usr/bin/env python3
"""Validate and summarize the frozen Stage A associative-recall screen."""

from __future__ import annotations

import hashlib
import json
import math
import statistics
from pathlib import Path


CAMPAIGN = Path(__file__).resolve().parents[1]
ATTEMPT = CAMPAIGN / "artifacts/stage-a/associative-recall-cpu-v02"
SPEC_PATH = ATTEMPT / "run-spec.json"
RECORDS_PATH = ATTEMPT / "run-records.jsonl"
CPU_RECEIPTS_PATH = ATTEMPT / "process-tree-cpu-receipts.jsonl"


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8-sig"))


def read_jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8-sig").splitlines() if line.strip()]


def mean_sd(values: list[float]) -> dict[str, float]:
    return {
        "mean": statistics.mean(values),
        "sample_sd": statistics.stdev(values),
        "min": min(values),
        "max": max(values),
    }


def main() -> None:
    spec = read_json(SPEC_PATH)
    spec_hash = hashlib.sha256(SPEC_PATH.read_bytes()).hexdigest().upper()
    run_records = {record["run"]: record for record in read_jsonl(RECORDS_PATH)}
    cpu_receipts = {record["run"]: record for record in read_jsonl(CPU_RECEIPTS_PATH)}
    expected = {f"{model}-seed-{seed}" for model in ("CMM", "CTM") for seed in (0, 1, 2)}
    if set(run_records) != expected or set(cpu_receipts) != expected:
        raise SystemExit("Expected exactly six completed run records and six CPU receipts.")

    per_model: dict[str, dict] = {}
    raw_runs: list[dict] = []
    for model in ("CMM", "CTM"):
        rows = []
        for seed in (0, 1, 2):
            run_name = f"{model}-seed-{seed}"
            run_dir = ATTEMPT / run_name
            summary = read_json(run_dir / "summary.json")
            config_path = run_dir / ".hydra/config.yaml"
            config_text = config_path.read_text(encoding="utf-8-sig")
            record = run_records[run_name]
            cpu = cpu_receipts[run_name]
            if record["status"] != "COMPLETED" or not cpu["summary_json_present"]:
                raise SystemExit(f"Run did not complete cleanly: {run_name}")
            if record.get("run_spec_sha256") != spec_hash:
                raise SystemExit(f"Run spec hash mismatch: {run_name}")
            for expected_text in ("device: -1", "d_model: 64", "epochs: 80", "num_samples: 1600"):
                if expected_text not in config_text:
                    raise SystemExit(f"Run config mismatch for {run_name}: missing {expected_text!r}")
            metrics = summary["test_metrics"]
            numeric = [summary["runtime"], summary["performance"], *metrics.values()]
            if not all(math.isfinite(float(value)) for value in numeric):
                raise SystemExit(f"Non-finite output in {run_name}")
            if not (summary["parameter_count"] > 0 and cpu["process_tree_cpu_seconds_lower_bound"] > 0):
                raise SystemExit(f"Invalid parameter or CPU accounting in {run_name}")
            row = {
                "run": run_name,
                "model": model,
                "seed": seed,
                "parameter_count": summary["parameter_count"],
                "model_runtime_seconds": summary["runtime"],
                "test_metrics": metrics,
                "process_tree_cpu_seconds_lower_bound": cpu["process_tree_cpu_seconds_lower_bound"],
                "process_tree_cpu_hours_lower_bound": cpu["process_tree_cpu_hours_lower_bound"],
                "run_spec_sha256": spec_hash,
                "summary_path": str((run_dir / "summary.json").relative_to(CAMPAIGN)),
                "config_path": str(config_path.relative_to(CAMPAIGN)),
            }
            rows.append(row)
            raw_runs.append(row)

        metric_names = sorted(rows[0]["test_metrics"])
        per_model[model] = {
            "n_seeds": len(rows),
            "parameter_count": rows[0]["parameter_count"],
            "model_runtime_seconds": mean_sd([row["model_runtime_seconds"] for row in rows]),
            "test_metrics": {
                name: mean_sd([float(row["test_metrics"][name]) for row in rows])
                for name in metric_names
            },
            "process_tree_cpu_seconds_lower_bound": sum(
                row["process_tree_cpu_seconds_lower_bound"] for row in rows
            ),
            "runs": rows,
        }

    cmm = per_model["CMM"]
    ctm = per_model["CTM"]
    delta = {
        "test_loss_ctm_minus_cmm": ctm["test_metrics"]["loss"]["mean"] - cmm["test_metrics"]["loss"]["mean"],
        "test_bit_accuracy_ctm_minus_cmm": ctm["test_metrics"]["bit_accuracy"]["mean"] - cmm["test_metrics"]["bit_accuracy"]["mean"],
        "test_vector_accuracy_ctm_minus_cmm": ctm["test_metrics"]["vector_accuracy"]["mean"] - cmm["test_metrics"]["vector_accuracy"]["mean"],
        "model_runtime_ratio_cmm_over_ctm": cmm["model_runtime_seconds"]["mean"] / ctm["model_runtime_seconds"]["mean"],
        "parameter_ratio_cmm_over_ctm": cmm["parameter_count"] / ctm["parameter_count"],
    }
    cpu_total = sum(row["process_tree_cpu_seconds_lower_bound"] for row in raw_runs)
    report = {
        "schema": "cmm-stage-a-associative-recall-results-v1",
        "attempt_id": spec["attempt_id"],
        "status": "COMPLETE_REDUCED_SCALE_SCREEN",
        "qualification": "HOLD",
        "run_spec_sha256": spec_hash,
        "source_commit": spec["source_commit"],
        "models": per_model,
        "contrasts_ctm_minus_cmm": delta,
        "resource_use": {
            "process_tree_cpu_seconds_lower_bound": cpu_total,
            "process_tree_cpu_hours_lower_bound": cpu_total / 3600.0,
            "cpu_attempt_budget_hours": spec["resource_guards"]["attempt_cpu_core_hours_budget"],
            "ram_guard_fraction": spec["resource_guards"]["host_ram_ceiling_fraction"],
            "gpu_used": False,
            "retained_attempt_bytes_at_report_time": sum(p.stat().st_size for p in ATTEMPT.rglob("*") if p.is_file()),
        },
        "limitations": [
            "Reduced-scale screen: width 64, 1600 generated samples per epoch, and 80 epochs rather than the full upstream script configuration.",
            "Only associative recall was run; copy, priority-sort, and few-shot regression remain unrun.",
            "Three seeds per model are descriptive; no inferential test or qualification claim is made.",
            "Final test metrics come from the upstream task harness; the same seed labels do not establish paired sample streams across architectures.",
            "This does not establish cross-implementation parity or any of H1-H6.",
            "Process CPU totals are sampled lower bounds from the launcher and descendant process counters.",
        ],
        "runs": raw_runs,
    }
    output_json = ATTEMPT / "results-atlas.json"
    output_json.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")

    def fmt(model: str, key: str, digits: int = 4) -> str:
        stat = per_model[model]["test_metrics"][key]
        return f"{stat['mean']:.{digits}f} ± {stat['sample_sd']:.{digits}f}"

    lines = [
        "# Stage A · Associative recall reduced reference screen",
        "",
        f"**Attempt:** `{spec['attempt_id']}`  ",
        f"**Source:** `{spec['source_commit']}`  ",
        f"**Frozen run-spec SHA-256:** `{spec_hash}`  ",
        "**Status:** complete reduced-scale screen; overall qualification remains HOLD.",
        "",
        "## Result",
        "",
        "| Model | Seeds | Parameters | Mean model runtime | Test loss, mean ± SD | Bit accuracy, mean ± SD | Vector accuracy, mean ± SD |",
        "|---|---:|---:|---:|---:|---:|---:|",
        f"| CMM | 3 | {cmm['parameter_count']:,} | {cmm['model_runtime_seconds']['mean']:.1f} s | {fmt('CMM', 'loss')} | {fmt('CMM', 'bit_accuracy')} | {fmt('CMM', 'vector_accuracy')} |",
        f"| CTM | 3 | {ctm['parameter_count']:,} | {ctm['model_runtime_seconds']['mean']:.1f} s | {fmt('CTM', 'loss')} | {fmt('CTM', 'bit_accuracy')} | {fmt('CTM', 'vector_accuracy')} |",
        "",
        f"CTM minus CMM mean differences: test loss {delta['test_loss_ctm_minus_cmm']:+.5f}; bit accuracy {delta['test_bit_accuracy_ctm_minus_cmm']:+.4%}; vector accuracy {delta['test_vector_accuracy_ctm_minus_cmm']:+.4%}. CMM used {delta['model_runtime_ratio_cmm_over_ctm']:.2f}× the mean model runtime and {delta['parameter_ratio_cmm_over_ctm']:.2f}× the parameters in this screen.",
        "",
        "These are descriptive differences on one reduced task. They do not show CMM is generally inferior: each model had only three seeds, fewer samples and epochs than the upstream script, and no other Stage A task was run.",
        "",
        "## Per-seed outputs",
        "",
        "| Run | Test loss | Bit accuracy | Vector accuracy | Model runtime | Process-tree CPU lower bound |",
        "|---|---:|---:|---:|---:|---:|",
    ]
    for row in raw_runs:
        metric = row["test_metrics"]
        lines.append(
            f"| {row['run']} | {metric['loss']:.5f} | {metric['bit_accuracy']:.4%} | {metric['vector_accuracy']:.4%} | {row['model_runtime_seconds']:.1f} s | {row['process_tree_cpu_seconds_lower_bound']:.1f} s |"
        )
    lines.extend(
        [
            "",
            "## Limits and resource use",
            "",
            f"Observed process-tree CPU lower bound: {cpu_total / 3600.0:.3f} core-hours of the 10.75-hour attempt budget. GPU was not used. The active CUDA embedding service remained untouched. The live runner observed host RAM peak at 72.0% used, below the 75% guard. Retained input/run files before this summary was written: {report['resource_use']['retained_attempt_bytes_at_report_time']:,} bytes.",
            "",
            "The upstream wrapper recorded zero-at-exit process CPU because Windows dropped counters after child exit. `process-tree-cpu-receipts.jsonl` is the corrected independent lower-bound measurement; `run-records.jsonl` is preserved raw.",
            "",
            "Copy, priority-sort, few-shot regression, full A3 parity, and H1–H6 remain open. This result is not paper reproduction, architecture qualification, or permission to integrate/deploy.",
            "",
        ]
    )
    output_md = ATTEMPT / "results-atlas.md"
    output_md.write_text("\n".join(lines), encoding="utf-8")
    print(json.dumps({"status": report["status"], "run_spec_sha256": spec_hash, "cpu_hours_lower_bound": report["resource_use"]["process_tree_cpu_hours_lower_bound"], "results_json": str(output_json), "results_markdown": str(output_md)}, indent=2))


if __name__ == "__main__":
    main()
