# Phase Warper Tile · `phase-warper-tile-a001` Results

- **Campaign:** `phase-warper-tile-a001` (ORRÆNIX R02 campaign `ginger-kitsune-odin-lab-v01`)
- **Authority:** `proposed` · **Scientific Qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Isolation:** **Standalone package** under `Orraea-Odin/phase-warper-tile/`. Seeker's `Orraea-Odin/phase-warper/src/` remained **100% untouched** (`SEEKER_PHASE_WARPER_UNTOUCHED=True` across all 7 SHA-256 digests). `ocellus_slots_used=0`.

## Hygiene, ABI, Tests & Reproducibility

- Static hygiene: `PWT_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`.
- Exact ABI sizes (`#assert` verified): `Warp_Bus_Frame_64` = `64` B (`#align(64)`), `Mirror_3328` = `3,328` B (`#align(64)`), `GF2_Gauge_56` = `56` B, `Clock_Fiber_32` = `32` B.
- Unit tests (`odin test`): `4/4` passed in `2.49 ms`.
- Binary: `535,552` B, SHA-256 `86eeaf52036264a5bd1a6c4378f7d6efac8df8e63ac1fa7542c3e8cfae888ac6`.
- Dual-pass determinism: `PWT_DET_OK`, `PWT-A001-RECEIPT.json` SHA-256 `2b0883e31b8599de01da51760c5e377e83dd4a706356692a0d44d72b4ad805dd` identical across both passes.

## Verified Results

- **Sturmian cadence parity:** `sturmian_brute_1000_mm=0` (`1,000/1,000` random slopes match exact brute force); Luz 9th-tick `[9, 10]` + `Refuse/Unresolved/Admit` + `Clock_Fault` lane passed in `pwt_test.odin`.
- **Positive falsification test (zero-retraining transfer, `64` inputs, frozen 3-XOR):** `GF(2)` involution scramble (`G^2=I`, `gf2_involution_ok=true`) dropped raw unwarped accuracy to **`0/64`**; unwarping via `G` preserved **`64/64`** with `0` weight updates; `ofa_s256_ok=true`.
- **Negative control (over-warping trap, `64` trials, exact gap `3` vs `4`):** `consequence_footer=64/64` (reads conserved `Warp_Bus_Frame_64.delta_t`). **Honest test-harness caveat:** `naive_snapped` also scored `64/64` because `(4,4,4,4,4)` routed to `Exact_GCD (p_scale=4)` while `(4,4,4,4,3)` routed to `Sturmian_Exact (b_hi=3)`, so `p_scale` preserved the distinction rather than collapsing into `Jitter_Snap`. A `Jitter_Snap`-collapsing gap fixture remains a follow-up control.
- **3-way causal attribution:** `3/3` (`.Frame_Warped`, `.Environment_Shifted`, `.Circuit_Mutated`).
- **Lease & Pin-Drain safety:** `1,024/1,024` stale leases revoked in `O(1)` by `pwt_lease_bump_warp_gen`; `17/17` pinned slots refused eviction (`pin_drain_17_refused=true`); `u32` wrap exhaustion fails closed.
- **Native throughput (`PWT-A001-BENCH.csv`):** `50,000` Sturmian normalize + `Warp_Bus_Frame_64` emissions in `18.55 ms` pass 1 / `18.67 ms` pass 2 (**`~371–373 ns/frame`**).
- **Cold-H (`0x00020500`):** `H=0`, `H=1`, `H=32` write/verify (`reopen_bytes=0 sha_checks=0 handles=0 digest=69480cdd095dde17`), tamper caught (`frame_ok=false`), byte-flip refused (`exit=4`).

## Non-Claims & Scope Limits

- AI-only self-audit (`ai_only_self_audit`); no independent human adjudication or production authorization.
- Standalone synthetic frozen 3-XOR test — live multi-tile wire tests against frozen `glasswing-tempest` / `chronospindle` binaries remain a follow-up.
