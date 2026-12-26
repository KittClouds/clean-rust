# PANTHEON-ALKAHEST-a020 · ALLOSTERY — Failure Ledger

1. **Initial Odin compile error:** unused `rng` variable caught by `-vet -warnings-as-errors`; removed.
2. **Initial native signal bias (`switches=0`):** `((h + t) & 3) == 0 ? 1 : -1` had mean `-0.5`, preventing `ev_accum` from crossing `+8`; replaced with unbiased alternating regime signal (`switches = 54,528`, `inhibits = 872,448`).
3. **DeadSea negative economic finding:** when competing mechanisms have identical loss, **every** regulator imposes pure overhead (`static < adaptive < reactive`).
4. **Storm rapid-change finding:** immediate reactive switching pays repeated transition penalties; static/inhibited regulation wins.
5. **Eclipse identifiability warning:** skipping rare observation `x = 63` destroys distinguishability between the two mechanisms.
6. **Donor availability note:** `GENOTYPE-a019` was not present on disk in this workspace.
