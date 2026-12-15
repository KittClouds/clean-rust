"""Bounded E0-E3 factorized-reader comparison over immutable V03 caches."""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import ctypes
from ctypes import wintypes
import hashlib
import json
import math
import os
from pathlib import Path
import random
import time

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np
import torch
from torch import nn
import torch.nn.functional as F

ROOT = Path(__file__).resolve().parent
RUN = Path("D:/codex-runs/fpi-binding-transfer-dev-v03")
V04 = Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
OUT = Path("D:/codex-runs/fpi-binding-third-pass-dev-v01")
SEEDS = (20261202, 20261203)
ARMS = ("E0", "E1", "E2", "E3")
UPDATES = 512
BATCH = 32
CONSISTENCY_WEIGHT = 0.10
CPU_LIMIT_SECONDS = 3600.0
RSS_INCREMENT_LIMIT = 2048 * 1024 * 1024
ABSTAIN = 10


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def file_sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


class ProcessMemory:
    """Windows process and host memory readings without an extra package."""
    class Counters(ctypes.Structure):
        _fields_ = [("cb", wintypes.DWORD), ("PageFaultCount", wintypes.DWORD),
            ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
            ("QuotaPeakPagedPoolUsage", ctypes.c_size_t), ("QuotaPagedPoolUsage", ctypes.c_size_t),
            ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t), ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
            ("PagefileUsage", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t),
            ("PrivateUsage", ctypes.c_size_t)]

    class Status(ctypes.Structure):
        _fields_ = [("dwLength", wintypes.DWORD), ("dwMemoryLoad", wintypes.DWORD),
            ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
            ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
            ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
            ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]

    @classmethod
    def working_set(cls) -> int:
        counters = cls.Counters()
        counters.cb = ctypes.sizeof(counters)
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        psapi = ctypes.WinDLL("psapi", use_last_error=True)
        kernel32.GetCurrentProcess.restype = wintypes.HANDLE
        get_info = psapi.GetProcessMemoryInfo
        get_info.argtypes = [wintypes.HANDLE, ctypes.POINTER(cls.Counters), wintypes.DWORD]
        get_info.restype = wintypes.BOOL
        ok = get_info(kernel32.GetCurrentProcess(), ctypes.byref(counters), counters.cb)
        if not ok:
            raise OSError(ctypes.get_last_error(), "GetProcessMemoryInfo failed")
        return int(counters.WorkingSetSize)

    @classmethod
    def available_host(cls) -> int:
        status = cls.Status()
        status.dwLength = ctypes.sizeof(status)
        kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
        function = kernel32.GlobalMemoryStatusEx
        function.argtypes = [ctypes.POINTER(cls.Status)]
        function.restype = wintypes.BOOL
        if not function(ctypes.byref(status)):
            raise OSError(ctypes.get_last_error(), "GlobalMemoryStatusEx failed")
        return int(status.ullAvailPhys)


