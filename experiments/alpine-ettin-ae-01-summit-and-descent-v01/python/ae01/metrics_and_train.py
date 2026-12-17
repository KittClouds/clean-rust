"""Evaluation metrics, paired episode bootstrap, and GPU/CPU training loop for AE-01."""

from __future__ import annotations

import ctypes
import math
import os
import random
import time
from dataclasses import asdict, dataclass
from typing import Any, Callable, Dict, Iterable, List, Mapping, Optional, Sequence, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from .specimens import AEBaseSpecimen
from .vocab_and_encoding import MAX_CONTAINERS, N_REL_CLASSES, N_SYM_CLASSES, collate_episode_batch


def get_peak_rss_mib() -> float:
    """Return process peak resident set size (MiB) using Windows PSAPI or POSIX resource."""
    if os.name == "nt":
        import ctypes.wintypes as wt

        class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
            _fields_ = [
                ("cb", wt.DWORD),
                ("PageFaultCount", wt.DWORD),
                ("PeakWorkingSetSize", ctypes.c_size_t),
                ("WorkingSetSize", ctypes.c_size_t),
                ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPagedPoolUsage", ctypes.c_size_t),
                ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                ("PagefileUsage", ctypes.c_size_t),
                ("PeakPagefileUsage", ctypes.c_size_t),
            ]

        k32 = ctypes.windll.kernel32
        psapi = ctypes.windll.psapi
        k32.GetCurrentProcess.restype = wt.HANDLE
        psapi.GetProcessMemoryInfo.argtypes = [wt.HANDLE, ctypes.POINTER(PROCESS_MEMORY_COUNTERS), wt.DWORD]
        psapi.GetProcessMemoryInfo.restype = wt.BOOL

        counters = PROCESS_MEMORY_COUNTERS()
        counters.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
        handle = k32.GetCurrentProcess()
        if psapi.GetProcessMemoryInfo(handle, ctypes.byref(counters), counters.cb):
            return float(counters.PeakWorkingSetSize) / (1024.0 * 1024.0)
        return 0.0
    import resource

    usage = resource.getrusage(resource.RUSAGE_SELF)
    return float(usage.ru_maxrss) / 1024.0


@dataclass
class EpisodeEvalMetrics:
    world_exact_match: float
    per_container_acc: float
    clipped_nll: float
    brier_score: float
    rel_tristate_acc: float
    abstain_auroc: float
    selective_coverage: float
    selective_risk: float
    n_episodes: int
    n_world_episodes: int
    n_rel_episodes: int


@dataclass
class TrainConfig:
    epochs: int = 10
    batch_size: int = 32
    lr: float = 1e-3
    weight_decay: float = 1e-2
    lr_schedule: str = "cosine"  # "cosine" | "step" | "none"
    grad_clip: float = 1.0
    use_amp: bool = False
    seed: int = 42
    device: str = "cuda" if torch.cuda.is_available() else "cpu"
    abstain_loss_weight: float = 0.25
    rel_loss_weight: float = 1.0


@dataclass
class TrainRunStats:
    seed: int
    device: str
    wall_time_s: float
    cpu_time_s: float
    peak_vram_mib: float
    peak_rss_mib: float
    trainable_params: int
    active_state_bytes: int
    final_loss: float
    loss_history: List[float]


