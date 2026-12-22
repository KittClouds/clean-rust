# PRISM Baseline Fairness & Read-Only Custody Audit

- **Read-only instrument:** `prism_adapters.odin` hashes full byte spans of live `gw.GW_TinyWing` and `cs.Chronospindle_Tile` before and after observation (`live_mutations = 0`, SHA-256 bit-identical).
- **Exact arithmetic:** All `P3` expectations use gcd-reduced `Rational_I128` verified bit-for-bit against clean-room Python `fractions.Fraction` (`total_mismatches = 0`).
- **No shared code between Odin and Oracle:** `oracles/verify_prism.py` recomputes `P0..P6` independently in Python.
- **No floats / no `do` / no bright Eyes / no warm allocs:** Verified statically (`0/0/0`) and dynamically via `mem.Tracking_Allocator` (`128` sweeps, `0` warm allocs, `0` bad frees).
- **Zero writes to frozen predecessors or `G:`.**
