"""HAIL MARY HM-00R / V03 — Stage S3 Integrity Examination & DEV Headroom Audit.

Zero EVAL_V03 or LEGACY_V03_EVAL access. Fails closed on any integrity, immutability,
leak, or economic non-triviality failure. Freezes V03 source SHA-256 digests on PASS.
"""

from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import random
import statistics
import sys
import time
from typing import Any

os.environ["CUDA_VISIBLE_DEVICES"] = ""
os.environ["OMP_NUM_THREADS"] = "1"
os.environ["MKL_NUM_THREADS"] = "1"

import torch

SRC_DIR = Path(__file__).resolve().parent
V03_ROOT = SRC_DIR.parent
ART_DIR = V03_ROOT / "artifacts"
ART_DIR.mkdir(parents=True, exist_ok=True)
EXPS_ROOT = V03_ROOT.parent

sys.path.insert(0, str(SRC_DIR))
V02_SRC = EXPS_ROOT / "hail-mary-hm00-summit-v02" / "src"
V02_CKPT = EXPS_ROOT / "hail-mary-hm00-summit-v02" / "artifacts" / "checkpoints" / "a002"
IG01_ART = EXPS_ROOT / "hail-mary-hm00-ig01-diagnostic-v01" / "artifacts"

from v03_abi import BDTruth, DRORefusal, VerificationTier, stable_hash  # noqa: E402
from v03_engine import EngineSession, ast_canon, template_canon  # noqa: E402
from v03_env import EDENV03Env  # noqa: E402
from v03_examiner import IndependentExaminer, solve_ho_exact_with_gates  # noqa: E402
from v03_models import CompactCandidateScorer  # noqa: E402
from v03_organs import H0RepairedCoordinator  # noqa: E402
from v03_supervision import check_host_headroom, compute_dev_constructive_oracle, record_supervisor_cell  # noqa: E402


def _sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def gate_i1_immutability_and_leaks() -> dict[str, Any]:
    v02_dir = EXPS_ROOT / "hail-mary-hm00-summit-v02"
    v02_expected = {
        "SUMMIT-HANDOFF-V02.md": "7f1b339df072bfa3c99fcff33ebea1c816c863ae37de8c529cb3b00768bb5f9c",
        "artifacts/S3-EXAMINATION-RECEIPT.json": "5df2d927e348288af6f778fe97114424eb673af80f49282736ffe6bdb8c0cced",
        "src/eden_abi.py": "bbbd8a9f67021df93e8b4fc2834589b7e641dd44b07a7360b5abb709cafa9e4b",
        "src/eden_env.py": "4c287225e442d1da57e349b2a2ed5a030023252a289d9a6f10ad2a016be9e783",
        "src/organs.py": "1e5e9bad01a4200f0ed7761067c9fed49134c6b4532a1f1689ea026572bd8560",
        "src/eden_examiner.py": "70d543a152a5955ce4dcfc75a74e246ca1a8173a82bc09cc29688f74ff4fb007",
    }
    for rel, exp in v02_expected.items():
        got = _sha256_file(v02_dir / rel)
        assert got == exp, f"V02 tampered: {rel} ({got} != {exp})"

    man = json.loads((IG01_ART / "IG01-ALPINE-ETTIN-SOURCE-MANIFEST.json").read_text(encoding="utf-8"))
    for rel, exp in man["donor_source_digests"].items():
        got = _sha256_file(EXPS_ROOT / rel)
        assert got == exp["sha256"], f"Ettin tampered: {rel}"

    # Leak barrier check on DEV_V03 public_view()
    eng = EngineSession("DEV_V03", 2000)
    forbidden = {"_w_true", "w_true", "target_ast_by_h", "target_template_by_h", "rng"}
    for obj in eng.objectives[:4]:
        pv = obj.public_view()
        assert not (forbidden & set(pv.keys())), "Hidden field leaked in public_view"

    return {"pass": True, "v02_verified": len(v02_expected), "ettin_verified": len(man["donor_source_digests"])}


