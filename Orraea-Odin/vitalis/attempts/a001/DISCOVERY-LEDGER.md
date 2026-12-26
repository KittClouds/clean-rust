# VITALIS · `vitalis-a001` Discovery Ledger

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`.

1. **Equal-Byte `V7` Admission Closes Belys's Footprint Caveat (`VT-G3`):**
   - At an exact `256 B` budget (`64` seeds × `12,000` reqs), `Admit_14d_8g4_256B` (`14×16 B` data + `8×4 B` key-only ghost ring) hits **`66.15%`** (`+2.25 pp` over `LRU_16`'s `63.90%`, `+4.39 pp` over `Anchor_16`'s `61.76%`) while reducing persistent writes **`85.34%`** (`191,824 → 28,113`). Extra metadata (`384 B` ref) accounts for the remaining `+2.10 pp` (`68.25%`).
2. **Faculty-Level Funded `Lux` Leases Solve Anonymous Coalition Starvation Without Synergy Collapse (`VT-G4`):**
   - Protecting the `4` individual faculties via `best | (1 << ov)` inside `fac_lease_adaptive` achieves BOTH top overall utility (**`5,286,435`** across `64` seeds × `8,192` ticks with `1..16`-tick random feedback delay) AND bounded faculty starvation (**`fac_maxgap = 96 <= 128`** vs `160` for `adaptive_joint` and `167` for `local`) with `0` conservation or credit violations.
3. **1,000,000-Tick Bare-Metal Conservation at `39.5 ns/tick` With `0` Warm Allocations (`VT-G2`):**
   - Exact 3-currency ledger (`Vita/Lux/Memoria`) + `16 B` `u128` sliding duplicate-rejection bitmap processed `1,000,000` ticks in **`39.48 ms`** with `0` heap allocations, `0` negative balances, `0` conservation violations, `62,499` duplicates rejected, `43,750` funded `Lux` ops during `4×` Vita drought, and `543,482` partial/cancel credits reclaimed.
4. **Calibration-Trust Guard Crushes Exploitative Fraud Without Breaking Honest Adaptation (`VT-G5`):**
   - Slashing `trust_q8` on high-confidence misses drove Faculty 1's mean trust `255 → 1`, kept honest Faculties 0/2 at `250`/`230`, cut exploitative fraud picks **`835 → 168` (`-79.88%`)**, raised utility `9,295 → 9,342`, and preserved `95.06%` post-shift honest recovery.
5. **64-Bit FNV-1a Collision Caught by Clean-Room BFS Parity (`VT-OD-R05`):**
   - During `V9-C` (`PRISM` depth-3 volume), `vt_dyad_hash` dropped 1 distinct 3-qubit dyadic state (`44` vs Python `45`). Replacing hash-based deduplication with exact structural equality (`cur_p2[j] == np && cur_amp[j] == na`) immediately restored exact `[1, 5, 16, 45]` volume and `prism_lux_debt = 44`.
6. **`Cold-H` (`0x00020500`) Preserves In-Flight Reservations & Duplicate Window Across Child Restart (`VT-G7`):**
   - All 3 horizons (`H0, H1, H32`) restored live `inflight = 5`, non-zero `u128` sliding bitmap, `cons_ok = true`, and refused post-restore duplicate replay (`dup_caught = true`) while refusing tampered mother (`mom_ok = false`) and byte-flipped frames (`exit = 4`).
