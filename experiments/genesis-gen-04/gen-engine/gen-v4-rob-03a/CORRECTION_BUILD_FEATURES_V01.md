# ROB-03A correction: build feature set (V01)

**Finding.** The ROB-03A harness `rob03a_run` was built with the crate's default feature set (no features; `gen_engine` fingerprint features `[]`). Under that build the compact active-width winner storage (`o1_compact`, `w1_active`) is not compiled, so the native runs used the historical fixed-width path (stride = 32). The ROB-03A contract and preregistration labelled the parent as "W1-H / IDX-R0", which names `--features w1_active` in this crate (see `Cargo.toml`: `w1_active` = high-water W1-H).

**Test performed.** The same harness was rebuilt with `--features w1_active` into a scratch target directory and replayed on the identical instrument (`instrument/rob03a_worlds_v02.json`, 984 queries, fresh and shared arms).

**Result.** Both replays are byte-identical to the originally registered raw traces (`raw/native_fresh_v02.json`, `raw/native_shared_v02.json`). Observation parity: 0 mismatches in 984 queries, in both builds. Hashes are in `receipts/ROB03A_W1H_REPLAY_HASHES_V01.txt`.

**Consequence.** The ROB-03A findings hold for the W1-H parent as well as for the default build, on this instrument. The registered ROB-03A raw traces, analysis and Library record remain as originally produced; this note adds the build provenance that was missing. The ROB-03A native contract's wording "W1-H" should be read with this build note.

**Not changed.** No ROB-03A artifact was edited or re-registered.
