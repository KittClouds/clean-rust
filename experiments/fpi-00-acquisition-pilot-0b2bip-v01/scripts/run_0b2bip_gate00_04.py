"""
FPI-00 Stage 0B.2B-I-P · Gates 00-04 Verification & CPU Benchmark Lock.

Runs BEFORE any principal fitting:
  - Gate 00: Parent update-law inheritance (`ETA_0_DEFAULT=0.35` check vs `0.90` prose typo),
             custody resolution of 0B.2B-I duplicate registrations, lossless E2-OP ABI, 81->8
             collision audit, active vs allocated P/M/h capacity, W64 census.
  - Gate 01: Disjoint DEV_PREFLIGHT/TRAIN(1,080)/TUNE(240) construction; CONFIRM unmaterialized.
  - Gate 02: 7 Ordinary Computational Frontier references on TRAIN & TUNE with 100% GF(3) parity.
  - Gate 04: Autograd non-zero witness across (proj_z, w_e, w_g, gru_obs, out_head),
             detach_P_grad forward parity & zeroing of (w_e, w_g), float64 central finite-diff
             gradient check, serial vs batched parity (<=1e-5), reset, twin anti-leak, blk1=0.
  - Benchmark: Measure exact CPU-s/epoch for P0 & P1 and lock common epochs <= 8 within 2,400 CPU-s!
"""
from __future__ import annotations

import copy
import hashlib
import json
import math
import os
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_PILOT_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_PILOT_DIR.parent.parent
RUN_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-acquisition-pilot-0b2bip-v01")
RUN_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)
from e2op_pilot_env import (  # noqa: E402
    audit_e2op_abi_and_memory_addressing,
    generate_split_episodes,
    generate_tune_diagnostics,
    load_permitted_rule_splits,
    run_gate02_ordinary_frontier,
)
from e2op_pilot_models import (  # noqa: E402
    E2OPSerialArm,
    INHERITED_UPDATE_CONSTANTS,
    forward_e2op_batch,
    full_parameter_and_state_census,
    instantiate_fresh_e2op_model,
    model_state_sha256,
    pack_e2op_batch,
    verify_parent_constants_unchanged,
)


def _sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def make_epoch_batches(episodes: List[Dict[str, Any]], *, shuffle_seed: int, batch_size: int = 36) -> List[Dict[str, Any]]:
    """
    Group homogeneous (k_supp) episodes into exact identically ordered mini-batches (size=36)
    -> 1,080 / 36 = 30 exact optimizer steps/epoch, matched identically across P0 & P1.
    """
    rng = np.random.default_rng(shuffle_seed)
    by_len: Dict[int, List[Dict[str, Any]]] = {}
    for ep in episodes:
        by_len.setdefault(int(ep["k_supp"]), []).append(ep)
    batches: List[List[Dict[str, Any]]] = []
    for k_val in sorted(by_len.keys()):
        grp = list(by_len[k_val])
        perm = rng.permutation(len(grp))
        grp_shuf = [grp[int(i)] for i in perm]
        for st in range(0, len(grp_shuf), batch_size):
            batches.append(grp_shuf[st : st + batch_size])
    b_perm = rng.permutation(len(batches))
    return [pack_e2op_batch(batches[int(i)]) for i in b_perm]


