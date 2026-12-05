"""FPI ordered-record second pass, development-only.

Reconstructs the two frozen R4 proposal surfaces, writes five legal span-pair
menus per row, then compares the native reader, top-pair rule, an independent
role reader, and a joint contextual reader. Gold fields are emitted only in
separate scoring ledgers and are never model inputs.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import gc
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import platform
import sys
import time

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
os.environ["OMP_NUM_THREADS"] = "2"
os.environ["MKL_NUM_THREADS"] = "2"

import numpy as np
import torch
from torch import nn
import torch.nn.functional as F

ROOT = Path(__file__).resolve().parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from second_pass_oof import make_oof_train
from second_pass_metrics import family_summary, paired_family_comparison, permutation_null
PARENT = ROOT.parent / "fpi-00-frozen-plastic-interface-v04"
RUN = Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
SOURCE = PARENT / "scripts/fpi_v04_risc_worker.py"
INDEX = RUN / "stage0a2r_token_shards/public_token_index.json"
PINNED_INDEX_SHA = "d4de9cd182ba59f5642c6e195ef5b96c1f319c13e00ce1978279adf7a7b5ac96"
SEEDS = (20261202, 20261203)
MENU_K = 5
ABSTAIN_CLASS = 10
READER_RANK = 8
READER_STEPS = 512


def sha_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def canonical_json(value) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode("utf-8")


def worker_module():
    spec = importlib.util.spec_from_file_location("fpi_v04_secondpass_v02_worker", SOURCE)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def nonoverlap(a, b):
    return a[1] < b[0] or b[1] < a[0]


def candidate_menu(first, second, legal, pairs, k=MENU_K):
    """Return the full stable ranking and the truncated legal menu."""
    legal_set = set(legal)
    choices = []
    for i, a in enumerate(pairs):
        if i not in legal_set:
            continue
        for j in range(i + 1, len(pairs)):
            if j not in legal_set or not nonoverlap(a, pairs[j]):
                continue
            b = pairs[j]
            ab = float(first[i] + second[j])
            ba = float(first[j] + second[i])
            orientation = 0 if ab >= ba else 1
            choices.append((max(ab, ba), tuple(a), tuple(b), orientation, ab, ba))
    choices.sort(key=lambda x: (-x[0], x[1], x[2]))
    unique, seen = [], set()
    for item in choices:
        key = tuple(sorted((item[1], item[2])))
        if key in seen:
            continue
        seen.add(key)
        unique.append(item)
    return unique, unique[:k]


def word_byte_offsets(text: str, words: list[str]):
    """Map tokenizer words to exact UTF-8 [start,end) spans in pinned text."""
    offsets = []
    cursor = 0
    for word in words:
        pos = text.find(word, cursor)
        if pos < 0:
            raise ValueError(f"token not found in pinned observation bytes: {word!r}")
        end = pos + len(word)
        offsets.append((len(text[:pos].encode("utf-8")), len(text[:end].encode("utf-8"))))
        cursor = end
    return offsets


def span_bytes(span, offsets):
    lo, hi = span
    if lo < 0 or hi < lo or hi >= len(offsets):
        raise ValueError(f"invalid inclusive word span {span}")
    return [offsets[lo][0], offsets[hi][1]]


def span_text(span, words):
    return " ".join(words[span[0]:span[1] + 1])


def exact_span_text(span, text, offsets):
    lo, hi = span_bytes(span, offsets)
    return text.encode("utf-8")[lo:hi].decode("utf-8")


def masked_argmax(logits, mask):
    values = logits.copy()
    values[~mask] = -np.inf
    return int(values.argmax())


def make_r4_output(out, bt, rows, shards):
    l1, l2 = out["lo_a1"].numpy(), out["lo_a2"].numpy()
    q1, q2 = out["lq_a1"].numpy(), out["lq_a2"].numpy()
    odir, qdir = out["o_dir_p"].numpy(), out["q_dir_p"].numpy()
    val = out["val_lg"].argmax(-1).numpy()
    rel = out["rel_lg"].argmax(-1).numpy()
    result = []
    for i, row in enumerate(rows):
        item = shards["pub"][row["cache_idx"]]
        opairs, qpairs = bt["o_pairs"], bt["q_pairs"]
        omask = bt["o_smask"][i].numpy().astype(bool)
        qmask = bt["q_smask"][i].numpy().astype(bool)
        oi1, oi2 = masked_argmax(l1[i], omask), masked_argmax(l2[i], omask)
        qi1, qi2 = masked_argmax(q1[i], qmask), masked_argmax(q2[i], qmask)
        owords, qwords = item["obs_word_strs"], item["qry_word_strs"]
        octx_first, qctx_first = bool(odir[i] >= 0.5), bool(qdir[i] >= 0.5)
        ospans = [opairs[oi1], opairs[oi2]]
        qspans = [qpairs[qi1], qpairs[qi2]]
        octx, oent = (ospans if octx_first else ospans[::-1])
        qctx, qent = (qspans if qctx_first else qspans[::-1])
        valid = nonoverlap(tuple(ospans[0]), tuple(ospans[1]))
        present = bool(row["observed_presence"])
        result.append({
            "observed_present": present,
            "observed_valid_pair": valid,
            "observed_context_span": list(octx) if present and valid else None,
            "observed_entity_span": list(oent) if present and valid else None,
            "observed_context_text": span_text(octx, owords) if present and valid else None,
            "observed_entity_text": span_text(oent, owords) if present and valid else None,
            "query_context_span": list(qctx), "query_entity_span": list(qent),
            "query_context_text": span_text(qctx, qwords),
            "query_entity_text": span_text(qent, qwords),
            "predicted_value": int(val[i]), "predicted_relation": int(rel[i]),
        })
    return result


def state_sha(model):
    h = hashlib.sha256()
    for name, tensor in model.state_dict().items():
        h.update(name.encode("utf-8"))
        h.update(tensor.detach().cpu().contiguous().numpy().tobytes())
    return h.hexdigest()


def save_weights(path: Path, model):
    with path.open("xb") as f:
        torch.save({k: v.detach().cpu() for k, v in model.state_dict().items()}, f)
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": sha_file(path)}


def features_for(words, spans):
    n, d = words.shape
    (a, b), (c, e) = spans
    if c < a:
        (a, b), (c, e) = (c, e), (a, b)
    left, right = words[a:b + 1].mean(0), words[c:e + 1].mean(0)
    pre = words[:a].mean(0) if a else np.zeros(d, np.float32)
    mid = words[b + 1:c].mean(0) if c > b + 1 else np.zeros(d, np.float32)
    post = words[e + 1:].mean(0) if e + 1 < n else np.zeros(d, np.float32)
    return np.stack((left, right, pre, mid, post)).astype(np.float16)


def write_jsonl(path: Path, rows):
    with path.open("x", encoding="utf-8", newline="\n") as f:
        for row in rows:
            f.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")


def make_split(worker, model, split, stats, cache_dir, source_pins, *,
               preloaded=None, row_indices=None, artifact_key=None):
    if preloaded is None:
        splits, _, shards = worker.load_public_shards_and_splits((split,))
        rows = splits[split]
        bt = worker.pack_rows_tensors(rows, shards, stats, include_supervision=False)
    else:
        rows, bt, shards = preloaded
        splits = None
    candidate_state_hash = state_sha(model)
    with torch.no_grad():
        raw = model(bt)
    parent = make_r4_output(raw, bt, rows, shards)
    l1, l2 = raw["lo_a1"].numpy(), raw["lo_a2"].numpy()
    k = MENU_K
    x = np.zeros((len(rows), k, 5, 4096), dtype=np.float16)
    menus, labels, sources = [], [], []
    rank_counts, family = Counter(), defaultdict(Counter)
    source_span_checks = Counter()
    menu_replay = hashlib.sha256()
    for i, row in enumerate(rows):
        source_row_index = row_indices[i] if row_indices is not None else i
        item = shards["pub"][row["cache_idx"]]
        words = item["obs_word_strs"]
        raw_text = row["observation_text"]
        text = raw_text if isinstance(raw_text, str) else ""
        offsets = word_byte_offsets(text, words)
        legal = [j for j, ok in enumerate(bt["o_smask"][i].tolist()) if ok]
        ranked, chosen = candidate_menu(l1[i], l2[i], legal, bt["o_pairs"])
        replay, replay_top = candidate_menu(l1[i], l2[i], legal, bt["o_pairs"])
        if canonical_json([(z[0], z[1], z[2], z[3], z[4], z[5]) for z in chosen]) != canonical_json(
            [(z[0], z[1], z[2], z[3], z[4], z[5]) for z in replay_top]
        ):
            raise AssertionError("menu byte replay mismatch")
        gold_pair = None
        if row["observed_presence"]:
            gold_pair = {tuple(row["gold_obs_ctx_span"]), tuple(row["gold_obs_ent_span"])}
            legal_spans = {tuple(bt["o_pairs"][j]) for j in legal}
            source_span_checks["observed_gold_spans"] += 2
            source_span_checks["gold_spans_legal"] += sum(int(span in legal_spans) for span in gold_pair)
            sorted_gold = sorted(gold_pair)
            source_span_checks["gold_pair_nonoverlap"] += int(len(sorted_gold) == 2 and nonoverlap(*sorted_gold))
            source_span_checks["overlap_pruned_pairs"] += len(legal) * (len(legal) - 1) // 2 - len(ranked)
        gold_rank = next((j + 1 for j, z in enumerate(ranked) if {z[1], z[2]} == gold_pair), None)
        tie_count = 0
        ties_before = 0
        if gold_rank is not None:
            rank_counts[f"rank_{gold_rank}"] += 1
            family[row["cluster_id"]][f"gold_rank_{gold_rank}"] += 1
            gold_score = ranked[gold_rank - 1][0]
            ties = [z for z in ranked if abs(z[0] - gold_score) <= 1e-8]
            tie_count = len(ties)
            ties_before = sum(abs(z[0] - gold_score) <= 1e-8 for z in ranked[:gold_rank - 1])
            source_span_checks["gold_pairs_with_tied_scores"] += int(tie_count > 1)
            source_span_checks["gold_ranks_preceded_by_tie"] += int(ties_before > 0)
        label = None
        if gold_rank is not None and gold_rank <= MENU_K and row["slice_kind"] != "ROLE_DELETION_CTRL":
            z = ranked[gold_rank - 1]
            direction = 0 if z[1] == tuple(row["gold_obs_ctx_span"]) else 1
            label = (gold_rank - 1) * 2 + direction
        unresolved_kind = None
        if not row["observed_presence"]:
            label, unresolved_kind = ABSTAIN_CLASS, "NO_OBSERVATION"
        elif row["slice_kind"] in ("REPEATED_ID", "ROLE_DELETION_CTRL"):
            label, unresolved_kind = ABSTAIN_CLASS, row["slice_kind"]
        elif gold_rank is None:
            family[row["cluster_id"]]["gold_pair_missing_from_menu_top5"] += 1
        elif gold_rank > MENU_K:
            family[row["cluster_id"]]["gold_pair_below_menu"] += 1
        label_entry = {
            "id": row["prompt_id"], "family_id": row["family_id"],
            "source_row_index": source_row_index,
            "cluster_id": row["cluster_id"], "slice": row["slice_kind"],
            "role_variant": row["role_variant"], "observed": bool(row["observed_presence"]),
            "role_scorable": bool(row["observed_presence"] and row["slice_kind"] not in ("REPEATED_ID", "ROLE_DELETION_CTRL")),
            "gold_ordered_label": label if label != ABSTAIN_CLASS else None,
            "gold_context_span": list(row["gold_obs_ctx_span"]) if row["observed_presence"] else None,
            "gold_entity_span": list(row["gold_obs_ent_span"]) if row["observed_presence"] else None,
            "gold_pair_rank": gold_rank, "gold_pair_in_menu": bool(gold_rank is not None and gold_rank <= k),
            "gold_pair_tie_count": tie_count, "gold_ties_preceding_rank": ties_before,
            "menu_candidate_count": len(chosen),
            "unresolved_target": label == ABSTAIN_CLASS, "unresolved_kind": unresolved_kind,
            "query_gold_context": row["qry_ctx_str"], "query_gold_entity": row["qry_ent_str"],
            "query_gold_context_span": row["gold_qry_ctx_span"], "query_gold_entity_span": row["gold_qry_ent_span"],
            "gold_relation": row["relation_id"], "gold_value": row["obs_label_3"],
            "gold_correspondence": row["correspondence_3cls"],
        }
        labels.append(label_entry)
        candidate_rows = []
        for rank, z in enumerate(chosen, 1):
            score, s1, s2, orientation, ab, ba = z
            b1, b2 = span_bytes(s1, offsets), span_bytes(s2, offsets)
            source_bytes = text.encode("utf-8")
            if not source_bytes[b1[0]:b1[1]] or not source_bytes[b2[0]:b2[1]]:
                raise AssertionError(f"empty candidate source span: {row['prompt_id']}")
            if b1[0] != offsets[s1[0]][0] or b1[1] != offsets[s1[1]][1]:
                raise AssertionError(f"span 1 byte boundary mismatch: {row['prompt_id']}")
            if b2[0] != offsets[s2[0]][0] or b2[1] != offsets[s2[1]][1]:
                raise AssertionError(f"span 2 byte boundary mismatch: {row['prompt_id']}")
            source_span_checks["candidate_byte_spans_valid"] += 2
            is_gold = bool(gold_pair is not None and {s1, s2} == gold_pair)
            candidate_rows.append({
                "rank": rank, "span_1_word_inclusive": list(s1), "span_2_word_inclusive": list(s2),
                "span_1_byte_half_open": b1, "span_2_byte_half_open": b2,
                "span_1_text": exact_span_text(s1, text, offsets), "span_2_text": exact_span_text(s2, text, offsets),
                "span_1_token_text": span_text(s1, words), "span_2_token_text": span_text(s2, words),
                "candidate_score": score, "context_first_score": ab, "context_second_score": ba,
                "initial_context_span": 1 if orientation == 0 else 2,
                "source_text_sha256": sha_bytes(text.encode("utf-8")),
            })
            x[i, rank - 1] = features_for(bt["o_words"][i].numpy(), (s1, s2))
        if gold_rank is None:
            family[row["cluster_id"]]["gold_pair_not_ranked"] += int(row["observed_presence"])
        if gold_rank is not None and gold_rank <= MENU_K:
            rank_counts["within_5"] += 1
        source_id = row["prompt_id"]
        obs_bytes, qry_bytes = text.encode("utf-8"), row["query_text"].encode("utf-8")
        obs_sha = sha_bytes(obs_bytes) if raw_text is not None else None
        sources.append({"source_id": source_id, "source_row_index": source_row_index,
                        "observation_utf8": raw_text,
                        "observation_sha256": obs_sha, "query_utf8": row["query_text"],
                        "query_sha256": sha_bytes(qry_bytes)})
        menu_row = {
            "id": source_id, "source_row_index": source_row_index,
            "family_id": row["family_id"], "cluster_id": row["cluster_id"],
            "slice": row["slice_kind"], "role_variant": row["role_variant"],
            "r4_state_sha256": candidate_state_hash,
            "source_pin": {"observation_sha256": obs_sha, "query_sha256": sha_bytes(qry_bytes)},
            "observation_word_tokens": words, "query_word_tokens": item["qry_word_strs"],
            "candidate_pool_size": len(legal), "legal_unique_pair_count": len(ranked),
            "candidates": candidate_rows, "native_r4": parent[i],
        }
        menus.append(menu_row)
        menu_replay.update(canonical_json(menu_row))
    key = artifact_key or split.lower()
    feature_path = cache_dir / f"{key}-features.f16"
    x.tofile(feature_path)
    menu_path, labels_path, sources_path = (cache_dir / f"{key}-{name}.jsonl" for name in ("menu", "labels", "sources"))
    write_jsonl(menu_path, menus)
    write_jsonl(labels_path, labels)
    write_jsonl(sources_path, sources)
    stats_out = {
        "rows": len(rows), "role_scorable": sum(z["role_scorable"] for z in labels),
        "unresolved_targets": dict(Counter(z["unresolved_kind"] for z in labels if z["unresolved_kind"])),
        "candidate_rank": dict(rank_counts),
        "source_span_checks": dict(source_span_checks),
        "candidate_budget_accounting": {"pairs_retained_by_nonoverlap": sum(len(r["candidates"]) for r in menus),
            "five_pair_budget": MENU_K, "menu_rows": len(menus)},
        "gold_pair_rank_1": sum(z["gold_pair_rank"] == 1 for z in labels if z["role_scorable"]),
        "candidate_menu_sha256": menu_replay.hexdigest(),
        "r4_state_sha256": candidate_state_hash,
        "files": {"features": str(feature_path), "menu": str(menu_path), "labels": str(labels_path), "sources": str(sources_path)},
        "feature_shape": list(x.shape), "family_rank_counts": {key: dict(value) for key, value in family.items()},
        "source_split_sha256": source_pins[split],
    }
    del raw, bt, shards, rows, splits, x, menus, labels, sources, parent
    gc.collect()
    return stats_out


class PairScorer(nn.Module):
    """Shared-size role scorer; only interaction features differ by arm."""
    def __init__(self, rank=READER_RANK, interaction=True):
        super().__init__()
        d = 4096
        self.ctx = nn.Linear(d, rank, bias=False)
        self.ent = nn.Linear(d, rank, bias=False)
        self.pre = nn.Linear(d, rank, bias=False)
        self.mid = nn.Linear(d, rank, bias=False)
        self.post = nn.Linear(d, rank, bias=False)
        self.interaction = interaction
        self.out = nn.Sequential(nn.Linear(5 * rank, 32), nn.GELU(), nn.Linear(32, 1))
        self.abstain = nn.Linear(d, 1)

    def forward(self, x):
        c, e = self.ctx(x[:, :, 0]), self.ent(x[:, :, 1])
        pre, mid, post = self.pre(x[:, :, 2]), self.mid(x[:, :, 3]), self.post(x[:, :, 4])
        if self.interaction:
            z = torch.cat((c, e, pre + post, mid, c * mid - e * mid), dim=-1)
        else:
            z = torch.cat((c, e, pre + mid + post, torch.zeros_like(c), torch.zeros_like(e)), dim=-1)
        scores = self.out(z).squeeze(-1)
        pooled_context = x[:, :, 2:5].mean(dim=(1, 2))
        abstain = self.abstain(pooled_context)
        return scores, abstain


def scorer_logits(model, features, candidate_counts=None):
    f = features.float()
    scores, _ = model(f)
    swapped = f.clone()
    swapped[:, :, 0], swapped[:, :, 1] = f[:, :, 1], f[:, :, 0]
    reverse, abstain = model(swapped)
    ordered = torch.stack((scores, reverse), -1)
    if candidate_counts is not None:
        slots = torch.arange(ordered.shape[1], device=ordered.device)[None, :]
        valid = slots < torch.as_tensor(candidate_counts, device=ordered.device)[:, None]
        ordered = ordered.masked_fill(~valid[:, :, None], float("-inf"))
    return torch.cat((ordered.flatten(1), abstain), dim=1)


def fit_reader(train_x, train_labels, candidate_counts, seed, interaction, steps=READER_STEPS):
    torch.manual_seed(seed)
    model = PairScorer(interaction=interaction)
    params = sum(p.numel() for p in model.parameters())
    if params > 250_000:
        raise AssertionError(f"reader exceeds parameter cap: {params}")
    xs = torch.from_numpy(np.asarray(train_x).copy())
    ys = torch.as_tensor(train_labels, dtype=torch.long)
    counts = torch.as_tensor(candidate_counts, dtype=torch.long)
    rng = np.random.default_rng(seed)
    opt = torch.optim.AdamW(model.parameters(), lr=3e-4, weight_decay=0.01)
    model.train()
    start = time.perf_counter()
    for _ in range(steps):
        idx = rng.integers(0, len(ys), size=32)
        logits = scorer_logits(model, xs[idx], counts[idx])
        opt.zero_grad(set_to_none=True)
        loss = F.cross_entropy(logits, ys[idx])
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step()
    elapsed = time.perf_counter() - start
    model.eval()
    return model, params, elapsed


def read_jsonl(path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def derive_correspondence(obs_ctx, obs_ent, qry_ctx, qry_ent):
    if obs_ctx is None or obs_ent is None:
        return None
    direct = obs_ctx == qry_ctx and obs_ent == qry_ent
    reverse = obs_ctx == qry_ent and obs_ent == qry_ctx
    if direct and reverse:
        return "AMBIGUOUS"
    if direct:
        return "MATCH"
    if reverse:
        return "SWAP"
    return "MISMATCH"


def evaluate(model, block, split, arm_name):
    cache = Path(block["files"]["features"])
    menus = read_jsonl(Path(block["files"]["menu"]))
    labels = read_jsonl(Path(block["files"]["labels"]))
    x = np.memmap(cache, dtype=np.float16, mode="r", shape=tuple(block["feature_shape"]))
    pred_classes = []
    confidences = []
    candidate_counts = torch.as_tensor([len(row["candidates"]) for row in menus], dtype=torch.long)
    for lo in range(0, len(x), 32):
        with torch.no_grad():
            logits = scorer_logits(model, torch.from_numpy(np.asarray(x[lo:lo + 32]).copy()), candidate_counts[lo:lo + 32])
            probs = torch.softmax(logits, dim=-1)
        pred_classes.extend(logits.argmax(-1).tolist())
        confidences.extend(probs.max(-1).values.tolist())
    preds, paired = [], Counter()
    role_n = role_correct = committed = committed_wrong = abstain_targets = abstain_correct = 0
    pair_correct = pair_gold = orientation_correct = orientation_den = 0
    relation_correct = value_correct = record_correct = derived_correct = query_exact = 0
    noobs_n = noobs_abstain = ambiguous_n = ambiguous_abstain = 0
    risk_rows = []
    for i, (row, lab, cls) in enumerate(zip(menus, labels, pred_classes, strict=True)):
        abstained = cls == ABSTAIN_CLASS
        if lab["unresolved_target"]:
            abstain_targets += 1
            abstain_correct += int(abstained)
            if lab["unresolved_kind"] == "NO_OBSERVATION":
                noobs_n += 1; noobs_abstain += int(abstained)
            else:
                ambiguous_n += 1; ambiguous_abstain += int(abstained)
        address_exact = False
        selected = None
        if lab["role_scorable"]:
            role_n += 1
            if not abstained:
                committed += 1
                rank, direction = cls // 2 + 1, cls % 2
                selected = next((c for c in row["candidates"] if c["rank"] == rank), None)
                if selected is not None:
                    exact_pair = bool(lab["gold_pair_rank"] == rank)
                    pair_correct += int(exact_pair)
                    pair_gold += int(lab["gold_pair_in_menu"])
                    orientation_den += int(exact_pair)
                    orientation_correct += int(exact_pair and (lab["gold_ordered_label"] % 2 == direction))
                    address_exact = bool(lab["gold_ordered_label"] == cls)
            role_correct += int(address_exact)
            committed_wrong += int(not address_exact and not abstained)
            paired[f"{int(lab['gold_ordered_label'] is not None)}->{int(address_exact)}"] += 1
        native = row["native_r4"]
        query_exact += int(native["query_context_span"] == lab["query_gold_context_span"] and native["query_entity_span"] == lab["query_gold_entity_span"])
        if selected and not abstained:
            obs_ctx = selected["span_1_token_text"] if cls % 2 == 0 else selected["span_2_token_text"]
            obs_ent = selected["span_2_token_text"] if cls % 2 == 0 else selected["span_1_token_text"]
        else:
            obs_ctx = obs_ent = None
        if selected and not abstained:
            pred_corr = derive_correspondence(obs_ctx, obs_ent, native["query_context_text"], native["query_entity_text"])
            derived_correct += int(pred_corr is not None and pred_corr != "AMBIGUOUS" and
                                   {"MATCH": 0, "SWAP": 1, "MISMATCH": 2}.get(pred_corr) == lab["gold_correspondence"])
        else:
            pred_corr = "UNRESOLVED" if abstained else "NO_CANDIDATE"
        relation_ok = native["predicted_relation"] == lab["gold_relation"]
        value_ok = native["predicted_value"] == lab["gold_value"]
        if lab["observed"]:
            relation_correct += int(relation_ok); value_correct += int(value_ok)
        full = bool(lab["role_scorable"] and address_exact and relation_ok and value_ok and
                    native["query_context_span"] == lab["query_gold_context_span"] and
                    native["query_entity_span"] == lab["query_gold_entity_span"] and
                    {"MATCH": 0, "SWAP": 1, "MISMATCH": 2}.get(pred_corr) == lab["gold_correspondence"])
        record_correct += int(full)
        preds.append({"id": row["id"], "family_id": lab["family_id"], "class": int(cls),
                      "abstained": abstained, "exact_ordered": address_exact,
                      "selected_rank": (cls // 2 + 1) if not abstained else None,
                      "orientation": ("span_1_context" if cls % 2 == 0 else "span_2_context") if not abstained else None,
                      "predicted_correspondence": pred_corr, "full_record_exact": full,
                      "relation_correct": relation_ok, "value_correct": value_ok})
        risk_rows.append((float(confidences[i]), address_exact, lab["role_scorable"], abstained))
    coverage_curve = []
    for threshold in (0.0, .25, .50, .75, .90):
        selected_rows = [r for r in risk_rows if r[2] and not r[3] and r[0] >= threshold]
        coverage_curve.append({"min_confidence": threshold, "committed": len(selected_rows),
                               "eligible": role_n, "coverage": len(selected_rows) / max(1, role_n),
                               "correct": sum(int(r[1]) for r in selected_rows),
                               "risk": 1 - sum(int(r[1]) for r in selected_rows) / max(1, len(selected_rows))})
    return {
        "arm": arm_name, "split": split, "rows": len(labels), "role_scorable": role_n,
        "gold_pair_in_menu": sum(int(z["gold_pair_in_menu"]) for z in labels if z["role_scorable"]),
        "gold_pair_missing": sum(int(z["role_scorable"] and not z["gold_pair_in_menu"]) for z in labels),
        "exact_ordered": role_correct, "exact_ordered_rate": role_correct / max(1, role_n),
        "committed": committed, "committed_wrong": committed_wrong,
        "risk_among_committed": committed_wrong / max(1, committed),
        "correct_pair": pair_correct, "gold_pair_denominator": pair_gold,
        "orientation_given_correct_pair": {"correct": orientation_correct, "denominator": orientation_den,
                                            "rate": orientation_correct / max(1, orientation_den)},
        "unresolved_target_count": abstain_targets, "correct_abstentions": abstain_correct,
        "no_observation": {"n": noobs_n, "correct_abstain": noobs_abstain},
        "ambiguous_or_role_deleted": {"n": ambiguous_n, "correct_abstain": ambiguous_abstain},
        "paired_transition_counts": dict(paired),
        "native_query_exact": {"correct": query_exact, "denominator": len(labels)},
        "derived_correspondence_exact": {"correct": derived_correct, "denominator": role_n},
        "frozen_aux_relation_correct": {"correct": relation_correct, "denominator": sum(int(z["observed"]) for z in labels)},
        "frozen_aux_value_correct": {"correct": value_correct, "denominator": sum(int(z["observed"]) for z in labels)},
        "full_observation_query_record_exact": {"correct": record_correct, "denominator": role_n},
        "complete_four_variant_families": family_summary(preds, labels),
        "permutation_null": permutation_null(pred_classes, labels, menus),
        "risk_coverage": coverage_curve,
        "predictions": preds,
    }


def eval_fixed_baselines(block, split):
    menus, labels = read_jsonl(Path(block["files"]["menu"])), read_jsonl(Path(block["files"]["labels"]))
    r4 = Counter(); top1 = Counter(); aux = Counter(); downstream = Counter()
    rows_out = []
    for row, lab in zip(menus, labels, strict=True):
        native = row["native_r4"]
        native_ok = bool(lab["role_scorable"] and native["observed_valid_pair"] and
            native["observed_context_span"] == lab["gold_context_span"] and
            native["observed_entity_span"] == lab["gold_entity_span"])
        query_ok = (native["query_context_span"] == lab["query_gold_context_span"] and
                    native["query_entity_span"] == lab["query_gold_entity_span"])
        aux_ok = native["predicted_relation"] == lab["gold_relation"] and native["predicted_value"] == lab["gold_value"]
        pred_corr = derive_correspondence(native["observed_context_text"], native["observed_entity_text"],
                                          native["query_context_text"], native["query_entity_text"])
        corr_ok = ({"MATCH": 0, "SWAP": 1, "MISMATCH": 2}.get(pred_corr) == lab["gold_correspondence"])
        if lab["observed"]:
            aux["observed"] += 1
            aux["relation_correct"] += int(native["predicted_relation"] == lab["gold_relation"])
            aux["value_correct"] += int(native["predicted_value"] == lab["gold_value"])
        downstream["query_rows"] += 1; downstream["query_exact"] += int(query_ok)
        if lab["role_scorable"]:
            r4["eligible"] += 1; r4["correct"] += int(native_ok)
            downstream["eligible"] += 1; downstream["derived_correspondence_correct"] += int(corr_ok)
            downstream["full_record_exact"] += int(native_ok and aux_ok and query_ok and corr_ok)
            gold = lab["gold_ordered_label"]
            c = row["candidates"][0] if row["candidates"] else None
            top_ok = bool(c is not None and gold == (0 if c["initial_context_span"] == 1 else 1))
            top1["eligible"] += 1; top1["correct"] += int(top_ok)
            rows_out.append({"id": row["id"], "family_id": lab["family_id"],
                             "native_exact": native_ok, "top1_exact": top_ok})
    return {"native_r4": dict(r4), "menu_top1_r4_orientation": dict(top1),
            "frozen_aux": dict(aux), "downstream": dict(downstream), "rows": rows_out}


def main(output: Path):
    if sha_file(INDEX) != PINNED_INDEX_SHA:
        raise RuntimeError("public token index hash differs from the pinned v04 identity")
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        raise FileExistsError(output)
    worker = worker_module()
    worker.setup_cpu_worker()
    t0 = time.perf_counter()
    split_names = ("DEV_B_TRAIN", "DEV_B_TUNE", "DEV_B_CONFIRM")
    corpus_hashes = {sp: sha_file(RUN / "stage0a2r_corpus" / f"{sp.lower()}.jsonl") for sp in split_names}
    index_data = json.loads(INDEX.read_text(encoding="utf-8"))
    shard_pins = []
    for shard in index_data["shards"]:
        shard_path = Path(shard["path"])
        actual = sha_file(shard_path)
        if actual != shard["sha256"]:
            raise RuntimeError(f"feature shard hash mismatch: {shard_path}")
        shard_pins.append({"shard_id": shard["shard_id"], "path": str(shard_path),
                           "bytes": shard_path.stat().st_size, "sha256": actual})
    dataset_pins = {"worker_sha256": sha_file(SOURCE), "public_token_index_sha256": sha_file(INDEX),
                    "corpus_split_sha256": corpus_hashes, "feature_shards": shard_pins,
                    "analysis_code_sha256": {str(path): sha_file(path) for path in
                        (Path(__file__).resolve(), ROOT / "second_pass_oof.py", ROOT / "second_pass_metrics.py")}}
    input_manifest = {
        "identity": "FPI_BINDING_SECOND_PASS_DEV_V03_INPUTS",
        "classification": "opened_development_only",
        "created_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "dataset_pins": dataset_pins,
        "configuration": {"seeds": list(SEEDS), "r4_epochs": 120, "candidate_pairs": MENU_K,
            "reader_rank": READER_RANK, "reader_steps": READER_STEPS, "reader_batch": 32,
            "reader_parameter_cap": 250000, "unresolved_class": ABSTAIN_CLASS,
            "train_menu_generation": "five family-held-out folds per seed",
            "fold_normalization": "fit on fold TRAIN rows only"},
        "runtime": {"python": sys.version, "platform": platform.platform(), "torch": torch.__version__,
            "numpy": np.__version__, "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES")},
    }
    manifest_path = output.with_name(output.stem + "-input-manifest.json")
    with manifest_path.open("x", encoding="utf-8") as f:
        json.dump(input_manifest, f, indent=2, ensure_ascii=False)
        f.write("\n")
    all_results, parameter_counts, fit_times = {}, {}, {}
    for seed in SEEDS:
        cache_dir = output.parent / f"{output.stem}-seed{seed}-cache"
        cache_dir.mkdir(parents=True, exist_ok=False)
        splits, _, shards = worker.load_public_shards_and_splits(("DEV_B_TRAIN",))
        train_rows = splits["DEV_B_TRAIN"]
        stats = worker.compute_train_stats(train_rows, shards, depth_mode="dual")
        train_bt = worker.pack_rows_tensors(train_rows, shards, stats, include_supervision=True)
        r4, r4_params = worker.fit_risc_arm("R4", "dual", seed, train_bt, epochs=120)
        r4_sha = state_sha(r4)
        r4_file = save_weights(cache_dir / f"r4-seed{seed}.pt", r4)
        del train_bt
        gc.collect()
        train_oof = make_oof_train(worker, train_rows, shards, seed,
            cache_dir, corpus_hashes["DEV_B_TRAIN"], make_split, save_weights,
            read_jsonl, write_jsonl, state_sha, menu_k=MENU_K, folds=5)
        train_oof["r4_seed"] = seed
        del train_rows, splits, shards
        gc.collect()
        split_reports = {"DEV_B_TRAIN": train_oof}
        for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
            split_reports[split] = make_split(worker, r4, split, stats, cache_dir, corpus_hashes)
            split_reports[split]["r4_seed"] = seed
        del stats, r4
        gc.collect()
        train_block = split_reports["DEV_B_TRAIN"]
        train_x = np.memmap(train_block["files"]["features"], dtype=np.float16, mode="r", shape=tuple(train_block["feature_shape"]))
        train_labels_full = read_jsonl(Path(train_block["files"]["labels"]))
        fit_indices = [i for i, z in enumerate(train_labels_full) if z["gold_ordered_label"] is not None or z["unresolved_target"]]
        y = np.asarray([ABSTAIN_CLASS if train_labels_full[i]["unresolved_target"] else train_labels_full[i]["gold_ordered_label"] for i in fit_indices], dtype=np.int64)
        counts = np.asarray([train_labels_full[i]["menu_candidate_count"] for i in fit_indices], dtype=np.int64)
        tx = np.asarray(train_x[fit_indices]).copy()
        benchmark_n = min(128, len(y))
        _, _, benchmark_seconds = fit_reader(tx[:benchmark_n], y[:benchmark_n], counts[:benchmark_n], seed + 90000,
                                             interaction=False, steps=32)
        gc.collect()
        seed_results = {"r4_seed": seed, "r4_state_sha256": r4_sha, "r4_parameters": r4_params,
                        "r4_weight_file": r4_file,
                        "fit_examples": len(y), "training_targets": dict(Counter(map(int, y))), "splits": split_reports,
                        "train_only_timing_benchmark": {"examples": benchmark_n, "updates": 32,
                            "seconds": round(benchmark_seconds, 3),
                            "projected_seconds_for_512_updates": round(benchmark_seconds * READER_STEPS / 32, 3),
                            "evaluation_material_accessed": False},
                        "baseline": {sp: eval_fixed_baselines(split_reports[sp], sp) for sp in ("DEV_B_TUNE", "DEV_B_CONFIRM")},
                        "readers": {}}
        for arm_name, interaction in (("independent_C", False), ("joint_D", True)):
            reader, nparams, elapsed = fit_reader(tx, y, counts, seed, interaction)
            fit_times[f"{seed}_{arm_name}"] = elapsed
            parameter_counts[f"{seed}_{arm_name}"] = nparams
            arm_eval = {}
            for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
                arm_eval[split] = evaluate(reader, split_reports[split], split, arm_name)
                labels = read_jsonl(Path(split_reports[split]["files"]["labels"]))
                baseline = seed_results["baseline"][split]
                arm_eval[split]["paired_vs_native_r4"] = paired_family_comparison(
                    arm_eval[split], baseline, labels, "native_exact", seed + len(split))
                arm_eval[split]["paired_vs_menu_top1"] = paired_family_comparison(
                    arm_eval[split], baseline, labels, "top1_exact", seed + len(split) + 9)
            seed_results["readers"][arm_name] = {"parameters": nparams, "train_seconds": round(elapsed, 3),
                "state_sha256": state_sha(reader), "weight_file": save_weights(cache_dir / f"{arm_name}-seed{seed}.pt", reader),
                "evaluation": arm_eval}
            del reader
            gc.collect()
        all_results[str(seed)] = seed_results
        del train_x, tx, y, counts, train_labels_full
        gc.collect()
    if len(set(parameter_counts.values())) != 1:
        raise AssertionError(f"C/D capacity mismatch: {parameter_counts}")
    seed_effect_summary = {}
    for arm_name in ("independent_C", "joint_D"):
        for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
            for comp in ("paired_vs_native_r4", "paired_vs_menu_top1"):
                vals = [all_results[str(seed)]["readers"][arm_name]["evaluation"][split][comp]["arm_minus_baseline"]
                        for seed in SEEDS]
                seed_effect_summary[f"{arm_name}/{split}/{comp}"] = {
                    "seed_effects": vals, "mean_of_seed_effects": float(np.mean(vals))}
    result = {
        "identity": "FPI_BINDING_SECOND_PASS_DEV_V03",
        "classification": "opened_development_comparison_not_qualification",
        "parent": "FPI-00 Stage 0A.2R v04; reconstructed R4 per prespecified seed",
        "dataset_pins": dataset_pins,
        "input_manifest": {"path": str(manifest_path), "sha256": sha_file(manifest_path)},
        "configuration": {"candidate_seeds": list(SEEDS), "reader_seeds": list(SEEDS), "r4_epochs": 120,
            "menu_pairs": MENU_K, "reader_rank": READER_RANK, "reader_steps": READER_STEPS,
            "unresolved_class": ABSTAIN_CLASS, "capacity_matched_C_D": True,
            "train_menu_generation": "five family-held-out folds; normalization fit within fold",
            "gold_miss_training": "excluded from choice loss and reported as proposal miss; never mislabeled as semantic abstention",
            "training_unresolved": ["NO_OBSERVATION", "REPEATED_ID", "ROLE_DELETION_CTRL"]},
        "reader_parameters": parameter_counts, "reader_fit_seconds": fit_times,
        "paired_seed_effect_summary": seed_effect_summary,
        "elapsed_seconds": round(time.perf_counter() - t0, 3), "memory": worker.mem_snapshot(),
        "seed_results": all_results,
        "query_consumer_property": {"same_pair": derive_correspondence("A", "B", "A", "B"),
            "swapped_query": derive_correspondence("A", "B", "B", "A"),
            "unrelated_query": derive_correspondence("A", "B", "C", "D"),
            "observation_reader_query_input": False},
        "limitations": ["Synthetic opened v04 rows only.", "Candidate R4 is reconstructed from TRAIN for each seed.",
            "The new reader predicts ordered observation spans; query spans and predicate/value remain the same frozen R4 auxiliary path.",
            "No operational write authority or independent qualification is evaluated."],
    }
    with output.open("x", encoding="utf-8") as f:
        json.dump(result, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(json.dumps({"output": str(output), "identity": result["identity"],
        "elapsed_seconds": result["elapsed_seconds"], "memory": result["memory"],
        "reader_parameters": parameter_counts, "reader_fit_seconds": fit_times}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    main(args.output)