def gate_i2_dro_idempotence_and_examiner() -> dict[str, Any]:
    env = EDENV03Env("DEV_V03", 2000)
    # 1. Force SYNTH_CONSTRUCT + CANCEL_PENDING (W06 preservation)
    cands = env.get_candidate_actions()
    synth_i = next(i for i, a in enumerate(cands) if a["op_family"] == "SYNTH_CONSTRUCT")
    env.step(synth_i)
    assert env.pending_op is not None
    cands2 = env.get_candidate_actions()
    cancel_i = next(i for i, a in enumerate(cands2) if a["op_family"] == "CANCEL_PENDING")
    _, _, info = env.step(cancel_i)
    assert info["refusal"] == DRORefusal.CANCELLED.value
    assert env.pending_op is None
    env.ledger.assert_invariant()

    # 2. Check ACQUIRE_DEF canonical idempotence on identical continuation state
    # Solve obj 1 via observations then retain definition once; verify ACQUIRE_DEF gets masked cleanly on repeat
    env2 = EDENV03Env("DEV_V03", 2000)
    while env2.obj_idx < 1:
        _, _, _, cs = env2.encode_state_and_candidates()
        leg = [i for i, c in enumerate(cs) if c["legal"]]
        env2.step(leg[0] if not cs[leg[-1]]["op_family"] == "DEFER" else leg[0])
    # Narrow until established
    while not env2._verdict_established_on_J()[0]:
        _, _, _, cs = env2.encode_state_and_candidates()
        obs_i = next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "OBS" and c["args"][0] != "obs_output")
        env2.step(obs_i)
    # Acquire once
    _, _, _, cs = env2.encode_state_and_candidates()
    acq_i = next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "ACQUIRE_DEF")
    env2.step(acq_i)
    _, _, _, cs = env2.encode_state_and_candidates()
    adv_i = next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "ADVANCE_PENDING")
    env2.step(adv_i)
    assert len(env2.forge.library) == 1
    # Verify ACQUIRE_DEF is now MASKED (canonical idempotence!)
    _, _, _, cs_after = env2.encode_state_and_candidates()
    acq_legal_after = [c["legal"] for c in cs_after if c["op_family"] == "ACQUIRE_DEF"]
    assert acq_legal_after == [False], f"Canonical acquisition idempotence failed: {acq_legal_after}"

    # 3. Check fail-closed BUDGET_EXHAUSTED when ledger exhausted
    env3 = EDENV03Env("DEV_V03", 2001)
    env3.ledger.available = 0
    env3.ledger.spent = env3.ledger.initial_budget
    assert env3.fail_closed_if_exhausted() is True
    assert env3.obj_idx == 1 and env3.metrics.budget_exhausted_exits == 1

    # 4. Examiner mutant rejection suite (OUTPUT_SENSOR bypass, wrong epoch, unestablished guess, bad AST)
    ex = IndependentExaminer()
    pv = env2.engine.objectives[1].public_view()
    assert not ex.evaluate_submission(pv, [], "COMMIT_QUERY", (1, 0), None, pv["regime_epoch"], pv["universe_hash"], (1, 0)).accepted
    assert not ex.evaluate_submission(pv, [], "COMMIT_AST", None, ("TRUE",), pv["regime_epoch"] + 99, pv["universe_hash"], (1, 0)).accepted
    assert not ex.evaluate_submission(pv, [], "COMMIT_AST", None, ("TRUE",), pv["regime_epoch"], pv["universe_hash"], (1, 0)).accepted

    return {"pass": True, "w06_cancel_ok": True, "canonical_acq_idempotence_ok": True, "fail_closed_budget_ok": True, "mutants_rejected": 3}


