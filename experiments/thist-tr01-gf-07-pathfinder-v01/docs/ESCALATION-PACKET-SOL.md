# GF07 · escalation packet for GPT-6.2 High (Sol): prepared, NOT consulted

GO §2.2 asks for escalation to GPT-6.2 High (Sol) if available. It was not available to this agent: there
is no tool, connector or credential for it in this session. **Sol was not consulted.** No statement in GF07
reflects Sol's review. This packet is kept so the owner or the scientist can send it.

## Questions that would benefit from an independent reviewer

1. **First Breath bound (docs/FB-BOUND.md).** Is the inversion |t − s| ≤ η + r √(1 − s²) with the stated
   E term a valid bound for the phoenix-turboquant-owned kernel? Specifically: (a) the claim that the u8
   lookup-table rounding is bounded by 384 · lut_scale · row_scale; (b) the f32 rotation error constant
   EPS_R = 34 u₃₂; (c) whether the 1e-3 · r allowance, added after the first audit failed on two self-match
   rows, covers |Q|, |X| ≠ 1 in general or only on the audited data.
2. **Outsider frontier (native/src/persist.rs).** The repair re-evaluates every occurrence of the ranked
   identities and resolves outsiders whose route through a decreased or added well can fall below the stored
   floor, with one pruned ball per decreased well of radius f/e − a_z. Is the floor update
   min(f, d(p,z) e) for immune decreases sufficient when several decreases land between reads?
3. **Query motion.** The reuse rule 2 (δ e + W α) < f − U with the computed-angle slack
   3 · acos((1 − η)² − 1e-13). The slack was found necessary by a failing test (computed angles of
   non-unit f32 vectors are not a metric). Is 3δ enough, given that the query norm may also deviate?
4. **Planner.** One constant (cap) chosen on development cells. Is the K4 regret criterion a fair summary of
   planner quality, or does it hide the expensive mid-ρ band (ρ_ecc ≈ 0.5–1)?

## Materials

`docs/RECONCILIATION-GF06.md`, `docs/FB-BOUND.md`, `docs/CONFIRMATION-CONTRACT.md`, `native/src/{route,search,persist}.rs`,
`native-fb/src/lib.rs`, the result summaries named in the GF07 report. Source text of the corpus is not
included (metadata-only retention).
