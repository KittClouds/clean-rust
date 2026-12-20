# COUNTEREXAMPLE LEDGER (`20` Verified Section 7 Cases)

| ID | Counterexample | Observed Empirical Evidence |
|---|---|---|
| `CE-01` | **Insufficient adaptive headroom in stationary world** | `Stage A insuff_stationary`: DEV fixed `0000` (`0.03200`) == DP `L*` (`0.03200`), headroom `0.00%` (`INSUFFICIENT_ADAPTIVE_HEADROOM`). |
| `CE-02` | **Static mixed hybrid eliminates dynamic headroom** | `Stage A insuff_static_hybrid`: static `1000` (`0.04400`) == DP `L*` (`0.04400`), headroom `0.00%`. |
| `CE-03` | **Fast oscillation beats causal adaptive policies** | `Stage A insuff_fast_osc`: DEV fixed `0.10267` vs simple causal adaptive `0.23052`; `Stage D rapid_oscillation` adaptive local degrades sharply. |
| `CE-04` | **Clairvoyant DP surrogate overstates realizable gain** | `Stage 0A`: XII `offline_dp_oracle` omitted logical state & had pre/post-switch cost indexing mismatch across 480 traces. |
| `CE-05` | **Iterated dependency closure expands beyond 1-hop neighbors** | `Stage A2 chain_dep`: 1-hop `{0,1}` (`0.50`) misses indirect group `2` inside `cl({0})={0,1,2}` (`0.75`). |
| `CE-06` | **Shared coupling collapses local adaptation to global** | `Stage E4_shared_global_coupled`: `|cl|=8`, `EFO` (`2048.0 B`) converges to global switching. |
| `CE-07` | **Duplicate global staging breaches 1024 B tight cap** | `Stage B`: `dup_and_migrate` hits `B_peak=1056 B > 1024 B` and aborts cleanly while `selective_regional` (`916 B`) completes. |
| `CE-08` | **Streaming global cuts peak bytes yet still wastes copies/latency** | `Stage B`: `bounded_streaming_global` touches all 8 groups (`480 B`, `8` ticks) vs `selective_regional` (`60 B`, `1` tick, `-87.5%`). |
| `CE-09` | **Uncharged canonical backing invalidates tight-cap claims** | `Stage 0C`: XII `F4` `M2_grouped_cow` initialized illegally at `1088 B > 1024 B`; enforcing cap at init/exec disqualifies `M2`. |
| `CE-10` | **Blocked transition suppresses unaffected healthy service** | `Stage 0D`: XII `F4` collapsed to `0.0000` coverage on `CCOR`; retaining valid groups raises coverage cleanly inside `1024 B`. |
| `CE-11` | **Mid-migration storage corruption defeated by CRC + atomic rollback** | `Stage B4 Case 1`: injected bitflip in packed target aborts cleanly leaving canonical `ver=1, val=42` intact. |
| `CE-12` | **Ghost generation reissue blocked by monotone epoch fence** | `Stage B4 Case 5`: stale `gen=4 <= committed=5` rejected (`known_stale == 0` enforced across Stage E). |
| `CE-13` | **Uniform risk defeats bounded spare relocation** | `Stage C2 fixed_count_uniform_cap2`: `EFO` gives zero gain over `optimized_static_hybrid` (no local predictive signal). |
| `CE-14` | **Correlated multi-group blast defeats single-group spares** | `Stage C2 correlated_shared_fault_cap2`: moving 2 local spares fails to rescue 4-group correlated fault blast. |
| `CE-15` | **Deceptive telemetry induces thrashing in unguarded adaptive policies** | `Stage D misleading_telemetry`: simple local reacts to periodic false alarms while `EFO` hysteresis+cost gate avoids false switches. |
| `CE-16` | **Unobservable public shifts destroy any adaptive headroom** | `Stage D public_indistinguishable`: identical public signals give zero causal advantage to any non-oracle policy. |
| `CE-17` | **Delayed public telemetry shrinks adaptive break-even margin** | `Stage D delayed_telemetry` (`12`-tick lag): shrinks gain relative to clean low-lag crossovers. |
| `CE-18` | **Unseen off-lane revocation dominates fixed loss floor** | `Stage 0B`: XII `1,142` `unseen_global_stale` commits equal `0.05710/step` (`77.42%` of `fixed+inq` `0.07375`). |
| `CE-19` | **Python hash() salting breaks cross-process trajectory replay** | `Stage 0B/0E`: XII used salted `hash(str)` for seeds; `SBP-10R` mandates deterministic SHA-256 `stable_seed()`. |
| `CE-20` | **Flat switch cost overcharges 1-group moves vs granularity cost** | `Stage D4 / Stage E`: flat `0.04/switch` vs `0.005 + 0.035*bytes/B_ref` shifts switch threshold for small local updates. |