def gate_i3_verification_tier_and_coincidence() -> dict[str, Any]:
    """Proves full finite-domain check distinguishes genuine AST reuse vs partial check & rejects random coincidence."""
    env = EDENV03Env("DEV_V03", 2000)
    # Obj 1 has fixed_motif_0; solve & retain it cleanly
    while env.obj_idx < 1:
        _, _, _, cs = env.encode_state_and_candidates()
        # commit or defer quickly
        act = next((i for i, c in enumerate(cs) if c["legal"] and c["op_family"] in ("COMMIT_QUERY", "COMMIT_AST")), None)
        if act is None:
            act = next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "OBS")
        env.step(act)
    while not env._verdict_established_on_J()[0]:
        _, _, _, cs = env.encode_state_and_candidates()
        env.step(next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "OBS" and c["args"][0] != "obs_output"))
    _, _, _, cs = env.encode_state_and_candidates()
    env.step(next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "ACQUIRE_DEF"))
    _, _, _, cs = env.encode_state_and_candidates()
    env.step(next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "ADVANCE_PENDING"))
    entry = env.forge.library[0]

    # Test Tier Separation on obj 5 (same motif_0!) vs obj 15 (ADVERSE_RECRUIT adverse_xor!)
    pv_match = env.engine.objectives[5].public_view()
    surv_m = list(range(pv_match["num_hypotheses"]))
    ok_full, _, tier_full = env.forge.verify_and_instantiate_entry(entry, pv_match, surv_m, max_domain_pts=None)
    ok_part, _, tier_part = env.forge.verify_and_instantiate_entry(entry, pv_match, surv_m, max_domain_pts=4)
    assert ok_full and tier_full == VerificationTier.VERIFICATION_EXHAUSTIVE_DOMAIN
    assert ok_part and tier_part == VerificationTier.VERIFICATION_PARTIAL_MULTIPOINT

    # Reject random adverse / mismatched targets even when singleton truth is tested
    adverse_false_hits = 0
    for lid in range(2000, 2016):
        eng = EngineSession("DEV_V03", lid)
        pv_adv = eng.objectives[14].public_view()  # ADVERSE_RECRUIT
        w_t = eng.objectives[14]._w_true
        ok_adv, _, _ = env.forge.verify_and_instantiate_entry(entry, pv_adv, [w_t], max_domain_pts=None)
        if ok_adv:
            adverse_false_hits += 1
    assert adverse_false_hits == 0, f"Adverse distractor false hit! {adverse_false_hits}"

    # Verify Failed-Invocation dominance masks INVOKE_DEF after failure & re-enables after J_t refinement
    env_inv = EDENV03Env("DEV_V03", 2000)
    env_inv.forge.library.append(entry)
    while env_inv.obj_idx < 3:
        _, _, _, cs = env_inv.encode_state_and_candidates()
        act = next((i for i, c in enumerate(cs) if c["legal"] and c["op_family"] in ("COMMIT_QUERY", "COMMIT_AST", "DEFER")), None)
        if act is None:
            act = next(i for i, c in enumerate(cs) if c["legal"] and c["op_family"] == "OBS")
        env_inv.step(act)
    # On obj 3 (fixed_motif_1 != motif_0), INVOKE_DEF fails once and gets masked on unchanged J_t
    _, _, _, cs3 = env_inv.encode_state_and_candidates()
    inv_i = next(i for i, c in enumerate(cs3) if c["legal"] and c["op_family"] == "INVOKE_DEF")
    _, _, inf3 = env_inv.step(inv_i)
    assert inf3["refusal"] == DRORefusal.VERIFICATION_FAILED.value
    _, _, _, cs3_after = env_inv.encode_state_and_candidates()
    assert [c["legal"] for c in cs3_after if c["op_family"] == "INVOKE_DEF"] == [False]
    # Refine J_t via OBS -> INVOKE_DEF legal state cleanly re-evaluates!
    obs_i = next(i for i, c in enumerate(cs3_after) if c["legal"] and c["op_family"] == "OBS")
    env_inv.step(obs_i)
    _, _, _, cs3_refined = env_inv.encode_state_and_candidates()
    assert [c["legal"] for c in cs3_refined if c["op_family"] == "INVOKE_DEF"] == [True]

    return {
        "pass": True,
        "exhaustive_tier": tier_full.value,
        "partial_tier": tier_part.value,
        "adverse_false_hits_of_16": adverse_false_hits,
        "failed_invoke_dominance_and_reenable_ok": True,
    }


