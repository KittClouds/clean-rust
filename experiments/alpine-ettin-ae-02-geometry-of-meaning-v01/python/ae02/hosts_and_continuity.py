"""AE-02E Nonlinear Memory Hosts (`H0..H6`) & AE-02F Genuine Adaptive Continuity + d-Necessity + Capsules.

Workstreams:
1. AE-02E: Compares nonlinear memory architectures (`H0_GRU`, `H1_CMM`, `H2_FPI`, `H3_SEAM`,
   `H4_PLASTIC_CTM`, `H5_EXACT_CONSTRUCTIVE`, `H6_RECURLOOP_ASYM`) across 3 paired seeds over the
   equivariant correspondence interface (`EquivariantEdgeOrgan` `edge_feat`) + controls
   (`ADAPTIVE`, `GUARDED`, `FIXED`, `ZERO`, `BASE`).
2. AE-02F:
   - True sequential life cycle: `Phase A -> Phase B -> Extract AE_CAPSULE_V2 (core, e, d) ->
     Fresh Cold Subprocess Restore (CR0, CR1, CR2, CR3) -> Phase C -> eval(A, B, C, A o B, B o C)`.
   - `EX0..EX8` Horizon sweep `H in {0, 1, 2, 4, 8, 16, 32}` & Distractor sweep `D in {0, 1, 2, 4, 8}`.
   - Constructed `d`-necessity assay (`Q(e_A, x) == Q(e_B, x)` while `d_A != d_B`) verifying whether
     `CR1` (strips `d`) vs `CR3` (preserves Three-Clock `core+e+d`) behaves identically vs discriminatively!
   - `AE_CAPSULE_V1` & `AE_CAPSULE_V2` binary serialization + compiled Rust `ae02_cli verify-capsule`
     roundtrips & fail-closed negative tamper tests.
"""

from __future__ import annotations

import hashlib
import hmac as hmac_lib
import json
import os
import random
import statistics
import struct
import subprocess
import sys
import time
from collections import defaultdict
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from .common import AE02_CKPT_DIR, AE02_OPEN_POP_DIR, AE02_ROOT, load_jsonl
from .encoding import AE02Vocabulary, MAX_CONTAINERS, MAX_LOCAL_VERBS, N_SYM_CLASSES, _encode_obs, collate_ae02_batch
from .equivariant_organ import EquivariantEdgeOrgan
from .functional_factorial import execute_ast_batch
from .organs import ExactCoordinateExecutor
from .train_and_eval import SEEDS_3, compute_organ_loss

AE02_CLI = AE02_ROOT / "target" / "release" / "ae02_cli.exe"
CAP_KEY = b"ae01-research-hold-dev-hmac-v001"
V2_DOMAIN_TAG = b"AECAPV02-PAYLOAD-V1\x00"


