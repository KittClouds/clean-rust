"""Frozen Single-Pass Confirmation Evaluation (`AE-CONFIRM`, 1,200 independent episode groups).

CUSTODY LOCK:
- Refuses to execute unless BOTH `manifests/STATISTICAL-PRECOMMITMENT.json` and
  `manifests/SPECIMEN-FREEZE-MANIFEST.json` already exist on disk.
- Runs strictly ONCE over frozen checkpoints without gradient updates or hyperparameter tuning.
"""

from __future__ import annotations

import json
import sys
from dataclasses import asdict
from pathlib import Path
from typing import Any, Dict, List

import torch

PKG_ROOT = Path(__file__).resolve().parent.parent
EXP_ROOT = PKG_ROOT.parent
BANK_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-01")
CKPT_DIR = BANK_ROOT / "checkpoints"
CONFIRM_PATH = BANK_ROOT / "populations" / "confirm_custody" / "ae_confirm.jsonl"

if str(PKG_ROOT) not in sys.path:
    sys.path.insert(0, str(PKG_ROOT))

from ae01.metrics_and_train import evaluate_specimen, paired_episode_bootstrap, precollate_dataset  # noqa: E402
from ae01.specimens import SpecimenConfig, build_specimen  # noqa: E402
from ae01.vocab_and_encoding import AE01Vocabulary  # noqa: E402


def main() -> None:
    precommit_path = EXP_ROOT / "manifests" / "STATISTICAL-PRECOMMITMENT.json"
    freeze_path = EXP_ROOT / "manifests" / "SPECIMEN-FREEZE-MANIFEST.json"
    if not precommit_path.exists() or not freeze_path.exists():
        raise PermissionError(
            "CUSTODY BLOCK: STATISTICAL-PRECOMMITMENT.json and SPECIMEN-FREEZE-MANIFEST.json MUST exist before evaluating AE-CONFIRM."
        )

    freeze = json.loads(freeze_path.read_text(encoding="utf-8"))
    frozen_ids: List[str] = freeze["frozen_run_ids"]

    with open(CONFIRM_PATH, "r", encoding="utf-8") as f:
        confirm_eps = [json.loads(line) for line in f if line.strip()]

    device = "cuda" if torch.cuda.is_available() else "cpu"
    vocab = AE01Vocabulary()

    batches = {
        "D0_RAW": precollate_dataset(confirm_eps, vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
    }
    if any("D3_TYPED_AST" in rid for rid in frozen_ids):
        batches["D3_TYPED_AST"] = precollate_dataset(confirm_eps, vocab=vocab, mode="D3_TYPED_AST", include_targets=True, device=device)

    strata = sorted({e.get("stratum", "standard") for e in confirm_eps})
    level_batches = {
        "D0_RAW": {
            lvl: precollate_dataset([e for e in confirm_eps if e["level"] == lvl], vocab=vocab, mode="D0_RAW", include_targets=True, device=device)
            for lvl in ("L0", "L1", "L2")
        }
    }
    stratum_batches = {
        "D0_RAW": {
            st: precollate_dataset([e for e in confirm_eps if e.get("stratum") == st], vocab=vocab, mode="D0_RAW", include_targets=True, device=device)
            for st in strata
        }
    }
    if "D3_TYPED_AST" in batches:
        level_batches["D3_TYPED_AST"] = {
            lvl: precollate_dataset([e for e in confirm_eps if e["level"] == lvl], vocab=vocab, mode="D3_TYPED_AST", include_targets=True, device=device)
            for lvl in ("L0", "L1", "L2")
        }
        stratum_batches["D3_TYPED_AST"] = {
            st: precollate_dataset([e for e in confirm_eps if e.get("stratum") == st], vocab=vocab, mode="D3_TYPED_AST", include_targets=True, device=device)
            for st in strata
        }

    eval_rows = []
    exact_vecs: Dict[str, List[float]] = {}

    for rid in frozen_ids:
        meta = json.loads((CKPT_DIR / f"{rid}.meta.json").read_text(encoding="utf-8"))
        dmode = meta["diagnostic_mode"]
        cfg = SpecimenConfig(
            family=meta["family"],
            control=meta["control"],
            width=meta["width"],
            T_ticks=meta["T_ticks"],
            sink_mode=meta["sink_mode"],
            structural_mode=meta["structural_mode"],
            diagnostic_mode=dmode,
        )
        m = build_specimen(cfg).to(device)
        m.load_state_dict(torch.load(meta["checkpoint_pt"], map_location=device, weights_only=True))
        m.eval()

        overall, evec = evaluate_specimen(m, batches[dmode], device=device)
        exact_vecs[rid] = evec
        by_lvl = {lvl: asdict(evaluate_specimen(m, b, device=device)[0]) for lvl, b in level_batches[dmode].items()}
        by_str = {st: asdict(evaluate_specimen(m, b, device=device)[0]) for st, b in stratum_batches[dmode].items()}

        eval_rows.append({
            "run_id": rid,
            "family": meta["family"],
            "control": meta["control"],
            "seed": meta["seed"],
            "width": meta["width"],
            "T_ticks": meta["T_ticks"],
            "structural_mode": meta["structural_mode"],
            "diagnostic_mode": dmode,
            "overall": asdict(overall),
            "by_level": by_lvl,
            "by_stratum": by_str,
        })
        print(
            f"CONFIRM {rid}: exact={overall.world_exact_match:.4f} per_cont={overall.per_container_acc:.4f} "
            f"rel={overall.rel_tristate_acc:.4f} nll={overall.clipped_nll:.4f} "
            f"(L0={by_lvl['L0']['world_exact_match']:.3f}, L1={by_lvl['L1']['world_exact_match']:.3f}, L2={by_lvl['L2']['world_exact_match']:.3f})"
        )

    bootstraps: Dict[str, Any] = {}
    gru_id = "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207"
    if gru_id in exact_vecs:
        for rid, vec in exact_vecs.items():
            if rid != gru_id:
                bootstraps[f"{rid}__minus__{gru_id}"] = paired_episode_bootstrap(vec, exact_vecs[gru_id], n_resamples=2000, seed=20261207)

    out = {
        "schema": "ae01.confirm_evaluation/1",
        "n_confirm_episodes": len(confirm_eps),
        "frozen_count": len(eval_rows),
        "rows": eval_rows,
        "paired_bootstrap_vs_s1_gru_s0": bootstraps,
    }
    (EXP_ROOT / "manifests" / "CONFIRMATION-EVALUATION-RAW.json").write_text(json.dumps(out, indent=2), encoding="utf-8")
    print(f"SAVED CONFIRMATION-EVALUATION-RAW.json ({len(eval_rows)} frozen specimens)")


if __name__ == "__main__":
    main()