def eval_policy_dev(split: str, start_lid: int, n_lids: int, policy: str, seed: int = 0) -> dict[str, Any]:
    """Evaluates deterministic baselines (selective, always_b12, none, r32_obs) or random policy cleanly."""
    rng = random.Random(seed)
    costs = []
    corr = abst = abst_pre = undef = rej = inv_adm = tout = exh_exits = forced = decs = inv_hits = inv_fails = acq_n = 0
    for off in range(n_lids):
        lid = start_lid + off
        env = EDENV03Env(split, lid)
        h0 = H0RepairedCoordinator(acquire_policy=policy if policy != "random" else "selective", seed=seed + off)
        while not env.done:
            if env.fail_closed_if_exhausted():
                continue
            _, _, _, cands = env.encode_state_and_candidates()
            legal = [(i, c) for i, c in enumerate(cands) if c["legal"]]
            if policy == "random":
                ai = rng.choice([i for i, _ in legal])
            else:
                aro = env.get_aro_summary()
                valid_lib = env.forge.valid_entries_for_scope(aro.regime_epoch, aro.universe_hash)
                inv_fail = any(
                    (env.obj_idx, e.def_id, aro.j_digest, aro.regime_epoch, aro.universe_hash) in env.failed_inv_states
                    for e in valid_lib[: env.forge.max_probe]
                )
                acq_done = aro.continuation_key() in env.seen_acq_states or (
                    env.current_candidate_ast is not None and env.forge.has_equivalent_entry(env.current_candidate_ast, env.pub_view)
                )
                ai, _ = h0.select_action_with_scores(legal, env.eye, env.forge, env.pub_view, aro, inv_fail, acq_done)
            env.step(ai)
        m = env.metrics
        costs.append(m.env_cost_total())
        corr += m.certified_correct
        abst += m.certified_abstain
        abst_pre += m.certified_abstain_pre_exhaustion
        undef += m.unjustified_defer
        rej += m.illegal_commits + m.gate_rejects
        inv_adm += m.accepted_invalid_commits
        tout += m.timeouts
        exh_exits += m.budget_exhausted_exits
        forced += m.forced_decisions
        decs += m.total_decisions
        inv_hits += m.invoke_hits_exhaustive + m.invoke_hits_partial
        inv_fails += m.invoke_fails
        acq_n += m.acq_ops

    total_objs = n_lids * 32
    return {
        "policy": policy,
        "split": split,
        "n_lids": n_lids,
        "costs": costs,
        "mean_cost": round(statistics.mean(costs), 4),
        "cert_rate": round((corr + abst) / total_objs, 6),
        "correct": corr,
        "abstain": abst,
        "abstain_pre_exhaustion": abst_pre,
        "unjustified_defer": undef,
        "rejected": rej,
        "accepted_invalid": inv_adm,
        "timeouts": tout,
        "budget_exits": exh_exits,
        "forced_action_rate": round(forced / max(1, decs), 6),
        "invoke_hits": inv_hits,
        "invoke_fails": inv_fails,
        "acq_ops": acq_n,
    }


def eval_frozen_v02_on_v03_dev() -> dict[str, Any]:
    """Evaluates all 9 frozen V02 checkpoints inside repaired EDENV03Env on DEV_V03 (2000..2015)."""
    sys.path.insert(0, str(V02_SRC))
    from neural_policies import EDENNeuralAgent

    out: dict[str, Any] = {}
    for arm in ("H1", "H2", "H3"):
        for seed in (101, 202, 303):
            ag = EDENNeuralAgent(arm, d_model=64, ctm_ticks=4, seed=seed)
            ag.load_state_dict(torch.load(V02_CKPT / f"{arm}_seed{seed}.pt", map_location="cpu", weights_only=True))
            ag.eval()
            corr = abst = tout = forced = decs = inv_adm = 0
            costs = []
            t0 = time.process_time()
            for lid in range(2000, 2016):
                env = EDENV03Env("DEV_V03", lid)
                rec = ag.init_recurrent(1)
                prev_blk = 0
                while not env.done:
                    if env.fail_closed_if_exhausted():
                        continue
                    blk = env.pub_view["block_idx"]
                    wipe = (blk == 2 and prev_blk < 2)
                    prev_blk = blk
                    s_vec, e_list, mask, _ = env.encode_state_and_candidates()
                    with torch.no_grad():
                        st_t = torch.tensor([s_vec], dtype=torch.float32)
                        et_t = torch.tensor([e_list], dtype=torch.float32)
                        mk_t = torch.tensor([mask], dtype=torch.bool)
                        h_out, rec, _, _, _ = ag.forward_step(st_t, rec, wipe_context=wipe)
                        ai = int(ag.score_candidates(h_out, et_t, mk_t).argmax(dim=-1).item())
                    env.step(ai)
                m = env.metrics
                costs.append(m.env_cost_total())
                corr += m.certified_correct
                abst += m.certified_abstain
                tout += m.timeouts
                forced += m.forced_decisions
                decs += m.total_decisions
                inv_adm += m.accepted_invalid_commits
            out[f"{arm}_s{seed}"] = {
                "cert_rate": round((corr + abst) / 512.0, 4),
                "correct": corr,
                "abstain": abst,
                "timeouts": tout,
                "accepted_invalid": inv_adm,
                "forced_action_rate": round(forced / max(1, decs), 4),
                "mean_cost": round(statistics.mean(costs), 2),
                "cpu_s": round(time.process_time() - t0, 3),
            }
    return out