class FactorizedReader(nn.Module):
    """Independent role evidence plus optional symmetric interaction/orientation."""
    def __init__(self, arm: str, rank: int = 8):
        super().__init__()
        if arm not in ARMS:
            raise ValueError(arm)
        self.arm = arm
        dim = 4096
        self.ctx_operand = nn.Linear(dim, rank, bias=False)
        self.ent_operand = nn.Linear(dim, rank, bias=False)
        self.pre = nn.Linear(dim, rank, bias=False)
        self.mid = nn.Linear(dim, rank, bias=False)
        self.post = nn.Linear(dim, rank, bias=False)
        role_dim = rank * 4
        self.ctx_role = nn.Linear(role_dim, 1)
        self.ent_role = nn.Linear(role_dim, 1)
        self.abstain = nn.Linear(rank * 3, 1)
        if arm != "E0":
            self.joint = nn.Sequential(nn.Linear(rank * 5, 8), nn.GELU(), nn.Linear(8, 1))
        if arm == "E1":
            self.orient = nn.Sequential(nn.Linear(rank * 5 + 2, 16), nn.GELU(), nn.Linear(16, 2))
        if arm in ("E2", "E3"):
            self.orient_scalar = nn.Sequential(nn.Linear(rank * 5 + 2, 16), nn.GELU(), nn.Linear(16, 1))

    def _encode(self, x):
        c1, c2 = self.ctx_operand(x[:, :, 0]), self.ctx_operand(x[:, :, 1])
        e1, e2 = self.ent_operand(x[:, :, 0]), self.ent_operand(x[:, :, 1])
        pre, mid, post = self.pre(x[:, :, 2]), self.mid(x[:, :, 3]), self.post(x[:, :, 4])
        ctx = torch.cat((pre, mid, post), dim=-1)
        z1, z2 = (c1 + e1) * 0.5, (c2 + e2) * 0.5
        d01 = self.ctx_role(torch.cat((c1, ctx), -1)).squeeze(-1) + self.ent_role(torch.cat((e2, ctx), -1)).squeeze(-1)
        d10 = self.ctx_role(torch.cat((c2, ctx), -1)).squeeze(-1) + self.ent_role(torch.cat((e1, ctx), -1)).squeeze(-1)
        ordered = torch.cat((z1, z2, ctx, d01.unsqueeze(-1), d10.unsqueeze(-1)), dim=-1)
        reverse = torch.cat((z2, z1, ctx, d10.unsqueeze(-1), d01.unsqueeze(-1)), dim=-1)
        return ctx, z1, z2, d01, d10, ordered, reverse

    def forward(self, x, candidate_counts=None, intervention=None):
        x = x.float()
        ctx, z1, z2, d01, d10, ordered, reverse = self._encode(x)
        if intervention == "no_independent":
            d01, d10 = torch.zeros_like(d01), torch.zeros_like(d10)
            ordered = torch.cat((z1, z2, ctx, d01.unsqueeze(-1), d10.unsqueeze(-1)), dim=-1)
            reverse = torch.cat((z2, z1, ctx, d10.unsqueeze(-1), d01.unsqueeze(-1)), dim=-1)
        independent = torch.stack((d01, d10), dim=-1)
        if self.arm == "E0":
            pair = torch.logsumexp(independent, dim=-1)
            joint_score = torch.zeros_like(pair)
            direction_logp = F.log_softmax(independent, dim=-1)
            orientation_margin = d01 - d10
        else:
            joint_features = torch.cat((torch.abs(z1 - z2), z1 * z2, ctx), dim=-1)
            joint_score = self.joint(joint_features).squeeze(-1)
            if intervention == "no_joint":
                joint_score = torch.zeros_like(joint_score)
            pair = torch.logsumexp(independent, dim=-1) + joint_score
            if self.arm == "E1":
                orientation_logits = independent + self.orient(ordered)
                orientation_margin = orientation_logits[..., 0] - orientation_logits[..., 1]
            else:
                # The independent role difference and learned term are both antisymmetric.
                learned = self.orient_scalar(ordered) - self.orient_scalar(reverse)
                orientation = 0.5 * (d01 - d10) + learned.squeeze(-1)
                orientation_logits = torch.stack((orientation, -orientation), dim=-1)
                orientation_margin = 2.0 * orientation
            direction_logp = F.log_softmax(orientation_logits, dim=-1)
        if intervention == "reverse_orientation":
            direction_logp = direction_logp.flip(-1)
        pair_logits = pair.unsqueeze(-1) + direction_logp
        if candidate_counts is not None:
            slots = torch.arange(pair_logits.shape[1], device=pair_logits.device)[None, :]
            valid = slots < torch.as_tensor(candidate_counts, device=pair_logits.device)[:, None]
            pair_logits = pair_logits.masked_fill(~valid[:, :, None], float("-inf"))
        pooled = ctx.mean(dim=1)
        abstain = self.abstain(pooled)
        logits = torch.cat((pair_logits.flatten(1), abstain), dim=-1)
        aux = {"pair_logits": pair, "direction_logp": direction_logp,
            "independent_direction_logits": independent, "orientation_margin": orientation_margin,
            "joint_score": joint_score, "independent_pair_score": torch.logsumexp(independent, dim=-1)}
        return logits, aux


def parameter_count(model: nn.Module) -> int:
    return sum(p.numel() for p in model.parameters() if p.requires_grad)


