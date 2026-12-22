# `glasswing-tempest-a001` — Source Attribution

*Tag: `Tempest` · Authority: `proposed` · Qualification: `HOLD` · Review: `ai_only_self_audit`*

Every file below was read directly on disk and kept completely unmodified. Exact byte counts and SHA-256 digests were computed locally via `hash_sources.py`.

| Role | Repository Path | Bytes | SHA-256 |
| --- | --- | ---: | --- |
| Glasswing v3 core | `experiments/glasswing-v3-simultaneous-tempest-v01/tempest_core.hpp` | 38053 | `1354c5c64ac5d3dd4f8d4b8779b2b503397da284948a4f9f9bac0576e323b077` |
| Glasswing v3 driver | `experiments/glasswing-v3-simultaneous-tempest-v01/run_v3_scope.cpp` | 82860 | `00e81d24a9a1739e64aa75516d5abe9692c88ea9f501c443a31627ab97caacb7` |
| Glasswing v3 C++ ref CSV | `experiments/glasswing-v3-simultaneous-tempest-v01/results_v3_iter2.csv` | 12195 | `c55ecdda61063e912badb0b73e76de93b01e6c006f461054140b90a93691b118` |
| Glasswing v4 core | `experiments/glasswing-v4-tempest-beyond-v01/tempest_v4.hpp` | 34699 | `b51366e9e1332e4e9a8631122755eb04de27f9c5dbdb048639d57a3f1bc92854` |
| Glasswing v4 driver | `experiments/glasswing-v4-tempest-beyond-v01/run_v4_beyond.cpp` | 48932 | `bdd749f540271572026fd99c73c622b0339823169fd6a918518a619358592452` |
| Glasswing v4 C++ ref CSV | `experiments/glasswing-v4-tempest-beyond-v01/results_v4_iter3.csv` | 3352 | `a496e221cf496c3f13b9d647794b061302596e62528f70430329d3f1ac157654` |
| Glasswing v2 `CoCrystalV2` | `experiments/glasswing-v2-self-boundary-v01/glasswing_v2.hpp` | 34044 | `f9bf9e2190746afc7d5e35016d8648889233e19aa2ca4058e7495189e87b277a` |
| Frozen Ocelli Contract v2 | `Orraea-Odin/orraea-eyes/ocellus_abi_v2/ocellus_abi_v2.odin` | 9804 | `fee121b877d7f5dea735858fe8303313a1f6251904c1ca7935792c421ec2da89` |
| Seeker/MALLABOR build ref | `Orraea-Odin/mallabor-a002/build-a002.ps1` | 4395 | `6eca02daaaf6596c7d977df22e5e05961095736086b090e73e5b7968aeb47a0f` |
| Cold-H `0x00020500` ref | `Orraea-Odin/mallabor-a002/src/ml2_childhood.odin` | 26662 | `7965fe463f558d5d2dde641e6452bd2a1bda699f3fe083eb0de1ab65041793b0` |
| Read-only Mnemosyne dep | `Orraea-Odin/mnemosyne-bc01/src/wal_frontier.odin` | 10239 | `afadc2eeb2ebf902e845fa2fccb0b2534f241bf97072db3225a13abce1f1423d` |

## Notes on Port Structure & Differences

- `Orraea-Odin/glasswing-tempest/src/` ports `tempest_core.hpp`, `tempest_v4.hpp`, `run_v3_scope.cpp`, `run_v4_beyond.cpp`, and the `CoCrystalV2`/`V2BankShelter` subset of `glasswing_v2.hpp` to strict zero-float, zero-heap, zero-`do` Odin.
- `src/gw_ocellus.odin` mirrors `ocellus_abi_v2.odin` byte-for-byte (`64` B, `#align(64)`, all 13 offsets `0..60`) using exact `i64` bounds to preserve `float_hits == 0` in `src/`, with `ocellus_bridge/` compile-time asserting exact layout identity against frozen `ocellus_abi_v2`.
- `src/gw_cold_h.odin` imports frozen `cbwa-v2/src` and `mnemosyne-bc01/src` read-only and follows `ml2_childhood.odin`'s `0x00020500` envelope and paged reader contract.