def compute_loss(
    preds: Mapping[str, torch.Tensor],
    batch: Mapping[str, Any],
    *,
    abstain_weight: float = 0.25,
    rel_weight: float = 1.0,
) -> torch.Tensor:
    """Compute masked multi-head loss across EXECUTION world states, RELATIONAL, and ABSTAIN."""
    world_logits = preds["world_logits"]  # [B, C, 7]
    rel_logits = preds["rel_logits"]      # [B, 3]
    abstain_logit = preds["abstain_logit"].squeeze(-1)  # [B]

    B, C, K = world_logits.shape
    c_mask = batch["query_container_mask"] * batch["target_has_world"].unsqueeze(-1)  # [B, C]
    ce_world = F.cross_entropy(
        world_logits.view(B * C, K),
        batch["target_world"].view(B * C),
        reduction="none",
    ).view(B, C)
    world_denom = c_mask.sum().clamp(min=1.0)
    loss_world = (ce_world * c_mask).sum() / world_denom
    if float(batch["target_has_world"].sum().item()) == 0.0:
        loss_world = loss_world * 0.0

    rel_mask = batch["target_has_rel"]
    ce_rel = F.cross_entropy(rel_logits, batch["target_rel"], reduction="none")
    rel_denom = rel_mask.sum().clamp(min=1.0)
    loss_rel = (ce_rel * rel_mask).sum() / rel_denom
    if float(rel_mask.sum().item()) == 0.0:
        loss_rel = loss_rel * 0.0

    loss_abstain = F.binary_cross_entropy_with_logits(abstain_logit, batch["target_abstain"])
    return loss_world + rel_weight * loss_rel + abstain_weight * loss_abstain


def _compute_auroc(labels: np.ndarray, scores: np.ndarray) -> float:
    """Exact rank-based ROC AUC; returns 0.5 if only one class is present."""
    pos = scores[labels == 1]
    neg = scores[labels == 0]
    if len(pos) == 0 or len(neg) == 0:
        return 0.5
    # Mann-Whitney U with tie averaging
    all_scores = np.concatenate([pos, neg])
    order = np.argsort(all_scores, kind="mergesort")
    ranks = np.empty_like(order, dtype=np.float64)
    sorted_scores = all_scores[order]
    n = len(sorted_scores)
    i = 0
    while i < n:
        j = i
        while j + 1 < n and sorted_scores[j + 1] == sorted_scores[i]:
            j += 1
        avg_rank = 0.5 * (i + j) + 1.0
        ranks[order[i : j + 1]] = avg_rank
        i = j + 1
    n_pos = len(pos)
    n_neg = len(neg)
    sum_pos_ranks = ranks[:n_pos].sum()
    return float((sum_pos_ranks - n_pos * (n_pos + 1) / 2.0) / (n_pos * n_neg))


