"""Pinned direct loader for the released G-reasoner checkpoint.

The source checkout is immutable at the recorded GFM-RAG commit. The loader
recreates the published model config and enforces strict checkpoint loading.
An optional pure-PyTorch PyG message/aggregate path avoids the upstream custom
RSPMM extension on platforms where it is unavailable; it preserves the layer
equations but trades throughput for portability and must be parity-checked.
"""

from __future__ import annotations

import json
import importlib.machinery
import sys
import types
from pathlib import Path
from types import MethodType
from typing import Any

import torch


GFM_RAG_COMMIT = "b441d578f4853f7c149225eb9aeccc82fe69eb8d"
G_REASONER_REVISION = "a3a4ed2c62281e1c3e0551bd42f2072d9204674f"


def _validated_config(config_path: Path) -> dict[str, Any]:
    with config_path.open("r", encoding="utf-8") as stream:
        payload = json.load(stream)
    config = payload.get("model_config")
    if not isinstance(config, dict):
        raise ValueError("checkpoint config is missing model_config")
    expected = {
        "_target_": "gfmrag.models.gfm_reasoner.GraphReasoner",
        "use_ent_emb": "early-late-fusion",
        "feat_dim": 1024,
    }
    for key, value in expected.items():
        if config.get(key) != value:
            raise ValueError(f"unexpected G-reasoner {key}: {config.get(key)!r}")
    entity = config.get("entity_model", {})
    if (
        entity.get("_target_") != "gfmrag.models.ultra.models.QueryNBFNet"
        or entity.get("input_dim") != 1024
        or entity.get("hidden_dims") != [1024] * 6
        or entity.get("message_func") != "distmult"
        or entity.get("aggregate_func") != "sum"
        or entity.get("short_cut") is not True
        or entity.get("layer_norm") is not True
        or entity.get("return_hidden") is not True
    ):
        raise ValueError("published G-reasoner graph-model contract differs from the pinned starting ABI")
    return config


def _generic_propagate(layer: Any, edge_index: torch.Tensor, size: Any = None, **kwargs: Any) -> torch.Tensor:
    """Force PyG's message + aggregate implementation, bypassing RSPMM fusion."""

    from torch_geometric.nn.conv import MessagePassing

    layer.fuse = False
    return MessagePassing.propagate(layer, edge_index, size, **kwargs)


def _install_portable_aggregation(model: torch.nn.Module) -> None:
    layers = getattr(getattr(model, "entity_model", None), "layers", None)
    if layers is None:
        raise TypeError("loaded model has no QueryNBFNet message-passing layers")
    for layer in layers:
        layer.fuse = False
        layer.propagate = MethodType(_generic_propagate, layer)


def _install_pinned_package_root(source: Path) -> None:
    """Make the pinned model modules importable without GFM-RAG's RAG stack."""

    root = source / "gfmrag"
    existing = sys.modules.get("gfmrag")
    if existing is not None:
        loaded_from = getattr(existing, "__file__", None)
        if loaded_from is not None and Path(loaded_from).resolve().parent != root.resolve():
            raise RuntimeError(f"a different gfmrag package is already imported from {loaded_from}")
        return
    package = types.ModuleType("gfmrag")
    package.__path__ = [str(root)]
    package.__package__ = "gfmrag"
    spec = importlib.machinery.ModuleSpec("gfmrag", loader=None, is_package=True)
    spec.submodule_search_locations = [str(root)]
    package.__spec__ = spec
    sys.modules["gfmrag"] = package


def load_g_reasoner(
    *,
    model_dir: str | Path,
    gfm_rag_source: str | Path,
    device: str = "cuda:0",
    portable_aggregation: bool = True,
) -> torch.nn.Module:
    """Load the exact released GraphReasoner weights and architecture locally.

    This function does not download model files. `model_dir` must already
    contain `config.json` and `model.pth`; the caller owns their hash checks.
    """

    source = Path(gfm_rag_source).resolve()
    model_root = Path(model_dir).resolve()
    if not (source / "gfmrag" / "models" / "gfm_reasoner" / "model.py").is_file():
        raise FileNotFoundError(f"GFM-RAG source tree not found at {source}")
    if not (model_root / "config.json").is_file() or not (model_root / "model.pth").is_file():
        raise FileNotFoundError(f"expected pinned config.json and model.pth in {model_root}")
    if GFM_RAG_COMMIT not in _git_head(source):
        raise ValueError("GFM-RAG source HEAD does not match the pinned commit")

    _install_pinned_package_root(source)
    sys.path.insert(0, str(source))
    try:
        from gfmrag.models.gfm_reasoner import GraphReasoner
        from gfmrag.models.ultra.models import QueryNBFNet

        config = _validated_config(model_root / "config.json")
        model_config = dict(config)
        entity_config = dict(model_config.pop("entity_model"))
        entity_config.pop("_target_", None)
        model_config.pop("_target_", None)
        model = GraphReasoner(entity_model=QueryNBFNet(**entity_config), **model_config)
        state = torch.load(model_root / "model.pth", map_location="cpu", weights_only=True)
        if not isinstance(state, dict) or not isinstance(state.get("model"), dict):
            raise ValueError("released model.pth does not contain the expected {'model': state_dict} mapping")
        model.load_state_dict(state["model"], strict=True)
        model.to(torch.device(device))
        model.eval()
        if portable_aggregation:
            _install_portable_aggregation(model)
        return model
    finally:
        sys.path.remove(str(source))


def _git_head(source: Path) -> str:
    import subprocess

    completed = subprocess.run(
        ["git", "-C", str(source), "rev-parse", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
    )
    return completed.stdout.strip()

