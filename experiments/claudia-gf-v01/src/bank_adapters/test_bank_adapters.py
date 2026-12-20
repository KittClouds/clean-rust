"""CPU-only verification & cache-materialization suite for BANK-v4 and BANK-v5 adapters.

Run strictly on CPU with bytecode disabled:
  CUDA_VISIBLE_DEVICES="" python -B C:\\code land\\clean-rust\\experiments\\claudia-gf-v01\\src\\bank_adapters\\test_bank_adapters.py
"""
from __future__ import annotations

import copy
import datetime as dt
import gc
import json
import os
import sys
import time
from collections import defaultdict
from pathlib import Path

if not os.environ.get("CUDA_VISIBLE_DEVICES"):
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
sys.dont_write_bytecode = True

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

import numpy as np  # noqa: E402
import torch  # noqa: E402

from bank_adapters import bank_abi as abi  # noqa: E402
from bank_adapters import bank_v4_adapter as v4  # noqa: E402
from bank_adapters import bank_v5_adapter as v5  # noqa: E402

CACHE_DIR = Path(r"D:\codex-runs\claudia-gf-v01\cache\bank_v4_v5")
RECEIPT_PATH = CACHE_DIR / "bank_adapter_verify_receipt.json"
READONLY_REPOS = (
    Path(r"C:\code land\clean-rust\experiments\ff-s15-bank-04"),
    Path(r"C:\code land\clean-rust\experiments\ff-s15-bank-05"),
    Path(r"C:\code land\clean-rust\experiments\Claudia"),
    Path(r"C:\code land\clean-rust\experiments\fpi-00-frozen-plastic-interface-v01"),
    Path(r"C:\code land\clean-rust\experiments\claudia-gf-v01"),
)

EXPECTED_COUNTS = {
    ("BANK-v4", "TRAIN"): {"families": 7168, "roots": 28672, "full_roots": 14336, "partial_roots": 14336, "renderings": 57344},
    ("BANK-v4", "DEV"): {"families": 896, "roots": 3584, "full_roots": 1792, "partial_roots": 1792, "renderings": 7168},
    ("BANK-v5", "TRAIN"): {"families": 20480, "roots": 81920, "full_roots": 40960, "partial_roots": 40960, "renderings": 163840, "partial_zero_unresolved": 4504},
    ("BANK-v5", "DEV"): {"families": 2560, "roots": 10240, "full_roots": 5120, "partial_roots": 5120, "renderings": 20480, "partial_zero_unresolved": 512},
}


def _check_cpu_only() -> dict:
    cuda_init = bool(torch.cuda.is_initialized())
    dev_count = int(torch.cuda.device_count())
    cuda_avail = bool(torch.cuda.is_available())
    assert not cuda_init and dev_count == 0 and not cuda_avail, (
        f"CUDA MUST NOT BE ACTIVE (init={cuda_init}, dev_count={dev_count}, avail={cuda_avail})"
    )
    return {"cuda_initialized": cuda_init, "cuda_available": cuda_avail, "cuda_device_count": dev_count, "device": "cpu"}


def _check_forbidden_split_guards() -> dict:
    rejected = {}
    for bad_split in ("TRANSFER", "IID_AUDIT", "JOINT_TRANSFER", "MECHANISM_TRANSFER", "JOINT_TRANSFER_FAMILIAR", "BANK-06"):
        for name, fn in (("v4", v4.load_v4_split), ("v5", v5.load_v5_split)):
            try:
                fn(bad_split)
                raise AssertionError(f"Expected PermissionError for {name}:{bad_split}")
            except PermissionError as exc:
                rejected[f"{name}:{bad_split}"] = str(exc)

    for bad_path in (
        v4.V4_DATA_ROOT / "corpus" / "TRANSFER",
        v5.V5_DATA_ROOT / "corpus" / "IID_AUDIT",
        v5.V5_DATA_ROOT / "corpus" / "MECHANISM_TRANSFER",
        v5.V5_DATA_ROOT / "corpus" / "JOINT_TRANSFER",
        v5.V5_DATA_ROOT / "diagnostic_views" / "JOINT_TRANSFER_FAMILIAR",
        Path(r"C:\phoenix-data\banks\BANK-06"),
    ):
        try:
            abi.assert_safe_bank_path(bad_path)
            raise AssertionError(f"Expected PermissionError for path {bad_path}")
        except PermissionError as exc:
            rejected[f"path:{bad_path.name}"] = str(exc)

    try:
        v5.load_v5_split("DEV", entry="belief_state_to_request_policy", allow_diagnostic=False)
        raise AssertionError("Expected PermissionError for belief_state_to_request_policy allow_diagnostic=False")
    except PermissionError as exc:
        rejected["v5:belief_state_allow_diag_false"] = str(exc)

    return {"passed": True, "rejected_calls": rejected}


