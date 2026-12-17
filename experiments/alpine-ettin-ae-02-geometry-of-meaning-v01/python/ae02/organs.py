"""AE-02C Semantic Memory Organs (C0..C6) and AE-02D Functional-Coordinate Factorization (FX0..FX4).

Design guarantees:
- Strict information-authority isolation: operational forward passes NEVER read `evaluator_only`.
- Shared role-aligned observable transition feature builder across matched organs C1..C6.
- Explicit separation of exact inference (C6_EXACT, FX0) from learned acquisition (FX1, FX3, FX4).
- Algebraic multi-clause source-map composition (`a_{G o F}(j) = a_F(a_G(j))`) for L1/L2 composition.
"""

from __future__ import annotations

import math
from typing import Any, Dict, List, Mapping, Optional, Tuple

import torch
import torch.nn as nn
import torch.nn.functional as F

from .encoding import (
    AE02Vocabulary,
    MAX_CONTAINERS,
    MAX_LOCAL_VERBS,
    MAX_PROMPT_TOKENS,
    N_OBS_STATES,
    N_REL_CLASSES,
    N_SYM_CLASSES,
)


class RoleAlignedTransitionEncoder(nn.Module):
    """Encodes observable support transitions `(x_i, args_i, m_i, y_i, p_i)` in verb-local role coordinates.

    Strictly uses observable prompt-parsed verb & argument handles (`support_verb_idx`, `support_args`)
    and observable world states (`support_initial_obs`, `support_final_obs`) — zero `evaluator_only`!
    """

    def __init__(self, width: int = 64, *, include_equality_matrix: bool = True) -> None:
        super().__init__()
        self.d = width
        self.include_equality_matrix = include_equality_matrix
        self.obs_emb = nn.Embedding(N_OBS_STATES, width // 2)
        self.verb_emb = nn.Embedding(MAX_LOCAL_VERBS + 1, width)  # 0..7 + unknown
        self.auth_emb = nn.Embedding(5, width // 4)
        # Formal role frame: 4 arg slots x (init_emb(d/2) + fin_emb(d/2)) + 16-bit equality indicator
        # Equality indicator E[r, c] = 1 iff fin_obs[arg_r] == init_obs[arg_c] (observable!)
        # + empty indicator Z[r] = 1 iff fin_obs[arg_r] == Empty (obs==1)
        eq_dim = (4 * 4 + 4 + 4) if include_equality_matrix else 0
        raw_dim = 4 * width + (width // 4) + eq_dim
        self.trans_mlp = nn.Sequential(
            nn.Linear(raw_dim, width),
            nn.LayerNorm(width),
            nn.GELU(),
            nn.Linear(width, width),
            nn.LayerNorm(width),
        )

    def gather_arg_obs(self, obs_world: torch.Tensor, args: torch.Tensor) -> Tuple[torch.Tensor, torch.Tensor]:
        """Gather `obs_world [N, C]` at `args [N, 4]` (-1 padded -> 0 Unknown)."""
        N = obs_world.shape[0]
        valid = (args >= 0) & (args < obs_world.shape[1])
        safe_idx = args.clamp(min=0, max=obs_world.shape[1] - 1)
        gathered = torch.gather(obs_world, 1, safe_idx)
        gathered = torch.where(valid, gathered, torch.zeros_like(gathered))
        return gathered, valid

    def forward_support_steps(self, batch: Mapping[str, Any]) -> Tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
        """Return `(v_keys [B, S, d], role_trans [B, S, d], lawful_mask [B, S])`."""
        sup_init = batch["support_initial_obs"]   # [B, S, C]
        sup_fin = batch["support_final_obs"]      # [B, S, C]
        sup_fa = batch["support_final_avail"]     # [B, S]
        sup_args = batch["support_args"]          # [B, S, 4]
        sup_v = batch["support_verb_idx"]         # [B, S]
        sup_auth = batch["support_authority_id"]  # [B, S]
        sup_valid = batch["support_valid"]        # [B, S]

        B, S, C = sup_init.shape
        N = B * S
        init_f = sup_init.reshape(N, C)
        fin_f = sup_fin.reshape(N, C)
        args_f = sup_args.reshape(N, 4)
        fa_f = sup_fa.reshape(N, 1)

        in_g, valid_a = self.gather_arg_obs(init_f, args_f)
        fn_g, _ = self.gather_arg_obs(fin_f, args_f)
        fn_g = fn_g * fa_f.long()

        in_e = self.obs_emb(in_g)  # [N, 4, d/2]
        fn_e = self.obs_emb(fn_g)  # [N, 4, d/2]
        pair_e = torch.cat([in_e, fn_e], dim=-1) * valid_a.unsqueeze(-1).float()
        pair_flat = pair_e.reshape(N, 4 * self.d)
        auth_e = self.auth_emb(sup_auth.reshape(N))

        parts = [pair_flat, auth_e]
        if self.include_equality_matrix:
            # Observable formal transition indicators (no evaluator truth):
            # 1) eq_rc[r, c] = 1 iff fin_arg[r] == init_arg[c] and valid and non-unknown
            in_known = (in_g > 0).unsqueeze(1) & valid_a.unsqueeze(1)
            fn_known = (fn_g > 0).unsqueeze(2) & valid_a.unsqueeze(2) & (fa_f.unsqueeze(-1) > 0.5)
            eq_rc = ((fn_g.unsqueeze(2) == in_g.unsqueeze(1)) & in_known & fn_known).float().reshape(N, 16)
            is_empty_out = ((fn_g == 1) & valid_a & (fa_f > 0.5)).float()  # [N, 4]
            is_arg_valid = valid_a.float()  # [N, 4]
            parts.extend([eq_rc, is_empty_out, is_arg_valid])

        r_vec = self.trans_mlp(torch.cat(parts, dim=-1)).view(B, S, self.d)

        v_idx_safe = torch.where(sup_v >= 0, sup_v.clamp(0, MAX_LOCAL_VERBS - 1), torch.full_like(sup_v, MAX_LOCAL_VERBS))
        k_vec = self.verb_emb(v_idx_safe)  # [B, S, d]
        lawful = ((sup_auth <= 1) & sup_valid & (sup_fa > 0.5) & (sup_v >= 0)).float()
        return k_vec, r_vec, lawful

    def query_verb_key(self, verb_idx: torch.Tensor) -> torch.Tensor:
        safe = torch.where(verb_idx >= 0, verb_idx.clamp(0, MAX_LOCAL_VERBS - 1), torch.full_like(verb_idx, MAX_LOCAL_VERBS))
        return self.verb_emb(safe)


class ExactCoordinateExecutor(nn.Module):
    """Deterministic / differentiable exact functional-coordinate executor (`FX0` & `FX1`).

    Given predicted source-coordinate distribution `P_a(j, k)` over local formal slots
    `0 = Empty, 1..4 = arg0..arg3`, scatters `local_P` cleanly into global `C`-container
    transition probability matrix `M_world: [B, C, C+1]` (leaving unreferenced containers as identity `k = j+1`)
    and executes algebraic composition for multi-clause instructions `M_comp = M_2 @ M_1`!
    """

    def __init__(self) -> None:
        super().__init__()

    @staticmethod
    def local_probs_to_global_matrix(
        local_coord_probs: torch.Tensor,  # [B, 4, 5] (4 formal output slots -> {0=Empty, 1..4=formal in})
        args: torch.Tensor,               # [B, 4] concrete container handles (-1 padded)
        n_containers: int = MAX_CONTAINERS,
    ) -> torch.Tensor:
        """Convert verb-local formal source-coordinate probs into global `[B, C, C+1]` transition matrix."""
        B = local_coord_probs.shape[0]
        dev = local_coord_probs.device
        # Initialize as global identity matrix: output slot j copies input j+1 (diag in 1..C)
        M = torch.zeros((B, n_containers, n_containers + 1), device=dev, dtype=local_coord_probs.dtype)
        for c in range(n_containers):
            M[:, c, c + 1] = 1.0

        # Overwrite rows belonging to concrete `args[b, r]` (`r in 0..3`)
        for r in range(4):
            a_r = args[:, r]  # [B]
            valid_r = (a_r >= 0) & (a_r < n_containers)
            if not bool(valid_r.any()):
                continue
            row_dist = torch.zeros((B, n_containers + 1), device=dev, dtype=local_coord_probs.dtype)
            row_dist[:, 0] = local_coord_probs[:, r, 0]  # Empty source
            for c_in in range(4):
                a_in = args[:, c_in]
                valid_in = (a_in >= 0) & (a_in < n_containers)
                tgt_col = (a_in.clamp(0, n_containers - 1) + 1).unsqueeze(-1)
                row_dist.scatter_add_(1, tgt_col, (local_coord_probs[:, r, c_in + 1] * valid_in.float()).unsqueeze(-1))
            # Vectorized scatter into global row `a_r` where valid_r
            b_idx = torch.arange(B, device=dev)[valid_r]
            M[b_idx, a_r[valid_r]] = row_dist[valid_r]
        return M

    @staticmethod
    def compose_global_matrices(M_first: torch.Tensor, M_second: torch.Tensor) -> torch.Tensor:
        """Algebraic source-map composition `a_{G o F}(j) = a_F(a_G(j))` on stochastic matrices.
        Inputs: `M_first`, `M_second` shape `[B, C, C+1]`. `a_F(0)=0` extends `M_first` with row 0 = [1, 0..0].
        """
        B, C, Cp1 = M_first.shape
        empty_row = torch.zeros((B, 1, Cp1), device=M_first.device, dtype=M_first.dtype)
        empty_row[:, 0, 0] = 1.0
        M_first_ext = torch.cat([empty_row, M_first], dim=1)  # [B, C+1, C+1]
        return torch.bmm(M_second, M_first_ext)                # [B, C, C+1]

    def execute_global_matrix(
        self,
        M: torch.Tensor,                  # [B, C, C+1]
        query_initial_obs: torch.Tensor,  # [B, C] (0=Unk, 1=Empty, 2..7=alpha..omega)
    ) -> torch.Tensor:
        """Return world probability logits `[B, C, 7]` strictly over target classes `0..6`."""
        B, C, _ = M.shape
        # Convert `query_initial_obs` into `[B, C+1, 7]` input symbol distribution:
        # index 0 = Empty ([1, 0, ...]), index k+1 = obs[k] (uniform over 0..6 if obs==0 Unknown, else 1-hot)
        sym_in = torch.zeros((B, C + 1, N_SYM_CLASSES), device=M.device, dtype=M.dtype)
        sym_in[:, 0, 0] = 1.0
        for c in range(C):
            ov = query_initial_obs[:, c]
            is_unk = ov == 0
            known_cls = (ov - 1).clamp(0, N_SYM_CLASSES - 1)
            oh = F.one_hot(known_cls, num_classes=N_SYM_CLASSES).to(M.dtype)
            unif = torch.full_like(oh, 1.0 / float(N_SYM_CLASSES))
            sym_in[:, c + 1] = torch.where(is_unk.unsqueeze(-1), unif, oh)
        out_probs = torch.bmm(M, sym_in).clamp(min=1e-7, max=1.0)
        return torch.log(out_probs)


class SemanticMemoryOrgan(nn.Module):
    """Unified semantic memory organ family `C0..C6` + `FX0..FX4` heads."""

    def __init__(
        self,
        organ_id: str,
        *,
        width: int = 64,
        vocab_size: Optional[int] = None,
        executor_mode: str = "FX1",  # "FX1" (learned coords -> exact exec) | "FX3" (learned coords -> learned exec) | "FX4" (direct world)
        key_mode: str = "episode_local",  # "hash64" for C0 vs "episode_local"
        disable_plastic: bool = False,
        fixed_plastic: bool = False,
        include_equality_matrix: bool = True,
    ) -> None:
        super().__init__()
        self.organ_id = organ_id
        self.d = width
        self.executor_mode = executor_mode
        self.key_mode = key_mode
        self.disable_plastic = disable_plastic
        self.fixed_plastic = fixed_plastic
        self.include_equality_matrix = include_equality_matrix
        if vocab_size is None:
            vocab_size = AE02Vocabulary().vocab_size

        # C0 historical encoder pathway (for negative reference C0_AE01)
        if organ_id == "C0_AE01":
            self.tok_emb = nn.Embedding(vocab_size, width, padding_idx=0)
            self.obs_emb_c0 = nn.Embedding(N_OBS_STATES, width)
            self.auth_emb_c0 = nn.Embedding(5, width)
            self.seq_gru = nn.GRU(width, width, batch_first=True)
            self.sup_fuse_c0 = nn.Sequential(nn.Linear(4 * width, width), nn.LayerNorm(width), nn.GELU())
            self.ep_gru = nn.GRUCell(width, width)
            self.qry_fuse_c0 = nn.Sequential(nn.Linear(2 * width, width), nn.LayerNorm(width), nn.GELU())
            self.direct_head_c0 = nn.Sequential(nn.Linear(2 * width, width), nn.GELU(), nn.Linear(width, MAX_CONTAINERS * N_SYM_CLASSES))
            self.rel_head = nn.Sequential(nn.Linear(2 * width, width), nn.GELU(), nn.Linear(width, N_REL_CLASSES))
            self.abstain_head = nn.Sequential(nn.Linear(2 * width, width // 2), nn.GELU(), nn.Linear(width // 2, 1))
            return

        # Structured role-aligned transition encoder shared cleanly across C1..C6
        self.trans_enc = RoleAlignedTransitionEncoder(width=width, include_equality_matrix=include_equality_matrix)

        # Fixed orthonormal verb key table K_ortho [MAX_LOCAL_VERBS + 1, K] for exact TP / Fast-Weight / Bilinear separation
        self.tp_k_dim = MAX_LOCAL_VERBS
        q_mat, _ = torch.linalg.qr(torch.randn(MAX_LOCAL_VERBS, MAX_LOCAL_VERBS, generator=torch.Generator().manual_seed(2026)))
        key_bank = torch.zeros(MAX_LOCAL_VERBS + 1, self.tp_k_dim)
        key_bank[:MAX_LOCAL_VERBS] = q_mat
        self.register_buffer("ortho_key_bank", key_bank)

        if organ_id == "C1_KEYED_EVIDENCE":
            self.q_attn_proj = nn.Linear(width, width)
            self.val_proj = nn.Sequential(nn.Linear(width, width), nn.LayerNorm(width), nn.GELU())
        elif organ_id == "C2_TYPED_NONLINEAR":
            self.pair_mlp = nn.Sequential(
                nn.Linear(2 * width, width),
                nn.LayerNorm(width),
                nn.GELU(),
                nn.Linear(width, width),
                nn.LayerNorm(width),
                nn.GELU(),
            )
            self.read_mlp = nn.Sequential(nn.Linear(2 * width, width), nn.LayerNorm(width), nn.GELU())
        elif organ_id == "C3_BILINEAR":
            self.u_key = nn.Linear(width, width)
            self.v_val = nn.Linear(width, width)
            self.post_bilin = nn.Sequential(nn.Linear(width, width), nn.LayerNorm(width), nn.GELU())
            self.q_mod = nn.Linear(width, width)
        elif organ_id == "C4_TENSOR_PRODUCT":
            self.tp_val = nn.Sequential(nn.Linear(width, width), nn.LayerNorm(width), nn.Tanh())
            self.tp_post = nn.Sequential(nn.Linear(width, width), nn.LayerNorm(width), nn.GELU())
        elif organ_id == "C5_KEYED_PLASTIC":
            self.lambda_p = 0.0
            self.eta_net = nn.Sequential(nn.Linear(width, 1), nn.Sigmoid())
            self.p_init = nn.Parameter(torch.randn(1, width, self.tp_k_dim) * 0.02) if fixed_plastic else None
            self.p_post = nn.Sequential(nn.Linear(width, width), nn.LayerNorm(width), nn.GELU())
        elif organ_id in ("C6_EXACT_HYP", "C6_LEARNED_HYP"):
            self.hyp_scorer = nn.Sequential(
                nn.Linear(width, width),
                nn.GELU(),
                nn.Linear(width, 4 * 5),
            )
        else:
            raise ValueError(f"Unknown organ_id {organ_id!r}")

        # Functional coordinate decoder: retrieved state -> formal 4x5 source coordinates
        self.coord_head = nn.Sequential(
            nn.Linear(width, width),
            nn.LayerNorm(width),
            nn.GELU(),
            nn.Linear(width, 4 * 5),
        )
        self.exact_exec = ExactCoordinateExecutor()

        # FX2/FX3 Learned coordinate executor + FX4 Direct world head + Auxiliary heads
        self.obs_emb_q = nn.Embedding(N_OBS_STATES, width // 2)
        self.learned_exec_mlp = nn.Sequential(
            nn.Linear(MAX_CONTAINERS * (MAX_CONTAINERS + 1) + MAX_CONTAINERS * (width // 2), 2 * width),
            nn.LayerNorm(2 * width),
            nn.GELU(),
            nn.Linear(2 * width, MAX_CONTAINERS * N_SYM_CLASSES),
        )
        self.fx4_direct_head = nn.Sequential(
            nn.Linear(width + MAX_CONTAINERS * (width // 2) + 4 * 8, 2 * width),
            nn.LayerNorm(2 * width),
            nn.GELU(),
            nn.Linear(2 * width, MAX_CONTAINERS * N_SYM_CLASSES),
        )
        self.rel_head = nn.Sequential(
            nn.Linear(width + MAX_CONTAINERS * N_SYM_CLASSES + width // 2, width),
            nn.GELU(),
            nn.Linear(width, N_REL_CLASSES),
        )
        self.abstain_head = nn.Sequential(
            nn.Linear(width + 4 * 5, width // 2),
            nn.GELU(),
            nn.Linear(width // 2, 1),
        )

    def _ortho_keys(self, v_idx: torch.Tensor) -> torch.Tensor:
        safe = torch.where(v_idx >= 0, v_idx.clamp(0, MAX_LOCAL_VERBS - 1), torch.full_like(v_idx, MAX_LOCAL_VERBS))
        return self.ortho_key_bank[safe]

    def _forward_c0(self, batch: Mapping[str, Any]) -> Dict[str, Any]:
        sup_tok = batch["support_tokens"]
        B, S, Tp = sup_tok.shape
        txt = self.tok_emb(sup_tok.reshape(B * S, Tp))
        _, h_txt = self.seq_gru(txt)
        txt_v = h_txt.squeeze(0).view(B, S, self.d)
        in_p = self.obs_emb_c0(batch["support_initial_obs"]).mean(dim=2)
        fn_p = self.obs_emb_c0(batch["support_final_obs"]).mean(dim=2) * batch["support_final_avail"].unsqueeze(-1)
        a_v = self.auth_emb_c0(batch["support_authority_id"])
        x_sup = self.sup_fuse_c0(torch.cat([txt_v, in_p, fn_p, a_v], dim=-1))

        h = torch.zeros((B, self.d), device=sup_tok.device)
        sup_v = batch["support_valid"]
        sup_a = batch["support_authority_id"]
        for s in range(S):
            m = ((sup_a[:, s] <= 1) & sup_v[:, s]).float().unsqueeze(-1)
            h_n = self.ep_gru(x_sup[:, s], h)
            h = m * h_n + (1.0 - m) * h

        _, q_h = self.seq_gru(self.tok_emb(batch["query_tokens"]))
        q_in = self.obs_emb_c0(batch["query_initial_obs"]).mean(dim=1)
        qv = self.qry_fuse_c0(torch.cat([q_h.squeeze(0), q_in], dim=-1))
        feat = torch.cat([h, qv], dim=-1)
        w_logits = self.direct_head_c0(feat).view(B, MAX_CONTAINERS, N_SYM_CLASSES) * batch["query_container_mask"].unsqueeze(-1)
        return {
            "world_logits": w_logits,
            "rel_logits": self.rel_head(feat),
            "abstain_logit": self.abstain_head(feat),
            "local_coord_logits": torch.zeros((B, 4, 5), device=w_logits.device),
            "retrieved_vec": h,
        }

    def acquire_representation(self, batch: Mapping[str, Any]) -> Tuple[torch.Tensor, Dict[str, Any]]:
        """Acquire functional memory state across lawful support events (`B x S`)."""
        k_vec, r_vec, lawful = self.trans_enc.forward_support_steps(batch)
        B, S, D = r_vec.shape
        sup_v = batch["support_verb_idx"]  # [B, S]

        if self.organ_id == "C1_KEYED_EVIDENCE":
            return r_vec, {"k_vec": k_vec, "r_vec": r_vec, "sup_v": sup_v, "lawful": lawful}

        if self.organ_id == "C2_TYPED_NONLINEAR":
            step_rep = self.pair_mlp(torch.cat([k_vec, r_vec], dim=-1)) * lawful.unsqueeze(-1)
            # Slot-indexed bank over local verbs 0..7 preserving key-scoped accumulation
            bank = torch.zeros((B, MAX_LOCAL_VERBS, D), device=r_vec.device, dtype=r_vec.dtype)
            counts = torch.zeros((B, MAX_LOCAL_VERBS, 1), device=r_vec.device, dtype=r_vec.dtype)
            for s in range(S):
                v_s = sup_v[:, s].clamp(0, MAX_LOCAL_VERBS - 1)
                oh = F.one_hot(v_s, num_classes=MAX_LOCAL_VERBS).to(r_vec.dtype) * lawful[:, s].unsqueeze(-1)
                bank = bank + oh.unsqueeze(-1) * step_rep[:, s].unsqueeze(1)
                counts = counts + oh.unsqueeze(-1)
            bank = bank / counts.clamp(min=1.0)
            return bank, {"bank": bank, "counts": counts}

        if self.organ_id == "C3_BILINEAR":
            u = torch.tanh(self.u_key(k_vec))
            v = torch.tanh(self.v_val(r_vec))
            z = self.post_bilin(u * v) * lawful.unsqueeze(-1)
            # Store per-verb bilinear summary via keyed cosine attention or keyed slot
            ok = self._ortho_keys(sup_v)  # [B, S, K]
            M_bil = torch.einsum("bsk,bsd->bkd", ok * lawful.unsqueeze(-1), z)
            return M_bil, {"M_bil": M_bil, "counts": (ok * lawful.unsqueeze(-1)).sum(dim=1)}

        if self.organ_id == "C4_TENSOR_PRODUCT":
            ok = self._ortho_keys(sup_v)  # [B, S, K]
            val = self.tp_val(r_vec) * lawful.unsqueeze(-1)
            M_tp = torch.einsum("bsk,bsd->bkd", ok, val)  # Sum_i k(v_i) x r_i
            return M_tp, {"M_tp": M_tp}

        if self.organ_id == "C5_KEYED_PLASTIC":
            ok = self._ortho_keys(sup_v)  # [B, S, K]
            if self.disable_plastic:
                P = torch.zeros((B, D, self.tp_k_dim), device=r_vec.device, dtype=r_vec.dtype)
            elif self.fixed_plastic and self.p_init is not None:
                P = self.p_init.expand(B, D, self.tp_k_dim).clone()
            else:
                P = torch.zeros((B, D, self.tp_k_dim), device=r_vec.device, dtype=r_vec.dtype)
                for s in range(S):
                    m = lawful[:, s]
                    if not bool((m > 0.5).any()):
                        continue
                    k_s = ok[:, s]  # [B, K]
                    target_r = r_vec[:, s]  # [B, D]
                    pred_r = torch.bmm(P, k_s.unsqueeze(-1)).squeeze(-1)
                    err = target_r - pred_r
                    eta = self.eta_net(target_r).view(B, 1, 1)
                    k_norm2 = (k_s * k_s).sum(dim=-1).clamp(min=1e-4).view(B, 1, 1)
                    outer = torch.bmm(err.unsqueeze(-1), k_s.unsqueeze(1)) / k_norm2
                    P_cand = (1.0 - self.lambda_p) * P + eta * outer
                    P = m.view(B, 1, 1) * P_cand + (1.0 - m.view(B, 1, 1)) * P
            return P, {"P": P}

        if self.organ_id == "C6_EXACT_HYP":
            # Vectorized exact coordinate elimination per local verb across observations: [B, V, 4, 5]
            in_g, va = self.trans_enc.gather_arg_obs(
                batch["support_initial_obs"].reshape(B * S, -1),
                batch["support_args"].reshape(B * S, 4),
            )
            fn_g, _ = self.trans_enc.gather_arg_obs(
                batch["support_final_obs"].reshape(B * S, -1),
                batch["support_args"].reshape(B * S, 4),
            )
            in_g = in_g.view(B, S, 4)
            fn_g = fn_g.view(B, S, 4)
            va = va.view(B, S, 4)
            compat = torch.zeros((B, S, 4, 5), device=r_vec.device, dtype=torch.bool)
            compat[:, :, :, 0] = (fn_g == 1) & va
            compat[:, :, :, 1:5] = va.unsqueeze(2) & ((in_g.unsqueeze(2) == 0) | (in_g.unsqueeze(2) == fn_g.unsqueeze(3)))
            active_slot = (lawful.view(B, S, 1) > 0.5) & va & (fn_g != 0)
            step_compat = torch.where(active_slot.unsqueeze(-1), compat, torch.ones_like(compat))
            v_oh = F.one_hot(sup_v.clamp(0, MAX_LOCAL_VERBS - 1), num_classes=MAX_LOCAL_VERBS).bool()
            v_oh = v_oh & (sup_v >= 0).unsqueeze(-1) & (lawful > 0.5).unsqueeze(-1)
            per_v_step = torch.where(
                v_oh.unsqueeze(-1).unsqueeze(-1),
                step_compat.unsqueeze(2),
                torch.ones((B, S, MAX_LOCAL_VERBS, 4, 5), device=r_vec.device, dtype=torch.bool),
            )
            return r_vec, {"feas": per_v_step.all(dim=1), "seen": v_oh.float().sum(dim=1), "learned_bank": None}

        if self.organ_id == "C6_LEARNED_HYP":
            scores = self.hyp_scorer(r_vec) * lawful.unsqueeze(-1)
            v_s = sup_v.clamp(0, MAX_LOCAL_VERBS - 1)
            oh = F.one_hot(v_s, num_classes=MAX_LOCAL_VERBS).float() * ((sup_v >= 0).float() * lawful).unsqueeze(-1)  # [B, S, V]
            learned_bank = torch.einsum("bsv,bsd->bvd", oh, scores)
            cnts = oh.sum(dim=1).unsqueeze(-1)
            learned_bank = learned_bank / cnts.clamp(min=1.0)
            return r_vec, {"feas": None, "seen": oh.sum(dim=1), "learned_bank": learned_bank}

        raise ValueError(self.organ_id)

    def retrieve_for_verb(
        self,
        mem_aux: Mapping[str, Any],
        verb_idx: torch.Tensor,
        *,
        unkeyed_ablation: bool = False,
    ) -> Tuple[torch.Tensor, Optional[torch.Tensor]]:
        """Retrieve acquired representation (and exact coord probs if C6_EXACT_HYP) for `verb_idx [B]`."""
        B = verb_idx.shape[0]
        if self.organ_id == "C1_KEYED_EVIDENCE":
            r_vec = mem_aux["r_vec"]    # [B, S, D]
            sup_v = mem_aux["sup_v"]    # [B, S]
            lawful = mem_aux["lawful"]  # [B, S]
            if unkeyed_ablation:
                match = lawful
            else:
                match = ((sup_v == verb_idx.unsqueeze(1)) & (verb_idx.unsqueeze(1) >= 0)).float() * lawful
            vals = self.val_proj(r_vec)
            denom = match.sum(dim=1, keepdim=True).clamp(min=1.0)
            ret = torch.sum(vals * match.unsqueeze(-1), dim=1) / denom
            return ret, None

        if self.organ_id == "C2_TYPED_NONLINEAR":
            bank = mem_aux["bank"]
            q_k = self.trans_enc.query_verb_key(verb_idx)
            if unkeyed_ablation:
                ret_v = bank.mean(dim=1)
            else:
                safe = verb_idx.clamp(0, MAX_LOCAL_VERBS - 1)
                has = (verb_idx >= 0).float().unsqueeze(-1)
                ret_v = bank[torch.arange(B, device=bank.device), safe] * has
            return self.read_mlp(torch.cat([q_k, ret_v], dim=-1)), None

        if self.organ_id == "C3_BILINEAR":
            M_bil = mem_aux["M_bil"]  # [B, K, D]
            q_ok = self._ortho_keys(verb_idx)  # [B, K]
            raw_ret = torch.einsum("bk,bkd->bd", q_ok, M_bil)
            q_mod = torch.tanh(self.q_mod(self.trans_enc.query_verb_key(verb_idx)))
            return raw_ret * q_mod, None

        if self.organ_id == "C4_TENSOR_PRODUCT":
            M_tp = mem_aux["M_tp"]  # [B, K, D]
            q_ok = self._ortho_keys(verb_idx)
            unbound = torch.einsum("bk,bkd->bd", q_ok, M_tp)
            return self.tp_post(unbound), None

        if self.organ_id == "C5_KEYED_PLASTIC":
            P = mem_aux["P"]  # [B, D, K]
            q_ok = self._ortho_keys(verb_idx)
            ret = torch.bmm(P, q_ok.unsqueeze(-1)).squeeze(-1)
            return self.p_post(ret), None

        if self.organ_id in ("C6_EXACT_HYP", "C6_LEARNED_HYP"):
            safe = verb_idx.clamp(0, MAX_LOCAL_VERBS - 1)
            b_idx = torch.arange(B, device=verb_idx.device)
            if self.organ_id == "C6_EXACT_HYP":
                feas_v = mem_aux["feas"][b_idx, safe].float()  # [B, 4, 5]
                # Uniform probability over remaining consistent candidates (preserves exact uncertainty!)
                s = feas_v.sum(dim=-1, keepdim=True)
                unif = torch.full_like(feas_v, 0.2)
                probs = torch.where(s > 0.0, feas_v / s.clamp(min=1.0), unif)
                dummy = torch.zeros((B, self.d), device=verb_idx.device)
                return dummy, probs
            else:
                l_logits = mem_aux["learned_bank"][b_idx, safe].view(B, 4, 5)
                probs = torch.softmax(l_logits, dim=-1)
                dummy = torch.zeros((B, self.d), device=verb_idx.device)
                return dummy, probs

        raise ValueError(self.organ_id)

    def forward(
        self,
        batch: Mapping[str, Any],
        *,
        override_mem_aux: Optional[Mapping[str, Any]] = None,
        unkeyed_ablation: bool = False,
    ) -> Dict[str, Any]:
        if self.organ_id == "C0_AE01":
            return self._forward_c0(batch)

        _, mem_aux_local = self.acquire_representation(batch)
        mem_aux = override_mem_aux if override_mem_aux is not None else mem_aux_local

        B = batch["query_initial_obs"].shape[0]
        dev = batch["query_initial_obs"].device

        # Clause 1 retrieval
        ret1, exact_probs1 = self.retrieve_for_verb(mem_aux, batch["query_verb_idx"], unkeyed_ablation=unkeyed_ablation)
        if exact_probs1 is not None:
            local_logits1 = torch.log(exact_probs1.clamp(min=1e-7))
            local_probs1 = exact_probs1
        else:
            local_logits1 = self.coord_head(ret1).view(B, 4, 5)
            local_probs1 = torch.softmax(local_logits1, dim=-1)

        M_global = self.exact_exec.local_probs_to_global_matrix(local_probs1, batch["query_args"], n_containers=MAX_CONTAINERS)

        # Clause 2 algebraic composition if query has 2 clauses (`First F; then G`)
        has_c2 = batch["query_n_clauses"] >= 2
        if bool(has_c2.any()):
            ret2, exact_probs2 = self.retrieve_for_verb(mem_aux, batch["query_verb2_idx"], unkeyed_ablation=unkeyed_ablation)
            if exact_probs2 is not None:
                local_probs2 = exact_probs2
            else:
                local_probs2 = torch.softmax(self.coord_head(ret2).view(B, 4, 5), dim=-1)
            M2 = self.exact_exec.local_probs_to_global_matrix(local_probs2, batch["query_args2"], n_containers=MAX_CONTAINERS)
            M_comp = self.exact_exec.compose_global_matrices(M_global, M2)
            M_global = torch.where(has_c2.view(B, 1, 1), M_comp, M_global)

        c_mask = batch["query_container_mask"]
        q_in_emb = self.obs_emb_q(batch["query_initial_obs"]).reshape(B, -1)

        if self.executor_mode == "FX1":
            w_logits = self.exact_exec.execute_global_matrix(M_global, batch["query_initial_obs"])
        elif self.executor_mode == "FX3":
            exec_in = torch.cat([M_global.reshape(B, -1), q_in_emb], dim=-1)
            w_logits = self.learned_exec_mlp(exec_in).view(B, MAX_CONTAINERS, N_SYM_CLASSES)
        elif self.executor_mode == "FX4":
            args_oh = F.one_hot(batch["query_args"].clamp(0, 7), num_classes=8).float().reshape(B, -1)
            w_logits = self.fx4_direct_head(torch.cat([ret1, q_in_emb, args_oh], dim=-1)).view(B, MAX_CONTAINERS, N_SYM_CLASSES)
        else:
            raise ValueError(f"Unsupported executor_mode {self.executor_mode!r}")

        w_logits = w_logits * c_mask.unsqueeze(-1)
        rel_h_emb = self.obs_emb_q(torch.gather(batch["query_initial_obs"], 1, batch["query_rel_handle"].unsqueeze(-1)).squeeze(-1))
        rel_logits = self.rel_head(torch.cat([ret1, w_logits.reshape(B, -1), rel_h_emb], dim=-1))
        abstain_logit = self.abstain_head(torch.cat([ret1, local_probs1.reshape(B, -1)], dim=-1))

        return {
            "world_logits": w_logits,
            "rel_logits": rel_logits,
            "abstain_logit": abstain_logit,
            "local_coord_logits": local_logits1,
            "local_coord_probs": local_probs1,
            "global_transition_matrix": M_global,
            "retrieved_vec": ret1,
            "mem_aux": mem_aux_local,
        }
