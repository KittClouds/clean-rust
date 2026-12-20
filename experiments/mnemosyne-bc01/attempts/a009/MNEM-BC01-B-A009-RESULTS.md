# MNEM-BC01-B a009 — Coupled Continuation, Cost-Aware Quotients, and Cold H

**Disposition:** all three finite-model probes passed their registered falsification checks and an independent exact oracle; scientific qualification remains `HOLD`.

**Attempt:** `mnemosyne-bc01-a009`  
**Authority:** proposed research evidence  
**Inputs:** synthetic exact-rational models; no Odin implementation, external model, or production memory system was contacted.

## Results

### Coupled latent factor

Two histories give Component 1 the same success/failure counts `(1,1)` and leave Component 2 at `(0,0)`, so both histories have the same per-root Beta parameters. Their order nevertheless changes the shared two-state latent posterior:

| History | `P(Z=1 | H)` | Next Component 2 success probability |
|---|---:|---:|
| success, failure | `5/14` | `13/28` |
| failure, success | `9/14` | `15/28` |

Retracting the second observation from the second history changes the prediction from `15/28` to `15/32`. Selective suffix replay exactly matches full cold-history replay (zero rational residual) and flips the test viability decision at threshold `1/2` from viable to non-viable.

For the four-component coupled transition model, preserving `Z` yields 486 concrete states and 324 quotient states: a `243 -> 162` quotient independently within each `Z` stratum. All 1,674 checked member/action transitions agree. Forgetting `Z` produces a concrete lumpability counterexample. This supports carrying a coupled cluster posterior or an equivalent continuation class alongside per-root statistics; per-root counts alone are insufficient.

### Viability versus directed cost quotient

With symmetric transition, undo-cost, and undo-window labels, the `243 -> 162` quotient preserves exact directed shortest-path distances at ticks 0 and 2 (39,366 class comparisons at each tick).

With equal survival transitions but asymmetric labels for components 1 and 3 (`(kappa,tau)=(1,5)` versus `(10,1)`), viability remains exact under the 162-state quotient. Directed distances do not: at tick 0 the same quotient reports 14 where the concrete distance is 5; at tick 2 it reports unreachable where the concrete distance is 6. Refining by the declared transition profile, undo cost, and remaining-window class returns the 243 singleton quotient and exact distance parity at both ticks (59,049 comparisons each).

All 15 set partitions of the four components were enumerated. Two are compatible with the symmetric component signatures; only the singleton partition is compatible with the asymmetric signatures. This identifies the coarsest partition under this small model's declared signature rule. It does not establish a globally coarsest state bisimulation for arbitrary systems.

### Cold-H files and retractions

Each payload contains 1,050 ordered records: 1,000 observations and 50 appended retraction markers. The immutable file includes a canonical 160-byte `Sealed_Gen_Envelope` wire, a SHA-256 chunk table/root, and a fixed index. Each layout ran 1,000 margin-gated queries and matched the exact causal-prefix replay on all 1,000 decisions. The independent verifier recomputed file hashes, byte-read totals, SHA-check totals, and identical decision traces; four corruption controls per layout (header, envelope, payload, index) were all refused.

| Payload chunk cap | Chunks | Router read bytes | Full-replay bytes | Router SHA checks | Reconstitutions |
|---:|---:|---:|---:|---:|---:|
| 64 B | 525 | 8,525,360 | 29,361,168 | 75,969 | 423/1,000 |
| 256 B | 105 | 4,687,152 | 16,054,928 | 15,409 | 423/1,000 |
| 1,024 B | 25 | **4,151,952** | 13,885,712 | 3,875 | 423/1,000 |
| 4,096 B | 7 | 4,852,208 | 14,775,968 | **1,177** | 423/1,000 |

The router reads 28–33% of the corresponding full-replay file-API bytes. `1 KiB` had the lowest total router read bytes; `4 KiB` required the fewest hash checks and was fastest in the single observed timing pass. The timing sidecars are descriptive only and are not an NVMe throughput claim. Bytes mean exact counts returned by unbuffered file reads; Windows may satisfy them from its OS cache.

The 42.3% reconstitution rate is materially higher than the earlier modeled 5.7% W5B result. The new generated stream sits near the `1/2` decision boundary, and the width-8 success-count intervals often remain ambiguous. This is useful evidence about the margin rule's dependence on data distribution, not a contradiction of the earlier modeled-byte result.

## Independent verification and determinism

`independent_oracle_a009.py` imports no experiment producer code. It independently enumerates the two-tick latent paths, reconstructs coupled transitions, computes viability and directed distances, parses the binary cold-H files, replays the event logs, and recomputes actual file-API byte and hash counts. It passed on both formal runs. The producer's functional receipts are byte-identical across two runs (13,125 bytes; SHA-256 `48c1ce0d17ace5cb11ab4167bd5bc793a2277d117fd86b9ba553cf2d29ac906d`). Independent-oracle outputs are also identical (SHA-256 `99ef158202fdaa46bd5a25c01824b63e96b1924503ef411437e2c1d2ff83e918`).

An initial tamper-control verifier revision failed to close a Windows file handle after an expected exception. That verifier-only failure is preserved in `ORACLE-TAMPER-CONTROL-FAILURE.txt`; the corrected verifier passed all controls. It did not alter the sealed model outputs or source archives.

## Proposed Odin schema boundary

See [`MNEM-BC01-B-A009-ODIN-BLUEPRINT.md`](MNEM-BC01-B-A009-ODIN-BLUEPRINT.md). The candidate state must retain a coupled continuation posterior, a viability quotient, a separately refined cost/window quotient, and an immutable causal history with item-level retraction lookup. The `1 KiB` chunk layout is a sensible first implementation candidate for lowest observed read bytes; `4 KiB` remains a competing option for fewer hashes and lower observed cached-run time. Neither is qualified for physical cold-storage performance.

## Limits

- The latent process has two states and two observations; it does not establish a scalable latent model family.
- The directed cost graph is a toy W7 hazard-transition skeleton, not a physical action-cost or Lawvere quasimetric measurement.
- The archive was fully written and sealed before the causal-cursor replay. Concurrent append, crash recovery, partial-chunk sealing, and generation rollover were not tested.
- Envelope fields use deterministic a009 fixture values and reproduce the specified a007 160-byte canonical format; this is not a live cbwa generation handoff.
- Exact finite-model parity is not physical-systems safety qualification. `HOLD` remains in force.
