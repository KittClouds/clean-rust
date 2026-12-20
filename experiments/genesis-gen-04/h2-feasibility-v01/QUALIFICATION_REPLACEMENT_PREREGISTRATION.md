# H2 qualification correction — tied-tail fixture replacement

**Status:** frozen before replacement run  
**Purpose:** repair one qualification-population overlap; candidate inference method is unchanged  
**Prospective data:** none

## Integrity correction

After the v01 qualification completed, a fixture-identity audit found that
`null_tied_atoms_{positive,negative,independent}` used the exact two-arm
discrete populations already exposed in the V02.2 wild-bootstrap development
audit (`G={0.05(.15),0.65(.85)}` and
`P={0.10(.10),0.30(.10),0.80(.80)}`). Those three rows are retained in the
original JSON as exposed development diagnostics only and are excluded from
independent qualification. No other v01 fixture is removed.

The exclusion is based only on population identity, not its observed Type-I,
coverage, or power result. The v01 preregistration, code, freeze receipt,
binary, and raw result remain unchanged.

## Replacement population

Replace the three excluded equal-CVaR null rows with three new world-level
pairing fixtures, still using six equal-weight strata and 20 independent
world clusters per stratum:

- GEN: atom `0.12` with mass `0.14`; atom `0.68` with mass `0.86`.
- POOLED: atom `0.16` with mass `0.08`; atom `0.3733333333333333` with mass
  `0.12`; atom `0.75` with mass `0.80`.
- Both have population lower-tail `CVaR_0.20 = 0.288` exactly.
- Pairing variants: shared quantile (positive), reversed quantile (negative),
  and independent quantiles.
- Qualification seeds: `0xA7041001`, `0xA7041002`, `0xA7041003` respectively.
- Replications: 1,000 per pairing fixture.

These atoms and seeds differ from the exposed V02.2 fixtures and from the v01
qualification seeds. The replacement invokes the exact frozen v01 candidate
functions for dynamic CVaR, H2-A, and H2-B; it does not duplicate or alter
their formulas.

## Decision gates

No gates change. The replacement rows are equal-CVaR nulls and must each have
one-sided superiority Wilson 95% upper endpoint `<=0.08`, H2-A/H2-B
two-sided interval coverage Wilson lower endpoint `>=0.90`, with results
reported alongside the remaining 11 valid v01 null fixtures. This is a
fixture-identity repair, not model/procedure tuning.

The smoke path applies seed XOR mask `0x5245504C5F534D4B`. The frozen
qualification seeds above are used only by `--qualify`.