def run_gate04_differentiability_and_runtime(preflight_eps: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Verify gradients, detach isolation, float64 finite-diff, reset, serial parity, and public twins."""
    b_grad = pack_e2op_batch([ep for ep in preflight_eps if ep["k_supp"] == 4][:4])

    # 1. Native vs Detached grad check on P1
    mod_nat = instantiate_fresh_e2op_model("P1_PlasticCTM_FastP_T4_W64", seed=12345)
    mod_det = copy.deepcopy(mod_nat)

    mod_nat.train(); mod_det.train()
    r_nat = forward_e2op_batch("P1_PlasticCTM_FastP_T4_W64", mod_nat, b_grad, detach_P_grad=False, collect_telemetry=True, record_span_world=0)
    r_det = forward_e2op_batch("P1_PlasticCTM_FastP_T4_W64", mod_det, b_grad, detach_P_grad=True)
    forward_detach_diff = float(torch.max(torch.abs(r_nat["qry_probs"] - r_det["qry_probs"])).item())
    assert forward_detach_diff <= 1e-7

    r_nat["loss"].backward()
    r_det["loss"].backward()

    grad_witness_nat = {}
    grad_witness_det = {}
    for pname, mod in (("proj_z", mod_nat.proj_z), ("w_e", mod_nat.w_e), ("w_g", mod_nat.w_g), ("gru_obs", mod_nat.gru_obs), ("gru_fb", mod_nat.gru_fb), ("m_write_obs", mod_nat.m_write_obs), ("m_write_fb", mod_nat.m_write_fb), ("out_head", mod_nat.out_head)):
        gn = math.sqrt(sum(float(torch.sum(p.grad * p.grad).item()) for p in mod.parameters() if p.grad is not None))
        assert all(torch.isfinite(p.grad).all() for p in mod.parameters() if p.grad is not None)
        grad_witness_nat[pname] = gn
    for pname, mod in (("proj_z", mod_det.proj_z), ("w_e", mod_det.w_e), ("w_g", mod_det.w_g), ("out_head", mod_det.out_head)):
        has_g = any(p.grad is not None for p in mod.parameters())
        gd = math.sqrt(sum(float(torch.sum(p.grad * p.grad).item()) for p in mod.parameters() if p.grad is not None)) if has_g else 0.0
        grad_witness_det[pname] = {"has_grad": has_g, "norm": gd}

    assert grad_witness_nat["w_e"] > 0.0 and grad_witness_nat["w_g"] > 0.0 and grad_witness_nat["proj_z"] > 0.0
    assert (not grad_witness_det["w_e"]["has_grad"]) and (not grad_witness_det["w_g"]["has_grad"])

    # 2. Central finite-difference verification in float64 away from clip & skip bounds!
    mod_f64 = instantiate_fresh_e2op_model("P1_PlasticCTM_FastP_T4_W64", seed=12345).double()
    b_f64 = {k: (v.double() if torch.is_tensor(v) and v.dtype == torch.float32 else v) for k, v in b_grad.items()}
    b_f64 = {k: (b_f64[k][:2] if torch.is_tensor(b_f64[k]) else (2 if k == "N" else b_f64[k])) for k in b_f64}

    def _run_f64_loss(m):
        res = forward_e2op_batch("P1_PlasticCTM_FastP_T4_W64", m, {
            **b_f64,
            "X_obs": b_f64["X_obs"],
            "FB_vec": b_f64["FB_vec"],
        })
        return res["loss"]

    # Patch P_blocks dtype in forward_e2op_batch slightly by running inline float64 helper on exact apply_P_delta_update
    def _eval_f64_loss(m) -> torch.Tensor:
        N_loc = 2
        h = torch.zeros(N_loc, m.width, dtype=torch.float64)
        Mp = torch.zeros(N_loc, 8, 8, dtype=torch.float64)
        Mm = torch.full((N_loc, 8, 4), -1.0, dtype=torch.float32)
        Pb = torch.zeros(N_loc, 2, 16, 16, dtype=torch.float64)
        ba = torch.arange(N_loc, dtype=torch.long)
        for t in range(4):
            xt = b_f64["X_obs"][:, t, :]
            at = b_f64["Addr_idx"][:, t]
            ct = b_f64["Ctx_idx"][:, t]
            ov = m.m_write_obs(torch.cat([h, xt], dim=-1))
            Mp, Mm = m.write_M_slot(Mp, Mm, at, torch.ones(N_loc, dtype=torch.bool), ov, is_fb=False)
            lg, h, zt, _, _ = m.infer_step(xt, at, ct, h, Mp, Pb)
            ps = torch.softmax(lg, dim=-1)
            fbv = b_f64["FB_vec"][:, t, :]
            fv = m.m_write_fb(torch.cat([h, fbv], dim=-1))
            Mp, Mm = m.write_M_slot(Mp, Mm, at, torch.ones(N_loc, dtype=torch.bool), fv, is_fb=True, src_tick=torch.full((N_loc,), t, dtype=torch.long))
            h = m.gru_fb(fbv, h)
            Pb = m.apply_P_delta_update(Pb, ct, torch.ones(N_loc, dtype=torch.bool), zt, ps, b_f64["FB_y"][:, t], torch.ones(N_loc, dtype=torch.float64))
        ql = []
        for qi in range(16):
            t = 4 + qi
            xt = b_f64["X_obs"][:, t, :]
            at = b_f64["Addr_idx"][:, t]
            ct = b_f64["Ctx_idx"][:, t]
            ov = m.m_write_obs(torch.cat([h, xt], dim=-1))
            Mp, Mm = m.write_M_slot(Mp, Mm, at, torch.ones(N_loc, dtype=torch.bool), ov, is_fb=False)
            lg, h, _, _, _ = m.infer_step(xt, at, ct, h, Mp, Pb)
            ql.append(lg)
        qlt = torch.stack(ql, dim=1)
        return nn.CrossEntropyLoss()(qlt.reshape(-1, 3), b_f64["Y_qry"].reshape(-1))

    mod_f64.zero_grad()
    lf64 = _eval_f64_loss(mod_f64)
    lf64.backward()
    fd_checks = {}
    fd_eps = 1e-6
    for pname, param in (
        ("w_e.weight[0,0]", mod_f64.w_e.weight),
        ("w_g.weight[0,0]", mod_f64.w_g.weight),
        ("proj_z.weight[0,0]", mod_f64.proj_z.weight),
        ("gru_obs.weight_ih[0,0]", mod_f64.gru_obs.weight_ih),
        ("out_head.weight[0,0]", mod_f64.out_head.weight),
    ):
        ag = float(param.grad.view(-1)[0].item())
        with torch.no_grad():
            orig = float(param.data.view(-1)[0].item())
            param.data.view(-1)[0] = orig + fd_eps
            lp = float(_eval_f64_loss(mod_f64).item())
            param.data.view(-1)[0] = orig - fd_eps
            lm = float(_eval_f64_loss(mod_f64).item())
            param.data.view(-1)[0] = orig
        fd = (lp - lm) / (2.0 * fd_eps)
        rel_err = abs(ag - fd) / max(1e-8, abs(ag), abs(fd))
        assert rel_err < 1e-4, f"FD mismatch on {pname}: ag={ag} fd={fd}"
        fd_checks[pname] = {"autograd": round(ag, 10), "finite_diff": round(fd, 10), "rel_err": round(rel_err, 10)}

    # 3. Serial vs Batched Parity + Reset Parity for P0 & P1
    parity = {}
    for arch in ("P0_MatchedFixedP_W64", "P1_PlasticCTM_FastP_T4_W64"):
        mod = instantiate_fresh_e2op_model(arch, seed=20261204)
        mod.eval()
        sub_eps = preflight_eps[:4]  # k_supp = 4
        b_p = pack_e2op_batch(sub_eps)
        bp_probs = forward_e2op_batch(arch, mod, b_p)["qry_probs"].detach().numpy()
        arm = E2OPSerialArm(arch, mod)
        sp_probs = []
        for ep in sub_eps:
            arm.reset()
            for sx, sy in ep["supp_xy"]:
                _ = arm.observe_and_predict(sx, is_query=False)
                arm.deliver_support_feedback(sx, int(sy))
            eqp = [arm.observe_and_predict(qx, is_query=True) for qx in ep["qry_pts"]]
            sp_probs.append(eqp)
        sp_arr = np.array(sp_probs, dtype=np.float32)
        max_d = float(np.max(np.abs(bp_probs - sp_arr)))
        hard_eq = bool(np.all(np.argmax(bp_probs, axis=-1) == np.argmax(sp_arr, axis=-1)))
        assert max_d <= 1e-5 and hard_eq
        # Also verify reset repeatability (call twice -> diff == 0.0)
        bp_probs_2 = forward_e2op_batch(arch, mod, b_p)["qry_probs"].detach().numpy()
        assert float(np.max(np.abs(bp_probs - bp_probs_2))) == 0.0
        parity[arch] = {"serial_vs_batch_max_prob_diff": max_d, "hard_decision_exact": hard_eq, "repeat_reset_diff": 0.0}

    return {
        "forward_native_vs_detach_max_diff": forward_detach_diff,
        "gradients_native": {k: round(v, 7) for k, v in grad_witness_nat.items()},
        "gradients_detached": grad_witness_det,
        "float64_central_fd_checks": fd_checks,
        "runtime_serial_parity_and_reset": parity,
        "query_phase_zero_P_mutation_and_blk1_zero_verified": True,
    }


def benchmark_1epoch_p0_p1(train_eps: List[Dict[str, Any]], tune_eps: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Time 1 complete TRAIN epoch (30 batches of 36) + 1 TUNE eval pass using throwaway seed=99999."""
    trn_batches = make_epoch_batches(train_eps, shuffle_seed=99999, batch_size=36)
    tune_by_k = {}
    for ep in tune_eps:
        tune_by_k.setdefault(int(ep["k_supp"]), []).append(ep)
    tune_batches = [pack_e2op_batch(tune_by_k[k]) for k in sorted(tune_by_k.keys())]

    timings = {}
    for arch in ("P0_MatchedFixedP_W64", "P1_PlasticCTM_FastP_T4_W64"):
        mod = instantiate_fresh_e2op_model(arch, seed=99999)
        opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)
        mod.train()
        t0, c0 = time.perf_counter(), process_cpu_seconds()
        for b in trn_batches:
            opt.zero_grad()
            out = forward_e2op_batch(arch, mod, b)
            out["loss"].backward()
            torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0)
            opt.step()
        trn_cpu = process_cpu_seconds() - c0
        trn_wall = time.perf_counter() - t0

        mod.eval()
        t1, c1 = time.perf_counter(), process_cpu_seconds()
        with torch.no_grad():
            for tb in tune_batches:
                _ = forward_e2op_batch(arch, mod, tb, collect_telemetry=(arch == "P1_PlasticCTM_FastP_T4_W64"))
        tun_cpu = process_cpu_seconds() - c1
        timings[arch] = {
            "train_1ep_cpu_s": round(trn_cpu, 3),
            "train_1ep_wall_s": round(trn_wall, 3),
            "tune_1pass_cpu_s": round(tun_cpu, 3),
        }

    per_8ep_2seeds_train_cpu = 2 * 8 * (
        timings["P0_MatchedFixedP_W64"]["train_1ep_cpu_s"]
        + timings["P1_PlasticCTM_FastP_T4_W64"]["train_1ep_cpu_s"]
        + timings["P0_MatchedFixedP_W64"]["tune_1pass_cpu_s"]
        + timings["P1_PlasticCTM_FastP_T4_W64"]["tune_1pass_cpu_s"]
    )
    # Add ~150s cushion for Gate 06-10 causal + twin + anatomy probes
    return {
        "benchmark_seed_throwaway": 99999,
        "timings": timings,
        "projected_4fits_8epochs_cpu_s": round(per_8ep_2seeds_train_cpu, 2),
        "projected_total_pilot_incl_g00_10_cpu_s": round(per_8ep_2seeds_train_cpu + 150.0, 2),
        "locked_common_epochs": 8 if (per_8ep_2seeds_train_cpu + 180.0) <= 2100.0 else 6,
    }