def load_seed(seed: int):
    cache = RUN / f"second-pass-v03-seed{seed}-cache"
    shape = tuple(read_json(RUN / "second-pass-v03.json")["seed_results"][str(seed)]
        ["splits"]["DEV_B_TRAIN"]["feature_shape"])
    features = np.memmap(cache / "dev_b_train-oof-features.f16", dtype=np.float16, mode="r", shape=shape)
    labels = read_jsonl(cache / "dev_b_train-oof-labels.jsonl")
    menus = read_jsonl(cache / "dev_b_train-oof-menu.jsonl")
    raw = read_jsonl(V04 / "stage0a2r_corpus" / "dev_b_train.jsonl")
    if not (len(features) == len(labels) == len(menus) == len(raw) == 552):
        raise AssertionError("TRAIN row alignment/count changed")
    if [x["id"] for x in labels] != [x["id"] for x in menus]:
        raise AssertionError("TRAIN feature/menu labels do not align")
    if [x["id"] for x in labels] != [x["prompt_id"] for x in raw]:
        raise AssertionError("TRAIN raw source order differs from cached labels")
    return cache, features, labels, menus, raw


def build_schedule(labels, seed: int, steps: int = UPDATES):
    groups = defaultdict(list)
    noobs, repeated = [], []
    for index, row in enumerate(labels):
        if row["role_scorable"]:
            groups[row["family_id"]].append(index)
        elif row["unresolved_kind"] == "NO_OBSERVATION":
            noobs.append(index)
        elif row["unresolved_kind"] == "REPEATED_ID":
            repeated.append(index)
    complete = {k: sorted(v) for k, v in groups.items() if len(v) == 4}
    if len(complete) != 120 or len(noobs) != 48 or len(repeated) != 24:
        raise AssertionError("registered TRAIN family or unresolved composition changed")
    for family, indices in complete.items():
        if {labels[i]["role_variant"] for i in indices} != {"MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"}:
            raise AssertionError(f"incomplete family variant set: {family}")
    rng = np.random.default_rng(seed ^ 0xF91A)
    schedule = []
    for step in range(steps):
        chosen = rng.choice(sorted(complete), size=7, replace=False).tolist()
        family_rows = [idx for family in chosen for idx in complete[family]]
        # Two-of-three unresolved mix across each three-update cycle preserves 2:1 overall.
        if step % 3 == 2:
            selected_noobs = rng.choice(noobs, size=2, replace=False).tolist()
            selected_repeated = rng.choice(repeated, size=2, replace=False).tolist()
        else:
            selected_noobs = rng.choice(noobs, size=3, replace=False).tolist()
            selected_repeated = rng.choice(repeated, size=1, replace=False).tolist()
        batch = family_rows + selected_noobs + selected_repeated
        if len(batch) != BATCH or len(set(batch)) != BATCH:
            raise AssertionError("family batch is not a unique 32-row minibatch")
        rng.shuffle(batch)
        schedule.append(batch)
    return schedule


def ordered_outcomes(menu_row):
    outcomes = {}
    duplicate = set()
    for candidate in menu_row["candidates"]:
        rank = int(candidate["rank"])
        a, b = candidate["span_1_token_text"], candidate["span_2_token_text"]
        for direction, pair in ((0, (a, b)), (1, (b, a))):
            key = tuple(pair)
            cls = (rank - 1) * 2 + direction
            if key in outcomes:
                duplicate.add(key)
            else:
                outcomes[key] = cls
    for key in duplicate:
        outcomes.pop(key, None)
    return outcomes


def transformation_map(base_raw, child_raw, variant: str):
    a, b = base_raw["obs_ctx_str"], base_raw["obs_ent_str"]
    c, d = child_raw["obs_ctx_str"], child_raw["obs_ent_str"]
    maps = {"MATCH": {a: a, b: b}, "SWAP": {a: b, b: a},
        "MISMATCH_CTX": {a: c, b: b}, "MISMATCH_ENT": {a: a, b: d}}
    if variant not in maps:
        raise ValueError(variant)
    mapping = maps[variant]
    if len(mapping) != 2 or len(set(mapping.values())) != 2:
        return None
    return mapping


def mapped_class_pairs(base_menu, child_menu, base_raw, child_raw, variant: str):
    mapping = transformation_map(base_raw, child_raw, variant)
    if mapping is None:
        return []
    base_outcomes, child_outcomes = ordered_outcomes(base_menu), ordered_outcomes(child_menu)
    child_text = {t for c in child_menu["candidates"] for t in
        (c["span_1_token_text"], c["span_2_token_text"])}
    result, used = [], set()
    for outcome, base_class in base_outcomes.items():
        transformed = tuple(mapping.get(name, name) for name in outcome)
        if any(name not in child_text for name in transformed):
            continue
        child_class = child_outcomes.get(transformed)
        if child_class is None or child_class in used:
            continue
        result.append((base_class, child_class))
        used.add(child_class)
    return result


