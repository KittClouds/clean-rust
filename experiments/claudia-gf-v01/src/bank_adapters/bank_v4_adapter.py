"""BANK-v4 TRAIN & DEV adapter and cache manager (D1/D2 tracks + separated DIAGNOSTIC_GOLD_SUBSTITUTION).

Firewall guarantees:
- Loads strictly TRAIN and DEV splits across the 7 BANK-v4 lanes via read-only
  experiments/ff-s15-bank-04/loader.py (never touches TRANSFER or any forbidden split).
- Ordinary D1/D2 loader uses allow_diagnostic=False (partial consequences/optimal actions
  remain absent); diagnostic loader uses allow_diagnostic=True with explicit
  DIAGNOSTIC_GOLD_SUBSTITUTION tagging and separate v4_*_diag.pkl cache files.
- Heavy caches live strictly under D:\\codex-runs\\claudia-gf-v01\\cache\\bank_v4_v5\\.
"""
from __future__ import annotations

import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

sys.dont_write_bytecode = True

SRC_DIR = Path(__file__).resolve().parents[1]
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from bank_adapters import bank_abi as abi  # noqa: E402

V4_REPO = Path(r"C:\code land\clean-rust\experiments\ff-s15-bank-04")
V4_DATA_ROOT = Path(r"C:\phoenix-data\banks\BANK-v4-20261003-v01")
V4_CACHE_DIR = Path(r"D:\codex-runs\claudia-gf-v01\cache\bank_v4_v5")

V4_LANES = (
    "api_binding",
    "graph",
    "household",
    "planning",
    "policy_tools",
    "sokoban",
    "sudoku",
)
V4_ENTRIES = (
    "observation_to_grounding",
    "gold_grounding_to_consequence",
    "gold_consequence_to_decision",
    "integrated",
)


def load_v4_split(
    split: str,
    *,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
    lanes: Optional[Sequence[str]] = None,
    use_cache: bool = True,
    build_cache: bool = True,
    verify_views: bool = True,
    cache_dir: Path = V4_CACHE_DIR,
    max_roots_per_lane: Optional[int] = None,
) -> List[dict]:
    """Load normalized BANK-v4 TRAIN or DEV records (ordinary allow_diagnostic=False by default)."""
    if entry not in V4_ENTRIES:
        raise ValueError(f"UNKNOWN_V4_ENTRY_POINT:{entry}")
    return abi.load_or_build_bank_cache(
        bank="BANK-v4",
        repo_dir=V4_REPO,
        data_root=V4_DATA_ROOT,
        all_lanes=V4_LANES,
        cache_dir=cache_dir,
        cache_prefix="v4",
        split=split,
        entry=entry,
        allow_diagnostic=allow_diagnostic,
        lanes=lanes,
        use_cache=use_cache,
        build_cache=build_cache,
        verify_views=verify_views,
        max_roots_per_lane=max_roots_per_lane,
    )


def load_v4_diagnostic(
    split: str,
    *,
    entry: str = "integrated",
    lanes: Optional[Sequence[str]] = None,
    use_cache: bool = True,
    build_cache: bool = True,
    verify_views: bool = True,
    cache_dir: Path = V4_CACHE_DIR,
    max_roots_per_lane: Optional[int] = None,
) -> List[dict]:
    """Explicitly opt-in loader for DIAGNOSTIC_GOLD_SUBSTITUTION tracks on BANK-v4 TRAIN or DEV."""
    return load_v4_split(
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


def load_v4_train_splits(
    *,
    val_frac: float = 0.1,
    seed: int = 0,
    allow_diagnostic: bool = False,
    entry: str = "integrated",
    growth_sizes: Sequence[int] = (128, 512, 2048),
) -> Dict[str, object]:
    """Load V4 TRAIN and construct deterministic family-disjoint fit/val + 128/512/2048/full subsets."""
    train_items = load_v4_split("TRAIN", entry=entry, allow_diagnostic=allow_diagnostic)
    fit_items, val_items = abi.split_bank_train_val(train_items, val_frac=val_frac, seed=seed)
    growth = abi.get_bank_growth_splits(fit_items, sizes=growth_sizes, seed=seed)
    return {
        "train_all": train_items,
        "train_fit": fit_items,
        "train_val": val_items,
        "subset_128": growth.get("128") or abi.select_bank_subset(fit_items, n_roots=128, seed=seed),
        "growth_splits": growth,
    }


def load_v4_subset(
    split: str = "TRAIN",
    *,
    n_roots: int = 128,
    seed: int = 0,
    entry: str = "integrated",
    allow_diagnostic: bool = False,
) -> List[dict]:
    """Load deterministic balanced whole-family subset of size n_roots from BANK-v4."""
    items = load_v4_split(split, entry=entry, allow_diagnostic=allow_diagnostic)
    return abi.select_bank_subset(items, n_roots=n_roots, seed=seed)


if __name__ == "__main__":
    import argparse
    import json

    parser = argparse.ArgumentParser(description="Build & summarize BANK-v4 TRAIN/DEV caches (CPU-only).")
    parser.add_argument("--splits", nargs="+", default=["TRAIN", "DEV"], choices=["TRAIN", "DEV"])
    parser.add_argument("--entry", default="integrated", choices=V4_ENTRIES)
    parser.add_argument("--allow-diagnostic", action="store_true")
    args = parser.parse_args()

    for sp in args.splits:
        recs = load_v4_split(sp, entry=args.entry, allow_diagnostic=args.allow_diagnostic, use_cache=True, build_cache=True)
        print(f"V4 {sp} ({args.entry}, diag={args.allow_diagnostic}):", json.dumps(abi.summarize_bank_items(recs), sort_keys=True))
