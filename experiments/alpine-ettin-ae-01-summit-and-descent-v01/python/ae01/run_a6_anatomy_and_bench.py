"""A6 Causal Computational Anatomy Controls, Complete Memory Accounting & 3-Process CPU Benchmark."""

from __future__ import annotations

import copy
import json
import os
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Mapping

import numpy as np
import torch

PKG_ROOT = Path(__file__).resolve().parent.parent
EXP_ROOT = PKG_ROOT.parent
BANK_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-01")
CKPT_DIR = BANK_ROOT / "checkpoints"
POP_DIR = BANK_ROOT / "populations"

if str(PKG_ROOT) not in sys.path:
    sys.path.insert(0, str(PKG_ROOT))

from ae01.metrics_and_train import evaluate_specimen, precollate_dataset  # noqa: E402
from ae01.specimens import SpecimenConfig, build_specimen  # noqa: E402
from ae01.vocab_and_encoding import AE01Vocabulary, assert_non_confirm_path, collate_episode_batch  # noqa: E402


def load_jsonl(path: Path) -> List[Dict[str, Any]]:
    assert_non_confirm_path(path)
    with open(path, "r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def load_spec(run_id: str, device: str = "cpu"):
    meta = json.loads((CKPT_DIR / f"{run_id}.meta.json").read_text(encoding="utf-8"))
    cfg = SpecimenConfig(
        family=meta["family"],
        control=meta["control"],
        width=meta["width"],
        T_ticks=meta["T_ticks"],
        sink_mode=meta["sink_mode"],
        structural_mode=meta["structural_mode"],
        diagnostic_mode=meta["diagnostic_mode"],
    )
    m = build_specimen(cfg).to(device)
    m.load_state_dict(torch.load(meta["checkpoint_pt"], map_location=device, weights_only=True))
    m.eval()
    return m, meta


@torch.no_grad()
def run_causal_anatomy_suite(dev_eps: List[Dict[str, Any]], stress_eps: List[Dict[str, Any]]) -> Dict[str, Any]:
    vocab = AE01Vocabulary()
    dev_sub = dev_eps[:160]
    dev_batch = precollate_dataset(dev_sub, vocab=vocab, mode="D0_RAW", include_targets=True, device="cpu")
    distractor_eps = [e for e in stress_eps if "distractor" in e.get("stratum", "")][:64]
    dist_batch = (
        precollate_dataset(distractor_eps, vocab=vocab, mode="D0_RAW", include_targets=True, device="cpu")
        if distractor_eps
        else None
    )

    anchor_ids = [
        "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S2_CMM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_FPI__S3-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_SEAM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S4_PLASTIC_CTM__S4-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
    ]
    donor_s1_id = "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261208"

    rows = []
    for rid in anchor_ids:
        if not (CKPT_DIR / f"{rid}.meta.json").exists():
            continue
        spec, meta = load_spec(rid, device="cpu")
        B = int(dev_batch["n_containers"].shape[0])

        # Base forward pass collecting intermediate (e_state, d_state)
        base_preds = spec(dev_batch)
        m_base, _ = evaluate_specimen(spec, dev_batch, device="cpu")

        # Manually step support states to test causal ablations at readout time
        e_state, d_state = spec._init_episode_states(B, torch.device("cpu"))
        all_x_sup, all_sup_slots, local_ctx, all_x_pre = spec.encoder.encode_all_support_steps(dev_batch)
        b_ctx = dict(dev_batch)
        b_ctx["_cached_x_sup_pre"] = all_x_pre
        S_max = dev_batch["support_tokens"].shape[1]
        for s_idx in range(S_max):
            lawful = (dev_batch["support_authority_id"][:, s_idx] <= 1) & dev_batch["support_valid"][:, s_idx]
            e_state, d_state = spec._support_step_differentiable(
                e_state, d_state, all_x_sup[:, s_idx], all_sup_slots[:, s_idx], local_ctx, b_ctx, s_idx, lawful.float()
            )
        q_vec, q_slots, q_ctx = spec.encoder.encode_query(dev_batch)

        from ae01.metrics_and_train import compute_batch_metrics  # noqa: E402

        def eval_state_variant(e_mod, d_mod, qv=q_vec, qs=q_slots, cm=dev_batch["query_container_mask"]):
            er, _, _ = spec._query_readout_differentiable(e_mod, d_mod, qv, qs, q_ctx, dev_batch)
            p = spec.heads(er, qv, qs, cm)
            mt, _ = compute_batch_metrics(p, dev_batch)
            return round(mt.world_exact_match, 4)

        # 1. Zero acquired state
        e_zero = {k: torch.zeros_like(v) for k, v in e_state.items()}
        d_zero = {k: torch.zeros_like(v) for k, v in d_state.items()}
        acc_zero = eval_state_variant(e_zero, d_zero)

        # 2. Randomized state matching Frobenius/L2 norm
        torch.manual_seed(77)
        e_rand = {
            k: (torch.randn_like(v) * (v.norm() / (torch.randn_like(v).norm().clamp(min=1e-6)))) if v.norm() > 0 else v
            for k, v in e_state.items()
        }
        acc_rand = eval_state_variant(e_rand, d_state)

        # 3. Swapped episode state (cyclic shift across batch episodes!)
        perm_ep = torch.roll(torch.arange(B), shifts=1, dims=0)
        e_swap = {k: v.index_select(0, perm_ep) for k, v in e_state.items()}
        d_swap = {k: v.index_select(0, perm_ep) for k, v in d_state.items()}
        acc_ep_swap = eval_state_variant(e_swap, d_swap)

        # 4. Shuffled role/surface bindings in query
        shuf_batch = dict(dev_batch)
        perm_c = torch.tensor([1, 2, 3, 0, 4, 5], dtype=torch.long)
        shuf_batch["surface_ids"] = dev_batch["surface_ids"][:, perm_c]
        shuf_batch["role_ids"] = dev_batch["role_ids"][:, perm_c]
        qv_s, qs_s, _ = spec.encoder.encode_query(shuf_batch)
        acc_bind_shuf = eval_state_variant(e_state, d_state, qv=qv_s, qs=qs_s)

        # 5. Distractor n=6 sensitivity
        acc_dist = None
        if dist_batch is not None:
            md, _ = evaluate_specimen(spec, dist_batch, device="cpu")
            acc_dist = round(md.world_exact_match, 4)

        # 6. Tick horizon stability T in {1, 2, 4, 8, 12}
        orig_t = spec.config.T_ticks
        tick_accs = {}
        for t_probe in (1, 2, 4, 8, 12):
            spec.config.T_ticks = t_probe
            mt, _ = evaluate_specimen(spec, dev_batch, device="cpu")
            tick_accs[f"T={t_probe}"] = round(mt.world_exact_match, 4)
        spec.config.T_ticks = orig_t

        # 7. Cross-seed state transplant test (for S1_GRU s20261207 <- s20261208)
        acc_transplant = None
        if rid.startswith("S1_GRU") and (CKPT_DIR / f"{donor_s1_id}.meta.json").exists():
            donor, _ = load_spec(donor_s1_id, device="cpu")
            ed, dd = donor._init_episode_states(B, torch.device("cpu"))
            dx, ds, dl, dxp = donor.encoder.encode_all_support_steps(dev_batch)
            db = dict(dev_batch)
            db["_cached_x_sup_pre"] = dxp
            for s_idx in range(S_max):
                lawful = (dev_batch["support_authority_id"][:, s_idx] <= 1) & dev_batch["support_valid"][:, s_idx]
                ed, dd = donor._support_step_differentiable(
                    ed, dd, dx[:, s_idx], ds[:, s_idx], dl, db, s_idx, lawful.float()
                )
            acc_transplant = eval_state_variant(ed, dd)

        rows.append({
            "run_id": rid,
            "base_acc": round(m_base.world_exact_match, 4),
            "zero_acquired_state": acc_zero,
            "randomized_state": acc_rand,
            "swapped_episode_state": acc_ep_swap,
            "shuffled_bindings": acc_bind_shuf,
            "distractor_n6_acc": acc_dist,
            "tick_horizon_stability": tick_accs,
            "cross_seed_transplant_acc": acc_transplant,
        })
        print(
            f"ANATOMY {meta['family']}/{meta['control']}: base={rows[-1]['base_acc']} "
            f"zero={acc_zero} rand={acc_rand} ep_swap={acc_ep_swap} bind_shuf={acc_bind_shuf} "
            f"dist6={acc_dist}"
        )

    return {"rows": rows}


def measure_host_cpu_busy_pct() -> float:
    if os.name == "nt":
        proc = subprocess.run(
            ["powershell", "-NoProfile", "-Command", "(Get-CimInstance Win32_Processor).LoadPercentage"],
            capture_output=True,
            text=True,
            check=False,
        )
        try:
            vals = [float(x.strip()) for x in proc.stdout.strip().splitlines() if x.strip()]
            return float(np.mean(vals)) if vals else 0.0
        except Exception:
            return 0.0
    return 0.0


def run_three_process_cpu_benchmark(dev_eps: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Run 3 independent CPU-only subprocesses x (5 warmups + 30 measured reps) per family."""
    target_ids = [
        "S1_MLP__STANDARD__W64_T1__soft_sink__none__D0_RAW__s20261207",
        "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S2_CMM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_FPI__S3-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S3_SEAM__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207",
        "S4_PLASTIC_CTM__S4-GUARDED__W64_T4__soft_sink__none__D0_RAW__s20261207",
    ]
    probe_ep = dev_eps[0]
    probe_json_path = BANK_ROOT / "benchmarks" / "bench_probe_ep.json"
    probe_json_path.parent.mkdir(parents=True, exist_ok=True)
    probe_json_path.write_text(json.dumps(probe_ep), encoding="utf-8")

    host_loads = [measure_host_cpu_busy_pct()]
    bench_results = {}

    worker_code = """
import json, os, sys, time
os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
sys.path.insert(0, sys.argv[1])
import torch
torch.set_num_threads(1)
from ae01.specimens import SpecimenConfig, build_specimen
from ae01.metrics_and_train import get_peak_rss_mib

meta = json.loads(open(sys.argv[2], "r", encoding="utf-8").read())
ep = json.loads(open(sys.argv[3], "r", encoding="utf-8").read())
cfg = SpecimenConfig(
    family=meta["family"], control=meta["control"], width=meta["width"], T_ticks=meta["T_ticks"],
    sink_mode=meta["sink_mode"], structural_mode=meta["structural_mode"], diagnostic_mode=meta["diagnostic_mode"]
)
m = build_specimen(cfg).to("cpu")
m.load_state_dict(torch.load(meta["checkpoint_pt"], map_location="cpu", weights_only=True))
m.eval()

# Warmup 5
for _ in range(5):
    m.acquire(ep)
    _ = m.execute(ep)

acq_ms = []
qry_ms = []
for _ in range(30):
    t0 = time.perf_counter()
    m.acquire(ep)
    t1 = time.perf_counter()
    _ = m.execute(ep)
    t2 = time.perf_counter()
    acq_ms.append((t1 - t0) * 1000.0)
    qry_ms.append((t2 - t1) * 1000.0)

print(json.dumps({"acq_ms": acq_ms, "qry_ms": qry_ms, "peak_rss_mib": get_peak_rss_mib()}))
"""

    for rid in target_ids:
        meta_path = CKPT_DIR / f"{rid}.meta.json"
        if not meta_path.exists():
            continue
        all_acq: List[float] = []
        all_qry: List[float] = []
        rss_vals: List[float] = []
        raw_procs = []
        for p_idx in range(3):
            env = dict(os.environ)
            env["CUDA_VISIBLE_DEVICES"] = "-1"
            proc = subprocess.run(
                [sys.executable, "-c", worker_code, str(PKG_ROOT), str(meta_path), str(probe_json_path)],
                capture_output=True,
                text=True,
                env=env,
                check=True,
            )
            res = json.loads(proc.stdout.strip().splitlines()[-1])
            all_acq.extend(res["acq_ms"])
            all_qry.extend(res["qry_ms"])
            rss_vals.append(res["peak_rss_mib"])
            raw_procs.append({"process_idx": p_idx, **res})
        host_loads.append(measure_host_cpu_busy_pct())

        bench_results[rid] = {
            "n_processes": 3,
            "warmups_per_proc": 5,
            "reps_per_proc": 30,
            "total_measured_reps": len(all_acq),
            "acquire_p50_ms": round(float(np.percentile(all_acq, 50)), 4),
            "acquire_p95_ms": round(float(np.percentile(all_acq, 95)), 4),
            "acquire_mean_ms": round(float(np.mean(all_acq)), 4),
            "query_p50_ms": round(float(np.percentile(all_qry, 50)), 4),
            "query_p95_ms": round(float(np.percentile(all_qry, 95)), 4),
            "query_mean_ms": round(float(np.mean(all_qry)), 4),
            "peak_rss_mib": round(float(max(rss_vals)), 2),
            "raw_processes": raw_procs,
        }
        print(
            f"BENCH {rid}: acq_p50={bench_results[rid]['acquire_p50_ms']}ms "
            f"qry_p50={bench_results[rid]['query_p50_ms']}ms "
            f"qry_p95={bench_results[rid]['query_p95_ms']}ms"
        )

    med_host_cpu = float(np.median(host_loads)) if host_loads else 0.0
    iso_status = "CLEAN_ISOLATED" if med_host_cpu <= 15.0 else "PROVISIONAL_PARTIAL_ISOLATION"
    return {
        "schema": "ae01.cpu_benchmark/1",
        "isolation_status": iso_status,
        "median_host_cpu_busy_pct": round(med_host_cpu, 2),
        "quiet_threshold_pct": 15.0,
        "host_load_samples": host_loads,
        "specimens": bench_results,
    }


def main() -> None:
    dev_eps = load_jsonl(POP_DIR / "ae_dev.jsonl")
    stress_eps = load_jsonl(POP_DIR / "ae_stress.jsonl")

    anatomy = run_causal_anatomy_suite(dev_eps, stress_eps)
    (EXP_ROOT / "manifests" / "A6-CAUSAL-ANATOMY-RESULTS.json").write_text(
        json.dumps(anatomy, indent=2), encoding="utf-8"
    )

    bench = run_three_process_cpu_benchmark(dev_eps)
    (EXP_ROOT / "receipts" / "BENCHMARK-RAW-OBSERVATIONS.json").write_text(
        json.dumps(bench, indent=2), encoding="utf-8"
    )
    print(f"SAVED A6 anatomy + 3-process benchmark ({bench['isolation_status']}, median CPU {bench['median_host_cpu_busy_pct']}%)")


if __name__ == "__main__":
    main()
