# MONOLITH-IV-G3 Alchemist — preflight and inheritance

Status: authorized developmental flight; Gate is Owner:GO in directive `MONOLITH-IV-G3-ALCHEMIST-V01`.

## Frozen predecessor

- Navigator & Scrooge run: `research:run:genesis-camp-iv:navigator-scrooge-20261204:a001`.
- P2 exact-capacity reference: 103,754,092 retained bytes; no navigation treatment is enabled in this experiment.
- Ordered P2 posting sidecar: `D:\genesis-monolith-nav-scrooge-20261204\output\SCALE100K-P2-atlas-reference-r01.json.postings.ig01m.bin`; 99,937,567 bytes; file SHA-256 `3272bc94ea2492b811f6f54cf9417d21c5209842f73a4a8ec01463a4f078345e`.
- Sidecar record SHA-256 `eb0da6ad3aa1aaeadf7e822d88e8b0079756517bbd03fba4d1bdf495da935abe`.
- Input population: 100K mixed, seed 102. Protected evaluation material is not in scope.
- P1/R0 cross-layout equivalence remains unresolved and is not inherited as a claim.

## Operational envelope

- Target and new evidence: `D:\genesis-monolith-alchemist-20261204`.
- Isolated source: `experiments\genesis-gen-04\camp-iv-monolith-alchemist-20261204\source-p2-reference`.
- Verified free space at launch: C: 213,166,575,616 B; D: 347,290,816,512 B; G: 690,139,136 B.
- This flight's aggregate ceilings: supervised job/process commit 4 GiB; new temporary/experimental disk growth 8 GiB; output growth 1 GiB; cumulative supervised child execution 5,400 s. Relocation does not reset this flight's ledger.
- A Windows Job Object supervisor hard-enforces process/job commit and kill-on-close. Disk and output thresholds are sampled early-stop safeguards, not hard filesystem quotas.
- D: is selected; G: is not used as a new output or build target.
- Existing dependency cache is reused offline; release compilation uses a separate D: target.

## Source identity caveat to resolve

The predecessor lineage and JSON report state source SHA-256 `76e1c56f6b0accf7b278b257215d39409f86e8f72e02401dbdeadcc49f8f67ef`, while the ordered sidecar header binds `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef`. The sidecar file and record hashes match their registered values. This 2-character transposition is preserved as a provenance discrepancy; it will not be silently corrected. The deterministic population builder will be rerun in the isolated reference build to establish the actual source identity before native comparison.

## Initial scope lock

The initial comparison changes only exact numerical impact storage. P2 document/position layout, scoring, acquisition, query/menu/packing behavior, corpus and resource regimes remain unchanged. Navigator v02 and Restart-8 remain separately established candidates. No document-ID codec, new navigation, quantization or floating-point recomputation is included.
