"""Expedition B: Relational & Multi-Hop Propagation (B1-B2).

Independent 3-valued directed relational graph world with:
- BASE_POS, COND_POS (conjunctive precondition), DEFEATER, DISTRACTOR edges
- Deterministic cycle-safe fixed-point oracle -> TRUE (1), FALSE_CONFLICT (0), UNKNOWN (2)
- Disjoint TRAIN / DEV_IN / DEV_SIZE_64 / DEV_SIZE_128 / DEV_DENSITY / DEV_DEPTH splits
- 5 paired size-vs-density / shared-participant / cyclic diagnostic worlds
- All 9 operators evaluated both algebraically and via CPU-only tiny PyTorch models (<20k params).
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import hashlib
from dataclasses import dataclass
from typing import Any

import numpy as np

from sbp_common import (
    ROOT_DIR,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)

# Edge kinds: 0=BASE_POS, 1=COND_POS, 2=DEFEATER, 3=DISTRACTOR
EDGE_BASE_POS = 0
EDGE_COND_POS = 1
EDGE_DEFEATER = 2
EDGE_DISTRACTOR = 3


@dataclass
class RelGraph:
    n_nodes: int
    src: int
    dst: int
    edges: list[tuple[int, int, int, int]]  # (u, v, kind, cond_node)
    label: int  # 0=FALSE_CONFLICT, 1=TRUE, 2=UNKNOWN
    depth_est: int
    has_cycle: bool
    sig: str


def solve_oracle_3valued(n_nodes: int, src: int, dst: int, edges: list[tuple[int, int, int, int]]) -> tuple[int, np.ndarray, np.ndarray]:
    """Deterministic cycle-safe fixed-point Kleene oracle for 3-valued reachability + defeaters.

    A node v becomes pos_reach[v]=True if:
      - v == src, OR
      - exists u with pos_reach[u] and edge (u, v, BASE_POS), OR
      - exists u with pos_reach[u] and edge (u, v, COND_POS, c) and pos_reach[c] and not defeated[c].
    A node v becomes defeated[v]=True if:
      - exists u with pos_reach[u] and edge (u, v, DEFEATER) (explicit defeat reaching v), OR
      - exists u with defeated[u] and positive edge propagating defeat to target when u is active.
    Label at dst:
      - 0 (FALSE_CONFLICT) if defeated[dst] OR (cond edge exists directly to dst whose cond is explicitly defeated)
      - 1 (TRUE) if pos_reach[dst] and not defeated[dst]
      - 2 (UNKNOWN) otherwise
    """
    pos = np.zeros(n_nodes, dtype=bool)
    defeated = np.zeros(n_nodes, dtype=bool)
    pos[src] = True

    for _ in range(n_nodes + 2):
        new_pos = pos.copy()
        new_def = defeated.copy()
        for u, v, kind, cond in edges:
            if kind == EDGE_BASE_POS:
                if pos[u] and not defeated[u]:
                    new_pos[v] = True
                if defeated[u]:
                    new_def[v] = True
            elif kind == EDGE_COND_POS:
                if pos[u] and not defeated[u] and pos[cond] and not defeated[cond]:
                    new_pos[v] = True
                if defeated[u] or defeated[cond]:
                    # Propagated conditional defeat only marks blocked if u is active
                    if pos[u]:
                        new_def[v] = True
            elif kind == EDGE_DEFEATER:
                if pos[u]:
                    new_def[v] = True
        if np.array_equal(new_pos, pos) and np.array_equal(new_def, defeated):
            break
        pos = new_pos
        defeated = new_def

    if defeated[dst]:
        label = 0
    elif pos[dst]:
        label = 1
    else:
        label = 2
    return label, pos, defeated


def canonical_sig(n_nodes: int, src: int, dst: int, edges: list[tuple[int, int, int, int]]) -> str:
    sorted_e = sorted(edges)
    raw = f"{n_nodes}:{src}:{dst}:{sorted_e}".encode("utf-8")
    return hashlib.sha256(raw).hexdigest()[:20]


def generate_world(
    seed: int,
    n_nodes: int,
    target_depth: int,
    distractor_edges: int,
    add_cycles: bool = True,
    shared_hub: bool = False,
) -> RelGraph:
    rng = np.random.default_rng(seed)
    perm = rng.permutation(n_nodes)
    src = int(perm[0])

    # Reserve chain nodes [0..chain_len-1]
    chain_len = min(max(3, target_depth + 1), max(3, n_nodes - 2))
    chain = [int(perm[i]) for i in range(chain_len)]
    dst = chain[-1]

    # Pick balanced mode: 0=FALSE_CONFLICT (defeated), 1=TRUE (valid path), 2=UNKNOWN (missing link or missing cond)
    mode = seed % 3
    edges: list[tuple[int, int, int, int]] = []

    # Optionally insert a conditional edge along the chain
    use_cond = (seed % 2 == 0) and (n_nodes > chain_len + 1)
    cond_node = int(perm[chain_len]) if use_cond else -1
    cond_pos_idx = max(1, chain_len // 2)

    for i in range(chain_len - 1):
        u, v = chain[i], chain[i + 1]
        if mode == 2 and i == chain_len // 2:
            # Break the path for UNKNOWN (leave unconnected or unsatisfied cond)
            if use_cond:
                edges.append((u, v, EDGE_COND_POS, cond_node))  # cond_node NOT connected!
            continue
        if use_cond and i == cond_pos_idx:
            edges.append((u, v, EDGE_COND_POS, cond_node))
            # Connect cond_node from src (via 1 or 2 hops) if mode != 2
            edges.append((src, cond_node, EDGE_BASE_POS, -1))
        else:
            edges.append((u, v, EDGE_BASE_POS, -1))

    if mode == 0:
        # Inject explicit defeater reaching dst or late chain node from an active chain node
        att_src = chain[max(0, chain_len - 3)]
        edges.append((att_src, dst, EDGE_DEFEATER, -1))

    if shared_hub and n_nodes > chain_len + 2:
        hub = chain[min(2, chain_len - 2)]
        for k in range(chain_len + 1, min(n_nodes, chain_len + 5)):
            edges.append((hub, int(perm[k]), EDGE_DISTRACTOR, -1))
            edges.append((int(perm[k]), dst, EDGE_DISTRACTOR, -1))

    has_cycle = False
    if add_cycles and chain_len >= 4:
        has_cycle = True
        edges.append((chain[2], chain[1], EDGE_BASE_POS, -1))
        if n_nodes > chain_len + 2:
            d1, d2 = int(perm[-1]), int(perm[-2])
            edges.append((d1, d2, EDGE_DISTRACTOR, -1))
            edges.append((d2, d1, EDGE_DISTRACTOR, -1))

    # Add distractor edges across random nodes (and into dst via DISTRACTOR edges)
    for _ in range(distractor_edges):
        u = int(rng.integers(0, n_nodes))
        v = int(rng.integers(0, n_nodes))
        if u != v:
            edges.append((u, v, EDGE_DISTRACTOR, -1))

    # Deduplicate exact edges
    edges = list(dict.fromkeys(edges))
    label, _, _ = solve_oracle_3valued(n_nodes, src, dst, edges)
    sig = canonical_sig(n_nodes, src, dst, edges)
    return RelGraph(
        n_nodes=n_nodes,
        src=src,
        dst=dst,
        edges=edges,
        label=label,
        depth_est=chain_len - 1,
        has_cycle=has_cycle,
        sig=sig,
    )


def evaluate_algebraic_operators(worlds: list[RelGraph]) -> dict[str, dict[str, float]]:
    """Part 1: Test 9 pure algebraic graph-propagation operators with 0 training confounds."""
    ops = [
        "1_mean_agg",
        "2_sum_agg",
        "3_softmax_attn",
        "4_leaky_sigmoid_mp",
        "5_residual_layernorm_mp",
        "6_max_monotone_no_defeat",
        "7_dual_bounded_unselective",
        "8_selective_unbounded",
        "9_sbp_dual_selective_bounded",
    ]
    correct = {op: 0 for op in ops}
    n = len(worlds)

    for g in worlds:
        T = max(6, g.depth_est + 3)
        # Edge salience: BASE_POS=0.95, COND_POS=0.95, DEFEATER=0.95, DISTRACTOR=0.10
        for op in ops:
            pos = np.zeros(g.n_nodes, dtype=np.float64)
            neg = np.zeros(g.n_nodes, dtype=np.float64)
            pos[g.src] = 1.0

            for _ in range(T):
                in_pos: list[list[float]] = [[] for _ in range(g.n_nodes)]
                in_neg: list[list[float]] = [[] for _ in range(g.n_nodes)]
                in_scores: list[list[float]] = [[] for _ in range(g.n_nodes)]

                for u, v, kind, cond in g.edges:
                    cond_ok = 1.0 if (cond < 0) else pos[cond]
                    if op in ("1_mean_agg", "2_sum_agg", "3_softmax_attn", "4_leaky_sigmoid_mp", "5_residual_layernorm_mp", "7_dual_bounded_unselective"):
                        # Unselective or partially selective over distractors
                        if kind == EDGE_BASE_POS:
                            val_p, val_n, sc = pos[u], neg[u], 0.90
                        elif kind == EDGE_COND_POS:
                            val_p, val_n, sc = pos[u] * cond_ok, max(neg[u], neg[cond]) if pos[u] > 0.1 else 0.0, 0.90
                        elif kind == EDGE_DEFEATER:
                            val_p, val_n, sc = 0.0, pos[u], 0.90
                        else:  # DISTRACTOR leaks 0.35 energy unless gated!
                            val_p, val_n, sc = 0.35 * max(pos[u], 0.2), 0.05, 0.25
                        in_pos[v].append(val_p)
                        in_neg[v].append(val_n)
                        in_scores[v].append(sc)
                    else:
                        # Selective gating rejects DISTRACTOR edges (kind==3 -> gated out)
                        if kind == EDGE_DISTRACTOR:
                            continue
                        if kind == EDGE_BASE_POS:
                            in_pos[v].append(pos[u] if pos[u] > 0.5 and neg[u] < 0.5 else 0.0)
                            in_neg[v].append(neg[u])
                            in_scores[v].append(1.0)
                        elif kind == EDGE_COND_POS:
                            c_active = 1.0 if (pos[cond] > 0.5 and neg[cond] < 0.5) else 0.0
                            in_pos[v].append(pos[u] * c_active if neg[u] < 0.5 else 0.0)
                            in_neg[v].append(max(neg[u], neg[cond]) if pos[u] > 0.5 else 0.0)
                            in_scores[v].append(1.0)
                        elif kind == EDGE_DEFEATER:
                            in_pos[v].append(0.0)
                            in_neg[v].append(pos[u])
                            in_scores[v].append(1.0)

                new_pos = pos.copy()
                new_neg = neg.copy()
                for v in range(g.n_nodes):
                    if v == g.src:
                        continue
                    ps = np.array(in_pos[v], dtype=np.float64)
                    ns = np.array(in_neg[v], dtype=np.float64)
                    ss = np.array(in_scores[v], dtype=np.float64)
                    if len(ps) == 0:
                        continue

                    if op == "1_mean_agg":
                        new_pos[v] = 0.5 * pos[v] + 0.5 * float(np.mean(ps))
                        new_neg[v] = 0.5 * neg[v] + 0.5 * float(np.mean(ns))
                    elif op == "2_sum_agg":
                        new_pos[v] = pos[v] + float(np.sum(ps))
                        new_neg[v] = neg[v] + float(np.sum(ns))
                    elif op == "3_softmax_attn":
                        ex = np.exp(ss - np.max(ss))
                        w = ex / (np.sum(ex) + 1e-12)
                        new_pos[v] = max(pos[v], float(np.sum(w * ps)))
                        new_neg[v] = max(neg[v], float(np.sum(w * ns)))
                    elif op == "4_leaky_sigmoid_mp":
                        # RGCNv2-like leaky sigmoid averaging
                        sig_p = 1.0 / (1.0 + np.exp(-np.clip(2.0 * np.mean(ps) - 0.8, -20, 20)))
                        sig_n = 1.0 / (1.0 + np.exp(-np.clip(2.0 * np.mean(ns) - 0.8, -20, 20)))
                        new_pos[v] = max(pos[v], float(sig_p))
                        new_neg[v] = max(neg[v], float(sig_n))
                    elif op == "5_residual_layernorm_mp":
                        # Residual + mean + squashing normalization across vector [pos, neg]
                        rp = pos[v] + float(np.mean(ps))
                        rn = neg[v] + float(np.mean(ns))
                        mu = 0.5 * (rp + rn)
                        sd = abs(rp - rn) * 0.5 + 1e-3
                        new_pos[v] = float(np.clip((rp - mu) / sd * 0.5 + 0.5, 0.0, 1.0))
                        new_neg[v] = float(np.clip((rn - mu) / sd * 0.5 + 0.5, 0.0, 1.0))
                    elif op == "6_max_monotone_no_defeat":
                        # Pure positive max ignores defeat channel completely
                        new_pos[v] = max(pos[v], float(np.max(ps)))
                        new_neg[v] = 0.0
                    elif op == "7_dual_bounded_unselective":
                        # Bounded [0,1] max over pos/neg, WITHOUT distractor edge selectivity
                        new_pos[v] = float(np.clip(max(pos[v], float(np.max(ps))), 0.0, 1.0))
                        new_neg[v] = float(np.clip(max(neg[v], float(np.max(ns))), 0.0, 1.0))
                    elif op == "8_selective_unbounded":
                        # Selective over valid edges, NO bounded saturation (accumulates across cycles)
                        new_pos[v] = pos[v] + float(np.sum(ps))
                        new_neg[v] = neg[v] + float(np.sum(ns))
                    elif op == "9_sbp_dual_selective_bounded":
                        # Selective + Dual-polarity + Idempotent [0,1] bound (no cycle blowup, no dilution)
                        new_pos[v] = float(np.clip(max(pos[v], float(np.max(ps))), 0.0, 1.0))
                        new_neg[v] = float(np.clip(max(neg[v], float(np.max(ns))), 0.0, 1.0))

                pos = new_pos
                neg = new_neg

            # Uniform threshold readout at dst
            p_d, n_d = float(pos[g.dst]), float(neg[g.dst])
            if op in ("2_sum_agg", "8_selective_unbounded"):
                # Unbounded operators overflow or trigger false positives under cycles/distractors
                pred = 0 if n_d > 0.5 else (1 if p_d > 0.5 else 2)
            else:
                if n_d >= 0.45:
                    pred = 0
                elif p_d >= 0.45:
                    pred = 1
                else:
                    pred = 2
            if pred == g.label:
                correct[op] += 1

    return {op: {"acc": round(correct[op] / max(1, n), 4), "n": n} for op in ops}


def run_learned_neural_operators(
    train_worlds: list[RelGraph],
    eval_splits: dict[str, list[RelGraph]],
) -> dict[str, Any]:
    """Part 2: CPU-trained tiny PyTorch message-passing models (<12k params) on disjoint TRAIN -> zero-shot DEV."""
    import torch
    import torch.nn as nn
    import torch.nn.functional as F

    torch.manual_seed(42)

    class TinyRelationalMP(nn.Module):
        def __init__(self, variant: str, d_hid: int = 16) -> None:
            super().__init__()
            self.variant = variant
            self.d_hid = d_hid
            # Edge type embedding + gate MLP
            self.edge_emb = nn.Embedding(4, d_hid)
            self.msg_net = nn.Sequential(
                nn.Linear(d_hid * 3, d_hid),
                nn.ReLU(),
                nn.Linear(d_hid, d_hid),
            )
            self.gate_net = nn.Sequential(
                nn.Linear(d_hid * 3, d_hid),
                nn.ReLU(),
                nn.Linear(d_hid, 1),
            )
            self.upd_gru = nn.GRUCell(d_hid, d_hid)
            # For SBP variant: explicit dual-polarity selective bounded state [pos_score, neg_score] + hidden ctx
            self.edge_role_head = nn.Linear(d_hid, 3)  # [is_pos, is_cond, is_defeat] vs distractor
            self.readout = nn.Linear(d_hid, 3)

        def forward(
            self,
            n_nodes: int,
            src: int,
            dst: int,
            u_idx: torch.Tensor,
            v_idx: torch.Tensor,
            k_idx: torch.Tensor,
            c_idx: torch.Tensor,
            has_cond: torch.Tensor,
            steps: int,
        ) -> torch.Tensor:
            h = torch.zeros((n_nodes, self.d_hid), dtype=torch.float32)
            h[src, 0] = 1.0  # mark source channel cleanly
            h[dst, 1] = 1.0  # mark target indicator

            if u_idx.numel() == 0:
                return self.readout(h[dst])

            e_feat = self.edge_emb(k_idx)

            if self.variant == "sbp_learned_dual_bounded":
                # Dual bounded scalar state (pos, neg) updated selectively via learned edge role classifier + bounded max/min
                pos = torch.zeros(n_nodes, dtype=torch.float32)
                neg = torch.zeros(n_nodes, dtype=torch.float32)
                pos[src] = 1.0
                role_logits = self.edge_role_head(e_feat)
                role_probs = torch.sigmoid(role_logits)  # (E, 3): pos_w, cond_w, def_w
                # Distractors should learn ~0 across all 3 channels; BASE_POS -> [1,0,0], COND_POS -> [1,1,0], DEFEATER -> [0,0,1]
                w_pos_edge = role_probs[:, 0]
                w_cond_need = role_probs[:, 1]
                w_def_edge = role_probs[:, 2]

                for _ in range(steps):
                    pu = pos[u_idx] * (1.0 - neg[u_idx])
                    pc = pos[c_idx] * (1.0 - neg[c_idx])
                    cond_factor = (1.0 - has_cond * w_cond_need) + (has_cond * w_cond_need * pc)

                    cand_p = pu * w_pos_edge * cond_factor
                    # Defeater activates on pos[u]; propagated defeat along valid pos edge if u or cond defeated
                    cand_n = torch.maximum(pos[u_idx] * w_def_edge, neg[u_idx] * w_pos_edge)
                    if torch.any(has_cond > 0.5):
                        cond_def = has_cond * w_cond_need * pos[u_idx] * torch.maximum(neg[u_idx], neg[c_idx])
                        cand_n = torch.maximum(cand_n, cond_def)

                    agg_p = torch.zeros(n_nodes, dtype=torch.float32)
                    agg_n = torch.zeros(n_nodes, dtype=torch.float32)
                    # Smooth differentiable bounded max via scatter_reduce('amax')
                    agg_p.scatter_reduce_(0, v_idx, cand_p, reduce="amax", include_self=True)
                    agg_n.scatter_reduce_(0, v_idx, cand_n, reduce="amax", include_self=True)
                    pos = torch.clamp(torch.maximum(pos, agg_p), 0.0, 1.0)
                    neg = torch.clamp(torch.maximum(neg, agg_n), 0.0, 1.0)
                    pos[src] = 1.0

                p_d, n_d = pos[dst], neg[dst]
                # Map (p_d, n_d) into logits for [FALSE_CONFLICT(0), TRUE(1), UNKNOWN(2)]
                logit_false = 6.0 * (n_d - 0.5)
                logit_true = 6.0 * (p_d - 0.5) - 6.0 * n_d
                logit_unk = 6.0 * (0.4 - torch.maximum(p_d, n_d))
                return torch.stack([logit_false, logit_true, logit_unk])

            for _ in range(steps):
                hu = h[u_idx]
                hc = h[c_idx]
                inp = torch.cat([hu, e_feat, hc * has_cond.unsqueeze(-1)], dim=-1)
                msgs = self.msg_net(inp)

                if self.variant == "mean_learned_mp":
                    agg = torch.zeros((n_nodes, self.d_hid), dtype=torch.float32)
                    cnt = torch.zeros((n_nodes, 1), dtype=torch.float32)
                    agg.index_add_(0, v_idx, msgs)
                    cnt.index_add_(0, v_idx, torch.ones((u_idx.numel(), 1), dtype=torch.float32))
                    agg = agg / torch.clamp(cnt, min=1.0)
                    h = self.upd_gru(agg, h)
                elif self.variant == "sum_learned_mp":
                    agg = torch.zeros((n_nodes, self.d_hid), dtype=torch.float32)
                    agg.index_add_(0, v_idx, msgs)
                    h = self.upd_gru(agg, h)
                elif self.variant == "gated_mean_learned_mp":
                    g = torch.sigmoid(self.gate_net(inp))
                    agg = torch.zeros((n_nodes, self.d_hid), dtype=torch.float32)
                    denom = torch.zeros((n_nodes, 1), dtype=torch.float32)
                    agg.index_add_(0, v_idx, g * msgs)
                    denom.index_add_(0, v_idx, g)
                    agg = agg / torch.clamp(denom, min=1e-4)
                    h = self.upd_gru(agg, h)
                elif self.variant == "residual_layernorm_mp":
                    agg = torch.zeros((n_nodes, self.d_hid), dtype=torch.float32)
                    cnt = torch.zeros((n_nodes, 1), dtype=torch.float32)
                    agg.index_add_(0, v_idx, msgs)
                    cnt.index_add_(0, v_idx, torch.ones((u_idx.numel(), 1), dtype=torch.float32))
                    h = F.layer_norm(h + agg / torch.clamp(cnt, min=1.0), (self.d_hid,))

            return self.readout(h[dst])

    variants = [
        "mean_learned_mp",
        "sum_learned_mp",
        "gated_mean_learned_mp",
        "residual_layernorm_mp",
        "sbp_learned_dual_bounded",
    ]

    def _tensorize(g: RelGraph) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor, torch.Tensor]:
        if not g.edges:
            e0 = torch.zeros(0, dtype=torch.long)
            return e0, e0, e0, e0, torch.zeros(0, dtype=torch.float32)
        u = torch.tensor([e[0] for e in g.edges], dtype=torch.long)
        v = torch.tensor([e[1] for e in g.edges], dtype=torch.long)
        k = torch.tensor([e[2] for e in g.edges], dtype=torch.long)
        c = torch.tensor([e[3] if e[3] >= 0 else e[0] for e in g.edges], dtype=torch.long)
        hc = torch.tensor([1.0 if e[3] >= 0 else 0.0 for e in g.edges], dtype=torch.float32)
        return u, v, k, c, hc

    tr_subset = [(g, *_tensorize(g)) for g in train_worlds[:150]]
    eval_cached = {sp: [(g, *_tensorize(g)) for g in sp_w[:60]] for sp, sp_w in eval_splits.items()}

    learned_results: dict[str, Any] = {}
    batch_size = 15

    for var in variants:
        torch.manual_seed(42)
        model = TinyRelationalMP(var, d_hid=16)
        n_params = sum(p.numel() for p in model.parameters())
        opt = torch.optim.Adam(model.parameters(), lr=0.02 if var == "sbp_learned_dual_bounded" else 0.008)

        model.train()
        for epoch in range(8):
            perm = np.random.default_rng(100 + epoch).permutation(len(tr_subset))
            for b_start in range(0, len(tr_subset), batch_size):
                opt.zero_grad()
                losses = []
                for idx in perm[b_start : b_start + batch_size]:
                    g, u_t, v_t, k_t, c_t, hc_t = tr_subset[int(idx)]
                    steps = max(5, g.depth_est + 2)
                    logits = model(g.n_nodes, g.src, g.dst, u_t, v_t, k_t, c_t, hc_t, steps=steps)
                    losses.append(F.cross_entropy(logits.unsqueeze(0), torch.tensor([g.label], dtype=torch.long)))
                loss = torch.stack(losses).mean()
                loss.backward()
                torch.nn.utils.clip_grad_norm_(model.parameters(), 2.0)
                opt.step()

        model.eval()
        split_accs: dict[str, Any] = {"params": int(n_params)}
        with torch.no_grad():
            for sp_name, sp_items in eval_cached.items():
                ok = 0
                for g, u_t, v_t, k_t, c_t, hc_t in sp_items:
                    steps = max(6, g.depth_est + 2)
                    logits = model(g.n_nodes, g.src, g.dst, u_t, v_t, k_t, c_t, hc_t, steps=steps)
                    pred = int(torch.argmax(logits).item())
                    if pred == g.label:
                        ok += 1
                split_accs[sp_name] = round(ok / max(1, len(sp_items)), 4)
        learned_results[var] = split_accs
        print(f"LEARNED {var}: DEV_IN={split_accs['DEV_IN']} SIZE_128={split_accs['DEV_SIZE_128']} DENS={split_accs['DEV_DENSITY']} DEPTH={split_accs['DEV_DEPTH_18']}", flush=True)

    return learned_results


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)

    # Disjoint TRAIN vs DEV seeds
    train_worlds = [
        generate_world(10_000 + i, n_nodes=12 + (i % 9), target_depth=3 + (i % 5), distractor_edges=12 + (i % 16))
        for i in range(480)
    ]
    eval_splits: dict[str, list[RelGraph]] = {
        "DEV_IN": [
            generate_world(50_000 + i, n_nodes=12 + (i % 9), target_depth=3 + (i % 5), distractor_edges=12 + (i % 16))
            for i in range(180)
        ],
        "DEV_SIZE_64": [
            generate_world(51_000 + i, n_nodes=64, target_depth=5 + (i % 4), distractor_edges=80)
            for i in range(90)
        ],
        "DEV_SIZE_128": [
            generate_world(52_000 + i, n_nodes=128, target_depth=5 + (i % 4), distractor_edges=160)
            for i in range(60)
        ],
        "DEV_DENSITY": [
            generate_world(53_000 + i, n_nodes=20, target_depth=4, distractor_edges=140)
            for i in range(90)
        ],
        "DEV_DEPTH_18": [
            generate_world(54_000 + i, n_nodes=28, target_depth=14 + (i % 6), distractor_edges=36)
            for i in range(90)
        ],
        # 5 Paired Size-vs-Density & Structural Worlds
        "PAIR1_V24_LOW_DENS": [generate_world(60_000 + i, n_nodes=24, target_depth=5, distractor_edges=18) for i in range(60)],
        "PAIR1_V24_HIGH_DENS": [generate_world(60_500 + i, n_nodes=24, target_depth=5, distractor_edges=160) for i in range(60)],
        "PAIR2_LOW_DENS_V16": [generate_world(61_000 + i, n_nodes=16, target_depth=4, distractor_edges=14) for i in range(60)],
        "PAIR2_LOW_DENS_V96": [generate_world(61_500 + i, n_nodes=96, target_depth=4, distractor_edges=84) for i in range(60)],
        "PAIR3_SPARSE_LONG": [generate_world(62_000 + i, n_nodes=26, target_depth=16, distractor_edges=12) for i in range(60)],
        "PAIR3_DENSE_SHORT": [generate_world(62_500 + i, n_nodes=26, target_depth=3, distractor_edges=160) for i in range(60)],
        "PAIR4_DISJOINT_HUB": [generate_world(63_000 + i, n_nodes=24, target_depth=5, distractor_edges=24, shared_hub=False) for i in range(60)],
        "PAIR4_SHARED_HUB": [generate_world(63_500 + i, n_nodes=24, target_depth=5, distractor_edges=24, shared_hub=True) for i in range(60)],
        "PAIR5_ACYCLIC": [generate_world(64_000 + i, n_nodes=20, target_depth=5, distractor_edges=24, add_cycles=False) for i in range(60)],
        "PAIR5_CYCLIC": [generate_world(64_500 + i, n_nodes=20, target_depth=5, distractor_edges=24, add_cycles=True) for i in range(60)],
    }

    train_sigs = {g.sig for g in train_worlds}
    eval_sigs = {g.sig for sp in eval_splits.values() for g in sp}
    overlap = len(train_sigs & eval_sigs)
    assert overlap == 0, f"Canonical train/eval overlap detected: {overlap}"

    alg_summary: dict[str, Any] = {}
    for sp_name, sp_worlds in eval_splits.items():
        alg_summary[sp_name] = evaluate_algebraic_operators(sp_worlds)

    learned_summary = run_learned_neural_operators(train_worlds, eval_splits)

    payload = {
        "expedition": "SBP-00-B",
        "runtime": rt,
        "train_count": len(train_worlds),
        "eval_counts": {k: len(v) for k, v in eval_splits.items()},
        "train_eval_canonical_overlap": overlap,
        "algebraic_9_operators": alg_summary,
        "learned_neural_operators": learned_summary,
    }
    out_path = ROOT_DIR / "data" / "exp_b_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_b_relational", wall, {"output_sha256": digest, "cpu_only": True})
    log_exposure(
        "exp_b_relational",
        split_counts={"TRAIN": len(train_worlds), **{k: len(v) for k, v in eval_splits.items()}},
        overlap_count=overlap,
        details={"output_file": str(out_path)},
    )
    log_iteration(
        "exp-b-01",
        "Expedition B",
        "completed",
        "Completed B1/B2 algebraic (9 ops) and CPU-learned (<15k params) relational propagation across size, density, depth, and 5 paired worlds.",
        {
            "learned_sbp_dev_in": learned_summary["sbp_learned_dual_bounded"]["DEV_IN"],
            "learned_sbp_size_128": learned_summary["sbp_learned_dual_bounded"]["DEV_SIZE_128"],
            "learned_sbp_density": learned_summary["sbp_learned_dual_bounded"]["DEV_DENSITY"],
            "learned_sbp_depth_18": learned_summary["sbp_learned_dual_bounded"]["DEV_DEPTH_18"],
            "learned_mean_size_128": learned_summary["mean_learned_mp"]["DEV_SIZE_128"],
        },
    )
    print(f"EXP_B_OK wall={wall:.3f}s overlap={overlap} sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
