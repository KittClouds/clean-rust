"""CPU-only upstream source smoke, using each source tree in an isolated child."""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import types
from pathlib import Path


ROOT = Path(__file__).parents[1]
REFS = ROOT / "references"
ENVS = Path(r"D:\cmm-01-developing-organism-v01\envs")


def _tensors(value):
    import torch

    if isinstance(value, torch.Tensor):
        return [value]
    if isinstance(value, (tuple, list)):
        return [t for item in value for t in _tensors(item)]
    return []


def _child(family: str) -> dict:
    import torch

    # Load only the pinned model modules under their original names. Upstream
    # package initializers import unrelated optional model families (including
    # FlashAttention); this cell-focused harness does not initialize those.
    source_root = Path(os.environ["PYTHONPATH"])
    models_package = types.ModuleType("models")
    models_package.__path__ = [str(source_root / "models")]
    models_package.__package__ = "models"
    sys.modules["models"] = models_package
    cells_package = types.ModuleType("models.cells")
    cells_package.__path__ = [str(source_root / "models" / "cells")]
    cells_package.__package__ = "models.cells"
    sys.modules["models.cells"] = cells_package

    torch.set_num_threads(1)
    torch.use_deterministic_algorithms(True)
    torch.manual_seed(20261212)

    if family == "cmm":
        from models.cells.cmm import ContinuousMemoryMachine

        model = ContinuousMemoryMachine(
            d_input=4,
            d_model=8,
            memory_length=4,
            dropout=0.0,
            num_long_term_memory_tokens=3,
            memory_transformer_layers=1,
            num_heads=2,
            synapse_type="mlp",
        ).cpu().eval()
        recurrent = True
    elif family == "cmm_ctm":
        from models.cells.ctm import ContinuousThoughtMachine

        model = ContinuousThoughtMachine(d_input=4, d_model=8, memory_length=4, dropout=0.0).cpu().eval()
        recurrent = True
    elif family in {"plastic_ctm", "nonplastic_ctm"}:
        from models.cells.ctm import ContinuousThoughtMachineCell

        model = ContinuousThoughtMachineCell(
            d_input=4,
            d_model=8,
            memory_length=4,
            dropout=0.0,
            plastic=(family == "plastic_ctm"),
        ).cpu().eval()
        recurrent = True
    elif family == "original_ctm":
        from models.ctm import ContinuousThoughtMachine

        model = ContinuousThoughtMachine(
            iterations=3,
            d_model=8,
            d_input=4,
            heads=2,
            n_synch_out=8,
            n_synch_action=8,
            synapse_depth=1,
            memory_length=4,
            deep_nlms=False,
            memory_hidden_dims=4,
            do_layernorm_nlm=False,
            backbone_type="none",
            positional_embedding_type="none",
            out_dims=3,
            prediction_reshaper=[3],
            dropout=0.0,
            neuron_select_type="random-pairing",
        ).cpu().eval()
        recurrent = False
    else:
        raise ValueError(family)

    x = torch.linspace(-0.25, 0.25, 4).reshape(1, 4)

    def trace_once():
        torch.manual_seed(20261212)
        if recurrent:
            state = model.initialize_state()
            outputs = []
            all_states = []
            with torch.no_grad():
                for _ in range(4):
                    out, state = model(x, state)
                    outputs.append(out.detach().clone())
                    all_states.append(tuple(t.detach().clone() for t in _tensors(state)))
            tensors = outputs + [t for step in all_states for t in step]
            shapes = {
                "output": list(outputs[-1].shape),
                "recurrent_state": [list(t.shape) for t in _tensors(state)],
            }
        else:
            # Original CTM's feature interface is image-like: B,C,H,W with
            # backbone_type='none' treats C as its feature width.
            x_image = torch.linspace(-0.25, 0.25, 4 * 4 * 4).reshape(1, 4, 4, 4)
            with torch.no_grad():
                values = model(x_image)
            tensors = _tensors(values)
            shapes = {"returned": [list(t.shape) for t in tensors]}
        finite = all(bool(torch.isfinite(t).all()) for t in tensors)
        return tensors, shapes, finite

    first, shapes, finite = trace_once()
    second, _, finite2 = trace_once()
    repeat_error = max(
        (float((a - b).abs().max()) for a, b in zip(first, second)),
        default=0.0,
    )
    if len(first) != len(second):
        raise AssertionError("deterministic replay returned a different tensor roster")

    sync_error = None
    sync = getattr(model, "synchronizer", None)
    if sync is not None and family != "original_ctm":
        d = model.d_model
        z = torch.linspace(-0.4, 0.4, d).reshape(1, d)
        sync_width = sync.r.numel()
        alpha0 = torch.full((1, sync_width), 0.2)
        beta0 = torch.full((1, sync_width), 0.5)
        with torch.no_grad():
            actual, alpha, beta = sync(z, alpha0, beta0)
            pair = z[:, sync.neuron_idxs_left] * z[:, sync.neuron_idxs_right]
            decay = torch.exp(-sync.r).reshape(1, -1)
            alpha_ref = decay * alpha0 + pair
            beta_ref = decay * beta0 + 1.0
            if family == "plastic_ctm" or family == "nonplastic_ctm":
                signal = alpha_ref / (torch.sqrt(beta_ref) + 1e-8)
            else:
                signal = alpha_ref / beta_ref + 1e-8
            expected = sync.rmsn(signal) if hasattr(sync, "rmsn") else signal
            sync_error = float((actual - expected).abs().max())
            alpha_error = float((alpha - alpha_ref).abs().max())
            beta_error = float((beta - beta_ref).abs().max())
        sync_error = max(sync_error, alpha_error, beta_error)

    if family == "original_ctm":
        z1 = torch.linspace(-0.3, 0.3, model.d_model).reshape(1, model.d_model)
        z2 = torch.linspace(0.4, -0.2, model.d_model).reshape(1, model.d_model)
        decay = torch.exp(-model.decay_params_out).reshape(1, -1)
        left = model.out_neuron_indices_left
        right = model.out_neuron_indices_right
        with torch.no_grad():
            actual1, alpha1, beta1 = model.compute_synchronisation(z1, None, None, decay, "out")
            p1 = z1[:, left] * z1[:, right]
            expected1 = p1 / torch.sqrt(torch.ones_like(p1))
            actual2, alpha2, beta2 = model.compute_synchronisation(z2, alpha1, beta1, decay, "out")
            p2 = z2[:, left] * z2[:, right]
            alpha2_ref = decay * p1 + p2
            beta2_ref = decay * torch.ones_like(p1) + 1.0
            expected2 = alpha2_ref / torch.sqrt(beta2_ref)
            sync_error = max(
                float((actual1 - expected1).abs().max()),
                float((actual2 - expected2).abs().max()),
                float((alpha2 - alpha2_ref).abs().max()),
                float((beta2 - beta2_ref).abs().max()),
            )

    result = {
        "family": family,
        "torch": torch.__version__,
        "numpy": __import__("numpy").__version__,
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES"),
        "cuda_available": torch.cuda.is_available(),
        "loader_mode": "isolated_namespace_import; upstream model source files unchanged",
        "parameters": sum(p.numel() for p in model.parameters()),
        "finite_outputs_and_state": finite and finite2,
        "replay_max_abs_error": repeat_error,
        "sync_equation_max_abs_error": sync_error,
        "shapes": shapes,
    }
    if not result["finite_outputs_and_state"] or repeat_error > 0:
        raise AssertionError(result)
    if sync_error is not None and sync_error > 1e-6:
        raise AssertionError(result)
    return result


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--child", choices=["cmm", "cmm_ctm", "original_ctm", "plastic_ctm", "nonplastic_ctm"])
    args = parser.parse_args()
    if args.child:
        print(json.dumps(_child(args.child), sort_keys=True))
        return

    jobs = [
        ("cmm", "cmm-cpu", "continuous-memory-machines"),
        ("cmm_ctm", "cmm-cpu", "continuous-memory-machines"),
        ("original_ctm", "cmm-cpu", "continuous-thought-machines"),
        ("plastic_ctm", "plastic-cpu", "plastic-rnns"),
        ("nonplastic_ctm", "plastic-cpu", "plastic-rnns"),
    ]
    results = []
    for family, env_name, repo_name in jobs:
        python = ENVS / env_name / "Scripts" / "python.exe"
        repo = REFS / repo_name
        env = os.environ.copy()
        env["CUDA_VISIBLE_DEVICES"] = ""
        env["PYTHONPATH"] = str(repo)
        proc = subprocess.run(
            [str(python), str(Path(__file__).resolve()), "--child", family],
            cwd=repo,
            env=env,
            text=True,
            capture_output=True,
            check=False,
        )
        if proc.returncode:
            raise RuntimeError(f"{family} failed: {proc.stdout}\n{proc.stderr}")
        payload = next(line for line in reversed(proc.stdout.splitlines()) if line.startswith("{"))
        results.append(json.loads(payload))

    receipt = {
        "schema": "cmm-01-source-cell-smoke-v1",
        "purpose": "CPU-only import, one-step/recurrent cell, deterministic replay, finite-state and source sync-equation checks",
        "training": False,
        "gpu_used": False,
        "models": results,
        "interpretation": "This smoke is not upstream benchmark reproduction, cross-implementation parity, or qualification.",
    }
    output = ROOT / "artifacts" / "stage-a" / "source-cell-smoke.json"
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
