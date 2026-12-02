"""Read-only historical reproduction check for Claudia world-state checkpoints on BANK-v3-expanded DEV.

Strictly read-only on experiments/Claudia/:
- Sets sys.dont_write_bytecode = True and CLAUDIA_SMOKE_OUT before importing historical code.
- Reads checkpoints from experiments/Claudia/.../runs/{name}/model.pt in read-only mode.
- Loads cache/tensors-DEV.pkl and cache/synth-DEV.pkl directly via 'rb' (read-only).
- Writes heavy outputs/logs ONLY to D:\codex-runs\claudia-gf-v01\ and compact receipt to
  C:\code land\clean-rust\experiments\claudia-gf-v01\REPRODUCTION-RECEIPTS.json.
"""
import argparse
import datetime as dt
import hashlib
import json
import os
import pickle
import subprocess
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True

GF_ROOT = Path(r"C:\code land\clean-rust\experiments\claudia-gf-v01")
RUN_ROOT = Path(r"D:\codex-runs\claudia-gf-v01")
SMOKE_OUT = RUN_ROOT / "repro_smoke"
CLAUDIA_EXP = Path(r"C:\code land\clean-rust\experiments\Claudia\world-state-architectures-20261003-v01")
CLAUDIA_SRC = CLAUDIA_EXP / "source"

os.environ["CLAUDIA_SMOKE_OUT"] = str(SMOKE_OUT)
if str(CLAUDIA_SRC) not in sys.path:
    sys.path.insert(0, str(CLAUDIA_SRC))

import torch  # noqa: E402
import archs  # noqa: E402
import dev_eval  # noqa: E402
import evaluate as ev  # noqa: E402
from common import read, sha  # noqa: E402

TARGET_RUNS = ["tp", "graph", "recurrent", "recurrent-cond", "ruler"]

# Published figures from historical REPORT.md (§3.1, §3.2) and RESULTS-TABLES.md (T1, T4)
HISTORICAL_REPORT_REF = {
    "tp": {
        "report_md": {
            "cand_exact": 1.0000, "root_exact_all": 1.000, "unk_f1": 1.000,
            "deletion_a": 0.89, "deletion_b": 0.76,
            "role_swap_in_domain": 0.86, "role_swap_undeclared": 0.03,
        },
        "results_tables_md": {
            "cand_exact": 1.0000, "root_exact_all": 1.000, "unk_f1": 1.000,
            "deletion_a": 0.888, "deletion_b": 0.758,
            "role_swap_in_domain": 0.862, "role_swap_undeclared": 0.028,
        },
    },
    "graph": {
        "report_md": {
            "cand_exact": 1.0000, "root_exact_all": 0.999, "unk_f1": 1.000,
            "deletion_a": 0.07, "deletion_b": 0.89,
            "role_swap_in_domain": 0.79, "role_swap_undeclared": 0.26,
        },
        "results_tables_md": {
            "cand_exact": 1.0000, "root_exact_all": 0.999, "unk_f1": 1.000,
            "deletion_a": 0.070, "deletion_b": 0.893,
            "role_swap_in_domain": 0.790, "role_swap_undeclared": 0.262,
        },
    },
    "recurrent": {
        "report_md": {
            "cand_exact": 1.0000, "root_exact_all": 0.999, "unk_f1": 1.000,
            "deletion_a": 0.03, "deletion_b": 0.86,
            "role_swap_in_domain": 0.80, "role_swap_undeclared": 0.29,
        },
        "results_tables_md": {
            "cand_exact": 1.0000, "root_exact_all": 0.999, "unk_f1": 1.000,
            "deletion_a": 0.028, "deletion_b": 0.861,
            "role_swap_in_domain": 0.797, "role_swap_undeclared": 0.286,
        },
    },
    "recurrent-cond": {
        "report_md": {
            "cand_exact": 1.0000, "root_exact_all": 0.999, "unk_f1": 1.000,
            "deletion_a": 0.06, "deletion_b": 0.88,
            "role_swap_in_domain": 0.78, "role_swap_undeclared": 0.34,
        },
        "results_tables_md": {
            "cand_exact": 1.0000, "root_exact_all": 0.999, "unk_f1": 1.000,
            "deletion_a": 0.056, "deletion_b": 0.884,
            "role_swap_in_domain": 0.775, "role_swap_undeclared": 0.340,
        },
    },
    "ruler": {
        "report_md": {
            "cand_exact": 0.958, "root_exact_all": 0.590, "unk_f1": 0.720,
            "deletion_a": 0.12, "deletion_b": 0.35,
            "role_swap_in_domain": 0.67, "role_swap_undeclared": 0.00,
        },
        "results_tables_md": {
            "cand_exact": 0.9581, "root_exact_all": 0.590, "unk_f1": 0.720,
            "deletion_a": 0.116, "deletion_b": 0.350,
            "role_swap_in_domain": 0.673, "role_swap_undeclared": 0.000,
        },
    },
}