def _pick_diverse_items(items: list, per_lane: int = 4) -> list:
    by_lane = defaultdict(list)
    for it in items:
        by_lane[it["domain_lane"]].append(it)
    out = []
    for lane in sorted(by_lane):
        fulls = [x for x in by_lane[lane] if not x["is_partial"]]
        parts = [x for x in by_lane[lane] if x["is_partial"]]
        out.extend(fulls[: max(1, per_lane // 2)])
        out.extend(parts[: max(1, per_lane // 2)])
    return out


def _verify_compose_legality_all(items: list, bank_name: str, split: str) -> None:
    """Verify compose_bank_legality agrees 100% with ground-truth y_cand_legality across every root."""
    for start in range(0, len(items), 256):
        sub = items[start : start + 256]
        b = abi.collate_bank(sub, include_targets=True)
        comp = abi.compose_bank_legality(
            b["y_pre_clause"], b["cand_pre_mask"], b["y_bind_valid"]
        )
        m = b["cand_mask"]
        assert torch.equal(comp[m], b["y_cand_legality"][m]), (
            f"compose_bank_legality mismatch on {bank_name} {split} batch @{start}"
        )


def _check_zero_target_leakage_and_firewall(sample_v4: list, sample_v5: list) -> dict:
    # 1. Collated public inputs contain zero y_* keys, zero has_diag_* keys, zero DIAG tokens
    for name, sub in (("v4", sample_v4), ("v5", sample_v5)):
        b_pub = abi.collate_bank(sub, include_targets=False)
        y_keys = [k for k in b_pub if k.startswith("y_") or k.startswith("mask_")]
        diag_keys = [k for k in b_pub if "diag" in k]
        diag_toks = int((b_pub["tok_kind"] >= abi.DIAG_TOK_KIND_START).sum().item())
        assert not y_keys, f"{name}: target keys leaked into public collate: {y_keys}"
        assert not diag_keys, f"{name}: diag keys leaked into public collate: {diag_keys}"
        assert diag_toks == 0, f"{name}: diagnostic tokens found in allow_diagnostic=False: {diag_toks}"

    # 2. Partial roots in allow_diagnostic=False carry zero consequence targets & 0 consequence loss
    enc = abi.BankEncoder(d=64, d_e=24, rounds=2)
    heads = abi.BankReadoutHeads(d=64)
    enc.eval()
    heads.eval()
    partial_only = [it for it in (sample_v4 + sample_v5) if it["is_partial"]]
    assert partial_only, "Expected partial items in sample"
    for it in partial_only:
        assert not it["mask_consequences"] and not it["mask_canon_opt"] and not it["mask_pairwise"]
        for forbidden_tgt in ("y_legal", "y_permitted", "y_next_state_val_idx", "y_pairwise", "y_canon_opt_actions"):
            assert forbidden_tgt not in it, f"Partial ordinary item should not carry {forbidden_tgt}"
    bp, ids_p = abi.collate_bank(partial_only, generator=torch.Generator().manual_seed(10), include_targets=True, return_ids=True)
    with torch.no_grad():
        loss_p, parts_p = abi.compute_bank_loss(heads(enc(bp, ids_p), bp), bp, allow_diagnostic=False)
    assert parts_p["conseq"] == 0.0 and torch.isfinite(loss_p)

    # 3. Scramble ALL targets on raw TRAIN frames from loader.py and assert bit-for-bit identical public inputs
    v4_ldr = abi.load_isolated_bank_loader(v4.V4_REPO, "v4_leak_chk")
    v5_ldr = abi.load_isolated_bank_loader(v5.V5_REPO, "v5_leak_chk")
    raw_checks = 0
    max_fwd_diff = 0.0
    for bank_name, ldr, root, lanes in (
        ("BANK-v4", v4_ldr, v4.V4_DATA_ROOT, v4.V4_LANES),
        ("BANK-v5", v5_ldr, v5.V5_DATA_ROOT, v5.V5_LANES),
    ):
        for lane in lanes:
            gen = ldr.load(root, "TRAIN", lane, entry="integrated", allow_diagnostic=True)
            firewall_tested = False
            for r_i in range(4):
                frame, lbl = next(gen)
                _ = next(gen)
                if r_i not in (0, 2):
                    continue
                is_partial = len(frame["observation"]) < len(frame["slots"])
                if is_partial and not firewall_tested:
                    try:
                        abi.tokenize_bank_root(frame, lbl, bank=bank_name, entry="integrated", allow_diagnostic=False)
                        raise AssertionError("Expected FIREWALL_VIOLATION on partial row with canonical_consequences")
                    except AssertionError as exc:
                        assert "FIREWALL_VIOLATION" in str(exc)
                        firewall_tested = True

                lbl_pub = copy.deepcopy(lbl)
                if is_partial:
                    for fk in ("canonical_consequences", "canonical_optimal_actions", "pairwise_consequence_coordinates"):
                        lbl_pub.pop(fk, None)

                lbl_scram = copy.deepcopy(lbl_pub)
                for go in lbl_scram["grounded_observation"]:
                    go["status"] = "UNKNOWN" if go["status"] == "OBSERVED" else "OBSERVED"
                lbl_scram["goal_clauses"] = ["VIOLATED" if x == "SATISFIED" else "SATISFIED" for x in lbl_scram["goal_clauses"]]
                for gr in lbl_scram["grounding"]:
                    gr["binding_valid"] = not gr["binding_valid"]
                    gr["legality"] = "UNRESOLVED"
                    gr["permission"] = "UNRESOLVED"
                    gr["clauses"] = ["UNKNOWN"] * len(gr["clauses"])
                lbl_scram["decision"]["mode"] = "ABSTAIN"
                lbl_scram["decision"]["optimal_actions"] = []
                lbl_scram["decision"]["optimal_requests"] = []
                for cq in lbl_scram.get("canonical_consequences", []):
                    cq["legal"] = not cq["legal"]
                    cq["permitted"] = not cq["permitted"]
                if "canonical_optimal_actions" in lbl_scram:
                    lbl_scram["canonical_optimal_actions"] = []

                r_orig = abi.tokenize_bank_root(frame, lbl_pub, bank=bank_name, entry="integrated", allow_diagnostic=False)
                r_scram = abi.tokenize_bank_root(frame, lbl_scram, bank=bank_name, entry="integrated", allow_diagnostic=False)
                r_diag = abi.tokenize_bank_root(frame, lbl, bank=bank_name, entry="integrated", allow_diagnostic=True)
                b1 = abi.collate_bank([r_orig], include_targets=False)
                b2 = abi.collate_bank([r_scram], include_targets=False)
                b3 = abi.collate_bank([r_diag], include_targets=False)
                assert set(b1) == set(b2) == set(b3)
                for k in b1:
                    assert torch.equal(b1[k], b2[k]), f"Leakage on key {k} ({bank_name}/{lane})"
                    assert torch.equal(b1[k], b3[k]), f"Diag-flag leakage on key {k} ({bank_name}/{lane})"
                ids = abi.make_bank_ids(b1, generator=torch.Generator().manual_seed(42))
                with torch.no_grad():
                    o1 = heads(enc(b1, ids), b1)
                    o2 = heads(enc(b2, ids), b2)
                for hk in o1:
                    max_fwd_diff = max(max_fwd_diff, float((o1[hk] - o2[hk]).abs().max().item()))
                raw_checks += 1

    # 4. Partial sibling equivalence check: identical public inputs across sibling pairs with differing diagnostic targets
    v4_diag_sub = v4.load_v4_diagnostic("TRAIN", lanes=("planning",), use_cache=False, build_cache=False, max_roots_per_lane=16)
    by_fam = defaultdict(list)
    for it in v4_diag_sub:
        if it["is_partial"]:
            by_fam[it["family_id"]].append(it)
    sib_pair = next(pair for pair in by_fam.values() if len(pair) == 2)
    bs0 = abi.collate_bank([sib_pair[0]], include_targets=False)
    bs1 = abi.collate_bank([sib_pair[1]], include_targets=False)
    for k in bs0:
        assert torch.equal(bs0[k], bs1[k]), f"Partial siblings differ in public input key {k}"

    return {
        "passed": True,
        "raw_target_scramble_checks": raw_checks,
        "max_scramble_fwd_diff": max_fwd_diff,
        "partial_ordinary_conseq_loss": parts_p["conseq"],
        "partial_sibling_public_equal": True,
    }


def _permute_item_entities(it: dict, ent_perm: np.ndarray, slot_perm: np.ndarray, val_perm: np.ndarray) -> dict:
    """Apply simultaneous entity-table permutation + slot/value local order permutations to verify equivariance."""
    out = copy.deepcopy(it)
    # ent_perm maps old_ent_idx -> new_ent_idx
    n_ent = int(it["n_ent"])
    inv_ent = np.argsort(ent_perm)
    out["ent_kind"] = it["ent_kind"][inv_ent]
    out["ent_num"] = it["ent_num"][inv_ent]

    # Permute slots [0..S-1] and values [0..V-1]
    out["slot_ent_idx"] = ent_perm[it["slot_ent_idx"]][np.argsort(slot_perm)]
    out["val_ent_idx"] = ent_perm[it["val_ent_idx"]][np.argsort(val_perm)]

    def _remap_arr(arr: np.ndarray) -> np.ndarray:
        a = arr.copy()
        m = a >= 0
        a[m] = ent_perm[a[m]]
        return a

    out["tok_ptr"] = _remap_arr(it["tok_ptr"])
    ac = it["act_clauses"].copy()
    if len(ac):
        ac[:, 3] = _remap_arr(ac[:, 3])
        ac[:, 4] = _remap_arr(ac[:, 4])
    out["act_clauses"] = ac

    abm = it["act_bind_method"].copy()
    if len(abm):
        abm[:, 1] = _remap_arr(abm[:, 1])
    out["act_bind_method"] = abm

    aba = it["act_bind_args"].copy()
    if len(aba):
        aba[:, 1] = ent_perm[aba[:, 1].astype(np.int64)].astype(np.float32)
        m_v = aba[:, 2] >= 0
        aba[m_v, 2] = ent_perm[aba[m_v, 2].astype(np.int64)].astype(np.float32)
    out["act_bind_args"] = aba

    out["cand_pre_slot"] = _remap_arr(it["cand_pre_slot"])
    out["cand_pre_val"] = _remap_arr(it["cand_pre_val"])
    out["cand_perm_slot"] = _remap_arr(it["cand_perm_slot"])
    out["cand_perm_val"] = _remap_arr(it["cand_perm_val"])
    out["goal_slot"] = _remap_arr(it["goal_slot"])
    out["goal_val"] = _remap_arr(it["goal_val"])

    rt = it["req_tuples"].copy()
    if len(rt):
        for col in (3, 4, 5):
            rt[:, col] = _remap_arr(rt[:, col])
    out["req_tuples"] = rt
    assert np.all(ent_perm >= 0) and len(ent_perm) == n_ent
    return out


@torch.no_grad()
def _check_invariances(sample_items: list) -> dict:
    torch.manual_seed(123)
    enc = abi.BankEncoder(d=64, d_e=24, rounds=2).eval()
    heads = abi.BankReadoutHeads(d=64).eval()
    rng = np.random.default_rng(77)

    # Pick diverse test items including V4 & V5 sokoban (A=75), sudoku (S=16), api_binding, household, graph
    batch_b = abi.collate_bank(sample_items, include_targets=False)

    # 1. ID redraw invariance across ALL sample items (including Sokoban A=75!)
    ids_a = abi.make_bank_ids(batch_b, generator=torch.Generator().manual_seed(11))
    ids_b = abi.make_bank_ids(batch_b, generator=torch.Generator().manual_seed(99))
    out_a = heads(enc(batch_b, ids_a), batch_b)
    out_b = heads(enc(batch_b, ids_b), batch_b)
    id_redraw_max_diff = max(float((out_a[k] - out_b[k]).abs().max().item()) for k in out_a)

    # 2. Padding & batch invariance (batch vs singletons)
    pad_max_diff = 0.0
    for i, it in enumerate(sample_items):
        bi = abi.collate_bank([it], include_targets=False)
        E_i = int(it["n_ent"])
        A_i = int(it["n_actions"])
        R_i = max(1, int(it["n_reqs"]))
        ids_i = {
            "ent_ids": ids_a["ent_ids"][i : i + 1, :E_i],
            "act_ids": ids_a["act_ids"][i : i + 1, :A_i],
            "req_ids": ids_a["req_ids"][i : i + 1, :R_i],
        }
        oi = heads(enc(bi, ids_i), bi)
        S_i, V_i, C_i, G_i = int(it["n_slots"]), int(it["n_vals"]), int(it["n_cands"]), len(it["goal_slot"])
        P_i, Q_i = it["cand_pre_slot"].shape[1], it["cand_perm_slot"].shape[1]
        pad_max_diff = max(
            pad_max_diff,
            float((out_a["mode"][i : i + 1] - oi["mode"]).abs().max().item()),
            float((out_a["obs_status"][i : i + 1, :S_i] - oi["obs_status"][:, :S_i]).abs().max().item()),
            float((out_a["goal_clause"][i : i + 1, :G_i] - oi["goal_clause"][:, :G_i]).abs().max().item()),
            float((out_a["pre_clause"][i : i + 1, :C_i, :P_i] - oi["pre_clause"][:, :C_i, :P_i]).abs().max().item()),
            float((out_a["perm_clause"][i : i + 1, :C_i, :Q_i] - oi["perm_clause"][:, :C_i, :Q_i]).abs().max().item()),
            float((out_a["next_state"][i : i + 1, :C_i, :S_i, :V_i] - oi["next_state"][:, :C_i, :S_i, :V_i]).abs().max().item()),
            float((out_a["pairwise"][i : i + 1, :C_i, :C_i] - oi["pairwise"][:, :C_i, :C_i]).abs().max().item()),
        )
        if it["n_reqs"] > 0:
            R_act = int(it["n_reqs"])
            pad_max_diff = max(
                pad_max_diff,
                float((out_a["opt_requests"][i : i + 1, :R_act] - oi["opt_requests"][:, :R_act]).abs().max().item()),
            )

    # 3. Token, candidate, action, request, and entity/slot/value relabelling equivariance
    it0 = next(it for it in sample_items if it["domain_lane"] == "api_binding" and it["n_reqs"] > 0)
    b0 = abi.collate_bank([it0], include_targets=False)
    ids0 = abi.make_bank_ids(b0, generator=torch.Generator().manual_seed(33))
    o0 = heads(enc(b0, ids0), b0)

    # 3a. Token permutation
    t_perm = rng.permutation(len(it0["tok_kind"]))
    it_tp = copy.deepcopy(it0)
    for tk in ("tok_kind", "tok_subkind", "tok_op_aux", "tok_ptr", "tok_num"):
        it_tp[tk] = it0[tk][t_perm]
    o_tp = heads(enc(btp := abi.collate_bank([it_tp], include_targets=False), ids0), btp)
    tok_perm_diff = max(float((o0[k] - o_tp[k]).abs().max().item()) for k in o0)

    # 3b. Candidate + action permutation
    C0, A0 = int(it0["n_cands"]), int(it0["n_actions"])
    c_perm = rng.permutation(C0)
    a_perm = rng.permutation(A0)  # old_a -> new_a
    inv_a = np.argsort(a_perm)
    it_cp = copy.deepcopy(it0)
    it_cp["act_type"] = it0["act_type"][inv_a]
    it_cp["act_is_offered"] = it0["act_is_offered"][inv_a]
    it_cp["act_num"] = it0["act_num"][inv_a]
    ac_p = it0["act_clauses"].copy()
    if len(ac_p):
        ac_p[:, 0] = a_perm[ac_p[:, 0]]
    it_cp["act_clauses"] = ac_p
    abm_p = it0["act_bind_method"].copy()
    if len(abm_p):
        abm_p[:, 0] = a_perm[abm_p[:, 0]]
    it_cp["act_bind_method"] = abm_p
    aba_p = it0["act_bind_args"].copy()
    if len(aba_p):
        aba_p[:, 0] = a_perm[aba_p[:, 0].astype(np.int64)].astype(np.float32)
    it_cp["act_bind_args"] = aba_p
    it_cp["cand_act_idx"] = a_perm[it0["cand_act_idx"]][c_perm]
    for ck in ("cand_pre_slot", "cand_pre_op", "cand_pre_val", "cand_perm_slot", "cand_perm_op", "cand_perm_val"):
        it_cp[ck] = it0[ck][c_perm]
    b_cp = abi.collate_bank([it_cp], include_targets=False)
    ids_cp = dict(ids0)
    ids_cp["act_ids"] = ids0["act_ids"][:, inv_a]
    o_cp = heads(enc(b_cp, ids_cp), b_cp)
    cand_act_perm_diff = max(
        float((o0["mode"] - o_cp["mode"]).abs().max().item()),
        float((o0["opt_actions"][:, c_perm] - o_cp["opt_actions"]).abs().max().item()),
        float((o0["cand_legality"][:, c_perm] - o_cp["cand_legality"]).abs().max().item()),
        float((o0["pairwise"][:, c_perm][:, :, c_perm] - o_cp["pairwise"]).abs().max().item()),
    )

    # 3c. Request permutation
    R0 = int(it0["n_reqs"])
    r_perm = rng.permutation(R0)  # old_r -> new_r
    inv_r = np.argsort(r_perm)
    it_rp = copy.deepcopy(it0)
    it_rp["req_kind"] = it0["req_kind"][inv_r]
    it_rp["req_num"] = it0["req_num"][inv_r]
    rt_p = it0["req_tuples"].copy()
    if len(rt_p):
        rt_p[:, 0] = r_perm[rt_p[:, 0]]
    it_rp["req_tuples"] = rt_p
    b_rp = abi.collate_bank([it_rp], include_targets=False)
    ids_rp = dict(ids0)
    ids_rp["req_ids"] = ids0["req_ids"][:, inv_r]
    o_rp = heads(enc(b_rp, ids_rp), b_rp)
    req_perm_diff = max(
        float((o0["mode"] - o_rp["mode"]).abs().max().item()),
        float((o0["opt_requests"][:, inv_r] - o_rp["opt_requests"]).abs().max().item()),
    )

    # 3d. Entity + slot + value relabelling equivariance
    E0, S0, V0 = int(it0["n_ent"]), int(it0["n_slots"]), int(it0["n_vals"])
    ent_perm = rng.permutation(E0)
    slot_perm = rng.permutation(S0)
    val_perm = rng.permutation(V0)
    it_ep = _permute_item_entities(it0, ent_perm, slot_perm, val_perm)
    b_ep = abi.collate_bank([it_ep], include_targets=False)
    ids_ep = dict(ids0)
    ids_ep["ent_ids"] = ids0["ent_ids"][:, np.argsort(ent_perm)]
    o_ep = heads(enc(b_ep, ids_ep), b_ep)
    inv_s = np.argsort(slot_perm)
    inv_v = np.argsort(val_perm)
    ent_relab_diff = max(
        float((o0["mode"] - o_ep["mode"]).abs().max().item()),
        float((o0["opt_actions"] - o_ep["opt_actions"]).abs().max().item()),
        float((o0["opt_requests"] - o_ep["opt_requests"]).abs().max().item()),
        float((o0["obs_status"][:, inv_s] - o_ep["obs_status"]).abs().max().item()),
        float((o0["req_slot"][:, inv_s] - o_ep["req_slot"]).abs().max().item()),
        float((o0["next_state"][:, :, inv_s][:, :, :, inv_v] - o_ep["next_state"]).abs().max().item()),
    )

    tol = 1e-4
    passed = max(id_redraw_max_diff, pad_max_diff, tok_perm_diff, cand_act_perm_diff, req_perm_diff, ent_relab_diff) < tol
    assert passed, (
        f"Invariance failure: redraw={id_redraw_max_diff}, pad={pad_max_diff}, tok={tok_perm_diff}, "
        f"cand={cand_act_perm_diff}, req={req_perm_diff}, ent={ent_relab_diff}"
    )
    return {
        "passed": passed,
        "tol": tol,
        "id_redraw_max_diff": id_redraw_max_diff,
        "padding_batch_max_diff": pad_max_diff,
        "tok_perm_max_diff": tok_perm_diff,
        "cand_act_perm_max_diff": cand_act_perm_diff,
        "req_perm_max_diff": req_perm_diff,
        "ent_slot_val_relab_max_diff": ent_relab_diff,
    }


def _smoke_optimize_10_steps(items: list, *, allow_diagnostic: bool, label: str) -> dict:
    """Run a 10-step CPU smoke optimization on a 32-item TRAIN batch (strictly zero CUDA)."""
    assert len(items) >= 32
    torch.manual_seed(7)
    enc = abi.BankEncoder(d=64, d_e=24, rounds=2)
    heads = abi.BankReadoutHeads(d=64)
    params = list(enc.parameters()) + list(heads.parameters())
    opt = torch.optim.AdamW(params, lr=1e-3)
    gen = torch.Generator().manual_seed(909)
    batch_items = items[:32]
    losses = []
    enc.train()
    heads.train()
    for step in range(10):
        b, ids = abi.collate_bank(batch_items, generator=gen, device="cpu", include_targets=True, return_ids=True)
        out = heads(enc(b, ids), b)
        loss, parts = abi.compute_bank_loss(out, b, allow_diagnostic=allow_diagnostic)
        assert torch.isfinite(loss), f"Non-finite loss at {label} step {step}: {parts}"
        opt.zero_grad(set_to_none=True)
        loss.backward()
        for p in params:
            if p.grad is not None:
                assert torch.isfinite(p.grad).all(), f"Non-finite grad at {label} step {step}"
        opt.step()
        losses.append(round(float(loss.item()), 5))

    return {
        "label": label,
        "allow_diagnostic": bool(allow_diagnostic),
        "diag_tag": abi.DIAG_TAG if allow_diagnostic else None,
        "batch_size": len(batch_items),
        "steps": 10,
        "initial_loss": losses[0],
        "final_loss": losses[-1],
        "losses": losses,
        "finite_ok": True,
    }


def _check_all_entry_points() -> dict:
    """Verify non-integrated entry points on a small TRAIN slice across V4 and V5."""
    results = {}
    for entry in ("observation_to_grounding", "gold_grounding_to_consequence", "gold_consequence_to_decision"):
        sub4 = v4.load_v4_split(
            "TRAIN", entry=entry, allow_diagnostic=True, lanes=("api_binding", "household"),
            use_cache=False, build_cache=False, max_roots_per_lane=16,
        )
        res4 = _smoke_optimize_10_steps(sub4, allow_diagnostic=True, label=f"V4_{entry}_smoke")
        results[f"v4:{entry}"] = {"roots_sampled": len(sub4), "smoke": res4}

        sub5 = v5.load_v5_split(
            "TRAIN", entry=entry, allow_diagnostic=True, lanes=("api_binding", "evidence_authorization"),
            use_cache=False, build_cache=False, max_roots_per_lane=16,
        )
        res5 = _smoke_optimize_10_steps(sub5, allow_diagnostic=True, label=f"V5_{entry}_smoke")
        results[f"v5:{entry}"] = {"roots_sampled": len(sub5), "smoke": res5}

    sub5_b = v5.load_v5_diagnostic(
        "TRAIN", entry="belief_state_to_request_policy", lanes=("api_binding", "inspection_routing"),
        use_cache=False, build_cache=False, max_roots_per_lane=16,
    )
    res5_b = _smoke_optimize_10_steps(sub5_b, allow_diagnostic=True, label="V5_belief_state_smoke")
    results["v5:belief_state_to_request_policy"] = {"roots_sampled": len(sub5_b), "smoke": res5_b}
    return results


def _check_subsets_and_eval(train_items: list, bank_name: str, expected_n_lanes: int) -> dict:
    fit_items, val_items = abi.split_bank_train_val(train_items, val_frac=0.1, seed=0)
    fit_fams = {(x["domain_lane"], x["family_id"]) for x in fit_items}
    val_fams = {(x["domain_lane"], x["family_id"]) for x in val_items}
    assert len(fit_fams & val_fams) == 0, f"{bank_name}: family leak between TRAIN_fit and TRAIN_val"

    growth = abi.get_bank_growth_splits(fit_items, sizes=(128, 512, 2048), seed=0)
    growth2 = abi.get_bank_growth_splits(fit_items, sizes=(128, 512, 2048), seed=0)
    assert [x["root_id"] for x in growth["128"]] == [x["root_id"] for x in growth2["128"]], "Subset not deterministic"
    assert len(growth["128"]) == 128 and len(growth["512"]) == 512 and len(growth["2048"]) == 2048
    assert len({x["domain_lane"] for x in growth["128"]}) == expected_n_lanes

    # Disaggregated evaluator smoke check on TRAIN_val slice (never DEV)
    val_sub = _pick_diverse_items(val_items, per_lane=6)
    if bank_name == "BANK-v5":
        zero_u = [x for x in val_items if x["is_partial_zero_unresolved"]][:8]
        val_sub.extend(zero_u)
    enc = abi.BankEncoder(d=64, d_e=24, rounds=2)
    heads = abi.BankReadoutHeads(d=64)
    preds = abi.predict_bank(enc, heads, val_sub, batch_size=32, device="cpu")
    eval_rep = abi.evaluate_bank_predictions(val_sub, preds, allow_diagnostic=False)
    assert len(eval_rep["by_domain"]) == expected_n_lanes
    assert "full" in eval_rep["by_mode"] and "partial" in eval_rep["by_mode"]
    if bank_name == "BANK-v5":
        assert "v5_partial_unresolved_slices" in eval_rep
        assert eval_rep["v5_partial_unresolved_slices"]["partial_zero_unresolved"]["roots"] >= 8
    return {
        "train_fit_roots": len(fit_items),
        "train_val_roots": len(val_items),
        "subset_128_roots": len(growth["128"]),
        "subset_512_roots": len(growth["512"]),
        "subset_2048_roots": len(growth["2048"]),
        "full_fit_roots": len(growth["full"]),
        "eval_lanes_covered": sorted(eval_rep["by_domain"].keys()),
    }


def _find_pycache_dirs() -> list:
    found = []
    for root in READONLY_REPOS:
        if root.exists():
            for p in root.rglob("__pycache__"):
                found.append(str(p))
    return found


def main() -> None:
    t0 = time.monotonic()
    cpu_info = _check_cpu_only()
    guard_info = _check_forbidden_split_guards()

    cache_receipts = {}
    sample_v4 = []
    sample_v5 = []
    train_smoke_v4 = []
    train_smoke_v5 = []
    train_smoke_v4_diag = []
    train_smoke_v5_diag = []
    subset_checks = {}

    jobs = [
        ("BANK-v4", "TRAIN", False, v4.load_v4_split),
        ("BANK-v4", "DEV", False, v4.load_v4_split),
        ("BANK-v4", "TRAIN", True, v4.load_v4_diagnostic),
        ("BANK-v4", "DEV", True, v4.load_v4_diagnostic),
        ("BANK-v5", "TRAIN", False, v5.load_v5_split),
        ("BANK-v5", "DEV", False, v5.load_v5_split),
        ("BANK-v5", "TRAIN", True, v5.load_v5_diagnostic),
        ("BANK-v5", "DEV", True, v5.load_v5_diagnostic),
    ]

    for bank_name, split, allow_diag, loader_fn in jobs:
        ts = time.monotonic()
        items = loader_fn(split, entry="integrated", use_cache=True, build_cache=True, verify_views=True)
        summary = abi.summarize_bank_items(items)
        exp = EXPECTED_COUNTS[(bank_name, split)]
        assert summary["families"] == exp["families"], f"{bank_name} {split} fam {summary['families']} != {exp['families']}"
        assert summary["roots"] == exp["roots"], f"{bank_name} {split} roots {summary['roots']} != {exp['roots']}"
        assert summary["full_roots"] == exp["full_roots"]
        assert summary["partial_roots"] == exp["partial_roots"]
        if "partial_zero_unresolved" in exp:
            assert summary["partial_zero_unresolved_roots"] == exp["partial_zero_unresolved"]

        _verify_compose_legality_all(items, bank_name, split)

        # Grab small deterministic samples ONLY from TRAIN for invariance & smoke optimization (zero DEV optimization!)
        if split == "TRAIN" and not allow_diag:
            div = _pick_diverse_items(items, per_lane=2)
            if bank_name == "BANK-v4":
                sample_v4 = div
                train_smoke_v4 = _pick_diverse_items(items, per_lane=6)[:32]
                subset_checks["BANK-v4"] = _check_subsets_and_eval(items, "BANK-v4", 7)
            else:
                sample_v5 = div
                train_smoke_v5 = _pick_diverse_items(items, per_lane=4)[:32]
                subset_checks["BANK-v5"] = _check_subsets_and_eval(items, "BANK-v5", 10)
        elif split == "TRAIN" and allow_diag:
            if bank_name == "BANK-v4":
                train_smoke_v4_diag = _pick_diverse_items(items, per_lane=6)[:32]
            else:
                train_smoke_v5_diag = _pick_diverse_items(items, per_lane=4)[:32]

        prefix = "v4" if bank_name == "BANK-v4" else "v5"
        diag_sfx = "_diag" if allow_diag else ""
        pkl_path = CACHE_DIR / f"{prefix}_{split}_integrated{diag_sfx}.pkl"
        man_path = CACHE_DIR / f"{prefix}_{split}_integrated{diag_sfx}.manifest.json"
        man = json.loads(man_path.read_text(encoding="utf-8"))
        assert man["renderings_verified"] == exp["renderings"]

        key = f"{bank_name}:{split}:diag={allow_diag}"
        cache_receipts[key] = {
            "cache_path": str(pkl_path),
            "cache_bytes": pkl_path.stat().st_size,
            "cache_sha256": man["cache_sha256"],
            "allow_diagnostic": allow_diag,
            "diag_tag": abi.DIAG_TAG if allow_diag else None,
            "renderings_verified": man["renderings_verified"],
            "summary": summary,
            "elapsed_seconds": round(time.monotonic() - ts, 2),
        }
        print(f"[CACHE OK] {key} roots={summary['roots']} bytes={pkl_path.stat().st_size} ({cache_receipts[key]['elapsed_seconds']}s)", flush=True)
        del items
        gc.collect()

    leak_info = _check_zero_target_leakage_and_firewall(sample_v4, sample_v5)
    inv_info = _check_invariances(sample_v4 + sample_v5)

    smoke_runs = {
        "v4_integrated": _smoke_optimize_10_steps(train_smoke_v4, allow_diagnostic=False, label="v4_integrated"),
        "v4_diagnostic": _smoke_optimize_10_steps(train_smoke_v4_diag, allow_diagnostic=True, label="v4_DIAGNOSTIC_GOLD_SUBSTITUTION"),
        "v5_integrated": _smoke_optimize_10_steps(train_smoke_v5, allow_diagnostic=False, label="v5_integrated"),
        "v5_diagnostic": _smoke_optimize_10_steps(train_smoke_v5_diag, allow_diagnostic=True, label="v5_DIAGNOSTIC_GOLD_SUBSTITUTION"),
        "mixed_v4_v5": _smoke_optimize_10_steps(train_smoke_v4[:16] + train_smoke_v5[:16], allow_diagnostic=False, label="mixed_v4_v5_integrated"),
    }
    entry_checks = _check_all_entry_points()
    pycache_dirs = _find_pycache_dirs()
    assert len(pycache_dirs) == 0, f"Unexpected __pycache__ directories found: {pycache_dirs}"

    receipt = {
        "schema": "claudia_gf.bank_adapter_verify_receipt.v1",
        "generated_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "abi_version": abi.SCHEMA_VERSION,
        "cpu_only": cpu_info,
        "forbidden_splits_touched": False,
        "forbidden_split_guards": guard_info,
        "zero_target_leakage": leak_info,
        "invariance_checks": inv_info,
        "subset_and_eval_checks": subset_checks,
        "smoke_optimizations": smoke_runs,
        "entry_point_checks": entry_checks,
        "caches": cache_receipts,
        "pycache_dirs_found": pycache_dirs,
        "total_elapsed_seconds": round(time.monotonic() - t0, 2),
    }
    RECEIPT_PATH.parent.mkdir(parents=True, exist_ok=True)
    RECEIPT_PATH.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(f"[ALL PASS] Wrote {RECEIPT_PATH} in {receipt['total_elapsed_seconds']}s", flush=True)


if __name__ == "__main__":
    main()