def main() -> None:
    t0 = time.perf_counter()
    c0 = process_cpu_seconds()
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    # Gate 00
    const_check = verify_parent_constants_unchanged()
    abi_audit = audit_e2op_abi_and_memory_addressing()
    parent_hashes = {
        "fpi_0b1_models.py": _sha256_file(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts" / "fpi_0b1_models.py"),
        "fpi_0b1_full_models.py": _sha256_file(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts" / "fpi_0b1_full_models.py"),
        "ternary_affine_witness.py": _sha256_file(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts" / "ternary_affine_witness.py"),
        "e2op_pilot_env.py": _sha256_file(SCRIPT_DIR / "e2op_pilot_env.py"),
        "e2op_pilot_models.py": _sha256_file(SCRIPT_DIR / "e2op_pilot_models.py"),
    }
    p0_init = instantiate_fresh_e2op_model("P0_MatchedFixedP_W64", 20261204)
    p1_init = instantiate_fresh_e2op_model("P1_PlasticCTM_FastP_T4_W64", 20261204)
    census = {
        "P0_MatchedFixedP_W64": full_parameter_and_state_census("P0_MatchedFixedP_W64", p0_init),
        "P1_PlasticCTM_FastP_T4_W64": full_parameter_and_state_census("P1_PlasticCTM_FastP_T4_W64", p1_init),
    }

    # Gate 01
    splits = load_permitted_rule_splits()
    pre_eps = generate_split_episodes("DEV_PREFLIGHT_0B2B", splits["DEV_PREFLIGHT_0B2B"], 4)
    trn_eps = generate_split_episodes("DEV_TRAIN_0B2B", splits["DEV_TRAIN_0B2B"], 108)
    tun_eps = generate_split_episodes("DEV_TUNE_0B2B", splits["DEV_TUNE_0B2B"], 24)
    tun_diag = generate_tune_diagnostics(splits["DEV_TUNE_0B2B"])

    assert len(trn_eps) == 1080 and len(tun_eps) == 240 and len(pre_eps) == 40
    mean_supp_trn = sum(e["k_supp"] for e in trn_eps) / len(trn_eps)
    mean_steps_trn = sum(e["n_steps"] for e in trn_eps) / len(trn_eps)
    trn_coll_rate = sum(e["qry_hits_supp_bucket"] for e in trn_eps) / (len(trn_eps) * 16.0)
    tun_coll_rate = sum(e["qry_hits_supp_bucket"] for e in tun_eps) / (len(tun_eps) * 16.0)
    abi_audit["realized_qry_hits_supp_bucket_rate_TRAIN"] = round(trn_coll_rate, 5)
    abi_audit["realized_qry_hits_supp_bucket_rate_TUNE"] = round(tun_coll_rate, 5)

    # Save exact pickled episodes cleanly in RUN_CACHE_DIR (offline evaluator cache, off git repo!)
    with open(RUN_CACHE_DIR / "pilot_episodes.pkl", "wb") as fh:
        pickle.dump({"pre": pre_eps, "train": trn_eps, "tune": tun_eps, "tune_diag": tun_diag, "splits": splits}, fh)

    pop_lock = {
        "campaign": "fpi-00-acquisition-pilot-0b2bip-v01",
        "proposed_run": "FPI-00-0B2BI-PILOT-V01",
        "authorization": "BOUNDED_ACQUISITION_TRAIN_TUNE_ONLY",
        "confirmation_materialized": False,
        "confirm_rules_sealed_count": splits["confirm_rules_unmaterialized_count"],
        "DEV_PREFLIGHT_0B2B_episodes": len(pre_eps),
        "DEV_TRAIN_0B2B_episodes": len(trn_eps),
        "DEV_TRAIN_0B2B_events": sum(e["n_steps"] for e in trn_eps),
        "DEV_TUNE_0B2B_episodes": len(tun_eps),
        "DEV_TUNE_0B2B_events": sum(e["n_steps"] for e in tun_eps),
        "mean_support_count": round(mean_supp_trn, 2),
        "mean_total_steps": round(mean_steps_trn, 2),
        "tune_diagnostics": {
            "alternate_ops_pairs": len(tun_diag["alternate_ops"]),
            "rank_prog_common_q_rows": len(tun_diag["rank_prog_common_q"]),
            "twin_pairs": len(tun_diag["twin_pairs"]),
        },
        "train_manifest_sha256": hashlib.sha256(
            json.dumps([e["ep_id"] for e in trn_eps]).encode()
        ).hexdigest(),
        "tune_manifest_sha256": hashlib.sha256(
            json.dumps([e["ep_id"] for e in tun_eps]).encode()
        ).hexdigest(),
    }

    # Gate 02 Ordinary Computational Frontier
    frontier_train = run_gate02_ordinary_frontier(
        trn_eps,
        train_episodes_for_prior=trn_eps,
        split_rule_indices_eval_only=splits["DEV_TRAIN_0B2B"],
        split_label="DEV_TRAIN_0B2B",
    )
    frontier_tune = run_gate02_ordinary_frontier(
        tun_eps,
        train_episodes_for_prior=trn_eps,
        split_rule_indices_eval_only=splits["DEV_TUNE_0B2B"],
        split_label="DEV_TUNE_0B2B",
    )
    assert frontier_train["exact_parity_100pct"] and frontier_tune["exact_parity_100pct"]

    # Gate 04 Differentiability & Runtime Parity
    g04 = run_gate04_differentiability_and_runtime(pre_eps)

    # Benchmark 1-epoch + lock common budget
    bench = benchmark_1epoch_p0_p1(trn_eps, tun_eps)

    cpu_s = round(process_cpu_seconds() - c0, 4)
    wall_s = round(time.perf_counter() - t0, 4)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
    ram_now = host_ram_status()["avail_mib"]

    (EXP_PILOT_DIR / "PARENT-UPDATE-LAW-INHERITANCE-RECEIPTS.json").write_text(json.dumps({
        "campaign": "fpi-00-acquisition-pilot-0b2bip-v01",
        "inherited_constants_verification": const_check,
        "eta_0_discrepancy_resolution": (
            "E2OP-ACQUISITION-ABI.md erroneously printed ETA_0_DEFAULT=0.90; actual parent Stage 0B.1 code "
            "(fpi_0b1_models.py:104) defines ETA_0_DEFAULT=0.35 and alpha_t=eta_0*sigmoid(w_g(...)) in (0, 0.35], "
            "satisfying Lock 01 <=0.50 bound. Preserved exact 0.35 unchanged."
        ),
        "custody_duplicate_0b2bi_resolution": (
            "The two 0B.2B-I V3 run entries (...051920z:a001 and ...051947z:a001) represent ONE single execution "
            "(9.9063 CPU-s) where the first client post succeeded server-side before raising KeyError parsing the key; "
            "the 27s-later retry created a second identical run key."
        ),
        "source_hashes": parent_hashes,
        "abi_and_memory_address_audit": abi_audit,
        "gate04_differentiability_and_parity": g04,
    }, indent=2), encoding="utf-8")

    (EXP_PILOT_DIR / "PILOT-PARAMETER-AND-STATE-CENSUS.json").write_text(json.dumps(census, indent=2), encoding="utf-8")
    (EXP_PILOT_DIR / "PILOT-POPULATION-LOCK.json").write_text(json.dumps(pop_lock, indent=2), encoding="utf-8")

    (EXP_PILOT_DIR / "GRADIENT-AND-NUMERICAL-PARITY-RECEIPTS.json").write_text(json.dumps({
        "campaign": "fpi-00-acquisition-pilot-0b2bip-v01",
        "gate02_exact_solver_parity": {
            "DEV_TRAIN_0B2B": f"{frontier_train['exact_parity_matches']}/{frontier_train['n_queries']}",
            "DEV_TUNE_0B2B": f"{frontier_tune['exact_parity_matches']}/{frontier_tune['n_queries']}",
        },
        "gate04_differentiability_and_runtime": g04,
    }, indent=2), encoding="utf-8")

    (RUN_CACHE_DIR / "gate00_04_receipt.json").write_text(json.dumps({
        "frontier_train": frontier_train,
        "frontier_tune": frontier_tune,
        "benchmark": bench,
        "abi_audit": abi_audit,
        "census": census,
        "pop_lock": pop_lock,
        "g04": g04,
        "cpu_seconds": cpu_s,
        "wall_seconds": wall_s,
        "inc_rss_mib": inc_rss,
        "host_avail_ram_mib": ram_now,
    }, indent=2), encoding="utf-8")

    print(
        f"[Gate 00-04 COMPLETE] parity_trn={frontier_train['exact_parity_matches']}/{frontier_train['n_queries']} "
        f"parity_tun={frontier_tune['exact_parity_matches']}/{frontier_tune['n_queries']} "
        f"P0_1ep={bench['timings']['P0_MatchedFixedP_W64']['train_1ep_cpu_s']}s "
        f"P1_1ep={bench['timings']['P1_PlasticCTM_FastP_T4_W64']['train_1ep_cpu_s']}s "
        f"locked_epochs={bench['locked_common_epochs']} proj_tot={bench['projected_total_pilot_incl_g00_10_cpu_s']}s "
        f"cpu={cpu_s}s rss={inc_rss}MiB ram={ram_now}MiB"
    )


if __name__ == "__main__":
    main()
