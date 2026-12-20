"""Slot-Pair Equivariant Correspondence Organ (`EquivariantEdgeOrgan`).

Preserves permutation equivariance across formal container slots `r in 0..3`, `c in 0..4`
(`0 = Empty`, `1..4 = arg0..arg3`) using a single weight-shared pairwise transition encoder
and a single weight-shared scalar score decoder, strictly keyed by local verb `v in 0..7`.
Zero evaluator truth is accessed during acquisition or execution.
"""

from __future__ import annotations

from typing import Any, Dict, Mapping, Optional, Tuple

import torch
import torch.nn as nn
import torch.nn.functional as F

from .encoding import (
    MAX_CONTAINERS,
    MAX_LOCAL_VERBS,
    N_OBS_STATES,
    N_REL_CLASSES,
    N_SYM_CLASSES,
)
from .organs import ExactCoordinateExecutor


class EquivariantEdgeOrgan(nn.Module):
    """Slot-pair equivariant correspondence organ with pluggable `FX1`/`FX3`/`FX4` executor."""

    def __init__(
        self,
        *,
        edge_dim: int = 24,
        executor_mode: str = "FX1",
        key_mode: str = "episode_local",
        include_equality_features: bool = True,
    ) -> None:
        super().__init__()
        self.organ_id = "C7_EQUIV_EDGE"
        self.d = edge_dim
        self.executor_mode = executor_mode
        self.key_mode = key_mode
        self.include_equality_features = include_equality_features

        self.obs_emb = nn.Embedding(N_OBS_STATES, 12)
        in_dim = 12 + 12 + 2  # obs_in, obs_out, is_c0, valid_pair
        if include_equality_features:
            in_dim += 3  # eq_match, unk_in, unk_out

        self.edge_enc = nn.Sequential(
            nn.Linear(in_dim, edge_dim),
            nn.LayerNorm(edge_dim),
            nn.GELU(),
            nn.Linear(edge_dim, edge_dim),
            nn.LayerNorm(edge_dim),
            nn.GELU(),
        )
        # Weight-shared scalar compatibility logit per `(r_out, c_in)` edge!
        self.edge_head = nn.Sequential(
            nn.Linear(edge_dim, edge_dim),
            nn.GELU(),
            nn.Linear(edge_dim, 1),
        )
        self.exact_exec = ExactCoordinateExecutor()

        # Auxiliary & comparison heads (used cleanly for FX3 / FX4 / relational / conflict)
        self.obs_emb_q = nn.Embedding(N_OBS_STATES, 16)
        self.learned_exec_mlp = nn.Sequential(
            nn.Linear(MAX_CONTAINERS * (MAX_CONTAINERS + 1) + MAX_CONTAINERS * 16, 128),
            nn.LayerNorm(128),
            nn.GELU(),
            nn.Linear(128, MAX_CONTAINERS * N_SYM_CLASSES),
        )
        self.fx4_direct_head = nn.Sequential(
            nn.Linear(4 * 5 * edge_dim + MAX_CONTAINERS * 16 + 4 * 8, 128),
            nn.LayerNorm(128),
            nn.GELU(),
            nn.Linear(128, MAX_CONTAINERS * N_SYM_CLASSES),
        )
        self.rel_head = nn.Sequential(
            nn.Linear(MAX_CONTAINERS * N_SYM_CLASSES + 16, 64),
            nn.GELU(),
            nn.Linear(64, N_REL_CLASSES),
        )
        self.abstain_head = nn.Sequential(
            nn.Linear(4 * 5 + 16, 32),
            nn.GELU(),
            nn.Linear(32, 1),
        )

    @staticmethod
    def _gather(obs_world: torch.Tensor, args: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        valid = (args >= 0) & (args < obs_world.shape[1])
        safe = args.clamp(min=0, max=obs_world.shape[1] - 1)
        g = torch.where(valid, torch.gather(obs_world, 1, safe), torch.zeros_like(safe))
        return g, valid

    def encode_support_edges(self, batch: Mapping[str, Any]) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Return `(edge_feats [B, S, 4, 5, D_e], lawful [B, S], valid_out [B, S, 4])`."""
        sup_init = batch["support_initial_obs"]
        sup_fin = batch["support_final_obs"]
        sup_fa = batch["support_final_avail"]
        sup_args = batch["support_args"]
        sup_auth = batch["support_authority_id"]
        sup_valid = batch["support_valid"]
        sup_v = batch["support_verb_idx"]

        B, S, C = sup_init.shape
        N = B * S
        in_g, va = self._gather(sup_init.reshape(N, C), sup_args.reshape(N, 4))
        fn_g, _ = self._gather(sup_fin.reshape(N, C), sup_args.reshape(N, 4))
        fa_f = sup_fa.reshape(N, 1)
        fn_g = fn_g * fa_f.long()

        # Build [N, 4, 5] input obs tensor: c=0 -> Empty (1), c=1..4 -> in_g[:, c-1]
        empty_col = torch.ones((N, 1), dtype=torch.long, device=in_g.device)
        in_with_c0 = torch.cat([empty_col, in_g], dim=1)  # [N, 5]
        va_with_c0 = torch.cat([torch.ones((N, 1), dtype=torch.bool, device=in_g.device), va], dim=1)  # [N, 5]

        in_grid = in_with_c0.unsqueeze(1).expand(N, 4, 5)
        out_grid = fn_g.unsqueeze(2).expand(N, 4, 5)
        va_pair = (va.unsqueeze(2) & va_with_c0.unsqueeze(1)).float().unsqueeze(-1)
        is_c0 = torch.zeros((N, 4, 5, 1), device=in_g.device)
        is_c0[:, :, 0, 0] = 1.0

        parts = [self.obs_emb(in_grid), self.obs_emb(out_grid), is_c0, va_pair]
        if self.include_equality_features:
            eq_match = ((in_grid == out_grid) & (out_grid > 0) & (in_grid > 0)).float().unsqueeze(-1)
            unk_in = ((in_grid == 0) & (is_c0.squeeze(-1) < 0.5)).float().unsqueeze(-1)
            unk_out = (out_grid == 0).float().unsqueeze(-1)
            parts.extend([eq_match, unk_in, unk_out])

        feat = self.edge_enc(torch.cat(parts, dim=-1)).view(B, S, 4, 5, self.d)
        lawful = ((sup_auth <= 1) & sup_valid & (sup_fa > 0.5) & (sup_v >= 0)).float()
        return feat, lawful, va.view(B, S, 4)

    def acquire_representation(self, batch: Mapping[str, Any]) -> Tuple[torch.Tensor, Dict[str, Any]]:
        edge_feat, lawful, va_out = self.encode_support_edges(batch)
        B, S, _, _, D = edge_feat.shape
        sup_v = batch["support_verb_idx"]
        oh = F.one_hot(sup_v.clamp(0, MAX_LOCAL_VERBS - 1), num_classes=MAX_LOCAL_VERBS).float()
        w = oh * lawful.unsqueeze(-1) * (sup_v >= 0).float().unsqueeze(-1)  # [B, S, V]
        bank = torch.einsum("bsv,bsrcd->bvrcd", w, edge_feat)
        cnt = w.sum(dim=1).view(B, MAX_LOCAL_VERBS, 1, 1, 1).clamp(min=1.0)
        bank = bank / cnt
        return bank, {"bank": bank, "counts": w.sum(dim=1)}

    def retrieve_for_verb(
        self,
        mem_aux: Mapping[str, Any],
        verb_idx: torch.Tensor,
        *,
        unkeyed_ablation: bool = False,
    ) -> Tuple[torch.Tensor, torch.Tensor]:
        bank = mem_aux["bank"]  # [B, V, 4, 5, D]
        B = bank.shape[0]
        if unkeyed_ablation:
            e_ret = bank.mean(dim=1)
        else:
            safe = verb_idx.clamp(0, MAX_LOCAL_VERBS - 1)
            has = (verb_idx >= 0).float().view(B, 1, 1, 1)
            e_ret = bank[torch.arange(B, device=bank.device), safe] * has
        local_logits = self.edge_head(e_ret).squeeze(-1)  # [B, 4, 5]
        return e_ret.reshape(B, -1), local_logits

    def forward(
        self,
        batch: Mapping[str, Any],
        *,
        override_mem_aux: Optional[Mapping[str, Any]] = None,
        unkeyed_ablation: bool = False,
    ) -> Dict[str, Any]:
        _, mem_aux_local = self.acquire_representation(batch)
        mem_aux = override_mem_aux if override_mem_aux is not None else mem_aux_local
        B = batch["query_initial_obs"].shape[0]

        flat1, local_logits1 = self.retrieve_for_verb(mem_aux, batch["query_verb_idx"], unkeyed_ablation=unkeyed_ablation)
        local_probs1 = torch.softmax(local_logits1, dim=-1)
        M_global = self.exact_exec.local_probs_to_global_matrix(local_probs1, batch["query_args"], n_containers=MAX_CONTAINERS)

        has_c2 = batch["query_n_clauses"] >= 2
        if bool(has_c2.any()):
            _, local_logits2 = self.retrieve_for_verb(mem_aux, batch["query_verb2_idx"], unkeyed_ablation=unkeyed_ablation)
            local_probs2 = torch.softmax(local_logits2, dim=-1)
            M2 = self.exact_exec.local_probs_to_global_matrix(local_probs2, batch["query_args2"], n_containers=MAX_CONTAINERS)
            M_comp = self.exact_exec.compose_global_matrices(M_global, M2)
            M_global = torch.where(has_c2.view(B, 1, 1), M_comp, M_global)

        c_mask = batch["query_container_mask"]
        q_in_emb = self.obs_emb_q(batch["query_initial_obs"]).reshape(B, -1)
        if self.executor_mode == "FX1":
            w_logits = self.exact_exec.execute_global_matrix(M_global, batch["query_initial_obs"])
        elif self.executor_mode == "FX3":
            w_logits = self.learned_exec_mlp(torch.cat([M_global.reshape(B, -1), q_in_emb], dim=-1)).view(B, MAX_CONTAINERS, N_SYM_CLASSES)
        elif self.executor_mode == "FX4":
            args_oh = F.one_hot(batch["query_args"].clamp(0, 7), num_classes=8).float().reshape(B, -1)
            w_logits = self.fx4_direct_head(torch.cat([flat1, q_in_emb, args_oh], dim=-1)).view(B, MAX_CONTAINERS, N_SYM_CLASSES)
        else:
            raise ValueError(self.executor_mode)

        w_logits = w_logits * c_mask.unsqueeze(-1)
        rel_h_emb = self.obs_emb_q(torch.gather(batch["query_initial_obs"], 1, batch["query_rel_handle"].unsqueeze(-1)).squeeze(-1))
        rel_logits = self.rel_head(torch.cat([w_logits.reshape(B, -1), rel_h_emb], dim=-1))
        # Conflict detection via structural disagreement entropy on local_probs1
        abstain_logit = self.abstain_head(torch.cat([local_probs1.reshape(B, -1), rel_h_emb], dim=-1))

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