@torch.no_grad()
def compute_batch_metrics(
    preds: Mapping[str, torch.Tensor],
    batch: Mapping[str, Any],
    *,
    clip_eps: float = 1e-6,
    abstain_threshold: float = 0.5,
) -> Tuple[EpisodeEvalMetrics, List[float]]:
    """Compute full AE-01 evaluation metrics and per-episode exactness vector."""
    world_probs = torch.softmax(preds["world_logits"], dim=-1).clamp(min=clip_eps, max=1.0 - clip_eps)
    rel_probs = torch.softmax(preds["rel_logits"], dim=-1).clamp(min=clip_eps, max=1.0 - clip_eps)
    abstain_probs = torch.sigmoid(preds["abstain_logit"].squeeze(-1)).detach().cpu().numpy()

    world_pred = world_probs.argmax(dim=-1).detach().cpu().numpy()  # [B, C]
    world_probs_np = world_probs.detach().cpu().numpy()
    rel_probs_np = rel_probs.detach().cpu().numpy()
    rel_pred = rel_probs_np.argmax(axis=-1)

    c_mask = batch["query_container_mask"].detach().cpu().numpy()
    n_cont = batch["n_containers"].detach().cpu().numpy()
    t_world = batch["target_world"].detach().cpu().numpy()
    has_world = batch["target_has_world"].detach().cpu().numpy()
    t_rel = batch["target_rel"].detach().cpu().numpy()
    has_rel = batch["target_has_rel"].detach().cpu().numpy()
    identifiable = batch["target_identifiable"].detach().cpu().numpy().astype(np.int32)
    expected_worlds_list = batch.get("target_expected_worlds")

    B = world_pred.shape[0]
    exact_vec: List[float] = []
    container_correct = 0
    container_total = 0
    nll_sum = 0.0
    nll_count = 0
    brier_sum = 0.0
    brier_count = 0
    rel_correct = 0
    rel_total = 0

    for b in range(B):
        nc = int(n_cont[b])
        ep_ok = 0.0
        if has_world[b] > 0.5 and nc > 0:
            pred_slice = world_pred[b, :nc].tolist()
            if expected_worlds_list is not None and expected_worlds_list[b]:
                ep_ok = 1.0 if any(pred_slice == list(w[:nc]) for w in expected_worlds_list[b]) else 0.0
            else:
                ep_ok = 1.0 if pred_slice == t_world[b, :nc].tolist() else 0.0

            for c in range(nc):
                if c_mask[b, c] > 0.5:
                    y_c = int(t_world[b, c])
                    container_total += 1
                    if int(world_pred[b, c]) == y_c:
                        container_correct += 1
                    p_vec = world_probs_np[b, c]
                    nll_sum += -math.log(float(p_vec[y_c]))
                    nll_count += 1
                    oh = np.zeros((N_SYM_CLASSES,), dtype=np.float64)
                    oh[y_c] = 1.0
                    brier_sum += float(np.sum((p_vec - oh) ** 2))
                    brier_count += 1
        elif has_rel[b] > 0.5:
            ep_ok = 1.0 if int(rel_pred[b]) == int(t_rel[b]) else 0.0

        if has_rel[b] > 0.5:
            y_r = int(t_rel[b])
            rel_total += 1
            if int(rel_pred[b]) == y_r:
                rel_correct += 1
            p_r = rel_probs_np[b]
            nll_sum += -math.log(float(p_r[y_r]))
            nll_count += 1
            oh_r = np.zeros((N_REL_CLASSES,), dtype=np.float64)
            oh_r[y_r] = 1.0
            brier_sum += float(np.sum((p_r - oh_r) ** 2))
            brier_count += 1

        exact_vec.append(ep_ok)

    ambiguous_labels = 1 - identifiable
    auroc = _compute_auroc(ambiguous_labels, abstain_probs)

    accepted = abstain_probs < abstain_threshold
    sel_cov = float(np.mean(accepted)) if B > 0 else 0.0
    if np.any(accepted):
        exact_arr = np.asarray(exact_vec, dtype=np.float64)
        sel_risk = float(1.0 - np.mean(exact_arr[accepted]))
    else:
        sel_risk = 0.0

    n_world_eps = int(np.sum(has_world > 0.5))
    world_exact = (
        float(np.mean([exact_vec[i] for i in range(B) if has_world[i] > 0.5]))
        if n_world_eps > 0
        else 0.0
    )

    metrics = EpisodeEvalMetrics(
        world_exact_match=world_exact,
        per_container_acc=(container_correct / container_total) if container_total > 0 else 0.0,
        clipped_nll=(nll_sum / nll_count) if nll_count > 0 else 0.0,
        brier_score=(brier_sum / brier_count) if brier_count > 0 else 0.0,
        rel_tristate_acc=(rel_correct / rel_total) if rel_total > 0 else 0.0,
        abstain_auroc=auroc,
        selective_coverage=sel_cov,
        selective_risk=sel_risk,
        n_episodes=B,
        n_world_episodes=n_world_eps,
        n_rel_episodes=rel_total,
    )
    return metrics, exact_vec


def paired_episode_bootstrap(
    scores_a: Sequence[float],
    scores_b: Sequence[float],
    *,
    n_resamples: int = 2000,
    seed: int = 0,
) -> Dict[str, float]:
    """Paired episode bootstrap comparing `scores_a - scores_b` over `>= 2,000` resamples."""
    if n_resamples < 2000:
        raise ValueError(f"n_resamples must be >= 2000 per AE-01 statistical plan, got {n_resamples}")
    a = np.asarray(scores_a, dtype=np.float64)
    b = np.asarray(scores_b, dtype=np.float64)
    if a.shape != b.shape or a.ndim != 1 or len(a) == 0:
        raise ValueError("scores_a and scores_b must be non-empty 1D sequences of identical length")

    diffs = a - b
    n = len(diffs)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n, size=(n_resamples, n))
    boot_means = diffs[idx].mean(axis=1)

    obs_diff = float(diffs.mean())
    ci_low, ci_high = np.percentile(boot_means, [2.5, 97.5])
    # Two-sided p-value against zero delta
    p_le0 = float(np.mean(boot_means <= 0.0))
    p_ge0 = float(np.mean(boot_means >= 0.0))
    p_val = min(1.0, 2.0 * min(p_le0, p_ge0))
    return {
        "mean_delta": obs_diff,
        "ci_low": float(ci_low),
        "ci_high": float(ci_high),
        "p_value": float(p_val),
        "n_episodes": float(n),
        "n_resamples": float(n_resamples),
    }


