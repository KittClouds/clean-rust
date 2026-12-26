# `attn-law-a001` — Negative Results & Scientific Boundaries

Honest boundaries preserved per `AGENTS.md`.

## NR-1 · Opposite-Sign Head Cancellation in Folded Queries (`base_LGLG = 285/384 = 74.2%`)

When `16` multi-head queries are grouped into 4 symmetric sign quadrants `(+4,+4), (-4,+4), (+4,-4), (-4,-4)`, summing them into a single folded query vector `q_fold` causes **destructive cancellation** when all 4 heads fire equally. Across **64 independent seeds** (`384` planted laws in a `512`-law bank), the baseline Pass III `[L,G,L,G]` folded screen recovered only **`285 / 384` (`74.2%`)** (`3/6` in Odin seed `20261224`, `5/6` in Python seed `20261224`).

Adding a query-independent `O(D)` integer **L1-norm top-32 proposal channel** raised heavy-tail recall to **`384 / 384` (`100.0%`)** with `0` Eq. 7 mismatches — **however**, that rescue **exploits heavy-tail L1 key norm** (`44–56` vs background `~24`). For **norm-matched** targets hidden inside equal-energy distractors, an `L1_norm` prior provides zero signal; sign-consistent sub-bank folding (avoiding opposite-sign cancellation) remains open work for `attn-law-a002`.

## NR-2 · `AT3-T2B` 2×2 Ablation: Belnap Veto Alone Already Solves `((()())(()))`

On `((()())(()))`, **both** `belnap_veto_only` (`6/6`) and `depth_only` (`6/6`) independently achieved `100%` matching — because scanning right-to-left for the nearest *unmatched* `(` already simulates a stack! The claimed "Belnap + Depth both required" framing from Pass III was overstated for clean balanced strings; combining both remains useful as defense-in-depth (e.g. if a corrupt `(` is skipped or vetoed externally), not because either alone fails on balanced brackets.

## NR-3 · Pass III Python Oblique Detector Shortcut Repaired

The pasted Pass III Python `govern_with_multi_split_audit` returned `ST_CONTESTED_UNALIGNED` unconditionally whenever `active_mask == 0 and orig_l1 > 0`, which **would misclassify pure random noise as `CONTESTED`**. In Odin we replaced this with real diagonal conflict probes (`x0+x1` and `x0-x1`), achieving **`0/64` false globals and `0/64` false `CONTESTED` on pure noise** while catching **`57/64` (`89.1%`)** oblique splits (missing `7/64` seeds where the random sample split failed 4-sigma power).

## NR-4 · Cryostasis `thaw_thresh = 3` Trades 3-Tick Burst Immunity & Switch Lag

- `2`-tick outlier glitches: **`768 / 768` (`100%`)** immunity across 64 seeds (vs `0/768` stateless).
- `3`-tick burst glitches: **`4 / 6`** survived (expected: tick 3 hits `suspicion = 3` and triggers thaw).
- Regime-switch lag: `freeze_streak = 2` + `thaw_thresh = 3` loses `~18` ticks per 300-tick stream (`6` regimes), capping accuracy at `93.69%` (`17,989/19,200`) rather than `100%`.

## NR-5 · `writer_tau_drops_count = 0` on This Seed & AI-Only Review

On seed `20261224`, the planted heavy-tail keys cleared `tau_0` and `tau_3` simultaneously (`writer_tau_drops_count = 0`), so the reader-specific `tau_r` violation counterexample was not triggered by this particular seed (`act_law` already demonstrated it in a targeted unit test). All verification is **`ai_only_self_audit`**; qualification remains **`HOLD`**.