def gate_i4_dev_headroom_audit() -> dict[str, Any]:
    # 1. Measure genuine alpha-template & exact AST recurrence on DEV_V03 (2000..2015) vs LEGACY_V03_DEV (500..515)
    dev_alpha_rep = dev_exact_rep = dev_synth = 0
    ho_sum = ho_d2_sum = 0.0
    ho_cnt = 0
    for lid in range(2000, 2016):
        eng = EngineSession("DEV_V03", lid)
        seen_a = set()
        seen_e = set()
        for obj in eng.objectives:
            pv = obj.public_view()
            if obj.obj_class == "SYNTHESIZE_RULE":
                dev_synth += 1
                rc = template_canon(obj.target_template_by_h[obj._w_true])
                ec = ast_canon(obj.target_ast_by_h[obj._w_true])
                if rc in seen_a:
                    dev_alpha_rep += 1
                if ec in seen_e:
                    dev_exact_rep += 1
                seen_a.add(rc)
                seen_e.add(ec)
            if pv["num_hypotheses"] <= 32:
                ho_cnt += 1
                v_opt, _ = solve_ho_exact_with_gates(pv, has_bridge_def=(obj.family == "BRIDGE"), gate_fee=1, lookahead_depth=None)
                v_d2, _ = solve_ho_exact_with_gates(pv, has_bridge_def=(obj.family == "BRIDGE"), gate_fee=1, lookahead_depth=2)
                ho_sum += float(v_opt)
                ho_d2_sum += float(v_d2)

    alpha_rate = dev_alpha_rep / max(1, dev_synth)
    assert alpha_rate >= 0.25, f"Insufficient DEV_V03 genuine recurrence: {alpha_rate:.3f}"

    # 2. Baseline comparators on DEV_V03 (2000..2015)
    res_noacq = eval_policy_dev("DEV_V03", 2000, 16, "none")
    res_sel = eval_policy_dev("DEV_V03", 2000, 16, "selective")
    res_blind = eval_policy_dev("DEV_V03", 2000, 16, "always_b12")
    res_r32 = eval_policy_dev("DEV_V03", 2000, 16, "r32_obs", seed=77)
    res_rand = eval_policy_dev("DEV_V03", 2000, 16, "random", seed=777)

    diffs_sel = [a - b for a, b in zip(res_sel["costs"], res_noacq["costs"])]
    diffs_blind = [a - b for a, b in zip(res_blind["costs"], res_noacq["costs"])]
    g_oracle = sum(max(0.0, -(a - b)) for a, b in zip(res_sel["costs"], res_noacq["costs"])) / 16.0

    # Verify constructive opportunity cleanly exists on DEV_V03 AND blind spam is worse than selective!
    assert statistics.mean(diffs_sel) < -3.0, f"Expected net saving for selective H0_R, got {statistics.mean(diffs_sel)}"
    assert res_sel["mean_cost"] < res_blind["mean_cost"], "Adverse distractor test failed: blind equal/better than selective!"

    # 3. Also evaluate LEGACY_V03_DEV (500..515) baseline parity
    leg_noacq = eval_policy_dev("LEGACY_V03_DEV", 500, 16, "none")
    leg_sel = eval_policy_dev("LEGACY_V03_DEV", 500, 16, "selective")

    # 4. Constructive transition oracle (ae04r/constructive.py) check
    cons_ref = compute_dev_constructive_oracle(reuse_savings_per_slot=(4, 4, 4, 4), acq_cost=5, budget_slots=2)

    # 5. Frozen V02 checkpoints under V03 repairs on DEV_V03
    frozen_v02 = eval_frozen_v02_on_v03_dev()

    return {
        "pass": True,
        "dev_v03_recurrence": {
            "synth_total": dev_synth,
            "alpha_template_repeats": dev_alpha_rep,
            "alpha_repeat_rate": round(alpha_rate, 4),
            "exact_canon_repeats": dev_exact_rep,
        },
        "ho_tractable_508_mean_lt": round(ho_sum / 16.0, 4),
        "ho_depth2_mean_lt": round(ho_d2_sum / 16.0, 4),
        "constructive_oracle": cons_ref,
        "dev_v03_baselines": {
            "H0_R_selective": {k: v for k, v in res_sel.items() if k != "costs"},
            "H0_blind_b12": {k: v for k, v in res_blind.items() if k != "costs"},
            "H0_R_noacq": {k: v for k, v in res_noacq.items() if k != "costs"},
            "R32_obs": {k: v for k, v in res_r32.items() if k != "costs"},
            "H0_random": {k: v for k, v in res_rand.items() if k != "costs"},
            "net_sel_vs_noacq_mean": round(statistics.mean(diffs_sel), 4),
            "net_blind_vs_noacq_mean": round(statistics.mean(diffs_blind), 4),
            "g_oracle_sel_vs_noacq": round(g_oracle, 4),
        },
        "legacy_v03_dev": {
            "H0_R_noacq_mean_cost": leg_noacq["mean_cost"],
            "H0_R_sel_mean_cost": leg_sel["mean_cost"],
        },
        "frozen_v02_on_dev_v03": frozen_v02,
    }


