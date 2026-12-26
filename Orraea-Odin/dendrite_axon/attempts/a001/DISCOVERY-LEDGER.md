# DENDRITE × AXON · `dendrite-axon-a001` Discovery Ledger

Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only`.

| ID | Finding | Evidence | Status |
| --- | --- | --- | --- |
| `DA-D01` | Exact Integer Joint Gram-Schmidt reaches `65`-bit squared norms on `1,536`-row Boolean permutations, proving native `i128` is required (`i64` overflows); Odin `i128` hits `gs_max_dot_err = 0`. | `DA-PY-RECEIPT.json`, `DA-A001-RECEIPT.json` | Verified (`ai_only`) |
| `DA-D02` | `Maj3` `M1` top-3 lock accuracy jumps `78% (64t) → 90% (96t) → 96% (128t) → 100% (160t)` under `10%` label noise; premature `64t` consolidation caused false wakes and duplicate slots exhausting capacity before `Novel D`. | `HILLCLIMB-LOG.md` | Verified (`ai_only`) |
| `DA-D03` | `confirm_inv` polarity-mirror protection (`>= 18/24` Python, `>= 17/24` Odin) + `race_inv >= 13/16` drives `InvFlip` spawns from `17–27 → 0` in both Python and Odin without mutating consolidated `M1` weights. | `DA-PY-RECEIPT.json`, `DA-A001-RECEIPT.json` | Verified (`ai_only`) |
| `DA-D04` | Canonical + 32-probe functional duplicate `PRUNE` (over AXON `DETACH`/`QUIESCE`) lifts `return_D` from `53.80% → 93.84%` (Python) and `58.65% → 91.58%` (Odin) while keeping `2.58–2.66×` total eval savings and `0 B` dormant traffic. | `DA-PY-RECEIPT.json`, `DA-A001-RECEIPT.json` | Verified (`ai_only`) |
| `DA-D05` | Targeted `REPAIR` coupled over live `Axon_Live_Bus` restores `72.72% → 92.65%` bit-for-bit (`8/8` dead cells pinpointed, `8/8` intact edges preserved, `0` rebuilds, `24/24` stale pre-lesion packets rejected via `FENCE`, `8/8` shared-source echo poisons blocked via `Axon_Lineage_16`). | `DA-A001-RECEIPT.json` | Verified (`ai_only`) |
| `DA-D06` | Bare-metal Odin `dendrite-axon-a001` passes `5/5` tests (`3.57 ms`, `0` warm allocs / `10,000` ops), runs full crucible in `186.94 ms` (`~128×` faster than Python), achieves `5 ns/msg` MPSC+Window and `6 ns/msg` padded 3-VC crossbar+Lineage (single-thread), and seals `Cold-H` `0x00020500` across `H0/H1/H32`. | `DA-A001-TIMING-SIDECAR.json`, `DA-A001-COLD-H.json` | Verified (`ai_only`) |