def _set_seed(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)


def precollate_dataset(
    episodes: Sequence[Mapping[str, Any]],
    *,
    vocab: Any,
    mode: str = "D0_RAW",
    diagnostic_known_meanings: Optional[Mapping[str, str]] = None,
    include_targets: bool = True,
    device: Optional[torch.device | str] = None,
) -> Dict[str, Any]:
    """Collate an entire split once into tensors on `device` to avoid repeated CPU tokenization."""
    return collate_episode_batch(
        episodes,
        vocab=vocab,
        mode=mode,
        deliver_due_feedback=True,
        diagnostic_known_meanings=diagnostic_known_meanings,
        include_targets=include_targets,
        device=device,
    )


def slice_batch(full_batch: Mapping[str, Any], idx: Sequence[int] | torch.Tensor) -> Dict[str, Any]:
    """Slice a pre-collated batch dictionary by index vector."""
    if isinstance(idx, torch.Tensor):
        idx_t = idx
        idx_py = None
    else:
        idx_py = list(idx)
        first_tensor = next(v for v in full_batch.values() if isinstance(v, torch.Tensor))
        idx_t = torch.tensor(idx_py, dtype=torch.long, device=first_tensor.device)
    out: Dict[str, Any] = {}
    for k, v in full_batch.items():
        if isinstance(v, torch.Tensor):
            out[k] = v.index_select(0, idx_t)
        elif isinstance(v, list):
            if idx_py is None:
                idx_py = idx_t.detach().cpu().tolist()
            out[k] = [v[i] for i in idx_py]
        else:
            out[k] = v
    return out


@torch.no_grad()
def evaluate_specimen(
    specimen: AEBaseSpecimen,
    episodes_or_batch: Sequence[Mapping[str, Any]] | Mapping[str, Any],
    *,
    batch_size: int = 256,
    mode: str = "D0_RAW",
    diagnostic_known_meanings: Optional[Mapping[str, str]] = None,
    device: Optional[torch.device | str] = None,
) -> Tuple[EpisodeEvalMetrics, List[float]]:
    """Evaluate a specimen cleanly over episodes or a pre-collated batch."""
    was_training = specimen.training
    specimen.eval()
    dev = torch.device(device) if device is not None else next(specimen.parameters()).device
    specimen = specimen.to(dev)

    if isinstance(episodes_or_batch, Mapping):
        full_batch = episodes_or_batch
    else:
        full_batch = precollate_dataset(
            episodes_or_batch,
            vocab=specimen.vocab,
            mode=mode,
            diagnostic_known_meanings=diagnostic_known_meanings,
            include_targets=True,
            device=dev,
        )

    n = int(full_batch["n_containers"].shape[0])
    if n <= batch_size:
        preds = specimen(full_batch)
        metrics, exact_vec = compute_batch_metrics(preds, full_batch)
    else:
        world_logits_all = []
        rel_logits_all = []
        abstain_logits_all = []
        for s in range(0, n, batch_size):
            sb = slice_batch(full_batch, list(range(s, min(n, s + batch_size))))
            sp = specimen(sb)
            world_logits_all.append(sp["world_logits"])
            rel_logits_all.append(sp["rel_logits"])
            abstain_logits_all.append(sp["abstain_logit"])
        merged = {
            "world_logits": torch.cat(world_logits_all, dim=0),
            "rel_logits": torch.cat(rel_logits_all, dim=0),
            "abstain_logit": torch.cat(abstain_logits_all, dim=0),
        }
        metrics, exact_vec = compute_batch_metrics(merged, full_batch)

    if was_training:
        specimen.train()
    return metrics, exact_vec