def js_mapped_loss(logits, batch_indices, labels, menus, raw):
    local = {dataset_index: i for i, dataset_index in enumerate(batch_indices)}
    by_family = defaultdict(dict)
    for dataset_index in batch_indices:
        row = labels[dataset_index]
        if row["role_scorable"]:
            by_family[row["family_id"]][row["role_variant"]] = dataset_index
    values, eligible_edges, mapped_cells = [], 0, 0
    for variants in by_family.values():
        if set(variants) != {"MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"}:
            continue
        base_i = variants["MATCH"]
        for variant in ("SWAP", "MISMATCH_CTX", "MISMATCH_ENT"):
            child_i = variants[variant]
            pairs = mapped_class_pairs(menus[base_i], menus[child_i], raw[base_i], raw[child_i], variant)
            if len(pairs) < 2:
                continue
            left = torch.as_tensor([a for a, _ in pairs], dtype=torch.long, device=logits.device)
            right = torch.as_tensor([b for _, b in pairs], dtype=torch.long, device=logits.device)
            p = torch.softmax(logits[local[base_i]], dim=-1).index_select(0, left)
            q = torch.softmax(logits[local[child_i]], dim=-1).index_select(0, right)
            p, q = p / p.sum().clamp_min(1e-12), q / q.sum().clamp_min(1e-12)
            m = 0.5 * (p + q)
            js = 0.5 * (p * (p.clamp_min(1e-12).log() - m.clamp_min(1e-12).log())).sum()
            js += 0.5 * (q * (q.clamp_min(1e-12).log() - m.clamp_min(1e-12).log())).sum()
            values.append(js)
            eligible_edges += 1
            mapped_cells += len(pairs)
    if not values:
        return logits.new_zeros(()), 0, 0
    return torch.stack(values).mean(), eligible_edges, mapped_cells


def fit(model, features, labels, menus, raw, schedule, seed: int, steps: int,
        cpu_start: float, rss_base: int, rss_peak: list[int], e3_weight: float):
    xs = features
    ys = torch.as_tensor([r["gold_ordered_label"] if r["role_scorable"] else ABSTAIN for r in labels], dtype=torch.long)
    counts = torch.as_tensor([len(r["candidates"]) for r in menus], dtype=torch.long)
    optimizer = torch.optim.AdamW(model.parameters(), lr=3e-4, weight_decay=0.01)
    consistency_edges = consistency_cells = 0
    loss_last = {"supervised": None, "consistency": None}
    model.train()
    for step, indices in enumerate(schedule[:steps]):
        if time.process_time() - cpu_start > CPU_LIMIT_SECONDS:
            raise TimeoutError("third-pass cumulative CPU ceiling reached")
        current_ws = ProcessMemory.working_set()
        rss_peak[0] = max(rss_peak[0], current_ws)
        if rss_peak[0] - rss_base > RSS_INCREMENT_LIMIT:
            raise MemoryError("third-pass incremental RSS ceiling reached")
        index_tensor = torch.as_tensor(indices, dtype=torch.long)
        batch_x = torch.from_numpy(np.asarray(xs[index_tensor.numpy()]).copy())
        batch_y = ys.index_select(0, index_tensor)
        batch_counts = counts.index_select(0, index_tensor)
        logits, _ = model(batch_x, batch_counts)
        supervised = F.cross_entropy(logits, batch_y)
        if model.arm == "E3":
            consistency, edges, cells = js_mapped_loss(logits, indices, labels, menus, raw)
            consistency_edges += edges
            consistency_cells += cells
            loss = supervised + e3_weight * consistency
            loss_last["consistency"] = float(consistency.detach())
        else:
            loss = supervised
        optimizer.zero_grad(set_to_none=True)
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        optimizer.step()
        loss_last["supervised"] = float(supervised.detach())
    model.eval()
    return {"updates": steps, "trainable_parameters": parameter_count(model),
        "last_supervised_loss": loss_last["supervised"],
        "last_consistency_loss": loss_last["consistency"],
        "consistency_weight": e3_weight if model.arm == "E3" else 0.0,
        "consistency_edges_accumulated": consistency_edges,
        "mapped_class_cells_accumulated": consistency_cells}


