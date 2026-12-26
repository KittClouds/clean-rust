# PROMETHEUS-a001 · Layer I Reaction Atlas (`P01–P06`)

- **`P01_SELECTIVE`:** `DENDRITE` Belnap 4-valued selective reception merging Observer A (`QST`-style directional) and Observer B (`WALSHVEIL`-style spectral/parity). `CONTESTED` maps to `0` (abstention).
- **`P02_EVENT_DRIVEN`:** `AXON` 64-byte ring buffer (`AxonEvent64`, `#align(64)`) with optional event-triggered suppression (transmit on tag change or heartbeat).
- **`P03_PARALLEL_OBS`:** Dual-source convergence on identical environment under clean, noisy, and conflicting-source habitats.
- **`P04_RECURRENT`:** Bounded 4-tick feedback delay buffer tracking `BELNAP_CONTESTED` suspicion (zero unbounded loops).
- **`P05_ADAPTIVE_REC`:** Suspicion-modulated effective threshold (`eff_thresh = thresh + 4` when `qst_susp > 4`).
- **`P06_NEMESIS_SEARCH`:** Bounded 4-step register-machine mutation search (`HOLD`, `ADD_OBS`, `ADD_2OBS`, `DECAY_HALF`, `CLAMP_8`, `FLIP_ON_CONTEST`, packed in `u32`).
