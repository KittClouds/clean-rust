# Qualification Custody Design (`QUALIFICATION-CUSTODY-DESIGN`)

**Status:** `DESIGN_ONLY` | **Qualification:** `HOLD` | **Instantiated:** `false`

## Governing Requirements for `Atlas-Q` (`ATLAS-Q-QUALIFICATION`)

`Atlas-Q` is reserved strictly for independent qualification of generalized linguistic competence once an authorized Qualification Custodian process is established. It is **explicitly uninstantiated** in `LA-00–LA-01`.

### Mandatory Custody Invariants

1. **Source & Document Disjointness:** Zero overlap in source document IDs, duplicate families, near-duplicate clusters, or counterfactual roots with `partitions/acquisition/`, `calibration/`, or `developmental-evaluation/`.
2. **Genuine Natural-Language Novelty:** Must include unseen document sources, unseen entity surfaces, unseen linguistic constructions, cross-domain transfer, and known ambiguity cases — not template slot-swaps.
3. **No Simulated Custody:** Directory names (`populations/atlas-q-qualification/`) do not constitute cryptographic or process custody. Until an external Custody process issues access controls and blind keys outside acquisition-readable paths, no qualification labels are materialized inside `Atlas-Q`.
4. **Public Test Split Preservation:** Public official benchmark test splits (`Few-NERD test`, `GUM test/test2`, `WNUT17 test`, `CrossNER test`, `MultiCoNER test`) remain excluded from acquisition and are not silently repurposed as `Atlas-Q` without separate independent review.