def candidate_label_logits(model, features, menus, batch_size=32, intervention=None,
        permute_candidates=False, sham_seed=None):
    pred, probs_all, logits_all = [], [], []
    counts = [len(row["candidates"]) for row in menus]
    rng = np.random.default_rng(sham_seed) if sham_seed is not None else None
    for lo in range(0, len(features), batch_size):
        hi = min(len(features), lo + batch_size)
        x = torch.from_numpy(np.asarray(features[lo:hi]).copy())
        perms = []
        if permute_candidates:
            x = x.clone()
            for row_index, count in enumerate(counts[lo:hi]):
                perm = np.random.default_rng(0xD00D + lo + row_index).permutation(count).tolist()
                perms.append(perm)
                old = x[row_index, :count].clone()
                x[row_index, :count] = old[perm]
        with torch.no_grad():
            logits, aux = model(x, counts[lo:hi], intervention=intervention)
            if sham_seed is not None:
                signs = torch.from_numpy(rng.choice(np.asarray([-1.0, 1.0]),
                    size=tuple(aux["orientation_margin"].shape))).to(aux["orientation_margin"].dtype)
                margin = aux["orientation_margin"].abs() * signs
                direction = F.log_softmax(torch.stack((margin * .5, -margin * .5), dim=-1), dim=-1)
                pair = aux["pair_logits"].unsqueeze(-1) + direction
                slots = torch.arange(pair.shape[1])[None, :]
                valid = slots < torch.as_tensor(counts[lo:hi])[:, None]
                pair = pair.masked_fill(~valid[:, :, None], float("-inf"))
                logits = torch.cat((pair.flatten(1), logits[:, ABSTAIN:ABSTAIN + 1]), dim=-1)
            if permute_candidates:
                restored = logits.clone()
                for row_index, perm in enumerate(perms):
                    for new_slot, old_slot in enumerate(perm):
                        restored[row_index, old_slot * 2:old_slot * 2 + 2] = logits[
                            row_index, new_slot * 2:new_slot * 2 + 2]
                    restored[row_index, ABSTAIN] = logits[row_index, ABSTAIN]
                logits = restored
            probs = torch.softmax(logits, dim=-1)
        pred.extend(logits.argmax(-1).tolist())
        probs_all.extend(probs.tolist())
        logits_all.extend(logits.tolist())
    return pred, probs_all, logits_all


def class_to_pair(menu, cls):
    if cls == ABSTAIN:
        return None
    rank, direction = cls // 2 + 1, cls % 2
    cand = next((c for c in menu["candidates"] if c["rank"] == rank), None)
    if cand is None:
        return None
    a, b = cand["span_1_token_text"], cand["span_2_token_text"]
    return (a, b) if direction == 0 else (b, a)


def class_correct(label, cls):
    if not label["role_scorable"]:
        return None
    return int(cls == label["gold_ordered_label"])


def calibration_summary(probs, predictions, labels):
    targets = [int(row["gold_ordered_label"]) if row["role_scorable"] and
        row["gold_ordered_label"] is not None else ABSTAIN if not row["role_scorable"] else None
        for row in labels]
    valid = [i for i, target in enumerate(targets) if target is not None]
    if not valid:
        raise ValueError("no rows have a defined multiclass target")
    log_loss = -sum(math.log(max(1e-12, probs[i][targets[i]])) for i in valid) / len(valid)
    brier = sum(sum((probs[i][j] - float(j == targets[i])) ** 2 for j in range(11))
        for i in valid) / len(valid)
    confidence_accuracy = [(max(probs[i]), int(targets[i] is not None and predictions[i] == targets[i]))
        for i in range(len(labels))]
    bins = []
    ece = 0.0
    for lo, hi in ((0, .2), (.2, .4), (.4, .6), (.6, .8), (.8, 1.000001)):
        values = [z for z in confidence_accuracy if lo <= z[0] < hi]
        bins.append({"range": [lo, hi], "n": len(values),
            "mean_confidence": sum(z[0] for z in values) / max(1, len(values)),
            "accuracy": sum(z[1] for z in values) / max(1, len(values))})
        if values:
            ece += len(values) / len(labels) * abs(bins[-1]["accuracy"] - bins[-1]["mean_confidence"])
    return {"multiclass_log_loss": log_loss, "multiclass_brier": brier,
        "multiclass_score_denominator": len(valid),
        "unavailable_target_rows": len(labels) - len(valid), "top_label_ece": ece,
        "ece_bins": bins}


