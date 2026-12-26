# LIQUITSUGI-A003 · Negative Results & Hard Boundaries

**Authority / Qualification:** `proposed` / `HOLD` (`ai_only_self_audit`)

## 1. Failed Initial SPRT Parameterization Preserved Honestly
- **Initial `susp -= 2` decay on `!wrong` with slow `mu_q16`-only thermostat:** Eliminated `a002`'s edit weld drop (`24 / 24` welded vs `23 / 24`), **but still suffered `2` false local melts** (`1` at `20%`, `1` at `25%` stuck-black flicker). Cause: `mu_q16` takes `~150` ticks to warm up from `LK_MU_START`, leaving `melt_bar` at `4–5` during early flicker ticks, and `-2` decay allowed back-to-back stuck-black clusters separated by a single clean tick to accumulate.
- **Resolution:** Switching `!wrong` to exact crystal-confirmation reset (`susp = 0`) and coupling `lk3_effective_melt_bar` to the instantaneous 64-tick `errors_win` bitmask eliminated both false melts (`0` across `0–25%`) while keeping `24 / 24` real edits welded.

## 2. Boundary Conditions & Tradeoffs
1. **Exact crystal reset assumes noise rarely equals the old crystal colour (`cur_rgb`):** Under stuck-black (`{0,0,0}`) or uniform 24-bit RGB noise (`P = 2^-24`), a clean match during a real edit is virtually impossible. Under an adversarial **revert-to-old-colour flicker** (where a real edit randomly flashes back to the *exact previous pixel value* at `>= 25%`), `susp = 0` on `!wrong` would lengthen edit detection latency relative to `-2` decay.
2. **Compacted `LKJ3` chain verification relaxation:** When `compaction_count == 0`, `lk3_journal_deserialize` enforces strict contiguous `origin_root` chaining across every receipt. Once ring compaction (`compaction_count > 0`) drops intermediate receipts to stay bounded in RAM, contiguous chain verification between retained snapshot entries and the tail is relaxed in favor of whole-file `SHA-256` integrity and per-entry receipt seal verification.
3. **Origin seal recomputation cost on gold-seam welds:** Each gold-seam weld recomputes `qk3_fano_seal(&c.sheet)` over `7,168` bytes (`~20 us`). Acceptable for sparse local edits, but high-frequency per-tick edits across hundreds of pixels would benefit from an incremental or batched seal cadence.
4. **Weight-5 RAM forgery detection vs. recovery:** Like `quantsugi-a003`, `lk3_hot_heal_ram` reliably detects weight-5 RAM codeword forgeries (`.WHOLE_FORGED_REFUSED`), but recovery requires falling back to the shelter snapshot or `LKJ3` cold journal rather than algebraic MDS decoding.
