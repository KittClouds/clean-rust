"""BANK-v5 TRAIN & DEV adapter and cache manager (D3 bounded inquiry + DIAGNOSTIC_GOLD_SUBSTITUTION).

Firewall guarantees:
- Loads strictly TRAIN and DEV splits across the 10 BANK-v5 lanes via read-only
  experiments/ff-s15-bank-05/loader.py (never touches IID_AUDIT, MECHANISM_TRANSFER,
  JOINT_TRANSFER, JOINT_TRANSFER_FAMILIAR, or BANK-06).
- Preserves V5 partial-root `unresolved_count == 0` tracking metadata cleanly for
  disaggregated multi-hop evaluation.
- Enforces belief_state_to_request_policy diagnostic-only gating and caches ordinary vs
  DIAGNOSTIC_GOLD_SUBSTITUTION splits in separate v5_*.pkl vs v5_*_diag.pkl files
  under D:\\codex-runs\\claudia-gf-v01\\cache\\bank_v4_v5\\.
"""
from __future__ import annotations

import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence

sys.dont_write_bytecode = True

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from bank_adapters import bank_abi as abi  # noqa: E402

V5_REPO = Path(r"C:\code land\clean-rust\experiments\ff-s15-bank-05")
V5_DATA_ROOT = Path(r"C:\phoenix-data\banks\BANK-v5-20261118-v01")
V5_CACHE_DIR = Path(r"D:\codex-runs\claudia-gf-v01\cache\bank_v4_v5")

V5_LANES = (
    "api_binding",
    "evidence_authorization",
    "graph",
    "household",
    "inspection_routing",
    "planning",
    "policy_tools",
    "resource_scheduling",
    "sokoban",
    "sudoku",
)
V5_ENTRIES = (
    "observation_to_grounding",
    "gold_grounding_to_consequence",
    "gold_consequence_to_decision",
    "belief_state_to_request_policy",
    "integrated",
)


def load_v5_split(
    split: str,
    *,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
    lanes: Optional[Sequence[str]] = None,
    use_cache: bool = True,
    build_cache: bool = True,
    verify_views: bool = True,
    cache_dir: Path = V5_CACHE_DIR,
    max_roots_per_lane: Optional[int] = None,
) -> List[dict]:
    """Load normalized BANK-v5 TRAIN or DEV records (ordinary allow_diagnostic=False by default)."""
    if entry not in V5_ENTRIES:
        raise ValueError(f"UNKNOWN_V5_ENTRY_POINT:{entry}")
    if entry == "belief_state_to_request_policy" and not allow_diagnostic:
        raise PermissionError("BELIEF_STATE_TO_REQUEST_POLICY_IS_DIAGNOSTIC_ONLY")
    return abi.load_or_build_bank_cache(
        bank="BANK-v5",
        repo_dir=V5_REPO,
        data_root=V5_DATA_ROOT,
        all_lanes=V5_LANES,
        cache_dir=cache_dir,
        cache_prefix="v5",
        split=split,
        entry=entry,
        allow_diagnostic=allow_diagnostic,
        lanes=lanes,
        use_cache=use_cache,
        build_cache=build_cache,
        verify_views=verify_views,
        max_roots_per_lane=max_roots_per_lane,
    )


def load_v5_diagnostic(
    split: str,
    *,
    entry: str = "integrated",
    lanes: Optional[Sequence[str]] = None,
    use_cache: bool = True,
    build_cache: bool = True,
    verify_views: bool = True,
    cache_dir: Path = V5_CACHE_DIR,
    max_roots_per_lane: Optional[int] = None,
) -> List[dict]:
    """Explicitly opt-in loader for DIAGNOSTIC_GOLD_SUBSTITUTION tracks on BANK-v5 TRAIN or DEV."""
    return load_v5_split(
        split,
        entry=entry,
        allow_diagnostic=True,
        lanes=lanes,
        use_cache=use_cache,
        build_cache=build_cache,
        verify_views=verify_views,
        cache_dir=cache_dir,
        max_roots_per_lane=max_roots_per_lane,
    )


def load_v5_train_splits(
    *,
    val_frac: float = 0.1,
    seed: int = 0,
    allow_diagnostic: bool = False,
    entry: str = "integrated",
    growth_sizes: Sequence[int] = (128, 512, 2048),
) -> Dict[str, object]:
    """Load V5 TRAIN and construct deterministic family-disjoint fit/val + 128/512/2048/full subsets."""
    train_items = load_v5_split("TRAIN", entry=entry, allow_diagnostic=allow_diagnostic)
    fit_items, val_items = abi.split_bank_train_val(train_items, val_frac=val_frac, seed=seed)
    growth = abi.get_bank_growth_splits(fit_items, sizes=growth_sizes, seed=seed)
    return {
        "train_all": train_items,
        "train_fit": fit_items,
        "train_val": val_items,
        "subset_128": growth.get("128") or abi.select_bank_subset(fit_items, n_roots=128, seed=seed),
        "growth_splits": growth,
    }


def load_v5_subset(
    split: str = "TRAIN",
    *,
    n_roots: int = 128,
    seed: int = 0,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
) -> List[dict]:
    """Load deterministic balanced whole-family subset of size n_roots from BANK-v5."""
    items = load_v5_split(split, entry=entry, allow_diagnostic=allow_diagnostic)
    return abi.select_bank_subset(items, n_roots=n_roots, seed=seed)


def get_v5_partial_zero_unresolved_slice(items: List[dict]) -> List[dict]:
    """Return all V5 partial roots where candidate grounding has zero UNRESOLVED entries."""
    return [it for it in items if it["is_partial"] and it.get("is_partial_zero_unresolved", False)]


if __name__ == "__main__":
    import argparse
    import json

    parser = argparse.ArgumentParser(description="Build & summarize BANK-v5 TRAIN/DEV caches (CPU-only).")
    parser.add_argument("--splits", nargs="+", default=["TRAIN", "DEV"], choices=["TRAIN", "DEV"])
    parser.add_argument("--entry", default="integrated", choices=V5_ENTRIES)
    parser.add_argument("--allow-diagnostic", action="store_true")
    args = parser.parse_args()

    for sp in args.splits:
        recs = load_v5_split(sp, entry=args.entry, allow_diagnostic=args.allow_diagnostic, use_cache=True, build_cache=True)
        print(f"V5 {sp} ({args.entry}, diag={args.allow_diagnostic}):", json.dumps(abi.summarize_bank_items(recs), sort_keys=True))