def derived_correspondence(pair, native):
    if pair is None:
        return "UNRESOLVED"
    a, b = pair
    qa, qb = native["query_context_text"], native["query_entity_text"]
    direct, reverse = (a == qa and b == qb), (a == qb and b == qa)
    if direct and reverse:
        return "AMBIGUOUS"
    if direct:
        return "MATCH"
    if reverse:
        return "SWAP"
    return "MISMATCH"


def evaluate_arm(model, features, labels, menus, seed_result, split, arm, seed,
        intervention=None, permute_candidates=False, sham_seed=None):
    pred, probs, logits = candidate_label_logits(model, features, menus,
        intervention=intervention, permute_candidates=permute_candidates, sham_seed=sham_seed)
    role_rows, unresolved = [], defaultdict(Counter)
    group = defaultdict(list)
    class_correct_count = 0
    pair_correct = pair_den = orient_correct = 0
    full_correct = 0
    records = []
    for i, (lab, menu, cls, prob) in enumerate(zip(labels, menus, pred, probs, strict=True)):
        exact = class_correct(lab, cls)
        if lab["role_scorable"]:
            role_rows.append(i)
            class_correct_count += exact
            predicted_pair = class_to_pair(menu, cls)
            pair_ok = False
            orient_ok = None
            if cls != ABSTAIN:
                selected_rank = cls // 2 + 1
                pair_ok = selected_rank == lab["gold_pair_rank"]
                if pair_ok:
                    pair_den += 1
                    expected_direction = int(lab["gold_ordered_label"] % 2)
                    orient_ok = int(cls % 2 == expected_direction)
                    orient_correct += orient_ok
            pair_correct += int(pair_ok)
            native = menu["native_r4"]
            corr = derived_correspondence(predicted_pair, native)
            full = bool(exact and native["query_context_span"] == lab["query_gold_context_span"]
                and native["query_entity_span"] == lab["query_gold_entity_span"]
                and native["predicted_relation"] == lab["gold_relation"]
                and native["predicted_value"] == lab["gold_value"]
                and {"MATCH": 0, "SWAP": 1, "MISMATCH": 2}.get(corr) == lab["gold_correspondence"])
            full_correct += int(full)
            group[lab["family_id"]].append(int(exact))
        else:
            kind = lab["unresolved_kind"] or "UNKNOWN"
            unresolved[kind]["n"] += 1
            unresolved[kind]["correct_abstain"] += int(cls == ABSTAIN)
            unresolved[kind]["false_resolution"] += int(cls != ABSTAIN)
            predicted_pair = class_to_pair(menu, cls)
            pair_ok, orient_ok, full = None, None, None
            corr = "UNRESOLVED" if cls == ABSTAIN else "NO_CANDIDATE" if predicted_pair is None else "PREDICTED"
        if lab["unresolved_target"]:
            resolution_conf = 1.0 - float(prob[ABSTAIN])
            correct_resolution = int(cls != ABSTAIN) if lab["role_scorable"] else 0
            # For unresolved rows, a correct decision is abstention.
            risk_correct = int(cls == ABSTAIN)
        else:
            resolution_conf = 1.0 - float(prob[ABSTAIN])
            correct_resolution = int(exact == 1)
            risk_correct = int(exact == 1)
        records.append({"id": lab["id"], "family_id": lab["family_id"], "class": cls,
            "role_scorable": lab["role_scorable"], "unresolved_kind": lab["unresolved_kind"],
            "exact_ordered": exact, "pair_correct": int(pair_ok) if pair_ok is not None else None,
            "orientation_correct_given_pair": orient_ok, "predicted_pair": predicted_pair,
            "full_record_exact": int(full) if full is not None else None,
            "resolution_confidence": resolution_conf, "risk_correct": risk_correct,
            "predicted_correspondence": corr})
    complete = {f: v for f, v in group.items() if len(v) == 4}
    complete_all = sum(sum(v) == 4 for v in complete.values())
    group_dist = Counter(sum(v) for v in complete.values())
    n_role = len(role_rows)
    role_correct = class_correct_count
    committed = sum(pred[i] != ABSTAIN for i in role_rows)
    wrong_committed = sum(pred[i] != ABSTAIN and class_correct(labels[i], pred[i]) == 0 for i in role_rows)
    coverage_risk = []
    for threshold in (0.0, .25, .50, .75, .90):
        picked = [records[i] for i in role_rows if records[i]["resolution_confidence"] >= threshold and pred[i] != ABSTAIN]
        coverage_risk.append({"threshold": threshold, "committed": len(picked), "eligible": n_role,
            "coverage": len(picked) / max(1, n_role),
            "risk": 1.0 - sum(r["exact_ordered"] for r in picked) / max(1, len(picked))})
    calibration = calibration_summary(probs, pred, labels)
    return {"arm": arm, "seed": seed, "split": split, "rows": len(labels),
        "role_scorable": n_role, "ordered_address": {"correct": role_correct, "denominator": n_role,
            "rate": role_correct / max(1, n_role), "committed": committed,
            "wrong_committed": wrong_committed, "risk_among_committed": wrong_committed / max(1, committed)},
        "pair_selection": {"correct": pair_correct, "denominator": n_role,
            "conditional_orientation_correct": orient_correct, "conditional_orientation_denominator": pair_den},
        "complete_four_variant_families": len(complete), "complete_families_correct": complete_all,
        "complete_family_rate": complete_all / max(1, len(complete)),
        "family_correct_variant_distribution": {str(i): group_dist.get(i, 0) for i in range(5)},
        "full_record_correct": full_correct, "full_record_denominator": n_role,
        "unresolved": {k: dict(v) for k, v in unresolved.items()},
        "coverage_risk": coverage_risk, **calibration,
        "predictions": records}