def main() -> None:
    t0_wall = time.perf_counter()
    t0_cpu = time.process_time()
    ledger = ART_DIR / "SUPERVISOR-CELLS.jsonl"

    ok_hr, mm = check_host_headroom(2048)
    assert ok_hr, f"Insufficient host commit headroom: {mm}"

    # Verify CompactCandidateScorer footprint and gradient finiteness on both modes
    for mode in ("direct_selection", "baseline_relative"):
        sc = CompactCandidateScorer(64, mode=mode, seed=0)
        assert sc.param_count() == 12099
        s = torch.randn(2, 32)
        e = torch.randn(2, 10, 20)
        m = torch.ones(2, 10, dtype=torch.bool)
        b = torch.zeros(2, 10)
        lg, vc, vt = sc(s, e, m, b)
        (lg.sum() + vc.sum() + vt.sum()).backward()
        for p in sc.parameters():
            assert torch.isfinite(p.grad).all()

    g1 = gate_i1_immutability_and_leaks()
    g2 = gate_i2_dro_idempotence_and_examiner()
    g3 = gate_i3_verification_tier_and_coincidence()
    g4 = gate_i4_dev_headroom_audit()

    src_hashes = {p.name: _sha256_file(p) for p in sorted(SRC_DIR.glob("v03_*.py"))}
    cpu_s = time.process_time() - t0_cpu
    wall_s = time.perf_counter() - t0_wall
    sup = record_supervisor_cell(ledger, "S3_EXAMINATION_AND_DEV_HEADROOM", "OK", cpu_s, wall_s, {"v02_verified": g1["v02_verified"]})

    receipt = {
        "schema": "hail_mary.v03.s3_examination_receipt/1",
        "status": "PASS_AUTHORIZED_FOR_V03_S4",
        "qualification": "HOLD",
        "authority": "proposed",
        "eval_v03_touched": False,
        "legacy_v03_eval_touched": False,
        "source_sha256_freeze": src_hashes,
        "gate_i1_immutability_leaks": g1,
        "gate_i2_dro_examiner": g2,
        "gate_i3_verification_tiers": g3,
        "gate_i4_dev_headroom": g4,
        "gate_i5_supervisor": sup,
    }
    out_p = ART_DIR / "S3-V03-EXAMINATION-RECEIPT.json"
    out_p.write_text(json.dumps(receipt, indent=2), encoding="utf-8")
    print("S3_STATUS:", receipt["status"])
    print("DEV_V03_RECURRENCE:", g4["dev_v03_recurrence"])
    print("HO_TRACTABLE_508_MEAN_LT:", g4["ho_tractable_508_mean_lt"], "| HO_D2:", g4["ho_depth2_mean_lt"])
    print("DEV_V03_BASELINES:", json.dumps(g4["dev_v03_baselines"], indent=2))
    print("LEGACY_V03_DEV:", g4["legacy_v03_dev"])
    print("FROZEN_V02_ON_DEV_V03:", json.dumps(g4["frozen_v02_on_dev_v03"], indent=2))
    print("CPU_S:", round(cpu_s, 3), "| WALL_S:", round(wall_s, 3), "| PEAK_COMMIT_MIB:", sup["peak_commit_mib"])


if __name__ == "__main__":
    main()