def train_specimen(
    specimen: AEBaseSpecimen,
    episodes: Sequence[Mapping[str, Any]] | Mapping[str, Any],
    train_cfg: TrainConfig,
    *,
    mode: str = "D0_RAW",
    diagnostic_known_meanings: Optional[Mapping[str, str]] = None,
) -> TrainRunStats:
    """Train a specimen on GPU/CPU with AdamW, LR schedule, grad clipping, and resource logging."""
    _set_seed(train_cfg.seed)
    dev = torch.device(train_cfg.device)
    specimen = specimen.to(dev)
    specimen.train()

    if dev.type == "cuda":
        torch.cuda.reset_peak_memory_stats(dev)

    optimizer = torch.optim.AdamW(
        [p for p in specimen.parameters() if p.requires_grad],
        lr=train_cfg.lr,
        weight_decay=train_cfg.weight_decay,
    )
    if train_cfg.lr_schedule == "cosine":
        scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=max(1, train_cfg.epochs))
    elif train_cfg.lr_schedule == "step":
        scheduler = torch.optim.lr_scheduler.StepLR(optimizer, step_size=max(1, train_cfg.epochs // 3), gamma=0.5)
    else:
        scheduler = None

    use_amp = bool(train_cfg.use_amp and dev.type == "cuda")
    scaler = torch.amp.GradScaler("cuda", enabled=use_amp)

    t_wall0 = time.perf_counter()
    t_cpu0 = time.process_time()

    if isinstance(episodes, Mapping):
        pre_batch = {
            k: (v.to(dev) if isinstance(v, torch.Tensor) else v)
            for k, v in episodes.items()
        }
    else:
        pre_batch = precollate_dataset(
            episodes,
            vocab=specimen.vocab,
            mode=mode,
            diagnostic_known_meanings=diagnostic_known_meanings,
            include_targets=True,
            device=dev,
        )

    n_eps = int(pre_batch["n_containers"].shape[0])
    gen = torch.Generator(device=dev)
    gen.manual_seed(train_cfg.seed)
    loss_history: List[float] = []

    for _epoch in range(train_cfg.epochs):
        perm = torch.randperm(n_eps, generator=gen, device=dev)
        epoch_loss = 0.0
        n_batches = 0

        for start in range(0, n_eps, train_cfg.batch_size):
            idx_t = perm[start : start + train_cfg.batch_size]
            batch = {
                k: v.index_select(0, idx_t)
                for k, v in pre_batch.items()
                if isinstance(v, torch.Tensor)
            }

            optimizer.zero_grad(set_to_none=True)
            with torch.amp.autocast("cuda", enabled=use_amp):
                preds = specimen(batch)
                loss = compute_loss(
                    preds,
                    batch,
                    abstain_weight=train_cfg.abstain_loss_weight,
                    rel_weight=train_cfg.rel_loss_weight,
                )

            scaler.scale(loss).backward()
            if train_cfg.grad_clip > 0.0:
                scaler.unscale_(optimizer)
                torch.nn.utils.clip_grad_norm_(specimen.parameters(), train_cfg.grad_clip)
            scaler.step(optimizer)
            scaler.update()

            epoch_loss += float(loss.detach().item())
            n_batches += 1

        if scheduler is not None:
            scheduler.step()
        loss_history.append(epoch_loss / max(1, n_batches))

    if dev.type == "cuda":
        torch.cuda.synchronize(dev)

    wall_s = time.perf_counter() - t_wall0
    cpu_s = time.process_time() - t_cpu0
    peak_vram = (
        float(torch.cuda.max_memory_allocated(dev)) / (1024.0 * 1024.0)
        if dev.type == "cuda"
        else 0.0
    )
    peak_rss = get_peak_rss_mib()
    st = specimen.inspect_state()

    return TrainRunStats(
        seed=train_cfg.seed,
        device=str(dev),
        wall_time_s=wall_s,
        cpu_time_s=cpu_s,
        peak_vram_mib=peak_vram,
        peak_rss_mib=peak_rss,
        trainable_params=int(st["trainable_params"]),
        active_state_bytes=int(st["active_state_bytes"]),
        final_loss=loss_history[-1] if loss_history else 0.0,
        loss_history=loss_history,
    )