def save_state(path: Path, model):
    path.parent.mkdir(parents=True, exist_ok=True)
    torch.save({k: v.detach().cpu() for k, v in model.state_dict().items()}, path)
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": file_sha(path),
        "state_sha256": hashlib.sha256(b"".join(v.detach().cpu().contiguous().numpy().tobytes()
            for v in model.state_dict().values())).hexdigest()}


def fit_one(seed, arm, features, labels, menus, raw, schedule, steps, cpu_start, rss_base, rss_peak, e3_weight):
    torch.manual_seed(seed)
    model = FactorizedReader(arm)
    result = fit(model, features, labels, menus, raw, schedule, seed, steps,
        cpu_start, rss_base, rss_peak, e3_weight)
    return model, result


def run_benchmark():
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    rss_base = ProcessMemory.working_set()
    rss_peak = [rss_base]
    available = ProcessMemory.available_host()
    if available < 2048 * 1024 * 1024:
        raise MemoryError(f"available host RAM below 2048 MiB: {available}")
    cpu_start = time.process_time()
    rows = []
    updates_each = 16
    for seed in SEEDS:
        cache, features, labels, menus, raw = load_seed(seed)
        schedule = build_schedule(labels, seed, UPDATES)
        for arm in ARMS:
            model, fit_report = fit_one(seed, arm, features, labels, menus, raw, schedule,
                updates_each, cpu_start, rss_base, rss_peak, CONSISTENCY_WEIGHT)
            rows.append({"seed": seed, "arm": arm, **fit_report})
            del model
        del features, labels, menus, raw
    cpu_elapsed = time.process_time() - cpu_start
    total_updates = updates_each * len(ARMS) * len(SEEDS)
    projected = cpu_elapsed * (UPDATES * len(ARMS) * len(SEEDS) / total_updates)
    result = {"identity": "FPI_BINDING_THIRD_PASS_TRAIN_ONLY_RESOURCE_BENCHMARK_V01",
        "classification": "TRAIN-only discarded timing fits; not scientific results",
        "device": "CPU", "cuda_initialized": torch.cuda.is_initialized(),
        "torch_threads": torch.get_num_threads(), "inter_op_threads": torch.get_num_interop_threads(),
        "updates_per_arm_seed": updates_each, "total_updates": total_updates,
        "cpu_seconds_observed": cpu_elapsed, "projected_full_cpu_seconds_linear": projected,
        "cpu_ceiling_seconds": CPU_LIMIT_SECONDS, "available_ram_start_bytes": available,
        "incremental_peak_working_set_bytes": max(0, rss_peak[0] - rss_base),
        "incremental_rss_ceiling_bytes": RSS_INCREMENT_LIMIT,
        "cuda_initializations": int(torch.cuda.is_initialized()), "fits": rows,
        "go": projected <= CPU_LIMIT_SECONDS and max(0, rss_peak[0] - rss_base) <= RSS_INCREMENT_LIMIT
            and available >= 2048 * 1024 * 1024}
    out = OUT / "RESOURCE-BENCHMARK-V01.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    with out.open("x", encoding="utf-8") as stream:
        json.dump(result, stream, indent=2)
        stream.write("\n")
    print(json.dumps({k: v for k, v in result.items() if k != "fits"}, indent=2))
    return result


