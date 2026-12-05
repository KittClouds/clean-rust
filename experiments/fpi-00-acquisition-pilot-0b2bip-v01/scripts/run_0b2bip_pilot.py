"""
FPI-00 Stage 0B.2B-I-P · Developmental Acquisition Pilot Runner (Gates 05-10 & Stats).
Runs ONLY after run_0b2bip_gate00_04.py passes and locks common epochs (8).
Bills EVERY phase strictly inside <= 2,400 CPU-s (inclusive of Gate 00-04 + 2 dev failures!).
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_PILOT_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_PILOT_DIR.parent.parent
RUN_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-acquisition-pilot-0b2bip-v01")
CKPT_DIR = RUN_CACHE_DIR / "checkpoints"
CKPT_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)
from ternary_affine_witness import (  # noqa: E402
    FEASIBLE_SUPPORT_CELLS,
    QUERY_COUNT_K,
    score_e2op_queries,
    solve_gf3_gaussian,
)
from e2op_pilot_models import (  # noqa: E402
    INHERITED_UPDATE_CONSTANTS,
    forward_e2op_batch,
    instantiate_fresh_e2op_model,
    model_state_sha256,
    pack_e2op_batch,
)
from run_0b2bip_gate00_04 import make_epoch_batches  # noqa: E402

SEEDS_PILOT: Tuple[int, int] = (20261204, 20261205)
ARCHES_PILOT: Tuple[str, str] = ("P0_MatchedFixedP_W64", "P1_PlasticCTM_FastP_T4_W64")
TOTAL_CPU_CAP_S = 2400.0
MIN_AVAIL_RAM_MIB = 2048.0


def _file_sha256(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def _bucket_by_ksupp(episodes: Sequence[Dict[str, Any]], **pack_kwargs) -> Tuple[List[int], List[Dict[str, Any]], List[List[int]]]:
    groups: Dict[int, List[int]] = {}
    for idx, ep in enumerate(episodes):
        k_val = 0 if pack_kwargs.get("no_support_query_only") else int(ep["k_supp"])
        groups.setdefault(k_val, []).append(idx)
    keys = sorted(groups.keys())
    batches = []
    index_lists = []
    for k_val in keys:
        idxs = groups[k_val]
        index_lists.append(idxs)
        batches.append(pack_e2op_batch([episodes[i] for i in idxs], **pack_kwargs))
    return keys, batches, index_lists


def eval_model_on_episodes(
    arch: str,
    mod: torch.nn.Module,
    episodes: Sequence[Dict[str, Any]],
    *,
    withhold_support_labels: bool = False,
    no_support_query_only: bool = False,
    post_support_zeroP: bool = False,
    zeroP_throughout: bool = False,
    independent_query_forks: bool = False,
    collect_telemetry: bool = False,
    score_against_alt: bool = False,
) -> Dict[str, Any]:
    """Run frozen evaluation cleanly across mixed-length episode sets preserving original ordering."""
    mod.eval()
    _, batches, idx_lists = _bucket_by_ksupp(
        episodes,
        withhold_support_labels=withhold_support_labels,
        no_support_query_only=no_support_query_only,
        use_alt_support=score_against_alt,
    )
    N = len(episodes)
    per_ep_probs: List[np.ndarray] = [None] * N  # type: ignore[list-item]
    per_ep_ident: List[List[bool]] = [None] * N  # type: ignore[list-item]
    per_ep_ref_probs: List[List[List[float]]] = [None] * N  # type: ignore[list-item]
    per_ep_tgts: List[List[int]] = [None] * N  # type: ignore[list-item]
    telem_list = []

    with torch.no_grad():
        for b_idx, (batch, ep_idxs) in enumerate(zip(batches, idx_lists)):
            r = forward_e2op_batch(
                arch, mod, batch,
                post_support_zeroP=post_support_zeroP,
                zeroP_throughout=zeroP_throughout,
                independent_query_forks=independent_query_forks,
                collect_telemetry=collect_telemetry,
                record_span_world=(0 if (collect_telemetry and b_idx == len(batches) - 1) else None),
            )
            pr_np = r["qry_probs"].cpu().numpy()
            assert np.all(np.isfinite(pr_np)), "Nonfinite probabilities in frozen eval!"
            if collect_telemetry and "telemetry" in r:
                telem_list.append((batch["k_supp"], r["telemetry"]))
            for local_i, gi in enumerate(ep_idxs):
                ep = episodes[gi]
                per_ep_probs[gi] = pr_np[local_i]
                if score_against_alt:
                    sol = solve_gf3_gaussian(ep["supp_alt"], ep["qry_pts"])
                    per_ep_tgts[gi] = list(ep["q_alt"])
                else:
                    sol = solve_gf3_gaussian(ep.get("supp_xy", ep.get("supp_orig")), ep["qry_pts"])
                    per_ep_tgts[gi] = list(ep.get("qry_tgts", ep.get("q_orig")))
                per_ep_ident[gi] = [bool(q["identifiable"]) for q in sol["queries"]]
                per_ep_ref_probs[gi] = [list(q["probs"]) for q in sol["queries"]]

    # Flatten cleanly for overall + stratified scores
    flat_p, flat_t, flat_id, flat_ref = [], [], [], []
    per_ep_cll = []
    per_ep_acc = []
    per_ep_kl = []
    for gi, ep in enumerate(episodes):
        pr = per_ep_probs[gi]
        tg = np.asarray(per_ep_tgts[gi], dtype=np.int64)
        rf = np.asarray(per_ep_ref_probs[gi], dtype=np.float64)
        p_t = np.clip(pr[np.arange(len(tg)), tg], 1e-12, 1.0)
        cll_ep = -np.log(p_t)
        acc_ep = (np.argmax(pr, axis=-1) == tg).astype(np.float64)
        # Exact KL(exact_posterior || model_probs)
        p_clip = np.clip(pr, 1e-12, 1.0)
        kl_ep = np.sum(np.where(rf > 1e-12, rf * (np.log(np.clip(rf, 1e-12, 1.0)) - np.log(p_clip)), 0.0), axis=-1)

        per_ep_cll.append(float(cll_ep.mean()))
        per_ep_acc.append(float(acc_ep.mean()))
        per_ep_kl.append(float(kl_ep.mean()))

        flat_p.extend(pr.tolist())
        flat_t.extend(tg.tolist())
        flat_id.extend(per_ep_ident[gi])
        flat_ref.extend(rf.tolist())

    unk_false = [False] * len(flat_t)
    overall = score_e2op_queries(flat_p, unk_false, flat_t, flat_id)
    overall["mean_kl_vs_exact_full_prior"] = round(float(np.mean(per_ep_kl)), 5)

    # Rank-specific & cell-specific metrics
    by_rank = {}
    for rk in (3, 4, 5):
        r_idx = [i for i, ep in enumerate(episodes) if int(ep.get("req_rank", -1)) == rk]
        if not r_idx:
            continue
        rp, rt, ri, rkl = [], [], [], []
        for i in r_idx:
            rp.extend(per_ep_probs[i].tolist())
            rt.extend(per_ep_tgts[i])
            ri.extend(per_ep_ident[i])
            rkl.append(per_ep_kl[i])
        sc_r = score_e2op_queries(rp, [False] * len(rt), rt, ri)
        sc_r["mean_kl_vs_exact_full_prior"] = round(float(np.mean(rkl)), 5)
        by_rank[f"rank_{rk}"] = sc_r

    by_cell = {}
    for rk, ks in FEASIBLE_SUPPORT_CELLS:
        c_idx = [i for i, ep in enumerate(episodes) if int(ep.get("req_rank", -1)) == rk and int(ep["k_supp"]) == ks]
        if not c_idx:
            continue
        cp, ct, ci = [], [], []
        for i in c_idx:
            cp.extend(per_ep_probs[i].tolist())
            ct.extend(per_ep_tgts[i])
            ci.extend(per_ep_ident[i])
        by_cell[f"r{rk}_k{ks}"] = score_e2op_queries(cp, [False] * len(ct), ct, ci)

    return {
        "overall": overall,
        "by_rank": by_rank,
        "by_cell": by_cell,
        "per_ep_probs": per_ep_probs,
        "per_ep_cll": per_ep_cll,
        "per_ep_acc": per_ep_acc,
        "per_ep_kl": per_ep_kl,
        "telemetry_by_k": telem_list,
    }


def rule_clustered_bootstrap(
    vals_a: Sequence[float],
    vals_b: Sequence[float],
    episodes: Sequence[Dict[str, Any]],
    *,
    mask_fn=None,
    n_boot: int = 4000,
    seed: int = 20261204,
) -> Dict[str, Any]:
    """
    Rule-level paired bootstrap preserving latent-rule & construction dependence across all TUNE rules.
    Reports n_rules, mean_a, mean_b, mean_diff (a - b), and 95% CI.
    """
    by_rule: Dict[int, List[float]] = {}
    a_list, b_list = [], []
    for i, ep in enumerate(episodes):
        if mask_fn is not None and not mask_fn(ep):
            continue
        d = float(vals_a[i]) - float(vals_b[i])
        a_list.append(float(vals_a[i]))
        b_list.append(float(vals_b[i]))
        by_rule.setdefault(int(ep["rule_idx"]), []).append(d)
    rule_means = np.array([float(np.mean(v)) for v in by_rule.values()], dtype=np.float64)
    n_r = len(rule_means)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n_r, size=(n_boot, n_r))
    boot_m = rule_means[idx].mean(axis=1)
    lo, hi = np.percentile(boot_m, [2.5, 97.5])
    return {
        "n_rules": int(n_r),
        "n_episodes": int(len(a_list)),
        "mean_a": round(float(np.mean(a_list)), 6),
        "mean_b": round(float(np.mean(b_list)), 6),
        "mean_diff": round(float(np.mean(a_list) - np.mean(b_list)), 6),
        "ci95_low": round(float(lo), 6),
        "ci95_high": round(float(hi), 6),
    }


def run_principal_fit(
    arch: str,
    seed: int,
    n_epochs: int,
    trn_eps: List[Dict[str, Any]],
    tun_eps: List[Dict[str, Any]],
    traj_log_path: Path,
) -> Dict[str, Any]:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    mod = instantiate_fresh_e2op_model(arch, seed)
    opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)

    best_tune_loss = float("inf")
    best_epoch = -1
    ckpt_best_path = CKPT_DIR / f"{arch}_s{seed}_best_tune.pt"
    ckpt_last_path = CKPT_DIR / f"{arch}_s{seed}_ep{n_epochs}.pt"
    ep_rows = []
    min_avail_ram = host_ram_status()["avail_mib"]

    for ep_i in range(1, n_epochs + 1):
        ep_t0, ep_c0 = time.perf_counter(), process_cpu_seconds()
        # EXACT same shuffled batch order for P0 & P1 inside matching seed!
        batches = make_epoch_batches(trn_eps, shuffle_seed=seed * 100 + ep_i, batch_size=36)
        mod.train()
        trn_losses = []
        trn_corrs = []
        grad_norms = []
        g_vals, en_vals, dp_vals = [], [], []
        clips = 0; upd_cnt = 0; skp_cnt = 0

        for step_b in batches:
            opt.zero_grad()
            res = forward_e2op_batch(
                arch, mod, step_b,
                collect_telemetry=(arch == "P1_PlasticCTM_FastP_T4_W64"),
            )
            loss = res["loss"]
            assert torch.isfinite(loss), f"Nonfinite TRAIN loss at {arch} s{seed} ep{ep_i}"
            loss.backward()
            gn = float(torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0).item())
            assert math.isfinite(gn), f"Nonfinite grad norm at {arch} s{seed} ep{ep_i}"
            opt.step()

            with torch.no_grad():
                trn_losses.append(float(loss.item()))
                preds = torch.argmax(res["qry_logits"], dim=-1)
                trn_corrs.append(float((preds == step_b["Y_qry"]).float().mean().item()))
                grad_norms.append(gn)
                if "telemetry" in res:
                    tl = res["telemetry"]
                    upd_cnt += int(tl["updates"])
                    clips += int(tl["clip_hits"])
                    skp_cnt += int(tl["skipped"])
                    g_vals.append(float(tl["g_upd_mean"]))
                    en_vals.append(float(tl["e_norm_mean"]))
                    dp_vals.append(float(tl["delta_p_norm_mean"]))

        # Frozen TUNE evaluation (zero gradient, zero optimizer steps!)
        sd_before_tune = model_state_sha256(mod)
        tune_eval = eval_model_on_episodes(arch, mod, tun_eps)
        assert model_state_sha256(mod) == sd_before_tune, "Slow weights mutated during TUNE eval!"

        tun_loss = float(tune_eval["overall"]["clipped_logloss"])
        selected = False
        if tun_loss < best_tune_loss:
            best_tune_loss = tun_loss
            best_epoch = ep_i
            torch.save(mod.state_dict(), ckpt_best_path)
            selected = True

        ram_now = host_ram_status()["avail_mib"]
        min_avail_ram = min(min_avail_ram, ram_now)
        rss_inc = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
        row = {
            "arch": arch,
            "seed": seed,
            "epoch": ep_i,
            "optimizer_steps_cum": ep_i * len(batches),
            "train_query_loss": round(float(np.mean(trn_losses)), 5),
            "train_query_acc": round(float(np.mean(trn_corrs)), 5),
            "tune_query_loss": tun_loss,
            "tune_query_acc": tune_eval["overall"]["forced_choice_acc"],
            "tune_identifiable_acc": tune_eval["overall"]["identifiable_forced_acc"],
            "tune_identifiable_cll": tune_eval["overall"]["identifiable_clipped_logloss"],
            "tune_unresolved_acc": tune_eval["overall"]["unresolved_forced_acc"],
            "tune_rank5_acc": tune_eval["by_rank"]["rank_5"]["forced_choice_acc"],
            "tune_rank5_cll": tune_eval["by_rank"]["rank_5"]["clipped_logloss"],
            "grad_norm_mean": round(float(np.mean(grad_norms)), 4),
            "grad_norm_max": round(float(np.max(grad_norms)), 4),
            "p_updates": upd_cnt,
            "p_clip_hits": clips,
            "p_skipped": skp_cnt,
            "g_upd_mean": round(float(np.mean(g_vals)), 5) if g_vals else None,
            "e_norm_mean": round(float(np.mean(en_vals)), 5) if en_vals else None,
            "delta_p_norm_mean": round(float(np.mean(dp_vals)), 5) if dp_vals else None,
            "is_best_tune": selected,
            "epoch_cpu_s": round(process_cpu_seconds() - ep_c0, 3),
            "epoch_wall_s": round(time.perf_counter() - ep_t0, 3),
            "inc_rss_mib": rss_inc,
            "host_avail_ram_mib": ram_now,
        }
        ep_rows.append(row)
        with open(traj_log_path, "a", encoding="utf-8") as tfh:
            tfh.write(json.dumps(row) + "\n")
        print(
            f"  [{arch} s{seed} ep{ep_i}/{n_epochs}] trn={row['train_query_loss']:.4f}/{row['train_query_acc']:.4f} "
            f"tun={row['tune_query_loss']:.4f}/{row['tune_query_acc']:.4f} "
            f"r5={row['tune_rank5_acc']:.4f}/{row['tune_rank5_cll']:.4f} "
            f"best={selected} cpu={row['epoch_cpu_s']}s"
        )

    torch.save(mod.state_dict(), ckpt_last_path)
    return {
        "arch": arch,
        "seed": seed,
        "epochs": n_epochs,
        "best_tune_epoch": best_epoch,
        "best_tune_loss": best_tune_loss,
        "ckpt_best_path": str(ckpt_best_path),
        "ckpt_best_file_sha256": _file_sha256(ckpt_best_path),
        "ckpt_last_path": str(ckpt_last_path),
        "ckpt_last_file_sha256": _file_sha256(ckpt_last_path),
        "fit_cpu_s": round(process_cpu_seconds() - c0, 3),
        "fit_wall_s": round(time.perf_counter() - t0, 3),
        "min_host_avail_ram_mib": round(min_avail_ram, 2),
        "last_epoch": ep_rows[-1],
    }


def main() -> None:
    t0_all = time.perf_counter()
    c0_all = process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    # Load prior Gate 00-04 receipt + dev failure ledger baseline
    g04_cache = json.loads((RUN_CACHE_DIR / "gate00_04_receipt.json").read_text(encoding="utf-8"))
    n_epochs = int(g04_cache["benchmark"]["locked_common_epochs"])
    assert n_epochs <= 8

    with open(RUN_CACHE_DIR / "pilot_episodes.pkl", "rb") as fh:
        ep_bundle = pickle.load(fh)
    trn_eps = ep_bundle["train"]
    tun_eps = ep_bundle["tune"]
    tun_diag = ep_bundle["tune_diag"]

    # Billing prior dev failures + Gate 00-04 clean pass cleanly in PILOT-RESOURCE-LEDGER.jsonl
    ledger_rows: List[Dict[str, Any]] = [
        {"phase": "Dev_Failed_Task3296_MissingImportMath", "cpu_s": 20.0, "wall_s": 20.0, "status": "FAILED_BILLED", "cum_cpu_s": 20.0},
        {"phase": "Dev_Failed_Task3301_Float64MetaDtype", "cpu_s": 20.0, "wall_s": 19.0, "status": "FAILED_BILLED", "cum_cpu_s": 40.0},
        {
            "phase": "Gate00_04_Clean_And_BenchmarkLock",
            "cpu_s": float(g04_cache["cpu_seconds"]),
            "wall_s": float(g04_cache["wall_seconds"]),
            "inc_rss_mib": g04_cache["inc_rss_mib"],
            "avail_ram_after_mib": g04_cache["host_avail_ram_mib"],
            "locked_common_epochs": n_epochs,
            "status": "PASS",
            "cum_cpu_s": round(40.0 + float(g04_cache["cpu_seconds"]), 3),
        },
    ]
    cum_cpu = 40.0 + float(g04_cache["cpu_seconds"])

    eval_only_existing = "--eval-only-existing-fits" in sys.argv
    traj_log = EXP_PILOT_DIR / "PILOT-TRAINING-TRAJECTORIES.jsonl"
    fit_summaries: Dict[str, Any] = {}
    ckpt_integrity: Dict[str, Any] = {}

    if eval_only_existing:
        # Recover verified completed Gate 05 principal fits from PILOT-TRAINING-TRAJECTORIES.jsonl & saved checkpoints
        traj_rows = [json.loads(line) for line in traj_log.read_text(encoding="utf-8").splitlines() if line.strip()]
        assert len(traj_rows) == len(SEEDS_PILOT) * len(ARCHES_PILOT) * n_epochs, f"Expected 32 traj rows, got {len(traj_rows)}"
        for seed in SEEDS_PILOT:
            for arch in ARCHES_PILOT:
                k_arm = f"{arch}_s{seed}"
                arm_rows = sorted([r for r in traj_rows if r["arch"] == arch and int(r["seed"]) == seed], key=lambda r: int(r["epoch"]))
                assert len(arm_rows) == n_epochs
                best_row = min(arm_rows, key=lambda r: float(r["tune_query_loss"]))
                ckpt_best_path = CKPT_DIR / f"{arch}_s{seed}_best_tune.pt"
                ckpt_last_path = CKPT_DIR / f"{arch}_s{seed}_ep{n_epochs}.pt"
                assert ckpt_best_path.exists() and ckpt_last_path.exists()
                fit_cpu = round(sum(float(r["epoch_cpu_s"]) for r in arm_rows), 3)
                fit_wall = round(sum(float(r["epoch_wall_s"]) for r in arm_rows), 3)
                fs = {
                    "arch": arch,
                    "seed": seed,
                    "epochs": n_epochs,
                    "best_tune_epoch": int(best_row["epoch"]),
                    "best_tune_loss": float(best_row["tune_query_loss"]),
                    "ckpt_best_path": str(ckpt_best_path),
                    "ckpt_best_file_sha256": _file_sha256(ckpt_best_path),
                    "ckpt_last_path": str(ckpt_last_path),
                    "ckpt_last_file_sha256": _file_sha256(ckpt_last_path),
                    "fit_cpu_s": fit_cpu,
                    "fit_wall_s": fit_wall,
                    "min_host_avail_ram_mib": round(min(float(r["host_avail_ram_mib"]) for r in arm_rows), 2),
                    "last_epoch": arm_rows[-1],
                }
                fit_summaries[k_arm] = fs
                ckpt_integrity[k_arm] = {
                    "best_tune_epoch": fs["best_tune_epoch"],
                    "ckpt_best_path": fs["ckpt_best_path"],
                    "file_sha256_post_train": fs["ckpt_best_file_sha256"],
                    "file_sha256_last_epoch": fs["ckpt_last_file_sha256"],
                }
                cum_cpu += fit_cpu
                ledger_rows.append({
                    "phase": f"Gate05_Fit_{k_arm}_{n_epochs}ep_FromTask3321",
                    "cpu_s": fit_cpu,
                    "wall_s": fit_wall,
                    "min_avail_ram_mib": fs["min_host_avail_ram_mib"],
                    "status": "PASS",
                    "cum_cpu_s": round(cum_cpu, 3),
                })
        # Also bill failed Gate 06 evaluation attempts (task-3321 alt_op KeyError + twin schema key fix)
        cum_cpu += 20.0
        ledger_rows.append({
            "phase": "Gate06_Aborted_Task3321_And_TwinEvalSchemaFix",
            "cpu_s": 20.0,
            "wall_s": 18.0,
            "status": "FAILED_BILLED",
            "cum_cpu_s": round(cum_cpu, 3),
        })
    else:
        if traj_log.exists():
            traj_log.unlink()
        # Gate 05: 4 Principal Fits (P0/P1 x 2 seeds)
        for seed in SEEDS_PILOT:
            for arch in ARCHES_PILOT:
                assert host_ram_status()["avail_mib"] >= MIN_AVAIL_RAM_MIB
                assert (cum_cpu + (process_cpu_seconds() - c0_all)) < TOTAL_CPU_CAP_S
                fs = run_principal_fit(arch, seed, n_epochs, trn_eps, tun_eps, traj_log)
                k_arm = f"{arch}_s{seed}"
                fit_summaries[k_arm] = fs
                ckpt_integrity[k_arm] = {
                    "best_tune_epoch": fs["best_tune_epoch"],
                    "ckpt_best_path": fs["ckpt_best_path"],
                    "file_sha256_post_train": fs["ckpt_best_file_sha256"],
                    "file_sha256_last_epoch": fs["ckpt_last_file_sha256"],
                }
                ledger_rows.append({
                    "phase": f"Gate05_Fit_{k_arm}_{n_epochs}ep",
                    "cpu_s": fs["fit_cpu_s"],
                    "wall_s": fs["fit_wall_s"],
                    "min_avail_ram_mib": fs["min_host_avail_ram_mib"],
                    "cum_cpu_s": round(cum_cpu + (process_cpu_seconds() - c0_all), 3),
                })

    # Gate 06-10: Frozen TUNE Acquisition, Causal (CI-A/B/C), Twins, Geometry & Anatomy
    t_diag0, c_diag0 = time.perf_counter(), process_cpu_seconds()
    diag_results: Dict[str, Any] = {}
    for seed in SEEDS_PILOT:
        for arch in ARCHES_PILOT:
            k_arm = f"{arch}_s{seed}"
            mod = instantiate_fresh_e2op_model(arch, seed)
            cpath = Path(fit_summaries[k_arm]["ckpt_best_path"])
            fsha_pre = _file_sha256(cpath)
            mod.load_state_dict(torch.load(cpath, map_location="cpu", weights_only=True))
            mod.eval()
            for p in mod.parameters():
                p.requires_grad_(False)
            msha0 = model_state_sha256(mod)

            # A0 Native frozen-query (sequential) + telemetry for P1
            a0_seq = eval_model_on_episodes(arch, mod, tun_eps, collect_telemetry=(arch == "P1_PlasticCTM_FastP_T4_W64"))
            # Single-query independent fork check on A0
            a0_indep = eval_model_on_episodes(arch, mod, tun_eps, independent_query_forks=True)
            # A1 Direct no-support
            a1_nosupp = eval_model_on_episodes(arch, mod, tun_eps, no_support_query_only=True)
            # A2 Matched input, label-withheld
            a2_withheld = eval_model_on_episodes(arch, mod, tun_eps, withhold_support_labels=True)

            # A3 Alternate valid affine operation (60 pairs) -> score vs orig AND vs alt, especially on disagree queries!
            alt_eps = tun_diag["alternate_ops"]
            alt_nat_vs_orig = eval_model_on_episodes(arch, mod, alt_eps, score_against_alt=False)
            alt_swapped_eval = eval_model_on_episodes(arch, mod, alt_eps, score_against_alt=True)
            # Compute predictions under alt support explicitly on disagreeing queries against both y_orig and y_alt
            alt_probs = alt_swapped_eval["per_ep_probs"]
            dis_match_alt, dis_match_orig = [], []
            for pi, aep in enumerate(alt_eps):
                pr = np.argmax(alt_probs[pi], axis=-1)
                for qi, flag in enumerate(aep["disagree_mask"]):
                    if flag:
                        dis_match_alt.append(int(pr[qi] == aep["q_alt"][qi]))
                        dis_match_orig.append(int(pr[qi] == aep["q_orig"][qi]))

            # Gate 09 Paired common-query rank progression (r4_k4 -> r4_k8_redundant -> r5_k5_newrank -> r5_k8)
            rp_rows = tun_diag["rank_prog_common_q"]
            rank_prog_scores = {}
            for r_arm in ("r4_k4", "r4_k8_redundant", "r5_k5_newrank", "r5_k8"):
                sub_rp = [r for r in rp_rows if r["arm"] == r_arm]
                ev_rp = eval_model_on_episodes(arch, mod, sub_rp)
                rank_prog_scores[r_arm] = ev_rp["overall"]

            # Gate 08 TUNE Public Twins (`24` pairs) + resolving step (`+1` support example)
            tw_pairs = tun_diag["twin_pairs"]
            tw_batch_a = pack_e2op_batch([{"k_supp": 8, "k_qry": 16, "supp_xy": p["supp_a"], "qry_pts": p["qry_pts"], "qry_tgts": p["q_tgt_a"]} for p in tw_pairs])
            tw_batch_b = pack_e2op_batch([{"k_supp": 8, "k_qry": 16, "supp_xy": p["supp_b"], "qry_pts": p["qry_pts"], "qry_tgts": p["q_tgt_b"]} for p in tw_pairs])
            with torch.no_grad():
                pa = forward_e2op_batch(arch, mod, tw_batch_a)["qry_probs"].numpy()
                pb = forward_e2op_batch(arch, mod, tw_batch_b)["qry_probs"].numpy()
                twin_max_diff = float(np.max(np.abs(pa - pb)))
                assert twin_max_diff <= 1e-6, f"Twin public leak detected on {k_arm}: {twin_max_diff}"
                # Also resolve with extra resolving step!
                res_a_eps = [{"k_supp": 9, "k_qry": 16, "supp_xy": p["supp_a"] + [(p["resolving_x"], p["resolving_y_a"])], "qry_pts": p["qry_pts"], "qry_tgts": p["q_tgt_a"]} for p in tw_pairs]
                res_b_eps = [{"k_supp": 9, "k_qry": 16, "supp_xy": p["supp_b"] + [(p["resolving_x"], p["resolving_y_b"])], "qry_pts": p["qry_pts"], "qry_tgts": p["q_tgt_b"]} for p in tw_pairs]
                pra = eval_model_on_episodes(arch, mod, res_a_eps)["overall"]
                prb = eval_model_on_episodes(arch, mod, res_b_eps)["overall"]
            twin_pre_tgts_a = [y for p in tw_pairs for y in p["q_tgt_a"]]
            twin_pre_tgts_b = [y for p in tw_pairs for y in p["q_tgt_b"]]
            twin_pre_acc = 0.5 * (
                float(np.mean(np.argmax(pa.reshape(-1, 3), axis=-1) == np.asarray(twin_pre_tgts_a)))
                + float(np.mean(np.argmax(pb.reshape(-1, 3), axis=-1) == np.asarray(twin_pre_tgts_b)))
            )

            # Gate 07 Causal Contribution of Acquired P (P1 only: CI-A vs CI-B vs CI-C)
            causal_dict = None
            geom_summary = None
            if arch == "P1_PlasticCTM_FastP_T4_W64":
                ci_b_seq = eval_model_on_episodes(arch, mod, tun_eps, post_support_zeroP=True)
                ci_b_indep = eval_model_on_episodes(arch, mod, tun_eps, post_support_zeroP=True, independent_query_forks=True)
                ci_c_seq = eval_model_on_episodes(arch, mod, tun_eps, zeroP_throughout=True)
                ci_c_indep = eval_model_on_episodes(arch, mod, tun_eps, zeroP_throughout=True, independent_query_forks=True)

                # Immediate q_0 & trajectory KL/TV between CI-A and CI-B
                pa_all = np.stack(a0_seq["per_ep_probs"], axis=0)   # [240, 16, 3]
                pb_all = np.stack(ci_b_seq["per_ep_probs"], axis=0)
                q0_tv = float(0.5 * np.mean(np.sum(np.abs(pa_all[:, 0] - pb_all[:, 0]), axis=-1)))
                all_tv = float(0.5 * np.mean(np.sum(np.abs(pa_all - pb_all), axis=-1)))
                q0_kl = float(np.mean(np.sum(pa_all[:, 0] * (np.log(np.clip(pa_all[:, 0], 1e-12, 1.0)) - np.log(np.clip(pb_all[:, 0], 1e-12, 1.0))), axis=-1)))

                causal_dict = {
                    "CI_A_Native_seq": a0_seq["overall"],
                    "CI_A_Native_indep_fork": a0_indep["overall"],
                    "CI_B_PostSupportZeroP_seq": ci_b_seq["overall"],
                    "CI_B_PostSupportZeroP_indep_fork": ci_b_indep["overall"],
                    "CI_C_ZeroP_Throughout_seq": ci_c_seq["overall"],
                    "CI_C_ZeroP_Throughout_indep_fork": ci_c_indep["overall"],
                    "CI_A_vs_CI_B_q0_mean_tv": round(q0_tv, 6),
                    "CI_A_vs_CI_B_all_mean_tv": round(all_tv, 6),
                    "CI_A_vs_CI_B_q0_mean_kl": round(q0_kl, 6),
                    "boot_Native_vs_PostZeroP_cll": rule_clustered_bootstrap(a0_seq["per_ep_cll"], ci_b_seq["per_ep_cll"], tun_eps, seed=seed),
                    "boot_Native_vs_PostZeroP_acc": rule_clustered_bootstrap(a0_seq["per_ep_acc"], ci_b_seq["per_ep_acc"], tun_eps, seed=seed + 1),
                    "boot_Native_vs_PostZeroP_rank5_cll": rule_clustered_bootstrap(a0_seq["per_ep_cll"], ci_b_seq["per_ep_cll"], tun_eps, mask_fn=lambda e: int(e["req_rank"]) == 5, seed=seed + 2),
                    "boot_Native_vs_ZeroPThroughout_cll": rule_clustered_bootstrap(a0_seq["per_ep_cll"], ci_c_seq["per_ep_cll"], tun_eps, seed=seed + 3),
                    "per_ep_cll_CI_B": ci_b_seq["per_ep_cll"],
                    "per_ep_cll_CI_C": ci_c_seq["per_ep_cll"],
                }
                geom_summary = {str(k): t for k, t in a0_seq["telemetry_by_k"]}

            # Verify zero checkpoint corruption during evaluation!
            assert model_state_sha256(mod) == msha0
            assert _file_sha256(cpath) == fsha_pre
            ckpt_integrity[k_arm]["verified_immutable_post_tune"] = True

            diag_results[k_arm] = {
                "A0_native_seq": {k: a0_seq[k] for k in ("overall", "by_rank", "by_cell", "per_ep_cll", "per_ep_acc")},
                "A0_native_indep_fork": a0_indep["overall"],
                "A1_no_support": a1_nosupp["overall"],
                "A1_no_support_rank5": a1_nosupp["by_rank"]["rank_5"],
                "A2_label_withheld": a2_withheld["overall"],
                "A2_label_withheld_rank5": a2_withheld["by_rank"]["rank_5"],
                "A3_alt_op": {
                    "orig_eval_acc_cll": alt_nat_vs_orig["overall"],
                    "alt_eval_against_alt_tgt": alt_swapped_eval["overall"],
                    "disagree_queries_follow_alt_acc": round(float(np.mean(dis_match_alt)), 5),
                    "disagree_queries_follow_orig_acc": round(float(np.mean(dis_match_orig)), 5),
                    "n_disagree_queries": len(dis_match_alt),
                },
                "boot_A0_vs_A2_Withheld_cll": rule_clustered_bootstrap(a0_seq["per_ep_cll"], a2_withheld["per_ep_cll"], tun_eps, seed=seed + 10),
                "boot_A0_vs_A2_Withheld_acc": rule_clustered_bootstrap(a0_seq["per_ep_acc"], a2_withheld["per_ep_acc"], tun_eps, seed=seed + 11),
                "boot_A0_vs_A1_NoSupp_rank5_acc": rule_clustered_bootstrap(a0_seq["per_ep_acc"], a1_nosupp["per_ep_acc"], tun_eps, mask_fn=lambda e: int(e["req_rank"]) == 5, seed=seed + 12),
                "rank_prog_common_q": rank_prog_scores,
                "public_twins": {
                    "n_pairs": len(tw_pairs),
                    "max_prob_diff_identical_prefix": twin_max_diff,
                    "pre_twin_acc": round(twin_pre_acc, 5),
                    "post_resolve_A": pra,
                    "post_resolve_B": prb,
                },
                "causal_P": causal_dict,
                "geometry_anatomy_by_k": geom_summary,
            }

    # Architectural contrasts (P1_PlasticCTM vs P0_MatchedFixedP) per seed!
    arch_contrasts = {}
    for seed in SEEDS_PILOT:
        k_p1 = f"P1_PlasticCTM_FastP_T4_W64_s{seed}"
        k_p0 = f"P0_MatchedFixedP_W64_s{seed}"
        arch_contrasts[f"seed_{seed}"] = {
            "P1_vs_P0_ALL_cll": rule_clustered_bootstrap(
                diag_results[k_p1]["A0_native_seq"]["per_ep_cll"],
                diag_results[k_p0]["A0_native_seq"]["per_ep_cll"],
                tun_eps, seed=seed + 20,
            ),
            "P1_vs_P0_ALL_acc": rule_clustered_bootstrap(
                diag_results[k_p1]["A0_native_seq"]["per_ep_acc"],
                diag_results[k_p0]["A0_native_seq"]["per_ep_acc"],
                tun_eps, seed=seed + 21,
            ),
            "P1_vs_P0_Rank5_cll": rule_clustered_bootstrap(
                diag_results[k_p1]["A0_native_seq"]["per_ep_cll"],
                diag_results[k_p0]["A0_native_seq"]["per_ep_cll"],
                tun_eps, mask_fn=lambda e: int(e["req_rank"]) == 5, seed=seed + 22,
            ),
            "P1_vs_P0_Rank5_acc": rule_clustered_bootstrap(
                diag_results[k_p1]["A0_native_seq"]["per_ep_acc"],
                diag_results[k_p0]["A0_native_seq"]["per_ep_acc"],
                tun_eps, mask_fn=lambda e: int(e["req_rank"]) == 5, seed=seed + 23,
            ),
        }

    # Prospective Screen Evaluation & Honest Disposition (Section 15)
    screen_checks = {}
    all_acq_ok = True
    all_p_causal_ok = True
    all_p1_gt_p0 = True
    for seed in SEEDS_PILOT:
        kp1 = f"P1_PlasticCTM_FastP_T4_W64_s{seed}"
        kp0 = f"P0_MatchedFixedP_W64_s{seed}"
        r5_nat_acc = diag_results[kp1]["A0_native_seq"]["by_rank"]["rank_5"]["forced_choice_acc"]
        r5_nat_cll = diag_results[kp1]["A0_native_seq"]["by_rank"]["rank_5"]["clipped_logloss"]
        r5_a2_acc = diag_results[kp1]["A2_label_withheld_rank5"]["forced_choice_acc"]
        r5_a2_cll = diag_results[kp1]["A2_label_withheld_rank5"]["clipped_logloss"]
        nat_vs_cib_cll_gain = -float(diag_results[kp1]["causal_P"]["boot_Native_vs_PostZeroP_cll"]["mean_diff"])
        p1_vs_p0_cll_gain = -float(arch_contrasts[f"seed_{seed}"]["P1_vs_P0_ALL_cll"]["mean_diff"])
        p1_vs_p0_r5_cll_gain = -float(arch_contrasts[f"seed_{seed}"]["P1_vs_P0_Rank5_cll"]["mean_diff"])

        acq_ok = (r5_nat_acc >= 0.45) and ((r5_nat_acc - r5_a2_acc) >= 0.05) and ((r5_a2_cll - r5_nat_cll) >= 0.02)
        p_ok = nat_vs_cib_cll_gain >= 0.02
        inc_ok = p1_vs_p0_cll_gain >= 0.02
        all_acq_ok = all_acq_ok and acq_ok
        all_p_causal_ok = all_p_causal_ok and p_ok
        all_p1_gt_p0 = all_p1_gt_p0 and inc_ok

        screen_checks[f"seed_{seed}"] = {
            "rank5_native_acc": r5_nat_acc,
            "rank5_a2_withheld_acc": r5_a2_acc,
            "rank5_acc_gain_over_withheld": round(r5_nat_acc - r5_a2_acc, 5),
            "rank5_cll_gain_over_withheld": round(r5_a2_cll - r5_nat_cll, 5),
            "native_vs_post_zeroP_cll_gain": round(nat_vs_cib_cll_gain, 6),
            "p1_vs_p0_all_cll_gain": round(p1_vs_p0_cll_gain, 6),
            "p1_vs_p0_rank5_cll_gain": round(p1_vs_p0_r5_cll_gain, 6),
            "passes_acq_screen": acq_ok,
            "passes_p_causal_screen": p_ok,
            "passes_incremental_over_p0_all": inc_ok,
        }

    if all_acq_ok and all_p_causal_ok and all_p1_gt_p0:
        disposition = "POSITIVE_ACQUISITION_AND_P_CAUSAL_SIGNAL"
    elif all_acq_ok and not all_p_causal_ok:
        disposition = "POSITIVE_ACQUISITION_DISTRIBUTED_STATE_UNRESOLVED"
    elif all_acq_ok and not all_p1_gt_p0:
        disposition = "ACQUISITION_WITHOUT_INCREMENTAL_PLASTIC_ADVANTAGE"
    else:
        disposition = "INSUFFICIENT_ACQUISITION_EVIDENCE"

    diag_cpu = round(process_cpu_seconds() - c_diag0, 3)
    diag_wall = round(time.perf_counter() - t_diag0, 3)
    ram_end = host_ram_status()["avail_mib"]
    tot_cpu = round(cum_cpu + (process_cpu_seconds() - c0_all), 3)
    assert tot_cpu <= TOTAL_CPU_CAP_S

    ledger_rows.append({
        "phase": "Gate06_10_TUNE_Diagnostics_And_Bootstraps",
        "cpu_s": diag_cpu,
        "wall_s": diag_wall,
        "avail_ram_after_mib": ram_end,
        "cum_cpu_s": tot_cpu,
    })
    ledger_rows.append({
        "phase": "EXPEDITION_0B2BIP_TOTAL_INCL_DEV_FAILURES",
        "priority": prio,
        "total_cumulative_cpu_s": tot_cpu,
        "allocation_cap_cpu_s": TOTAL_CPU_CAP_S,
        "remaining_unused_cpu_s": round(TOTAL_CPU_CAP_S - tot_cpu, 3),
        "supervisor_wall_s": round(time.perf_counter() - t0_all, 3),
        "min_host_avail_ram_mib": min([ram_end, g04_cache["host_avail_ram_mib"]] + [f["min_host_avail_ram_mib"] for f in fit_summaries.values()]),
        "end_host_avail_ram_mib": ram_end,
    })
    (EXP_PILOT_DIR / "PILOT-RESOURCE-LEDGER.jsonl").write_text(
        "\n".join(json.dumps(r) for r in ledger_rows) + "\n", encoding="utf-8"
    )
    (EXP_PILOT_DIR / "PILOT-CHECKPOINT-INTEGRITY-RECEIPTS.json").write_text(
        json.dumps(ckpt_integrity, indent=2), encoding="utf-8"
    )

    # Compact matched results JSON (drop huge per_ep arrays to keep file light & under index limit!)
    compact_diag = {}
    for k, d in diag_results.items():
        cd = dict(d)
        cd["A0_native_seq"] = {kk: d["A0_native_seq"][kk] for kk in ("overall", "by_rank", "by_cell")}
        if cd["causal_P"]:
            cd["causal_P"] = {kk: vv for kk, vv in cd["causal_P"].items() if not kk.startswith("per_ep_")}
        compact_diag[k] = cd

    (EXP_PILOT_DIR / "PILOT-MATCHED-RESULTS.json").write_text(json.dumps({
        "campaign": "fpi-00-acquisition-pilot-0b2bip-v01",
        "run_id": "FPI-00-0B2BI-PILOT-V01",
        "disposition": disposition,
        "screen_checks": screen_checks,
        "arch_contrasts_P1_vs_P0": arch_contrasts,
        "fit_summaries": fit_summaries,
        "tune_diagnostics": compact_diag,
    }, indent=2), encoding="utf-8")

    print(
        f"[Pilot COMPLETE] disposition={disposition} tot_cpu={tot_cpu}s/{TOTAL_CPU_CAP_S}s "
        + " | ".join(
            f"s{s}: r5={screen_checks[f'seed_{s}']['rank5_native_acc']:.4f}(+{screen_checks[f'seed_{s}']['rank5_acc_gain_over_withheld']:.3f} vsA2) "
            f"dP={screen_checks[f'seed_{s}']['native_vs_post_zeroP_cll_gain']:+.4f}nat dP0={screen_checks[f'seed_{s}']['p1_vs_p0_all_cll_gain']:+.4f}nat"
            for s in SEEDS_PILOT
        )
    )


if __name__ == "__main__":
    main()
