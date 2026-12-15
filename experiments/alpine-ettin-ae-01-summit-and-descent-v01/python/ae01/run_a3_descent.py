"""A3 Functional Descent (`D0..D7` + factorial diagnostic substitutions + AF01..AF15 atlas)."""

from __future__ import annotations

import copy
import json
import sys
from pathlib import Path
from typing import Any, Dict, List, Mapping

import torch

PKG_ROOT = Path(__file__).resolve().parent.parent
EXP_ROOT = PKG_ROOT.parent
BANK_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-01")
CKPT_DIR = BANK_ROOT / "checkpoints"
POP_DIR = BANK_ROOT / "populations"

if str(PKG_ROOT) not in sys.path:
    sys.path.insert(0, str(PKG_ROOT))

from ae01.metrics_and_train import evaluate_specimen, precollate_dataset  # noqa: E402
from ae01.specimens import SpecimenConfig, build_specimen  # noqa: E402
from ae01.vocab_and_encoding import AE01Vocabulary, assert_non_confirm_path  # noqa: E402


def load_jsonl(path: Path) -> List[Dict[str, Any]]:
    assert_non_confirm_path(path)
    with open(path, "r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def make_reduced_depth(episodes: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    """D5 diagnostic slice: keep 1-2 step support/single-clause episodes on same worlds."""
    out = []
    for ep in episodes:
        ep_c = copy.deepcopy(ep)
        sups = ep_c.get("support_events", [])
        ep_c["support_events"] = sups[:2]
        out.append(ep_c)
    return out


def make_isolated_update_slice(episodes: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    """D7 diagnostic slice: isolate single-step transition (1 lawful support event -> query)."""
    out = []
    for ep in episodes:
        ep_c = copy.deepcopy(ep)
        sups = [ev for ev in ep_c.get("support_events", []) if ev.get("final_obs") is not None]
        ep_c["support_events"] = sups[:1]
        out.append(ep_c)
    return out


def classify_af_failures(rec: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Classify observed residuals into AF01..AF15 taxonomy."""
    d0 = rec["axes"]["D0_RAW"]["world_exact_match"]
    d1 = rec["axes"]["D1_ROLE_SPANS"]["world_exact_match"]
    d2 = rec["axes"]["D2_BOUND_HANDLES"]["world_exact_match"]
    d3 = rec["axes"]["D3_TYPED_AST"]["world_exact_match"]
    d4 = rec["axes"]["D4_KNOWN_MEANINGS"]["world_exact_match"]
    l0 = rec["strata"].get("L0", {}).get("world_exact_match", 0.0)
    l1 = rec["strata"].get("L1", {}).get("world_exact_match", 0.0)
    l2 = rec["strata"].get("L2", {}).get("world_exact_match", 0.0)
    amb = rec["axes"]["D0_RAW"]["abstain_auroc"]

    findings = []
    if d1 - d0 >= 0.015:
        findings.append({"id": "AF02", "territory": "Incorrect role localization", "delta_pp": round((d1 - d0) * 100, 2)})
    if d2 - d1 >= 0.015:
        findings.append({"id": "AF03", "territory": "Incorrect operand binding", "delta_pp": round((d2 - d1) * 100, 2)})
    if d3 - d2 >= 0.015:
        findings.append({"id": "AF06", "territory": "Inadequate syntactic/representational geometry", "delta_pp": round((d3 - d2) * 100, 2)})
    if d4 - d3 >= 0.015 or l0 < 0.90:
        findings.append({"id": "AF07", "territory": "Failed lexical acquisition", "l0_acc": round(l0, 4), "d4_minus_d3_pp": round((d4 - d3) * 100, 2)})
    if l0 - l1 >= 0.15:
        findings.append({"id": "AF08", "territory": "Failed functional composition (L1 < L0)", "l0_minus_l1_pp": round((l0 - l1) * 100, 2)})
    if 1.0 - d4 >= 0.25:
        findings.append({"id": "AF09", "territory": "Incorrect execution under known meanings", "residual_err": round(1.0 - d4, 4)})
    if amb < 0.70:
        findings.append({"id": "AF04", "territory": "Identity ambiguity / uncertainty calibration deficit", "abstain_auroc": round(amb, 4)})
    if l2 < 0.85:
        findings.append({"id": "AF10", "territory": "Credit assignment / multi-clause interference", "l2_acc": round(l2, 4)})
    return findings


def main() -> None:
    device = "cuda" if torch.cuda.is_available() else "cpu"
    vocab = AE01Vocabulary()
    dev_eps = load_jsonl(POP_DIR / "ae_dev.jsonl")
    sel_eps = load_jsonl(POP_DIR / "ae_select.jsonl")

    # Precollate diagnostic modes on AE-DEV (oracle-assisted diagnostics remain strictly DEV)
    diag_batches: Dict[str, Dict[str, Any]] = {}
    for dmode in ("D0_RAW", "D1_ROLE_SPANS", "D2_BOUND_HANDLES", "D3_TYPED_AST"):
        diag_batches[dmode] = precollate_dataset(dev_eps, vocab=vocab, mode=dmode, include_targets=True, device=device)

    # D4_KNOWN_MEANINGS uses episode hidden_mapping STRICTLY inside this diagnostic oracle arm!
    from ae01.vocab_and_encoding import collate_episode_batch  # noqa: E402

    # Per-episode diagnostic known meanings encoded individually then batched
    d4_list = []
    for ep in dev_eps:
        km = (ep.get("evaluator_only") or {}).get("hidden_mapping") or {}
        d4_list.append(ep)
    # Encode per episode with its diagnostic hidden_mapping
    from ae01.vocab_and_encoding import (  # noqa: E402
        MAX_AST_TOKENS, MAX_CONTAINERS, MAX_PROMPT_TOKENS, encode_episode, extract_eval_targets
    )
    # Reuse collate_episode_batch on a single merged mapping if unique, else encode per-ep cleanly
    d4_batches_single = [
        collate_episode_batch(
            [ep],
            vocab=vocab,
            mode="D4_KNOWN_MEANINGS",
            deliver_due_feedback=True,
            diagnostic_known_meanings=(ep.get("evaluator_only") or {}).get("hidden_mapping") or {},
            include_targets=True,
            device="cpu",
        )
        for ep in dev_eps
    ]
    d4_merged: Dict[str, Any] = {}
    for k in d4_batches_single[0]:
        v0 = d4_batches_single[0][k]
        if isinstance(v0, torch.Tensor):
            # Pad support dimension to max across dev_eps if needed
            if k.startswith("support_") and v0.ndim >= 2:
                max_s = max(b[k].shape[1] for b in d4_batches_single)
                padded = []
                for b in d4_batches_single:
                    t = b[k]
                    if t.shape[1] < max_s:
                        pad_shape = list(t.shape)
                        pad_shape[1] = max_s - t.shape[1]
                        t = torch.cat([t, torch.zeros(pad_shape, dtype=t.dtype)], dim=1)
                    padded.append(t)
                d4_merged[k] = torch.cat(padded, dim=0).to(device)
            else:
                d4_merged[k] = torch.cat([b[k] for b in d4_batches_single], dim=0).to(device)
        elif isinstance(v0, list):
            merged_list: List[Any] = []
            for b in d4_batches_single:
                merged_list.extend(b[k])
            d4_merged[k] = merged_list
    diag_batches["D4_KNOWN_MEANINGS"] = d4_merged

    diag_batches["D5_REDUCED_DEPTH"] = precollate_dataset(
        make_reduced_depth(dev_eps), vocab=vocab, mode="D0_RAW", include_targets=True, device=device
    )
    diag_batches["D6_PRIMITIVE_L0"] = precollate_dataset(
        [e for e in dev_eps if e["level"] == "L0"], vocab=vocab, mode="D0_RAW", include_targets=True, device=device
    )
    diag_batches["D7_ADAPTIVE_ISOLATED"] = precollate_dataset(
        make_isolated_update_slice(dev_eps), vocab=vocab, mode="D0_RAW", include_targets=True, device=device
    )

    strata_batches = {
        "L0": diag_batches["D6_PRIMITIVE_L0"],
        "L1": precollate_dataset([e for e in dev_eps if e["level"] == "L1"], vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
        "L2": precollate_dataset([e for e in dev_eps if e["level"] == "L2"], vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
        "EXECUTION": precollate_dataset([e for e in dev_eps if e["query"]["query_kind"] == "EXECUTION"], vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
        "RELATIONAL": precollate_dataset([e for e in dev_eps if e["query"]["query_kind"] == "RELATIONAL"], vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
        "heldout_templates_select": precollate_dataset(
            [e for e in sel_eps if "heldout_templates" in e.get("stratum", "")], vocab=vocab, mode="D0_RAW", include_targets=True, device=device
        ),
    }

    target_metas = sorted(CKPT_DIR.glob("*__s20261207.meta.json"))
    results: List[Dict[str, Any]] = []
    for mp in target_metas:
        meta = json.loads(mp.read_text(encoding="utf-8"))
        if meta["group"] not in ("primary_3seed", "structural_rescue", "typed_hybrid_d3"):
            continue
        cfg = SpecimenConfig(
            family=meta["family"],
            control=meta["control"],
            width=meta["width"],
            T_ticks=meta["T_ticks"],
            sink_mode=meta["sink_mode"],
            structural_mode=meta["structural_mode"],
            diagnostic_mode=meta["diagnostic_mode"],
        )
        model = build_specimen(cfg).to(device)
        model.load_state_dict(torch.load(meta["checkpoint_pt"], map_location=device, weights_only=True))

        axes: Dict[str, Any] = {}
        for axis_name, b_axis in diag_batches.items():
            m, _ = evaluate_specimen(model, b_axis, device=device)
            axes[axis_name] = {
                "world_exact_match": round(m.world_exact_match, 4),
                "per_container_acc": round(m.per_container_acc, 4),
                "clipped_nll": round(m.clipped_nll, 4),
                "rel_tristate_acc": round(m.rel_tristate_acc, 4),
                "abstain_auroc": round(m.abstain_auroc, 4),
            }

        strata_res: Dict[str, Any] = {}
        for sname, bs in strata_batches.items():
            if int(bs["n_containers"].shape[0]) == 0:
                continue
            sm, _ = evaluate_specimen(model, bs, device=device)
            strata_res[sname] = {
                "n": int(bs["n_containers"].shape[0]),
                "world_exact_match": round(sm.world_exact_match, 4),
                "per_container_acc": round(sm.per_container_acc, 4),
                "rel_tristate_acc": round(sm.rel_tristate_acc, 4),
                "clipped_nll": round(sm.clipped_nll, 4),
            }

        rec = {
            "run_id": meta["run_id"],
            "family": meta["family"],
            "control": meta["control"],
            "structural_mode": meta["structural_mode"],
            "diagnostic_mode": meta["diagnostic_mode"],
            "axes": axes,
            "strata": strata_res,
        }
        rec["af_failures"] = classify_af_failures(rec)
        results.append(rec)
        print(
            f"DESCENT {meta['run_id']}: D0={axes['D0_RAW']['world_exact_match']:.3f} "
            f"D1={axes['D1_ROLE_SPANS']['world_exact_match']:.3f} "
            f"D2={axes['D2_BOUND_HANDLES']['world_exact_match']:.3f} "
            f"D3={axes['D3_TYPED_AST']['world_exact_match']:.3f} "
            f"D4={axes['D4_KNOWN_MEANINGS']['world_exact_match']:.3f} "
            f"L0={strata_res['L0']['world_exact_match']:.3f} "
            f"L1={strata_res['L1']['world_exact_match']:.3f}"
        )

    out_path = EXP_ROOT / "manifests" / "A3-DESCENT-AND-FAILURE-ATLAS.json"
    out_path.write_text(json.dumps({"schema": "ae01.a3_descent/1", "results": results}, indent=2), encoding="utf-8")
    print(f"SAVED {out_path} ({len(results)} specimens)")


if __name__ == "__main__":
    main()