def query_gpu():
    """Check GPU availability and free VRAM via nvidia-smi."""
    info = {"nvidia_smi_ok": False, "gpus": [], "cuda_available": bool(torch.cuda.is_available())}
    try:
        out = subprocess.check_output(
            ["nvidia-smi", "--query-gpu=index,name,memory.total,memory.used,memory.free", "--format=csv,noheader,nounits"],
            text=True,
            stderr=subprocess.STDOUT,
            timeout=10,
        )
        info["nvidia_smi_ok"] = True
        for line in out.strip().splitlines():
            parts = [p.strip() for p in line.split(",")]
            if len(parts) == 5:
                info["gpus"].append({
                    "index": int(parts[0]),
                    "name": parts[1],
                    "memory_total_mib": int(parts[2]),
                    "memory_used_mib": int(parts[3]),
                    "memory_free_mib": int(parts[4]),
                })
    except Exception as exc:
        info["nvidia_smi_error"] = str(exc)
    selected = "cpu"
    if info["cuda_available"] and info["gpus"] and info["gpus"][0]["memory_free_mib"] >= 1500:
        selected = "cuda"
    info["selected_device"] = selected
    return info


def load_readonly_checkpoint(name, device):
    """Load historical checkpoint strictly read-only and verify PyTorch 2.11 weights_only=True compatibility."""
    run_dir = CLAUDIA_EXP / "runs" / name
    cfg_path = run_dir / "config.json"
    ckpt_path = run_dir / "model.pt"
    cfg = read(cfg_path)
    arch_name = cfg["args"]["arch"]
    model = archs.ARCHS[arch_name](**cfg["cfg"]).to(device)

    compat = {
        "torch_version": torch.__version__,
        "weights_only_true_ok": False,
        "strict_load_ok": False,
        "missing_keys": [],
        "unexpected_keys": [],
        "checkpoint_sha256": sha(ckpt_path),
        "config_sha256": sha(cfg_path),
        "bytes": ckpt_path.stat().st_size,
    }
    state_dict = torch.load(ckpt_path, map_location=device, weights_only=True)
    compat["weights_only_true_ok"] = True
    load_res = model.load_state_dict(state_dict, strict=True)
    compat["missing_keys"] = list(load_res.missing_keys)
    compat["unexpected_keys"] = list(load_res.unexpected_keys)
    compat["strict_load_ok"] = (len(compat["missing_keys"]) == 0 and len(compat["unexpected_keys"]) == 0)
    model.eval()
    return model, cfg, compat


def extract_metrics(summary, synth):
    return {
        "cand_exact": float(summary["cand_exact"]),
        "root_exact_all": float(summary["root_exact_all"]),
        "root_exact_clauses": float(summary["root_exact_clauses"]),
        "clause_acc": float(summary["clause_acc"]),
        "legality_acc": float(summary["legality_acc"]),
        "fq_acc": float(summary["fq_acc"]),
        "perm_acc": float(summary["perm_acc"]),
        "applicability_acc": float(summary["applicability_acc"]),
        "unk_f1": float(summary["unknown_clause"]["f1"]),
        "unk_precision": float(summary["unknown_clause"]["precision"]),
        "unk_recall": float(summary["unknown_clause"]["recall"]),
        "deletion_a": float(synth["fact_deletion"]["summary"]["flip_recovered"]),
        "deletion_a_pair_exact": float(synth["fact_deletion"]["summary"]["pair_exact"]),
        "deletion_b": float(synth["fact_and_slot_deletion"]["summary"]["flip_recovered"]),
        "deletion_b_pair_exact": float(synth["fact_and_slot_deletion"]["summary"]["pair_exact"]),
        "role_swap_in_domain": float(synth["role_swap"]["by_gold_domain"]["in_domain"]["cand_exact"]),
        "role_swap_undeclared": float(synth["role_swap"]["by_gold_domain"]["undeclared_slot_unknown_gold"]["cand_exact"]),
        "role_swap_overall": float(synth["role_swap"]["cand_exact"]),
    }