def run_full(attempt: str):
    torch.set_num_threads(2)
    torch.set_num_interop_threads(1)
    benchmark = read_json(OUT / "RESOURCE-BENCHMARK-V01.json")
    if not benchmark["go"]:
        raise RuntimeError("resource benchmark did not authorize full bounded comparison")
    if benchmark["projected_full_cpu_seconds_linear"] > CPU_LIMIT_SECONDS:
        raise RuntimeError("projected CPU use exceeds ceiling")
    if ProcessMemory.available_host() < 2048 * 1024 * 1024:
        raise MemoryError("free RAM fell below the preregistered floor")
    start_cpu = time.process_time()
    rss_base = ProcessMemory.working_set()
    rss_peak = [rss_base]
    results, fits, model_hashes = {}, [], {}
    v03 = read_json(RUN / "second-pass-v03.json")
    for seed in SEEDS:
        cache, features, labels, menus, raw = load_seed(seed)
        schedule = build_schedule(labels, seed, UPDATES)
        seed_result = v03["seed_results"][str(seed)]
        for arm in ARMS:
            model, fit_report = fit_one(seed, arm, features, labels, menus, raw, schedule,
                UPDATES, start_cpu, rss_base, rss_peak, CONSISTENCY_WEIGHT)
            state_path = OUT / f"{arm}-seed{seed}-step512-attempt{attempt}.pt"
            model_info = save_state(state_path, model)
            model_hashes[f"{arm}/{seed}"] = model_info
            fits.append({"arm": arm, "seed": seed, **fit_report, "checkpoint": model_info})
            for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
                block = seed_result["splits"][split]
                split_cache = np.memmap(block["files"]["features"], dtype=np.float16, mode="r",
                    shape=tuple(block["feature_shape"]))
                split_labels = read_jsonl(Path(block["files"]["labels"]))
                split_menus = read_jsonl(Path(block["files"]["menu"]))
                report = evaluate_arm(model, split_cache, split_labels, split_menus,
                    seed_result, split, arm, seed)
                report["checkpoint_sha256"] = model_info["sha256"]
                results[f"{seed}/{arm}/{split}"] = report
                del split_cache, split_labels, split_menus
            del model
        del features, labels, menus, raw
    cpu_elapsed = time.process_time() - start_cpu
    rss_peak[0] = max(rss_peak[0], ProcessMemory.working_set())
    if cpu_elapsed > CPU_LIMIT_SECONDS or rss_peak[0] - rss_base > RSS_INCREMENT_LIMIT:
        raise RuntimeError("actual resource ceiling exceeded; preserve partial artifacts and stop")
    output = {"identity": "FPI_BINDING_THIRD_PASS_DEV_V01_MATCHED_RESULTS",
        "classification": "opened V04 development comparison; not qualification",
        "training": {"seeds": list(SEEDS), "updates_per_seed_arm": UPDATES,
            "same_family_batch_schedule_within_seed": True,
            "batch_size": BATCH, "consistency_weight": CONSISTENCY_WEIGHT,
            "role_deletion_training_rows": 0, "cuda_initializations": int(torch.cuda.is_initialized()),
            "cpu_seconds": cpu_elapsed, "incremental_peak_working_set_bytes": max(0, rss_peak[0] - rss_base),
            "checkpoint_sha256": model_hashes, "fit_receipts": fits},
        "results": results,
        "limitations": ["TUNE and CONFIRM were previously opened development populations.",
            "Two seeds do not estimate full training-population variability.",
            "E3 consistency mappings use only source construction fields from TRAIN and only outcomes present in both menus.",
            "No fresh confirmation or operational promotion is represented."]}
    path = OUT / f"THIRD-PASS-MATCHED-RESULTS-V01-ATTEMPT{attempt}.json"
    with path.open("x", encoding="utf-8") as stream:
        json.dump(output, stream, indent=2, ensure_ascii=False)
        stream.write("\n")
    print(json.dumps({"results_path": str(path), "cpu_seconds": cpu_elapsed,
        "incremental_peak_working_set_bytes": max(0, rss_peak[0] - rss_base),
        "models": model_hashes}, indent=2))
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=("benchmark", "full"))
    parser.add_argument("--attempt", default="02")
    args = parser.parse_args()
    run_benchmark() if args.mode == "benchmark" else run_full(args.attempt)
