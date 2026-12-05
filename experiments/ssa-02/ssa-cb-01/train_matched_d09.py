"""Gated matched SSA-D09 trainer. No evaluation path is accepted or read.

The runner is implemented for future use but intentionally not invoked in this
preparation task. It requires an externally issued owner/Chief authorization
receipt and a frozen TRAIN-only bundle before it can fit.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import os
import random
import subprocess
import sys
import time
from pathlib import Path

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  TOKENIZERS_PARALLELISM="false")
sys.dont_write_bytecode = True

ROOT = Path(__file__).resolve().parent
SSA = ROOT.parent
D05 = SSA / "ssa-d05"
MODEL = Path(r"D:\codex-runs\encoder-contrast-01\models\LFM2.5-Encoder-230M")
ENCODER_SHA256 = "e2365f4805d311697d46c9aa326e50862466dab0b62c94b67c22b61aa779e45d"
TRAIN_FILES = ("TRAIN-INPUTS.jsonl", "TRAIN-SPANS.jsonl",
               "TRAIN-TARGETS.jsonl", "TRAIN-GROUPS.jsonl")
FAMILY_COUNT = 24
WORLDS_PER_FAMILY = 8
ROWS_PER_WORLD = 4
TRAIN_ROW_COUNT = FAMILY_COUNT * WORLDS_PER_FAMILY * ROWS_PER_WORLD
CELLS = {"active_forward", "active_reversed", "passive_forward", "passive_reversed"}
SEEDS = (101, 211)
UPDATES = 512
BATCH_SIZE = 16
SEQ_CAP = 64
MAX_WALL_SECONDS = 953
MAX_PEAK_BYTES = 4 * 1024**3
MIN_FREE_MIB = 5 * 1024
RANK = 4
ALPHA = 8
HEAD_LR = 2e-2
LORA_LR = 1e-4
WEIGHT_DECAY = 1e-4
# This preparation build is deliberately not an executable D09 release. A
# future, separately reviewed release may remove this lock only after SSA-CB-01
# is approved and registered and the new TRAIN/evaluation freezes exist.
FIT_RELEASED = False


def sha(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def jsonl(path: Path) -> list[dict]:
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def _contains_forbidden_key(value) -> bool:
    forbidden = {"target", "target_class", "label", "family", "family_id",
                 "world", "world_id", "cell", "direction", "agent_role",
                 "recipient_role", "construction_family"}
    if isinstance(value, dict):
        return bool(forbidden & {str(key).casefold() for key in value}) or any(
            _contains_forbidden_key(child) for child in value.values())
    if isinstance(value, list):
        return any(_contains_forbidden_key(child) for child in value)
    return False


def load_train_bundle(train_root: Path) -> dict:
    """Read only the fixed manifest and four TRAIN files from train_root."""
    manifest_path = train_root / "TRAIN-MANIFEST.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    forbidden_manifest_keys = ("eval", "valid", "test", "protected", "prediction")
    flattened = json.dumps(manifest, ensure_ascii=False).casefold()
    if any(key in flattened for key in forbidden_manifest_keys):
        raise ValueError("TRAIN_MANIFEST_MUST_NOT_CONTAIN_NONTRAIN_REFERENCES")
    if manifest.get("status") != "TRAIN_ONLY_FROZEN":
        raise ValueError("TRAIN_BUNDLE_NOT_FROZEN")
    if manifest.get("identity") != "SSA-D09-TRAIN-v01":
        raise ValueError("TRAIN_BUNDLE_IDENTITY")
    for field in ("target_compiler_sha256", "family_catalogue_sha256"):
        value = manifest.get(field)
        if not isinstance(value, str) or len(value) != 64:
            raise ValueError("TRAIN_MANIFEST_MISSING_" + field.upper())
    if manifest.get("family_count") != FAMILY_COUNT or manifest.get("worlds_per_family") != WORLDS_PER_FAMILY:
        raise ValueError("TRAIN_SUPPORT_COUNTS")
    if manifest.get("row_count") != TRAIN_ROW_COUNT:
        raise ValueError("TRAIN_ROW_COUNT")
    expected_hashes = manifest.get("file_sha256", {})
    if set(expected_hashes) != set(TRAIN_FILES):
        raise ValueError("TRAIN_MANIFEST_FILE_ALLOWLIST")
    for name in TRAIN_FILES:
        if sha(train_root / name) != expected_hashes[name]:
            raise ValueError("TRAIN_SOURCE_HASH:" + name)

    rows = jsonl(train_root / TRAIN_FILES[0])
    spans = jsonl(train_root / TRAIN_FILES[1])
    targets = jsonl(train_root / TRAIN_FILES[2])
    groups = jsonl(train_root / TRAIN_FILES[3])
    if not all(len(part) == TRAIN_ROW_COUNT for part in (rows, spans, targets, groups)):
        raise ValueError("TRAIN_SIDE_CAR_CARDINALITY")
    ids = [row.get("id") for row in rows]
    if len(set(ids)) != TRAIN_ROW_COUNT:
        raise ValueError("TRAIN_INPUT_ID_UNIQUENESS")
    if any([part[i].get("id") for i in range(TRAIN_ROW_COUNT)] != ids
           for part in (spans, targets, groups)):
        raise ValueError("TRAIN_SIDE_CAR_ORDER")
    if any(_contains_forbidden_key(row) for row in rows + spans):
        raise ValueError("TARGET_OR_GROUP_METADATA_IN_MODEL_INPUT")
    if any(set(target) != {"id", "target_class"} or target["target_class"] not in (0, 1)
           for target in targets):
        raise ValueError("TRAIN_TARGET_ABI")
    if any(set(group) != {"id", "family_id", "world_id", "cell"} or group["cell"] not in CELLS
           for group in groups):
        raise ValueError("TRAIN_GROUP_ABI")
    if any([entity.get("id") for entity in row.get("entities", [])] != ["e0", "e1"]
           for row in rows):
        raise ValueError("TRAIN_ENTITY_ORDER_ABI")

    family_world_cells: dict[str, dict[str, set[str]]] = {}
    for group in groups:
        family = str(group["family_id"])
        world = str(group["world_id"])
        family_world_cells.setdefault(family, {}).setdefault(world, set()).add(group["cell"])
    if len(family_world_cells) != FAMILY_COUNT:
        raise ValueError("TRAIN_FAMILY_CARDINALITY")
    for worlds in family_world_cells.values():
        if len(worlds) != WORLDS_PER_FAMILY or any(cells != CELLS for cells in worlds.values()):
            raise ValueError("TRAIN_FAMILY_WORLD_CELL_BALANCE")
    return {"manifest": manifest, "manifest_sha256": sha(manifest_path),
            "rows": rows, "spans": spans, "targets": targets, "groups": groups,
            "source_sha256": {name: expected_hashes[name] for name in TRAIN_FILES},
            "family_count": len(family_world_cells)}


def validate_approval(path: Path, bundle: dict) -> dict:
    approval = json.loads(path.read_text(encoding="utf-8"))
    required = {
        "status": "OWNER_APPROVED_AND_CHIEF_REGISTERED",
        "policy_identity": "SSA-CB-01",
        "experiment_identity": "SSA-D09-v01",
        "training_authorized": True,
        "train_manifest_sha256": bundle["manifest_sha256"],
    }
    for key, value in required.items():
        if approval.get(key) != value:
            raise ValueError("APPROVAL_RECEIPT_MISMATCH:" + key)
    for field in ("evaluation_freeze_sha256", "owner_approval_receipt_sha256",
                  "chief_registration_receipt_sha256"):
        value = approval.get(field)
        if not isinstance(value, str) or len(value) != 64:
            raise ValueError("APPROVAL_MISSING_" + field.upper())
    return approval


def gpu_preflight() -> dict:
    output = subprocess.run(
        ["nvidia-smi", "--query-gpu=name,memory.total,memory.free,utilization.gpu",
         "--format=csv,noheader,nounits"], check=True, capture_output=True, text=True).stdout.strip()
    fields = [part.strip() for part in output.splitlines()[0].split(",")]
    status = {"name": fields[0], "memory_total_mib": int(fields[1]),
              "memory_free_mib": int(fields[2]), "utilization_percent": int(fields[3])}
    if status["memory_free_mib"] < MIN_FREE_MIB or status["utilization_percent"] >= 60:
        raise RuntimeError("GPU_PREFLIGHT_UNSAFE")
    return status


def tokenize_bundle(bundle: dict, tokenizer) -> list[dict]:
    span_by_id = {row["id"]: row for row in bundle["spans"]}
    target_by_id = {row["id"]: row for row in bundle["targets"]}
    group_by_id = {row["id"]: row for row in bundle["groups"]}
    tokenized = []
    for row in bundle["rows"]:
        prefix = "Reference time: " + row["reference_time"]["value"] + "\n"
        encoded = tokenizer(prefix + row["text"], return_offsets_mapping=True,
                            truncation=False)
        raw_offsets = encoded.pop("offset_mapping")
        offsets = [(max(0, start - len(prefix)), max(0, end - len(prefix)))
                   if end > len(prefix) else (0, 0) for start, end in raw_offsets]
        if len(encoded["input_ids"]) > SEQ_CAP:
            raise ValueError("TRAIN_SEQUENCE_EXCEEDS_64_TOKEN_CAP")
        span = span_by_id[row["id"]]["entity_spans"]
        if set(span) != {"e0", "e1"}:
            raise ValueError("TRAIN_SPAN_ENTITY_KEYS")
        role_indexes = []
        for key in ("e0", "e1"):
            selected = [i for i, (start, end) in enumerate(offsets)
                        if end > start and any(start < b and a < end for a, b in span[key])]
            if not selected:
                raise ValueError("TRAIN_SPAN_HAS_NO_TOKENS")
            role_indexes.append(selected)
        context_indexes = [i for i, (start, end) in enumerate(offsets) if end > start]
        if not context_indexes:
            raise ValueError("TRAIN_CONTEXT_HAS_NO_SOURCE_TOKENS")
        tokenized.append({"id": row["id"], "input_ids": encoded["input_ids"],
                          "attention_mask": encoded.get("attention_mask", [1] * len(encoded["input_ids"])),
                          "role_indexes": role_indexes, "context_indexes": context_indexes,
                          "target_class": int(target_by_id[row["id"]]["target_class"]),
                          "family_id": group_by_id[row["id"]]["family_id"],
                          "world_id": group_by_id[row["id"]]["world_id"],
                          "cell": group_by_id[row["id"]]["cell"]})
    return tokenized


def token_length_summary(records: list[dict]) -> dict:
    lengths = [len(record["input_ids"]) for record in records]
    if not lengths or max(lengths) > SEQ_CAP:
        raise ValueError("TRAIN_SEQUENCE_LENGTH_AUDIT")
    histogram: dict[str, int] = {}
    for length in lengths:
        key = str(length)
        histogram[key] = histogram.get(key, 0) + 1
    return {"count": len(lengths), "minimum": min(lengths), "maximum": max(lengths),
            "cap": SEQ_CAP, "histogram": dict(sorted(histogram.items(), key=lambda row: int(row[0]))),
            "silent_truncation": False}


def make_update_batches(size: int, seed: int) -> list[list[int]]:
    rng = random.Random(seed)
    batches = []
    while len(batches) < UPDATES:
        order = list(range(size))
        rng.shuffle(order)
        for start in range(0, size, BATCH_SIZE):
            batches.append(order[start:start + BATCH_SIZE])
            if len(batches) == UPDATES:
                break
    if any(len(batch) != BATCH_SIZE for batch in batches):
        raise ValueError("BATCH_ORDER_SHAPE")
    return batches


def _lora_linear(base, rank: int, alpha: int, torch):
    from torch import nn
    import torch.nn.functional as F

    class LoRALinear(nn.Module):
        def __init__(self, linear):
            super().__init__()
            self.base = linear
            self.base.requires_grad_(False)
            self.a = nn.Parameter(torch.empty(rank, linear.in_features,
                                               device=linear.weight.device,
                                               dtype=linear.weight.dtype))
            self.b = nn.Parameter(torch.zeros(linear.out_features, rank,
                                               device=linear.weight.device,
                                               dtype=linear.weight.dtype))
            nn.init.kaiming_uniform_(self.a, a=math.sqrt(5))
            self.scale = alpha / rank

        def forward(self, x):
            return self.base(x) + F.linear(F.linear(x, self.a), self.b) * self.scale

    return LoRALinear(base)


def attach_lora(encoder, seed: int, torch) -> tuple[list, list[str]]:
    from transformers.models.lfm2.modeling_lfm2 import Lfm2Attention

    modules = [(name, module) for name, module in encoder.named_modules()
               if isinstance(module, Lfm2Attention)]
    if len(modules) < 2:
        raise ValueError("LFM2_ATTENTION_MODULES_MISSING")
    adapted = []
    parameters = []
    with torch.random.fork_rng(devices=[torch.cuda.current_device()]):
        torch.manual_seed(seed + 2100)
        torch.cuda.manual_seed_all(seed + 2100)
        for name, module in modules[-2:]:
            for projection in ("q_proj", "v_proj"):
                wrapped = _lora_linear(getattr(module, projection), RANK, ALPHA, torch)
                setattr(module, projection, wrapped)
                parameters.extend((wrapped.a, wrapped.b))
                adapted.append(f"{name}.{projection}")
    if sum(parameter.numel() for parameter in parameters) != 28672:
        raise ValueError("LORA_PARAMETER_COUNT")
    return parameters, adapted


def _head_state(seed: int, torch) -> dict:
    with torch.random.fork_rng(devices=[]):
        torch.manual_seed(seed + 1100)
        head = torch.nn.Linear(640, 1, dtype=torch.float32)
        return {key: value.detach().cpu().clone() for key, value in head.state_dict().items()}


def _collate(records: list[dict], indexes: list[int], pad_id: int, device, torch):
    length = max(len(records[i]["input_ids"]) for i in indexes)
    ids = torch.full((len(indexes), length), pad_id, dtype=torch.long, device=device)
    mask = torch.zeros_like(ids)
    selected = []
    labels = []
    for batch_i, index in enumerate(indexes):
        item = records[index]
        count = len(item["input_ids"])
        ids[batch_i, :count] = torch.tensor(item["input_ids"], device=device)
        mask[batch_i, :count] = 1
        selected.append(item)
        labels.append(item["target_class"])
    return ids, mask, selected, torch.tensor(labels, dtype=torch.long, device=device)


def pair_features(hidden, mask, selected: list[dict], projection_context,
                  projection_entity, torch):
    rows = []
    for index, item in enumerate(selected):
        sequence = hidden[index].float()
        context = sequence[item["context_indexes"]].mean(0) @ projection_context
        first = sequence[item["role_indexes"][0]].mean(0) @ projection_entity
        second = sequence[item["role_indexes"][1]].mean(0) @ projection_entity
        forward = torch.cat((context, first, second, first * second, first - second))
        reverse = torch.cat((context, second, first, second * first, second - first))
        rows.append(torch.stack((forward, reverse)))
    return torch.stack(rows)


def fit_arm(arm: str, seed: int, records: list[dict], batch_order: list[list[int]],
            model_root: Path, output_root: Path, torch, tokenizer,
            projection_context, projection_entity, started_at: float) -> dict:
    from transformers import AutoModelForMaskedLM
    import torch.nn.functional as F

    wrapper, load_info = AutoModelForMaskedLM.from_pretrained(
        model_root, local_files_only=True, trust_remote_code=True,
        attn_implementation="eager", dtype=torch.float32, output_loading_info=True)
    if any(load_info.get(key) for key in ("missing_keys", "unexpected_keys", "mismatched_keys")):
        raise ValueError("ENCODER_LOAD_KEYS")
    encoder = wrapper.lfm2.cuda()
    encoder.requires_grad_(False)
    adapted_modules = []
    if arm == "adapted":
        lora_parameters, adapted_modules = attach_lora(encoder, seed, torch)
    elif arm != "frozen":
        raise ValueError("UNKNOWN_ARM")
    with torch.random.fork_rng(devices=[torch.cuda.current_device()]):
        torch.manual_seed(seed + 1100)
        torch.cuda.manual_seed_all(seed + 1100)
        head = torch.nn.Linear(640, 1, dtype=torch.float32, device="cuda")
    head.load_state_dict(_head_state(seed, torch), strict=True)
    groups = [{"params": list(head.parameters()), "lr": HEAD_LR}]
    if arm == "adapted":
        groups.insert(0, {"params": lora_parameters, "lr": LORA_LR})
    optimizer = torch.optim.AdamW(groups, weight_decay=WEIGHT_DECAY)

    cached = None
    if arm == "frozen":
        cached = [None] * len(records)
        encoder.eval()
        with torch.no_grad():
            for start in range(0, len(records), BATCH_SIZE):
                picks = list(range(start, min(start + BATCH_SIZE, len(records))))
                ids, mask, selected, _ = _collate(records, picks, tokenizer.pad_token_id,
                                                    torch.device("cuda"), torch)
                hidden = encoder(input_ids=ids, attention_mask=mask,
                                 use_cache=False).last_hidden_state
                features = pair_features(hidden, mask, selected, projection_context,
                                         projection_entity, torch).detach().cpu()
                for local, record_index in enumerate(picks):
                    cached[record_index] = features[local]

    history = []
    for update, picks in enumerate(batch_order, start=1):
        if time.perf_counter() - started_at > MAX_WALL_SECONDS:
            raise TimeoutError("D09_TOTAL_WALL_CAP")
        optimizer.zero_grad(set_to_none=True)
        if arm == "frozen":
            x = torch.stack([cached[index] for index in picks]).to("cuda")
            labels = torch.tensor([records[index]["target_class"] for index in picks],
                                  dtype=torch.long, device="cuda")
            logits = head(x).squeeze(-1)
        else:
            ids, mask, selected, labels = _collate(
                records, picks, tokenizer.pad_token_id, torch.device("cuda"), torch)
            with torch.autocast(device_type="cuda", dtype=torch.bfloat16):
                hidden = encoder(input_ids=ids, attention_mask=mask,
                                 use_cache=False).last_hidden_state
                features = pair_features(hidden, mask, selected, projection_context,
                                         projection_entity, torch)
                logits = head(features).squeeze(-1)
        loss = F.cross_entropy(logits, labels)
        if not torch.isfinite(loss):
            raise FloatingPointError("D09_NONFINITE_LOSS")
        loss.backward()
        optimizer.step()
        if update % 64 == 0 or update == UPDATES:
            history.append({"update": update, "train_loss": float(loss.detach().cpu())})
    torch.cuda.synchronize()
    peak_bytes = int(torch.cuda.max_memory_allocated())
    if peak_bytes > MAX_PEAK_BYTES:
        raise RuntimeError("D09_VRAM_CAP")
    checkpoint = {"identity": "SSA-D09-v01", "arm": arm, "seed": seed,
                  "update": UPDATES, "encoder_sha256": ENCODER_SHA256,
                  "head_state": {key: value.detach().cpu().clone()
                                 for key, value in head.state_dict().items()},
                  "lora_state": ({key: value.detach().cpu().clone()
                                  for key, value in encoder.state_dict().items()
                                  if "lora" in key or ".a" in key or ".b" in key}
                                 if arm == "adapted" else {}),
                  "adapted_modules": adapted_modules}
    checkpoint_path = output_root / f"{arm}-seed-{seed}.pt"
    torch.save(checkpoint, checkpoint_path)
    receipt = {"arm": arm, "seed": seed, "updates": UPDATES,
               "adapted_modules": adapted_modules,
               "checkpoint": checkpoint_path.name,
               "checkpoint_sha256": sha(checkpoint_path),
               "peak_cuda_allocated_mib": round(peak_bytes / 1024**2, 3),
               "train_curve": history}
    del optimizer, head, encoder, wrapper
    torch.cuda.empty_cache()
    return receipt


def run_fit(train_root: Path, output_root: Path, approval_path: Path) -> dict:
    if not FIT_RELEASED:
        raise PermissionError(
            "SSA_D09_FIT_RELEASE_LOCKED: SSA-CB-01 is proposed, not active; "
            "create a separately reviewed release after owner approval, "
            "Chief/Library registration, and both freezes"
        )
    if output_root.exists():
        raise FileExistsError("D09_OUTPUT_EXISTS_PRESERVE_AND_VERSION")
    bundle = load_train_bundle(train_root)
    approval = validate_approval(approval_path, bundle)
    if sha(MODEL / "model.safetensors") != ENCODER_SHA256:
        raise ValueError("ENCODER_WEIGHTS_HASH")
    gpu = gpu_preflight()

    sys.path[:0] = [str(SSA), str(D05)]
    import torch
    from transformers import AutoTokenizer
    from readouts_d05 import make_projections

    torch.set_num_threads(1)
    torch.manual_seed(0)
    device = torch.device("cuda:0")
    tokenizer = AutoTokenizer.from_pretrained(MODEL, local_files_only=True,
                                               trust_remote_code=True)
    records = tokenize_bundle(bundle, tokenizer)
    token_lengths = token_length_summary(records)
    order_by_seed = {seed: make_update_batches(len(records), seed + 9100) for seed in SEEDS}
    projection_context, projection_entity = make_projections()
    projection_context = projection_context.to(device=device, dtype=torch.float32)
    projection_entity = projection_entity.to(device=device, dtype=torch.float32)
    output_root.mkdir(parents=True, exist_ok=False)
    started_at = time.perf_counter()
    encoder_files = ("config.json", "model.safetensors",
                     "modeling_lfm2_bidirectional.py", "tokenizer.json",
                     "tokenizer_config.json", "special_tokens_map.json")
    encoder_hashes = {name: sha(MODEL / name) for name in encoder_files}
    started = {"identity": "SSA-D09-v01", "status": "STARTED",
               "approval_sha256": sha(approval_path),
               "train_manifest_sha256": bundle["manifest_sha256"],
               "train_sources_sha256": bundle["source_sha256"],
               "trainer_sha256": sha(Path(__file__)),
               "encoder_artifact_sha256": encoder_hashes,
               "runtime": {"python": sys.version.split()[0], "torch": torch.__version__,
                           "transformers": __import__("transformers").__version__},
               "train_token_length_audit": token_lengths,
               "gpu_preflight": gpu, "started_unix": time.time(),
               "evaluation_or_prediction_files_opened": False}
    (output_root / "STARTED.json").write_text(json.dumps(started, indent=2) + "\n")
    receipts = []
    try:
        for seed in SEEDS:
            for arm in ("frozen", "adapted"):
                receipts.append(fit_arm(
                    arm, seed, records, order_by_seed[seed], MODEL, output_root,
                    torch, tokenizer, projection_context, projection_entity, started_at))
        final = {"identity": "SSA-D09-v01", "status": "FITS_COMPLETE_TRAIN_ONLY",
                 "approval_sha256": sha(approval_path),
                 "train_manifest_sha256": bundle["manifest_sha256"],
                 "train_sources_sha256": bundle["source_sha256"],
                 "encoder_sha256": ENCODER_SHA256,
                 "trainer_sha256": sha(Path(__file__)),
                 "encoder_artifact_sha256": encoder_hashes,
                 "runtime": started["runtime"],
                 "train_token_length_audit": token_lengths,
                 "fit_receipts": receipts,
                 "total_wall_seconds": round(time.perf_counter() - started_at, 3),
                 "evaluation_or_prediction_files_opened": False}
        (output_root / "TRAIN-FIT-RECEIPT.json").write_text(json.dumps(final, indent=2) + "\n")
        return final
    except Exception as error:
        failure = {"identity": "SSA-D09-v01", "status": "FAILED_NO_AUTO_RESUME",
                   "error_type": type(error).__name__, "error": str(error),
                   "completed_fit_receipts": receipts,
                   "total_wall_seconds": round(time.perf_counter() - started_at, 3),
                   "approval_sha256": sha(approval_path),
                   "train_manifest_sha256": bundle["manifest_sha256"]}
        (output_root / "FAILED.json").write_text(json.dumps(failure, indent=2) + "\n")
        raise


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--train-root", type=Path, required=True)
    parser.add_argument("--output-root", type=Path, required=True)
    parser.add_argument("--fit", action="store_true",
                        help="Fit only with a valid owner+Chief approval receipt")
    parser.add_argument("--approval-receipt", type=Path)
    args = parser.parse_args()
    bundle = load_train_bundle(args.train_root)
    if not args.fit:
        print(json.dumps({"identity": "SSA-D09-v01", "status": "TRAIN_BUNDLE_PREFLIGHT_ONLY",
                          "train_manifest_sha256": bundle["manifest_sha256"],
                          "rows": len(bundle["rows"]), "families": bundle["family_count"],
                          "fit_started": False, "evaluation_or_prediction_files_opened": False}, indent=2))
        return
    if args.approval_receipt is None:
        raise PermissionError("SSA_D09_REQUIRES_OWNER_AND_CHIEF_APPROVAL_RECEIPT")
    print(json.dumps(run_fit(args.train_root, args.output_root,
                             args.approval_receipt), indent=2))


if __name__ == "__main__":
    main()