def append_jsonl(path, entry):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as stream:
        stream.write(json.dumps(entry, sort_keys=False) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", default=",".join(TARGET_RUNS))
    ap.add_argument("--device", default="auto", choices=["auto", "cuda", "cpu"])
    ap.add_argument("--log-ledgers", action="store_true", help="Append DEV contact to EXPOSURE-LEDGER.jsonl and RESOURCE-LEDGER.jsonl")
    args = ap.parse_args()

    run_names = [r.strip() for r in args.runs.split(",") if r.strip()]
    t_start_utc = dt.datetime.now(dt.timezone.utc).isoformat()
    gpu_info = query_gpu()
    device = gpu_info["selected_device"] if args.device == "auto" else args.device

    RUN_ROOT.mkdir(parents=True, exist_ok=True)
    (RUN_ROOT / "logs").mkdir(parents=True, exist_ok=True)
    (RUN_ROOT / "runs").mkdir(parents=True, exist_ok=True)
    SMOKE_OUT.mkdir(parents=True, exist_ok=True)

    log_path = RUN_ROOT / "logs" / "repro_historical.log"
    tensors_dev_path = CLAUDIA_EXP / "cache" / "tensors-DEV.pkl"
    synth_dev_path = CLAUDIA_EXP / "cache" / "synth-DEV.pkl"

    tensors_dev_sha = sha(tensors_dev_path)
    synth_dev_sha = sha(synth_dev_path)

    with tensors_dev_path.open("rb") as f:
        dev_items = pickle.load(f)
    with synth_dev_path.open("rb") as f:
        synth_dev = pickle.load(f)

    log_lines = [
        f"[{t_start_utc}] Starting read-only historical reproduction on device={device}",
        f"Python={sys.version.split()[0]} PyTorch={torch.__version__} CUDA_avail={torch.cuda.is_available()}",
        f"GPU telemetry: {json.dumps(gpu_info)}",
        f"tensors-DEV.pkl sha256={tensors_dev_sha} roots={len(dev_items)}",
        f"synth-DEV.pkl sha256={synth_dev_sha} swap={len(synth_dev['swap'])} del={len(synth_dev['del'])} del_slot={len(synth_dev['del_slot'])}",
    ]
    for ln in log_lines:
        print(ln, flush=True)

    results = {}
    all_pass = True

    for name in run_names:
        t0 = time.time()
        if device == "cuda":
            torch.cuda.reset_peak_memory_stats()

        model, cfg, compat = load_readonly_checkpoint(name, device)
        preds = ev.predict(model, dev_items, device=device)
        pred_sha = dev_eval.pred_hash(preds)
        M = ev.stack(dev_items, preds)
        summary = ev.summarize(M)
        cf_r, cf_keys = ev.counterfactual(dev_items, preds)
        cf_sum = ev.cf_summary(cf_r, cf_keys)
        synth_out = dev_eval.synthetic_eval(model, synth_dev, device=device)
        elapsed_s = time.time() - t0
        peak_vram_mb = (torch.cuda.max_memory_allocated() / (1024 ** 2)) if device == "cuda" else 0.0

        reproduced = extract_metrics(summary, synth_out)
        hist_json = read(CLAUDIA_EXP / "results" / f"DEV-{name}.json")
        hist_metrics = extract_metrics(hist_json["summary"], hist_json["synthetic"])
        max_abs_diff_vs_json = max(abs(reproduced[k] - hist_metrics[k]) for k in reproduced)
        pred_sha_match = (pred_sha == hist_json["pred_sha256"])

        ref = HISTORICAL_REPORT_REF[name]
        report_deltas = {
            k: round(reproduced[k] - ref["report_md"][k], 6)
            for k in ref["report_md"]
        }
        tables_deltas = {
            k: round(reproduced[k] - ref["results_tables_md"][k], 6)
            for k in ref["results_tables_md"]
        }

        status = "PASS" if (compat["weights_only_true_ok"] and compat["strict_load_ok"] and max_abs_diff_vs_json < 1e-6) else "FAIL"
        if status != "PASS":
            all_pass = False

        run_payload = {
            "run": name,
            "arch": cfg["args"]["arch"],
            "params": int(cfg["params"]),
            "device": device,
            "status": status,
            "elapsed_s": round(elapsed_s, 3),
            "peak_vram_mb": round(peak_vram_mb, 2),
            "checkpoint_compat": compat,
            "reproduced_pred_sha256": pred_sha,
            "historical_pred_sha256": hist_json["pred_sha256"],
            "pred_sha256_exact_match": pred_sha_match,
            "reproduced_metrics": reproduced,
            "historical_dev_json_metrics": hist_metrics,
            "max_abs_diff_vs_dev_json": max_abs_diff_vs_json,
            "report_md_reference": ref["report_md"],
            "delta_vs_report_md": report_deltas,
            "results_tables_md_reference": ref["results_tables_md"],
            "delta_vs_results_tables_md": tables_deltas,
            "counterfactual_all": cf_sum["all"],
            "summary_full": summary,
            "synthetic_full": synth_out,
        }
        heavy_path = RUN_ROOT / "runs" / f"repro_historical_{name}.json"
        heavy_path.write_text(json.dumps(run_payload, indent=2) + "\n", encoding="utf-8")

        compact = {k: v for k, v in run_payload.items() if k not in ("summary_full", "synthetic_full")}
        compact["heavy_artifact_path"] = str(heavy_path)
        compact["heavy_artifact_sha256"] = sha(heavy_path)
        results[name] = compact

        msg = (
            f"  [{status}] {name:14s} cand={reproduced['cand_exact']:.4f} root_all={reproduced['root_exact_all']:.4f} "
            f"unk_f1={reproduced['unk_f1']:.4f} delA={reproduced['deletion_a']:.4f} delB={reproduced['deletion_b']:.4f} "
            f"swap_in={reproduced['role_swap_in_domain']:.4f} swap_unk={reproduced['role_swap_undeclared']:.4f} "
            f"max_diff={max_abs_diff_vs_json:.2e} pred_sha_match={pred_sha_match} t={elapsed_s:.1f}s vram={peak_vram_mb:.1f}MB"
        )
        print(msg, flush=True)
        log_lines.append(msg)

    t_end_utc = dt.datetime.now(dt.timezone.utc).isoformat()
    log_path.write_text("\n".join(log_lines) + "\n", encoding="utf-8")

    receipt = {
        "schema": "claudia_gf.reproduction_receipts.v1",
        "stage": "STAGE_1_HISTORICAL_REPRODUCTION",
        "kind": "HISTORICAL_REPRODUCTION",
        "status": "PASS" if all_pass else "FAIL",
        "created_utc": t_end_utc,
        "started_utc": t_start_utc,
        "read_only_claudia_source": str(CLAUDIA_SRC),
        "claudia_smoke_out": str(SMOKE_OUT),
        "environment": {
            "python": sys.version.split()[0],
            "pytorch": torch.__version__,
            "cuda_available": bool(torch.cuda.is_available()),
            "cuda_version": torch.version.cuda,
            "device_used": device,
            "gpu_telemetry_at_start": gpu_info,
        },
        "inputs": {
            "tensors_dev_path": str(tensors_dev_path),
            "tensors_dev_sha256": tensors_dev_sha,
            "tensors_dev_roots": len(dev_items),
            "synth_dev_path": str(synth_dev_path),
            "synth_dev_sha256": synth_dev_sha,
            "synth_counts": {k: len(v) for k, v in synth_dev.items()},
        },
        "log_path": str(log_path),
        "log_sha256": sha(log_path),
        "runs": results,
    }
    receipt_path = GF_ROOT / "REPRODUCTION-RECEIPTS.json"
    receipt_path.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {receipt_path} (sha256={sha(receipt_path)}, status={receipt['status']})", flush=True)

    if args.log_ledgers:
        append_jsonl(
            GF_ROOT / "EXPOSURE-LEDGER.jsonl",
            {
                "timestamp_utc": t_end_utc,
                "stage": "Stage_1",
                "event_type": "READ_ONLY_DEV_HISTORICAL_REPRODUCTION",
                "bank": "bank-v3-expanded-20261003-v02",
                "split": "DEV",
                "artifacts_read": [
                    {"path": str(tensors_dev_path), "sha256": tensors_dev_sha, "roots": len(dev_items)},
                    {"path": str(synth_dev_path), "sha256": synth_dev_sha, "counts": {k: len(v) for k, v in synth_dev.items()}},
                ],
                "checkpoints_evaluated": {
                    n: {
                        "path": str(CLAUDIA_EXP / "runs" / n / "model.pt"),
                        "checkpoint_sha256": results[n]["checkpoint_compat"]["checkpoint_sha256"],
                        "reproduced_pred_sha256": results[n]["reproduced_pred_sha256"],
                        "pred_sha256_exact_match": results[n]["pred_sha256_exact_match"],
                    }
                    for n in run_names
                },
                "model_selection_performed": False,
                "training_performed": False,
                "protected_eval_touched": False,
                "transfer_splits_touched": False,
                "script": str(GF_ROOT / "src" / "repro_historical.py"),
                "receipt_path": str(receipt_path),
                "receipt_sha256": sha(receipt_path),
            },
        )
        append_jsonl(
            GF_ROOT / "RESOURCE-LEDGER.jsonl",
            {
                "timestamp_utc": t_end_utc,
                "stage": "Stage_1",
                "task": "repro_historical",
                "device": device,
                "gpu_telemetry_start": gpu_info,
                "runs": {
                    n: {
                        "elapsed_s": results[n]["elapsed_s"],
                        "peak_vram_mb": results[n]["peak_vram_mb"],
                        "params": results[n]["params"],
                    }
                    for n in run_names
                },
                "total_elapsed_s": round(sum(results[n]["elapsed_s"] for n in run_names), 3),
                "max_peak_vram_mb": max(results[n]["peak_vram_mb"] for n in run_names),
            },
        )


if __name__ == "__main__":
    main()
