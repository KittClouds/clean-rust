# `attn-law-a001` — Inspection & Cleanup Receipt

Mandatory receipt per `AGENTS.md` (*Mandatory · Inspect & Clean Up*).

## A. What Was Inspected (Preflight)

- Read `attention/src/attn_types.odin`, `attention/src/attn_cold_h.odin`, `attention/build-a001.ps1`, `act_law/README.md`, `act_law/src/types.odin`, `act_law/oracles/verify_act_law.py`, and the pasted `attn_law_pass3_crucible.py`.
- Hash-pinned **35 frozen `.odin` files across 5 roots** (`CUSTODY-BASELINE.json`): `attention` (7), `attention-v2` (1), `act_law` (4), `cbwa-v2` (19), `kitsune-fst` (4).
- Verified zero pre-existing `attn-law` files anywhere in `Orraea-Odin/`.

## B. Defects Discovered & Repaired

1. **Pass III Python oblique shortcut (would flag pure noise as `CONTESTED`):** Replaced unconditional `ST_CONTESTED_UNALIGNED` with real diagonal conflict probes (`x0+x1`, `x0-x1`). Verified **`0/64` false globals & `0/64` false `CONTESTED` on pure noise**, **`57/64` oblique splits caught**.
2. **`sconv4_induction_predict` tap indexing bug (caught by `odin test`):** Initial Odin draft compared `tokens[s-delta] == tokens[t-delta]`, breaking unigram induction (`-1` instead of `12`). Split cleanly into `sconv4_induction_predict` (`tokens[s-delta] == tokens[t]`) and `sconv4_ngram_predict` (`tokens[s-1-k] == tokens[t-k]`), passing unigram (`12@6`), bigram (`11@2`), and no-match (`-1`).
3. **Cryostasis conservation accounting bug (`cryo_64_drift = 531`, caught by `odin test`):** On thaw ticks, `locked_law_id` became `-1` while `residual_e` was computed against the *old* locked law. Added `pred_used: i32` directly to `Cryo_Step_Out`, enforcing `pred_used + residual_e == obs_y` identically on every tick (`cryo_64_drift = 0 / 19,200`).
4. **Opposite-sign head cancellation in 512-law `[L,G,L,G]` folding (caught by `odin test` + independent Python 64-seed audit):** Baseline `[L,G,L,G]` recovered only `3/6` on Odin seed `20261224`, `5/6` on Python seed `20261224`, and `285/384` (`74.2%`) across 64 seeds. Added a query-independent `O(D)` integer `L1_norm` top-32 proposal channel, lifting recall to **`384/384` (`100.0%`)** with `0` Eq. 7 mismatches — and honestly documented the heavy-tail assumption in `NEGATIVE-RESULTS.md` NR-1.
5. **Unreachable `defer delete(raw)` before `os.exit` (`cli/main.odin`):** Replaced with explicit `delete(raw)` before exit; removed dead `pred_fallback` variable in `al_kernels.odin`.

## C. What Was Verified

- Static hygiene (`oracles/verify_attn_law.py`): `float_hits = 0`, `do_hits = 0`, `src_div_hits = 0`, `src_mod_hits = 0`.
- Build: `-o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors` (`500,736` B, SHA-256 `b076816e…`).
- Unit tests: `5/5` PASS (`41.8 ms`, memory tracking enabled, `0` leaks).
- Dual-run determinism: `run1 == run2` across all non-timing fields + byte-exact `attn_law_snapshot.bin` (`final_chain_root = 6f94b269a45a44cd`).
- Tamper probe: `--byte-flip` flipped 1 bit in receipt payload → `clean_ok=true`, `tampered_ok=false`, exit `4`.
- Frozen donor custody: `35/35` unchanged (`0` modified, `0` missing).
- Live `cbwa-v2` crystal seal & byte-exact reconstitution: `512` B (`19a2f37c…`).

## D. Remaining Unresolved Items

1. Sign-consistent sub-bank folding for **norm-matched** targets without relying on L1 norm (`NEGATIVE-RESULTS.md` NR-1).
2. Oblique probes are limited to `x0 ± x1` axes (`57/64` recall on random oblique samples).
3. No independent human review (`ai_only_self_audit`, qualification **`HOLD`**).
