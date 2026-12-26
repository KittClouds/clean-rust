# `bnd-law-a001` — Inspection & Cleanup Receipt

Mandatory receipt per `AGENTS.md` (*Mandatory · Inspect & Clean Up*).

## A. Preflight Inspection

- Verified `Orraea-Odin/bnd_law/` did not exist and created a completely standalone zero-dependency directory (zero edits to any other folder).
- Hash-pinned **16 read-only reference `.odin` files** across `boundary` (9), `act_law` (4), and `attn-law-a001` (3) in `CUSTODY-BASELINE.json`.
- Designed zero-padding ABI layouts verified with compile-time `#assert(size_of/align_of/offset_of)`: `Law_Atom` (`8 B`), `Bnd_Atom` (`8 B`), `Bnd_Law_Receipt_64` (`64 B`, `#align(64)`), and stack-allocated 7-node `Bnd_Tree_2L`.

## B. Defects Discovered & Repaired

1. **Double `strings.builder_destroy` caught before first build (`cli/main.odin`):** Removed duplicate explicit destroy call right before `defer`.
2. **`B5_CIRCLE_ORIGIN` gap-hugging defect (`src/discover.odin`, caught by `odin test`):** Initial scan tested only the lower gap edge `pairs[k-1].key` (`r_sq = 20`) on `idx_A`. Because `idx_A` had no point at `d2 = 25` while `idx_B` did, `r_sq = 20` leaked `resid_l1 = 114`. Upgraded both `s_out` and `s_in` scans to test lower edge, exact integer midpoint `(lo + hi) >> 1`, and upper edge `hi - 1` of the max-gain gap — immediately recovering exact `[5, 0, 0, 25, 0]` with `resid_l1 = 0` (`BD-G1: [0,0,0,0,0,0,0,0]`).

## C. Verification Executed

- Static hygiene (`oracles/verify_bnd_law.py`): `float_hits = 0`, `do_hits = 0`, `src_div_hits = 0`, `src_mod_hits = 0`.
- Build: Odin `dev-2026-12` `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors` (`497,152` B, SHA-256 `564472be37066d1beb846f918137f0fb88a3119b41a81b35d15c01b189bffca8`).
- Unit tests: `4/4` PASS (`98.3 ms`, memory tracking enabled, `0` leaks, `0` warm allocs across `10,000` hot calls).
- Dual-run determinism: byte-exact `bnd_law_run_raw.json` & `bnd_law_snapshot.bin` (`final_chain_root = da9825a0e359747a`).
- Tamper checks: `--byte-flip` exit `4`; `--tamper-sweep` `2,416/2,416` refused (`0` missed), including forged-digest chain flips and truncated prefixes.
- Independent Python oracle (`verify_bnd_law.py`): `all_passed = true` (`bd_g0..bd_g6` all `true`).
- Custody: `16/16` read-only reference files unchanged (`0` modified, `0` missing).

## D. Remaining Unresolved Notes

- Host timing was captured directly on the developer workstation without enforcing an external `<= 15%` quiet-host CPU-load gate; raw p50/p95 numbers are recorded in `C:\orraea-odin-target\bnd_law\timing\timing.json`.
- `BD-G1`–`BD-G7` verified via `ai_only_self_audit`; qualification remains **`HOLD`**.
