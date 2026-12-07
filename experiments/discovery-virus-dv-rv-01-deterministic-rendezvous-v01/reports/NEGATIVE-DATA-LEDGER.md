# Negative Data & Honest Failure Ledger (`DV-RV-01`)

1. **Preserved Inherited DV VII Recognition Limitations (`Qualification: HOLD`):**
   - Exact kernel execution does not fix upstream sensing/recognition gaps: `DV VII` still sits at `P=0.5046 / NovR=0.4336` (below `0.80 / 0.60`) and `DEV_ORIGINAL` retention `0.7403` (below `0.9605`).
   - Inside `WM-01A`, `9,934 / 26,759` (`37.12%`) gold entities remain structurally unproposed (`FN_UNPROPOSED` by `P6`), capping non-structural discourse improvement at `L4 = 64.91%` JointF1 on `DA-REG`.
2. **Provisional High-CPU Benchmark Attempts Preserved (`ATTEMPT-AND-RESCUE-LEDGER.json`):**
   - `6` bounded benchmark retries were triggered when initial host CPU readings hit `84.77%`, `89.84%`, `31.64%`, `51.17%`, and `21.88%`, before settling under `QUIET_HOST_ISOLATED` with median `14.45%` (`26.17%`, `9.16%`, `14.45%`). All high-CPU attempts are preserved in the attempt ledger rather than discarded silently.
3. **`UnifiedOpenAddr` Tail Latency & Memory Overhead (`RV_E4`):**
   - Although `RV_E4` achieved the lowest median `p50` on `W1_shortrun` (`31.066 ms`), its `3,162,144`B unified table suffered higher cache-miss tail latency (`p99 = 86.333 ms`) than `RV_E2` (`PerNamespaceOpenAddr`: `2,113,568`B, `p99 = 42.393 ms`, `max = 43.087 ms`).
4. **WM-01A Scientific Negative/Risk Findings:**
   - **Wrong-Type Operational Witness Contradictions:** `26.2%` of witnessed `DA-REG` opportunities and `43.1%` of witnessed `Re-DocRED` opportunities have a wrong-type majority operational cue; `L2` causal propagation *decreased* `Re-DocRED` `JointF1` by `-1.28 pp [-1.97, -0.64]`.
   - **Disabling Deferral (`OA10`):** Converting `192` `DEFERRED_UNKNOWN` occurrences yielded only `+56` hits (`29.2%`) and `+136` mis-types (`70.8%`), slightly hurting `JointF1`.
   - **`Re-DocRED` Null Long-Range Contrast (`WA-H12`):** `L3` vs `L1 (W=3)` reached only `+1.12 pp [+0.60, +1.69]` (`P(>=2pp)=0.003`), failing the `2.0 pp` precommitment on short Wikipedia documents (succeeding decisively on `DA-REG` at `+4.55 pp`, `P=1.000`).
   - **Parallel Subagent Wave 1 Compilation Contention:** `independent_verifier`'s initial Wave 1 Cargo run hit 19 compile errors from in-progress sibling edits in `kernel`/`recognition`/`diagnostics`; resolved once Wave 1 completed and re-verified clean (`6/6` verification tests + `65/65` lib tests).
