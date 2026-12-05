# COLLECTIVE IDENTIFIABILITY ATLAS (`Stage P2`)

- **P2.1 Unanchored Complete Chains:** `216` product triples (`6` compatible chains each); forced map = `0.1667`, forced nonzero query = `0.3333` (`1/3`), operational defers = `2592`, unjustified commits = `0`.
- **P2.2 Partial Anchoring Exact `N(d, r)`:**

| d | r | Expected N | Observed N | Out-Span Forced Acc | Match |
|---:|---:|---:|---:|---:|---|
| 2 | 0 | 6 | 6 | 0.3333 | `True` |
| 2 | 1 | 2 | 2 | 0.5000 | `True` |
| 2 | 2 | 1 | 1 | 1.0000 | `True` |
| 3 | 0 | 168 | 168 | 0.1429 | `True` |
| 3 | 1 | 24 | 24 | 0.1667 | `True` |
| 3 | 2 | 4 | 4 | 0.2500 | `True` |
| 3 | 3 | 1 | 1 | 1.0000 | `True` |

- **P2.4 Cut-Edge Disconnection & Backward Recovery:** Cutting edge `1, 2, or 3` leaves `6` independent downstream component candidates; introducing downstream anchor `M3` restores backward `M2 = inv(M3) P3` cleanly (`True`).
- **P2.5 Singular Bridges (`54` rank-1 + `6` zero = `60` cases):** `all_pass = True`, zero singular matrix inversions attempted, exact span commitment + outside-span deferral verified.