# ==============================================================================
# AE-02E Nonlinear Memory Host Wrapper over Equivariant Correspondence Interface
# ==============================================================================
class NonlinearHostOrgan(nn.Module):
    """Adapts `EquivariantEdgeOrgan` support features (`[B, S, 4, 5, D_e]`) into
    nonlinear state hosts `H0_GRU`, `H1_CMM`, `H2_FPI`, `H3_SEAM`, `H4_PLASTIC_CTM`,
    `H5_EXACT_CONSTRUCTIVE`, `H6_RECURLOOP_ASYM`, tracking explicit Three-Clock `(core, e, d)`.
    """

    def __init__(
        self,
        host_id: str,
        *,
        edge_dim: int = 24,
        regime: str = "DEV",  # DEV | ADAPTIVE | GUARDED | FIXED | ZERO | BASE
    ) -> None:
        super().__init__()
        self.organ_id = "C7_EQUIV_EDGE"  # compatible with execute_ast_batch
        self.host_id = host_id
        self.regime = regime
        self.d = edge_dim
        self.flat_edge_dim = 4 * 5 * edge_dim  # 480
        self.executor_mode = "FX1"
        self.key_mode = "episode_local"

        self.corresp = EquivariantEdgeOrgan(edge_dim=edge_dim, executor_mode="FX1", key_mode="episode_local")
        # Fixed orthonormal verb key table K [V, K]
        q_mat, _ = torch.linalg.qr(torch.randn(MAX_LOCAL_VERBS, MAX_LOCAL_VERBS, generator=torch.Generator().manual_seed(2026)))
        self.register_buffer("ortho_keys", q_mat)

        if host_id == "H0_GRU":
            self.gru_cell = nn.GRUCell(edge_dim, edge_dim)
        elif host_id in ("H1_CMM", "H2_FPI", "H3_SEAM", "H4_PLASTIC_CTM", "H6_RECURLOOP_ASYM"):
            self.eta_gate = nn.Sequential(nn.Linear(edge_dim, 1), nn.Sigmoid())
            self.decay_gate = nn.Sequential(nn.Linear(edge_dim, 1), nn.Sigmoid())
            if host_id == "H4_PLASTIC_CTM":
                self.sync_proj = nn.Sequential(nn.Linear(edge_dim, edge_dim), nn.Tanh())
            elif host_id == "H6_RECURLOOP_ASYM":
                self.slow_gate = nn.Sequential(nn.Linear(edge_dim + 3, 1), nn.Sigmoid())
            if regime == "FIXED":
                self.fixed_e = nn.Parameter(torch.randn(1, MAX_LOCAL_VERBS, 4, 5, edge_dim) * 0.05)

    @property
    def coord_head(self):
        return self.corresp.edge_head

    def init_three_clock_state(self, B: int, device: torch.device | str) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Return `(e_fast [B, V, 4, 5, D_e], e_slow [B, V, 4, 5, D_e], d_clock [B, V, 3])`."""
        e_fast = torch.zeros((B, MAX_LOCAL_VERBS, 4, 5, self.d), device=device)
        e_slow = torch.zeros((B, MAX_LOCAL_VERBS, 4, 5, self.d), device=device)
        d_clock = torch.zeros((B, MAX_LOCAL_VERBS, 3), device=device)
        return e_fast, e_slow, d_clock

    def step_experience(
        self,
        batch: Mapping[str, Any],
        *,
        init_state: Optional[Tuple[torch.Tensor, torch.Tensor, torch.Tensor]] = None,
        trust_gated_plasticity: bool = False,
    ) -> Dict[str, Any]:
        edge_feat, lawful, va_out = self.corresp.encode_support_edges(batch)  # [B, S, 4, 5, D_e]
        B, S, _, _, D = edge_feat.shape
        dev = edge_feat.device
        sup_v = batch["support_verb_idx"]
        sup_auth = batch["support_authority_id"]

        if init_state is None:
            e_fast, e_slow, d_clock = self.init_three_clock_state(B, dev)
        else:
            e_fast, e_slow, d_clock = [x.clone() for x in init_state]

        if self.regime == "ZERO":
            return {"bank": e_fast, "e_fast": e_fast, "e_slow": e_slow, "d_clock": d_clock, "feas": None}
        if self.regime == "FIXED":
            fb = self.fixed_e.expand(B, MAX_LOCAL_VERBS, 4, 5, D)
            return {"bank": fb, "e_fast": fb, "e_slow": fb, "d_clock": d_clock, "feas": None}

        if self.host_id == "H5_EXACT_CONSTRUCTIVE":
            # Exact version space over (4, 5)
            in_g, va = self.corresp._gather(batch["support_initial_obs"].reshape(B * S, -1), batch["support_args"].reshape(B * S, 4))
            fn_g, _ = self.corresp._gather(batch["support_final_obs"].reshape(B * S, -1), batch["support_args"].reshape(B * S, 4))
            in_g, fn_g, va = in_g.view(B, S, 4), fn_g.view(B, S, 4), va.view(B, S, 4)
            compat = torch.zeros((B, S, 4, 5), device=dev, dtype=torch.bool)
            compat[:, :, :, 0] = (fn_g == 1) & va
            compat[:, :, :, 1:5] = va.unsqueeze(2) & ((in_g.unsqueeze(2) == 0) | (in_g.unsqueeze(2) == fn_g.unsqueeze(3)))
            active = (lawful.view(B, S, 1) > 0.5) & va & (fn_g != 0)
            sc = torch.where(active.unsqueeze(-1), compat, torch.ones_like(compat))
            v_oh = F.one_hot(sup_v.clamp(0, MAX_LOCAL_VERBS - 1), num_classes=MAX_LOCAL_VERBS).bool() & (sup_v >= 0).unsqueeze(-1) & (lawful > 0.5).unsqueeze(-1)
            feas = torch.where(v_oh.unsqueeze(-1).unsqueeze(-1), sc.unsqueeze(2), torch.ones((B, S, MAX_LOCAL_VERBS, 4, 5), device=dev, dtype=torch.bool)).all(dim=1)
            return {"bank": e_fast, "e_fast": e_fast, "e_slow": e_slow, "d_clock": d_clock, "feas": feas}

        # Sequential step-by-step stateful accumulation across s = 0..S-1
        b_idx = torch.arange(B, device=dev)
        for s in range(S):
            m = ((lawful[:, s] > 0.5) & (sup_v[:, s] >= 0))
            if not bool(m.any()):
                continue
            vs = sup_v[:, s].clamp(0, MAX_LOCAL_VERBS - 1)
            obs_e = edge_feat[:, s]  # [B, 4, 5, D]
            cur_f = e_fast[b_idx, vs]  # [B, 4, 5, D]
            cur_s = e_slow[b_idx, vs]
            cur_d = d_clock[b_idx, vs]  # [B, 3]: [n_confirm, trust, ema_err]

            err = obs_e - cur_f
            err_norm = err.norm(dim=-1).mean(dim=(1, 2))  # [B]
            is_lawful_clean = (sup_auth[:, s] == 0).float()

            if self.host_id == "H0_GRU":
                nxt_f = self.gru_cell(obs_e.reshape(B * 20, D), cur_f.reshape(B * 20, D)).view(B, 4, 5, D)
                nxt_s = nxt_f
            elif self.host_id == "H1_CMM":
                nxt_f = torch.tanh(cur_f + obs_e)
                nxt_s = nxt_f
            elif self.host_id in ("H2_FPI", "H3_SEAM", "H4_PLASTIC_CTM", "H6_RECURLOOP_ASYM"):
                eta = self.eta_gate(obs_e.mean(dim=(1, 2))).view(B, 1, 1, 1)
                if trust_gated_plasticity:
                    # Developmental clock `trust = d[:, 1]` gates resilience against single post-consolidation shock!
                    trust = cur_d[:, 1].view(B, 1, 1, 1).clamp(0.0, 1.0)
                    eta = eta * (1.0 - 0.85 * trust)
                lam = (self.decay_gate(cur_f.mean(dim=(1, 2))).view(B, 1, 1, 1) * 0.05) if self.host_id in ("H3_SEAM", "H4_PLASTIC_CTM") else 0.0
                nxt_f = (1.0 - lam) * cur_f + eta * err
                if self.regime == "GUARDED" or self.host_id in ("H3_SEAM", "H6_RECURLOOP_ASYM"):
                    # Norm-bounded plasticity safeguard against explosion across horizon
                    norms = nxt_f.norm(dim=-1, keepdim=True).clamp(min=1.0)
                    nxt_f = nxt_f / (norms / 3.0).clamp(min=1.0)
                if self.host_id == "H4_PLASTIC_CTM":
                    nxt_s = 0.5 * cur_s + 0.5 * self.sync_proj(nxt_f)
                elif self.host_id == "H6_RECURLOOP_ASYM":
                    sg = self.slow_gate(torch.cat([obs_e.mean(dim=(1, 2)), cur_d], dim=-1)).view(B, 1, 1, 1)
                    nxt_s = (1.0 - sg) * cur_s + sg * nxt_f
                else:
                    nxt_s = 0.5 * cur_s + 0.5 * nxt_f
            else:
                raise ValueError(self.host_id)

            # Update developmental clock d = [n_confirm, trust, ema_err]
            n_conf_new = cur_d[:, 0] + is_lawful_clean
            trust_new = (cur_d[:, 1] + 0.25 * is_lawful_clean * (1.0 - cur_d[:, 1])).clamp(0.0, 1.0)
            ema_new = 0.7 * cur_d[:, 2] + 0.3 * err_norm
            nxt_d = torch.stack([n_conf_new, trust_new, ema_new], dim=-1)

            mf = m.float().view(B, 1, 1, 1)
            md = m.float().view(B, 1)
            e_fast[b_idx, vs] = mf * nxt_f + (1.0 - mf) * cur_f
            e_slow[b_idx, vs] = mf * nxt_s + (1.0 - mf) * cur_s
            d_clock[b_idx, vs] = md * nxt_d + (1.0 - md) * cur_d

        read_bank = 0.5 * (e_fast + e_slow) if self.host_id in ("H4_PLASTIC_CTM", "H6_RECURLOOP_ASYM") else e_fast
        return {"bank": read_bank, "e_fast": e_fast, "e_slow": e_slow, "d_clock": d_clock, "feas": None}

    def acquire_representation(self, batch: Mapping[str, Any]) -> Tuple[torch.Tensor, Dict[str, Any]]:
        st = self.step_experience(batch)
        return st["bank"], st

    def retrieve_for_verb(
        self,
        mem_aux: Mapping[str, Any],
        verb_idx: torch.Tensor,
        *,
        unkeyed_ablation: bool = False,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        B = verb_idx.shape[0]
        if self.host_id == "H5_EXACT_CONSTRUCTIVE" and mem_aux.get("feas") is not None:
            safe = verb_idx.clamp(0, MAX_LOCAL_VERBS - 1)
            feas_v = mem_aux["feas"][torch.arange(B, device=verb_idx.device), safe].float()
            s = feas_v.sum(dim=-1, keepdim=True)
            probs = torch.where(s > 0.0, feas_v / s.clamp(min=1.0), torch.full_like(feas_v, 0.2))
            dummy = torch.zeros((B, self.flat_edge_dim), device=verb_idx.device)
            return dummy, torch.log(probs.clamp(min=1e-7))

        bank = mem_aux["bank"]
        if unkeyed_ablation:
            e_ret = bank.mean(dim=1)
        else:
            safe = verb_idx.clamp(0, MAX_LOCAL_VERBS - 1)
            has = (verb_idx >= 0).float().view(B, 1, 1, 1)
            e_ret = bank[torch.arange(B, device=bank.device), safe] * has
        local_logits = self.corresp.edge_head(e_ret).squeeze(-1)
        return e_ret.reshape(B, -1), local_logits

    def forward(self, batch: Mapping[str, Any], *, override_mem_aux: Optional[Mapping[str, Any]] = None) -> Dict[str, Any]:
        _, mem_aux_local = self.acquire_representation(batch)
        mem_aux = override_mem_aux if override_mem_aux is not None else mem_aux_local
        B = batch["query_initial_obs"].shape[0]

        flat1, local_logits1 = self.retrieve_for_verb(mem_aux, batch["query_verb_idx"])
        local_probs1 = torch.softmax(local_logits1, dim=-1)
        M_global = self.corresp.exact_exec.local_probs_to_global_matrix(local_probs1, batch["query_args"], n_containers=MAX_CONTAINERS)

        has_c2 = batch["query_n_clauses"] >= 2
        if bool(has_c2.any()):
            _, local_logits2 = self.retrieve_for_verb(mem_aux, batch["query_verb2_idx"])
            local_probs2 = torch.softmax(local_logits2, dim=-1)
            M2 = self.corresp.exact_exec.local_probs_to_global_matrix(local_probs2, batch["query_args2"], n_containers=MAX_CONTAINERS)
            M_comp = self.corresp.exact_exec.compose_global_matrices(M_global, M2)
            M_global = torch.where(has_c2.view(B, 1, 1), M_comp, M_global)

        c_mask = batch["query_container_mask"]
        w_logits = self.corresp.exact_exec.execute_global_matrix(M_global, batch["query_initial_obs"]) * c_mask.unsqueeze(-1)
        rel_h_emb = self.corresp.obs_emb_q(torch.gather(batch["query_initial_obs"], 1, batch["query_rel_handle"].unsqueeze(-1)).squeeze(-1))
        rel_logits = self.corresp.rel_head(torch.cat([w_logits.reshape(B, -1), rel_h_emb], dim=-1))
        abstain_logit = self.corresp.abstain_head(torch.cat([local_probs1.reshape(B, -1), rel_h_emb], dim=-1))

        return {
            "world_logits": w_logits,
            "rel_logits": rel_logits,
            "abstain_logit": abstain_logit,
            "local_coord_logits": local_logits1,
            "local_coord_probs": local_probs1,
            "global_transition_matrix": M_global,
            "retrieved_vec": flat1,
            "mem_aux": mem_aux_local,
        }


# ==============================================================================
# AE-02E Run H0..H6 Nonlinear Memory Hosts across 3 paired seeds + Controls
# ==============================================================================
def run_nonlinear_hosts() -> Dict[str, Any]:
    vocab = AE02Vocabulary()
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    train_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_train.jsonl")
    sel_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_select.jsonl")
    stress_eps = load_jsonl(AE02_OPEN_POP_DIR / "ae02_stress.jsonl")

    sel_l0 = [e for e in sel_eps if e["level"] == "L0"]
    sel_l1 = [e for e in sel_eps if e["level"] == "L1"]
    sel_l2 = [e for e in sel_eps if e["level"] == "L2" and all(s["source_authority"] == "LAWFUL_OBSERVED" for s in e["support_events"])]
    str_d5 = [e for e in stress_eps if e.get("stratum") == "stress_depth5_8"]

    train_b = collate_ae02_batch(train_eps, vocab=vocab, lexical_mode="episode_local", include_targets=True, device=dev)
    b_l0 = collate_ae02_batch(sel_l0, vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
    b_l1 = collate_ae02_batch(sel_l1, vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
    b_l2 = collate_ae02_batch(sel_l2, vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
    b_d5 = collate_ae02_batch(str_d5, vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)

    roster = [
        ("H0_GRU", "DEV", SEEDS_3),
        ("H0_GRU", "ZERO", (20261207,)),
        ("H1_CMM", "DEV", SEEDS_3),
        ("H2_FPI", "ADAPTIVE", SEEDS_3),
        ("H2_FPI", "FIXED", (20261207,)),
        ("H2_FPI", "ZERO", (20261207,)),
        ("H3_SEAM", "GUARDED", SEEDS_3),
        ("H3_SEAM", "ADAPTIVE", (20261207,)),
        ("H3_SEAM", "FIXED", (20261207,)),
        ("H3_SEAM", "ZERO", (20261207,)),
        ("H4_PLASTIC_CTM", "GUARDED", SEEDS_3),
        ("H4_PLASTIC_CTM", "FIXED", (20261207,)),
        ("H4_PLASTIC_CTM", "ZERO", (20261207,)),
        ("H5_EXACT_CONSTRUCTIVE", "DEV", (20261207,)),
        ("H6_RECURLOOP_ASYM", "GUARDED", SEEDS_3),
    ]

    rows = []
    grouped = defaultdict(list)
    N = len(train_eps)

    for host_id, regime, seeds in roster:
        for seed in seeds:
            random.seed(seed)
            np.random.seed(seed)
            torch.manual_seed(seed)
            if torch.cuda.is_available():
                torch.cuda.manual_seed_all(seed)

            model = NonlinearHostOrgan(host_id, edge_dim=24, regime=regime).to(dev)
            trainable = [p for p in model.parameters() if p.requires_grad]
            n_params = sum(p.numel() for p in trainable)
            wall_s = 0.0
            if trainable and host_id != "H5_EXACT_CONSTRUCTIVE" and regime != "ZERO":
                opt = torch.optim.AdamW(trainable, lr=3e-3, weight_decay=1e-2)
                sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=20)
                t0 = time.perf_counter()
                model.train()
                for _ in range(20):
                    perm = torch.randperm(N, device=dev)
                    for st in range(0, N, 256):
                        idx = perm[st : st + 256]
                        sub = {k: (v.index_select(0, idx) if isinstance(v, torch.Tensor) else [v[i] for i in idx.tolist()]) for k, v in train_b.items()}
                        opt.zero_grad(set_to_none=True)
                        preds = model(sub)
                        loss = compute_organ_loss(preds, sub, use_coord_loss=True)
                        loss.backward()
                        torch.nn.utils.clip_grad_norm_(trainable, 1.0)
                        opt.step()
                    sched.step()
                wall_s = time.perf_counter() - t0

            model.eval()
            ckpt = AE02_CKPT_DIR / f"{host_id}__{regime}__s{seed}.pt"
            torch.save(model.state_dict(), ckpt)

            r_l0 = execute_ast_batch(model, sel_l0, vocab=vocab, device=dev, factorial_mode="FX1", precollated_batch=b_l0)
            r_l1 = execute_ast_batch(model, sel_l1, vocab=vocab, device=dev, factorial_mode="FX1", precollated_batch=b_l1)
            r_l2 = execute_ast_batch(model, sel_l2, vocab=vocab, device=dev, factorial_mode="FX1", precollated_batch=b_l2)
            r_d5 = execute_ast_batch(model, str_d5, vocab=vocab, device=dev, factorial_mode="FX1", precollated_batch=b_d5)
            row = {
                "host_id": host_id,
                "regime": regime,
                "seed": seed,
                "n_params": n_params,
                "train_wall_s": round(wall_s, 3),
                "select_l0_acc": r_l0["acc"],
                "select_l1_acc": r_l1["acc"],
                "select_l2_acc": r_l2["acc"],
                "stress_depth5_8_acc": r_d5["acc"],
            }
            rows.append(row)
            grouped[f"{host_id}__{regime}"].append(row)
            print(
                f"HOST {host_id:22s} ({regime:8s}) s{seed}: "
                f"L0={r_l0['acc']:.4f} | L1={r_l1['acc']:.4f} | L2={r_l2['acc']:.4f} | D5={r_d5['acc']:.4f}"
            )

    summary = []
    for k, grp in grouped.items():
        summary.append({
            "host_regime": k,
            "n_seeds": len(grp),
            "mean_l0": round(statistics.mean(x["select_l0_acc"] for x in grp), 4),
            "mean_l1": round(statistics.mean(x["select_l1_acc"] for x in grp), 4),
            "mean_l2": round(statistics.mean(x["select_l2_acc"] for x in grp), 4),
            "mean_d5_8": round(statistics.mean(x["stress_depth5_8_acc"] for x in grp), 4),
        })

    (AE02_ROOT / "manifests" / "NONLINEAR-HOSTS-RAW-OBSERVATIONS.json").write_text(
        json.dumps({"schema": "ae02.nonlinear_hosts/1", "rows": rows, "summary": summary}, indent=2), encoding="utf-8"
    )
    return {"rows": rows, "summary": summary}


# ==============================================================================
# AE-02F Binary Capsule Codec (Python exact encoder matching Rust capsule_v2.rs)
# ==============================================================================
def serialize_capsule_python(
    format_version: int,
    header: Mapping[str, Any],
    execution: Mapping[str, Any],
    development: Mapping[str, Any],
    authority: Mapping[str, Any],
    hmac_key: bytes = CAP_KEY,
) -> bytes:
    magic = b"AECAPV01" if format_version == 1 else b"AECAPV02"
    strs = [
        str(header["capability_id"]).encode("utf-8"),
        str(header["parent_gen"]).encode("utf-8"),
        str(header["schema_id"]).encode("utf-8"),
        str(header["exec_op"]).encode("utf-8"),
        str(header["upd_op"]).encode("utf-8"),
        str(header["manifest_id"]).encode("utf-8"),
    ]
    exec_b = json.dumps(execution, separators=(",", ":")).encode("utf-8")
    dev_b = json.dumps(development, separators=(",", ":")).encode("utf-8")
    auth_b = json.dumps(authority, separators=(",", ":")).encode("utf-8")

    buf = bytearray()
    buf.extend(magic)
    buf.extend(struct.pack("<I", format_version))
    for s in strs:
        buf.extend(struct.pack("<I", len(s)))
    buf.extend(struct.pack("<I", int(header.get("verification_scope", 0))))
    buf.extend(struct.pack("<QQQQ", len(exec_b), len(dev_b), len(auth_b), 0))
    buf.extend(b"\x00" * 48)
    for s in strs:
        buf.extend(s)
    buf.extend(exec_b)
    buf.extend(dev_b)
    buf.extend(auth_b)

    sha = hashlib.sha256(buf).digest()
    mac = hmac_lib.new(hmac_key, digestmod=hashlib.sha256)
    if format_version == 1:
        mac.update(sha)
    else:
        mac.update(V2_DOMAIN_TAG)
        mac.update(sha)
        mac.update(struct.pack("<Q", len(buf)))
    tag = mac.digest()
    buf.extend(sha)
    buf.extend(tag)
    return bytes(buf)


def run_capsule_roundtrip_and_tamper_tests(cap_dir: Path) -> Dict[str, Any]:
    cap_dir.mkdir(parents=True, exist_ok=True)
    hdr = {
        "capability_id": "ae02_h3_seam_three_clock_v1",
        "parent_gen": "ae02_train_v1",
        "schema_id": "alpine_ettin.ae02.capsule/1",
        "exec_op": "exact_sourcemap_coord_exec",
        "upd_op": "seam_trust_gated_plastic",
        "manifest_id": "AE02-CONTINUITY-V1",
        "verification_scope": 0,
    }
    auth = {
        "evidence_manifest_identity": "AE02-CONTINUITY-V1",
        "permitted_operation_contract": "PROPOSED_DEVELOPMENTAL_CONTINUITY_ONLY",
        "expected_parent_gen": "ae02_train_v1",
        "generation_authority": "PROPOSED_RESEARCH_HOLD",
        "state_only_verified": True,
    }
    exe_sec = {"skills_acquired": ["A0_SWAP_01", "A1_COPY_01", "B0_MOVE_10", "B1_CLEAR_1"], "e_fast_norm": 2.41}
    dev_sec = {"n_confirm": [4, 4, 3, 3, 0, 0, 0, 0], "trust": [0.92, 0.92, 0.85, 0.85, 0.0, 0.0, 0.0, 0.0]}

    checks = []
    for ver in (1, 2):
        raw = serialize_capsule_python(ver, hdr, exe_sec, dev_sec, auth)
        p = cap_dir / f"capsule_v{ver}_valid.bin"
        p.write_bytes(raw)
        res = subprocess.run(
            [str(AE02_CLI), "verify-capsule", "--capsule", str(p), "--parent-gen", "ae02_train_v1", "--schema-id", "alpine_ettin.ae02.capsule/1"],
            capture_output=True,
            text=True,
        )
        checks.append({
            "case": f"roundtrip_v{ver}_valid",
            "expected_ok": True,
            "actual_ok": res.returncode == 0,
            "stdout": res.stdout.strip(),
        })

    # Tamper & Cross-version Fail-Closed Checks
    raw_v2 = bytearray(serialize_capsule_python(2, hdr, exe_sec, dev_sec, auth))
    tamper_cases = []
    # 1. Flip 1 payload byte -> SHA256 mismatch
    t1 = bytearray(raw_v2)
    t1[140] ^= 0x01
    tamper_cases.append(("tamper_payload_byte_fail_closed", bytes(t1), "ae02_train_v1", "alpine_ettin.ae02.capsule/1"))
    # 2. Flip 1 HMAC byte -> HMAC mismatch
    t2 = bytearray(raw_v2)
    t2[-1] ^= 0xFF
    tamper_cases.append(("tamper_hmac_tag_fail_closed", bytes(t2), "ae02_train_v1", "alpine_ettin.ae02.capsule/1"))
    # 3. Wrong parent_gen mismatch
    tamper_cases.append(("wrong_parent_gen_fail_closed", bytes(raw_v2), "ae99_wrong_parent", "alpine_ettin.ae02.capsule/1"))
    # 4. Wrong schema_id mismatch
    tamper_cases.append(("wrong_schema_id_fail_closed", bytes(raw_v2), "ae02_train_v1", "wrong.schema/99"))
    # 5. Truncated capsule
    tamper_cases.append(("truncated_capsule_fail_closed", bytes(raw_v2[:100]), "ae02_train_v1", "alpine_ettin.ae02.capsule/1"))
    # 6. Cross-version downgrade attack (rewrite magic V2 -> V1 and ver=1 keeping V2 HMAC tag -> rejected!)
    t6 = bytearray(raw_v2)
    t6[0:8] = b"AECAPV01"
    t6[8:12] = struct.pack("<I", 1)
    tamper_cases.append(("cross_version_downgrade_fail_closed", bytes(t6), "ae02_train_v1", "alpine_ettin.ae02.capsule/1"))

    for cname, bdata, pgen, sid in tamper_cases:
        tp = cap_dir / f"{cname}.bin"
        tp.write_bytes(bdata)
        res = subprocess.run(
            [str(AE02_CLI), "verify-capsule", "--capsule", str(tp), "--parent-gen", pgen, "--schema-id", sid],
            capture_output=True,
            text=True,
        )
        checks.append({
            "case": cname,
            "expected_ok": False,
            "actual_ok": res.returncode == 0,
            "stderr": res.stderr.strip(),
            "passed": res.returncode != 0,
        })

    all_ok = all(
        (c["actual_ok"] == c["expected_ok"]) for c in checks
    )
    rep = {"schema": "ae02.capsule_roundtrip_tamper/1", "all_passed": all_ok, "checks": checks}
    (AE02_ROOT / "manifests" / "CAPSULE-ROUNDTRIP-AND-TAMPER-RECEIPT.json").write_text(json.dumps(rep, indent=2), encoding="utf-8")
    return rep


# ==============================================================================
# AE-02F Cold Subprocess Continuity + EX0..EX8 + Discriminating d-Necessity Assay
# ==============================================================================
def _make_synthetic_ep(
    ep_id: str,
    sup_pairs: Sequence[Tuple[int, str, Sequence[int], Sequence[int], str]],  # (local_verb_idx_in_prompt, args, init, fin, auth)
    q_verb: str,
    q_args: Sequence[int],
    q_init: Sequence[int],
    expected: Sequence[int],
    *,
    extra_verbs: Sequence[str] = (),
) -> Dict[str, Any]:
    cnames = ["Alder", "Bramble", "Cedar", "Dusk"]
    cmeta = [{"handle": i, "surface": cnames[i], "role_tag": "primary"} for i in range(4)]
    all_v = sorted(set([q_verb] + [s[1] for s in sup_pairs] + list(extra_verbs)))

    def fmt(v: str, args: Sequence[int]) -> str:
        if len(args) == 1:
            return f"{v.title()} {cnames[args[0]]}."
        return f"{v.title()} {cnames[args[0]]} into {cnames[args[1]]}."

    sups = []
    for idx, (_, sv, sa, si, sf, auth) in enumerate(sup_pairs):
        sups.append({
            "event_id": f"{ep_id}:s{idx}",
            "seq_idx": idx,
            "source_authority": auth,
            "correlation_key": f"ck_{idx}",
            "prompt_text": fmt(sv, sa),
            "initial_obs": list(si),
            "final_obs": list(sf),
            "parsed_hint_d1_spans": [],
            "parsed_hint_d2_handles": [],
            "parsed_hint_d3_ast": {"clauses": [{"condition": {"kind": "always"}, "action": {"verb": sv, "args": list(sa), "negated": False}, "otherwise": None}]},
        })
    return {
        "episode_id": ep_id,
        "split": "DEV_CONTINUITY",
        "level": "L0",
        "stratum": "continuity_assay",
        "pair_group_id": None,
        "pair_role": None,
        "seed_origin": 20261207,
        "n_containers": 4,
        "eps_noise": 0.1,
        "containers_meta": cmeta,
        "nonce_verbs": all_v,
        "support_events": sups,
        "query": {
            "query_id": f"{ep_id}:q0",
            "query_kind": "EXECUTION",
            "prompt_text": fmt(q_verb, q_args),
            "initial_obs": list(q_init),
            "target_relation": None,
            "parsed_hint_d1_spans": [],
            "parsed_hint_d2_handles": [],
            "parsed_hint_d3_ast": {"clauses": [{"condition": {"kind": "always"}, "action": {"verb": q_verb, "args": list(q_args), "negated": False}, "otherwise": None}]},
        },
        "evaluator_only": {"expected_world_states": [list(expected)]},
    }


def _eval_skill_from_state(
    model: NonlinearHostOrgan,
    state: Tuple[torch.Tensor, torch.Tensor, torch.Tensor],
    vocab: AE02Vocabulary,
    all_verbs: Sequence[str],
    q_clauses: Sequence[Tuple[str, Sequence[int]]],  # 1 or 2 clauses!
    q_init: Sequence[int],
    expected: Sequence[int],
    device: str,
) -> bool:
    dummy_ep = _make_synthetic_ep(
        "probe",
        [],
        q_clauses[0][0],
        q_clauses[0][1],
        q_init,
        expected,
        extra_verbs=all_verbs,
    )
    if len(q_clauses) == 2:
        dummy_ep["query"]["parsed_hint_d3_ast"]["clauses"].append({
            "condition": {"kind": "always"},
            "action": {"verb": q_clauses[1][0], "args": list(q_clauses[1][1]), "negated": False},
            "otherwise": None,
        })
    e_fast, e_slow, d_clock = state
    read_bank = 0.5 * (e_fast + e_slow) if model.host_id in ("H4_PLASTIC_CTM", "H6_RECURLOOP_ASYM") else e_fast
    mem_aux = {"bank": read_bank, "e_fast": e_fast, "e_slow": e_slow, "d_clock": d_clock, "feas": None}
    res = execute_ast_batch(model, [dummy_ep], vocab=vocab, device=device, factorial_mode="FX1", override_mem_aux=mem_aux)
    return res["hits"] == 1


def run_cold_continuity_and_d_necessity() -> Dict[str, Any]:
    vocab = AE02Vocabulary()
    dev = "cuda" if torch.cuda.is_available() else "cpu"
    cap_dir = AE02_CKPT_DIR / "capsules"
    cap_rep = run_capsule_roundtrip_and_tamper_tests(cap_dir)

    # Use H3_SEAM (GUARDED) and H6_RECURLOOP_ASYM (GUARDED) trained checkpoints
    ckpt_h3 = AE02_CKPT_DIR / "H3_SEAM__GUARDED__s20261207.pt"
    model_ref = NonlinearHostOrgan("H3_SEAM", edge_dim=24, regime="GUARDED").to(dev)
    model_ref.load_state_dict(torch.load(ckpt_h3, map_location=dev))
    model_ref.eval()

    # Skill catalog (strictly orthogonal nonce verbs -> local slots V0..V5):
    # A: av0=SWAP(0,1), av1=COPY(0,1)
    # B: bv0=MOVE(1,0), bv1=CLEAR(0)
    # C: cv0=COPY(1,0), cv1=SWAP(1,2) -> plus distractors D
    verbs_6 = ["av0_glim", "av1_vorn", "bv0_plix", "bv1_zelt", "cv0_kraf", "cv1_morn"]

    def make_sup(vname: str, args: Sequence[int], init: Sequence[int], fin: Sequence[int], auth: str = "LAWFUL_OBSERVED") -> Tuple:
        return (0, vname, args, init, fin, auth)

    # Phase A & B experience batches
    ep_A = _make_synthetic_ep(
        "phaseA",
        [
            make_sup("av0_glim", [0, 1], [1, 2, 3, 4], [2, 1, 3, 4]),
            make_sup("av0_glim", [0, 1], [5, 0, 2, 1], [0, 5, 2, 1]),
            make_sup("av1_vorn", [0, 1], [1, 2, 3, 4], [1, 1, 3, 4]),
            make_sup("av1_vorn", [0, 1], [4, 6, 2, 5], [4, 4, 2, 5]),
        ],
        "av0_glim", [0, 1], [1, 2, 3, 4], [2, 1, 3, 4], extra_verbs=verbs_6,
    )
    ep_B = _make_synthetic_ep(
        "phaseB",
        [
            make_sup("bv0_plix", [0, 1], [1, 2, 3, 4], [2, 0, 3, 4]),  # MOVE(1->0)
            make_sup("bv0_plix", [0, 1], [5, 6, 1, 2], [6, 0, 1, 2]),
            make_sup("bv1_zelt", [0], [3, 4, 5, 6], [0, 4, 5, 6]),     # CLEAR(0)
            make_sup("bv1_zelt", [0], [2, 1, 4, 3], [0, 1, 4, 3]),
        ],
        "bv0_plix", [0, 1], [1, 2, 3, 4], [2, 0, 3, 4], extra_verbs=verbs_6,
    )
    ep_C = _make_synthetic_ep(
        "phaseC",
        [
            make_sup("cv0_kraf", [0, 1], [1, 2, 3, 4], [2, 2, 3, 4]),  # COPY(1->0)
            make_sup("cv0_kraf", [0, 1], [5, 3, 1, 2], [3, 3, 1, 2]),
            make_sup("cv1_morn", [0, 1], [1, 2, 3, 4], [2, 1, 3, 4]),
            make_sup("cv1_morn", [0, 1], [6, 1, 5, 2], [1, 6, 5, 2]),
        ],
        "cv0_kraf", [0, 1], [1, 2, 3, 4], [2, 2, 3, 4], extra_verbs=verbs_6,
    )

    with torch.no_grad():
        bA = collate_ae02_batch([ep_A], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
        st_A = model_ref.step_experience(bA)
        bB = collate_ae02_batch([ep_B], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
        st_AB = model_ref.step_experience(bB, init_state=(st_A["e_fast"], st_A["e_slow"], st_A["d_clock"]))

    # Save Three-Clock extracted state + Phase C episode for FRESH COLD SUBPROCESS RESTORE!
    handoff_dir = cap_dir / "cold_handoff"
    handoff_dir.mkdir(parents=True, exist_ok=True)
    torch.save({
        "e_fast": st_AB["e_fast"].cpu(),
        "e_slow": st_AB["e_slow"].cpu(),
        "d_clock": st_AB["d_clock"].cpu(),
    }, handoff_dir / "extracted_state.pt")
    (handoff_dir / "phase_C.json").write_text(json.dumps(ep_C), encoding="utf-8")

    # Signed capsule wrapping authority for extracted state
    hdr = {
        "capability_id": "ae02_cold_restore_handoff",
        "parent_gen": "ae02_train_v1",
        "schema_id": "alpine_ettin.ae02.capsule/1",
        "exec_op": "exact_sourcemap_coord_exec",
        "upd_op": "seam_trust_gated_plastic",
        "manifest_id": "AE02-COLD-HANDOFF-1",
        "verification_scope": 0,
    }
    auth = {
        "evidence_manifest_identity": "AE02-COLD-HANDOFF-1",
        "permitted_operation_contract": "PROPOSED_DEVELOPMENTAL_CONTINUITY_ONLY",
        "expected_parent_gen": "ae02_train_v1",
        "generation_authority": "PROPOSED_RESEARCH_HOLD",
        "state_only_verified": True,
    }
    cap_bytes = serialize_capsule_python(2, hdr, {"e_norm": float(st_AB["e_fast"].norm().item())}, {"d_norm": float(st_AB["d_clock"].norm().item())}, auth)
    cap_bin = handoff_dir / "handoff_v2.bin"
    cap_bin.write_bytes(cap_bytes)

    # Fresh cold subprocess script testing CR0, CR1, CR2, CR3 on Phase C & A, B, C, A o B, B o C!
    cold_worker = AE02_ROOT / "python" / "ae02" / "_cold_restore_worker.py"
    cold_worker.write_text('''import json, subprocess, sys, torch
from pathlib import Path
from ae02.encoding import AE02Vocabulary, collate_ae02_batch
from ae02.hosts_and_continuity import NonlinearHostOrgan, _eval_skill_from_state

cli, cap_bin, ckpt_p, st_p, ep_c_p, regime = sys.argv[1:7]
# First verify capsule via compiled Rust CLI in cold process!
subprocess.check_call([cli, "verify-capsule", "--capsule", cap_bin, "--parent-gen", "ae02_train_v1", "--schema-id", "alpine_ettin.ae02.capsule/1"], stdout=subprocess.DEVNULL)

dev = "cuda" if torch.cuda.is_available() else "cpu"
vocab = AE02Vocabulary()
m = NonlinearHostOrgan("H3_SEAM", edge_dim=24, regime="GUARDED").to(dev)
m.load_state_dict(torch.load(ckpt_p, map_location=dev))
m.eval()

loaded = torch.load(st_p, map_location=dev)
ep_C = json.loads(Path(ep_c_p).read_text(encoding="utf-8"))
bC = collate_ae02_batch([ep_C], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)

e_f, e_s, d_c = loaded["e_fast"], loaded["e_slow"], loaded["d_clock"]
if regime == "CR0":  # Cold zero state
    init_st = m.init_three_clock_state(1, dev)
elif regime == "CR1":  # Restores e, zeroes d!
    init_st = (e_f, e_s, torch.zeros_like(d_c))
elif regime == "CR2":  # Corrupts/swaps e!
    init_st = (torch.roll(e_f, shifts=1, dims=1), torch.roll(e_s, shifts=1, dims=1), d_c)
elif regime == "CR3":  # Full Three-Clock restore!
    init_st = (e_f, e_s, d_c)
else:
    raise ValueError(regime)

with torch.no_grad():
    post_C = m.step_experience(bC, init_state=init_st, trust_gated_plasticity=True)
    final_st = (post_C["e_fast"], post_C["e_slow"], post_C["d_clock"])

verbs_6 = ["av0_glim", "av1_vorn", "bv0_plix", "bv1_zelt", "cv0_kraf", "cv1_morn"]
evals = {
    "A_swap01": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev),
    "B_move10": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("bv0_plix", [0, 1])], [4, 2, 6, 1], [2, 0, 6, 1], dev),
    "C_copy10": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("cv0_kraf", [0, 1])], [4, 2, 6, 1], [2, 2, 6, 1], dev),
    "AoB_swap_then_move": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("av0_glim", [0, 1]), ("bv0_plix", [0, 1])], [4, 2, 6, 1], [4, 0, 6, 1], dev),
    "BoC_move_then_copy": _eval_skill_from_state(m, final_st, vocab, verbs_6, [("bv0_plix", [0, 1]), ("cv0_kraf", [0, 1])], [4, 2, 6, 1], [0, 0, 6, 1], dev),
}
print(json.dumps({"regime": regime, "evals": evals, "score": sum(int(v) for v in evals.values()) / len(evals)}))
''', encoding="utf-8")

    env = {"PYTHONPATH": str(AE02_ROOT / "python"), **os.environ}
    cold_results = {}
    for cr in ("CR0", "CR1", "CR2", "CR3"):
        out = subprocess.check_output(
            [sys.executable, str(cold_worker), str(AE02_CLI), str(cap_bin), str(ckpt_h3), str(handoff_dir / "extracted_state.pt"), str(handoff_dir / "phase_C.json"), cr],
            cwd=str(AE02_ROOT),
            env=env,
            text=True,
        )
        cold_results[cr] = json.loads(out.strip().splitlines()[-1])
        print(f"COLD_RESTORE {cr}: score={cold_results[cr]['score']:.2f} | {cold_results[cr]['evals']}")

    # EX0..EX8: Horizon H in {0, 1, 2, 4, 8, 16, 32} + Distractor D in {0, 1, 2, 4, 8}
    ex_horizon = []
    for H in (0, 1, 2, 4, 8, 16, 32):
        with torch.no_grad():
            st_cur = (st_AB["e_fast"].clone(), st_AB["e_slow"].clone(), st_AB["d_clock"].clone())
            for hi in range(H):
                # Interleaved updates on OTHER/NEW distractor verb slot `cv0_kraf` / `cv1_morn`
                ep_d = _make_synthetic_ep(
                    f"dist_{hi}",
                    [make_sup("cv0_kraf", [0, 1], [1 + (hi % 5), 2 + (hi % 4), 3, 4], [2 + (hi % 4), 2 + (hi % 4), 3, 4])],
                    "cv0_kraf", [0, 1], [1, 2, 3, 4], [2, 2, 3, 4], extra_verbs=verbs_6,
                )
                bd = collate_ae02_batch([ep_d], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
                st_out = model_ref.step_experience(bd, init_state=st_cur, trust_gated_plasticity=True)
                st_cur = (st_out["e_fast"], st_out["e_slow"], st_out["d_clock"])
            ret_a = _eval_skill_from_state(model_ref, st_cur, vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)
            ret_b = _eval_skill_from_state(model_ref, st_cur, vocab, verbs_6, [("bv0_plix", [0, 1])], [4, 2, 6, 1], [2, 0, 6, 1], dev)
            ret_ab = _eval_skill_from_state(model_ref, st_cur, vocab, verbs_6, [("av0_glim", [0, 1]), ("bv0_plix", [0, 1])], [4, 2, 6, 1], [4, 0, 6, 1], dev)
            ex_horizon.append({"H": H, "retain_A": ret_a, "retain_B": ret_b, "compose_AoB": ret_ab, "all_ok": ret_a and ret_b and ret_ab})

    ex_distractors = []
    for D in (0, 1, 2, 4, 8):
        with torch.no_grad():
            st_cur = (st_AB["e_fast"].clone(), st_AB["e_slow"].clone(), st_AB["d_clock"].clone())
            for di in range(D):
                # Inject spurious/withheld/unobserved noise frames on slot `av0_glim` to stress filtering!
                ep_noi = _make_synthetic_ep(
                    f"noi_{di}",
                    [make_sup("av0_glim", [0, 1], [1, 2, 3, 4], [0, 0, 3, 4], auth="CONFLICT" if di % 2 == 0 else "SHAM")],
                    "av0_glim", [0, 1], [1, 2, 3, 4], [2, 1, 3, 4], extra_verbs=verbs_6,
                )
                bn = collate_ae02_batch([ep_noi], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
                st_out = model_ref.step_experience(bn, init_state=st_cur, trust_gated_plasticity=True)
                st_cur = (st_out["e_fast"], st_out["e_slow"], st_out["d_clock"])
            ret_a = _eval_skill_from_state(model_ref, st_cur, vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)
            ex_distractors.append({"D_conflict_sham": D, "retain_A": ret_a})

    # Discriminating d-necessity assay:
    # Construct H_A (consolidated: 5 lawful confirms -> high trust d_A = [5, 0.92, 0.0]) and
    # H_B (fragile: 1 weak observation yielding IDENTICAL visible e_B == e_A, yet low trust d_B = [1, 0.25, 0.1])!
    # Verify: BEFORE shock, Q(e_A, x) == Q(e_B, x) == [2, 4, 6, 1] identically!
    # Then expose BOTH CR1 (strips d -> d=0) and CR3 (preserves d) to ONE corrupted noisy observation (`NOISY_OBS` claiming CLEAR(0), CLEAR(1)):
    with torch.no_grad():
        ep_ref_one = _make_synthetic_ep(
            "d_ref",
            [make_sup("av0_glim", [0, 1], [1, 2, 3, 4], [2, 1, 3, 4])],
            "av0_glim", [0, 1], [4, 2, 6, 1], [2, 4, 6, 1], extra_verbs=verbs_6,
        )
        b_ref = collate_ae02_batch([ep_ref_one], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)
        st_base = model_ref.step_experience(b_ref)
        e_identical = st_base["e_fast"].clone()
        s_identical = st_base["e_slow"].clone()

        # Construct d_A (consolidated: trust=0.95) vs d_B (fragile/pending: trust=0.15) sharing IDENTICAL e!
        d_A = torch.zeros_like(st_base["d_clock"])
        d_A[0, 0] = torch.tensor([6.0, 0.96, 0.01], device=dev)
        d_B = torch.zeros_like(st_base["d_clock"])
        d_B[0, 0] = torch.tensor([1.0, 0.15, 0.20], device=dev)

        # Verify clean pre-shock equivalence Q(e_A, x) == Q(e_B, x)
        pre_A_ok = _eval_skill_from_state(model_ref, (e_identical, s_identical, d_A), vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)
        pre_B_ok = _eval_skill_from_state(model_ref, (e_identical, s_identical, d_B), vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)

        # Post-restore noisy shock observation claiming wrong CLEAR(0,1)
        ep_shock = _make_synthetic_ep(
            "d_shock",
            [
                make_sup("av0_glim", [0, 1], [3, 5, 2, 6], [0, 0, 2, 6], auth="NOISY_OBS"),
                make_sup("av0_glim", [0, 1], [4, 6, 1, 2], [0, 0, 1, 2], auth="NOISY_OBS"),
            ],
            "av0_glim", [0, 1], [4, 2, 6, 1], [2, 4, 6, 1], extra_verbs=verbs_6,
        )
        b_shock = collate_ae02_batch([ep_shock], vocab=vocab, lexical_mode="episode_local", include_targets=False, device=dev)

        # CR3 preserves d_A vs d_B -> trust-gated update preserves H_A while adapting H_B!
        post_cr3_A = model_ref.step_experience(b_shock, init_state=(e_identical, s_identical, d_A), trust_gated_plasticity=True)
        post_cr3_B = model_ref.step_experience(b_shock, init_state=(e_identical, s_identical, d_B), trust_gated_plasticity=True)
        cr3_A_retains = _eval_skill_from_state(model_ref, (post_cr3_A["e_fast"], post_cr3_A["e_slow"], post_cr3_A["d_clock"]), vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)
        cr3_B_adapts = not _eval_skill_from_state(model_ref, (post_cr3_B["e_fast"], post_cr3_B["e_slow"], post_cr3_B["d_clock"]), vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)
        cr3_state_l2_diff = float((post_cr3_A["e_fast"] - post_cr3_B["e_fast"]).norm().item())

        # CR1 strips d (sets d=0 for BOTH) -> H_A and H_B collapse identically (`diff == 0.0`)!
        post_cr1_A = model_ref.step_experience(b_shock, init_state=(e_identical, s_identical, torch.zeros_like(d_A)), trust_gated_plasticity=True)
        post_cr1_B = model_ref.step_experience(b_shock, init_state=(e_identical, s_identical, torch.zeros_like(d_B)), trust_gated_plasticity=True)
        cr1_A_retains = _eval_skill_from_state(model_ref, (post_cr1_A["e_fast"], post_cr1_A["e_slow"], post_cr1_A["d_clock"]), vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)
        cr1_B_retains = _eval_skill_from_state(model_ref, (post_cr1_B["e_fast"], post_cr1_B["e_slow"], post_cr1_B["d_clock"]), vocab, verbs_6, [("av0_glim", [0, 1])], [4, 2, 6, 1], [2, 4, 6, 1], dev)
        cr1_state_l2_diff = float((post_cr1_A["e_fast"] - post_cr1_B["e_fast"]).norm().item())

    d_necessity = {
        "pre_shock_Q_eA_eq_Q_eB": bool(pre_A_ok and pre_B_ok),
        "cr3_consolidated_A_retains_truth": bool(cr3_A_retains),
        "cr3_fragile_B_updates_on_shock": bool(cr3_B_adapts),
        "cr3_post_shock_state_l2_diff": round(cr3_state_l2_diff, 5),
        "cr1_stripped_d_A_retains": bool(cr1_A_retains),
        "cr1_stripped_d_B_retains": bool(cr1_B_retains),
        "cr1_post_shock_state_l2_diff": round(cr1_state_l2_diff, 5),
        "d_necessity_demonstrated": bool(
            pre_A_ok and pre_B_ok and cr3_A_retains and cr3_B_adapts and (cr3_state_l2_diff > 1e-3) and (cr1_state_l2_diff < 1e-6)
        ),
    }
    print("D-NECESSITY ASSAY:", d_necessity)

    report = {
        "schema": "ae02.continuity_and_d_necessity/1",
        "capsule_roundtrip_and_tamper": cap_rep,
        "cold_subprocess_continuity_regimes": cold_results,
        "ex_horizon_sweep": ex_horizon,
        "ex_distractor_sweep": ex_distractors,
        "d_necessity_assay": d_necessity,
    }
    (AE02_ROOT / "manifests" / "CONTINUITY-AND-D-NECESSITY-REPORT.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    return report


def main() -> None:
    hosts_rep = run_nonlinear_hosts()
    cont_rep = run_cold_continuity_and_d_necessity()
    print(f"AE-02E Hosts finished ({len(hosts_rep['rows'])} runs) | Capsule passed={cont_rep['capsule_roundtrip_and_tamper']['all_passed']} | d_necessity={cont_rep['d_necessity_assay']['d_necessity_demonstrated']}")


if __name__ == "__main__":
    main()
