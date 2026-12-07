# DRAGONFLY-OWNER-ACCEPTANCE-DA06-V01

**Campaign:** dragonfly-aho-v01 · **Directive:** DRAGONFLY-I-DA-01-V01 · **Phase:** DA-06 acceptance
**Starting checkpoint:** `49fa32e0` on branch `dragonfly-aho-v01`
**Status of this record:** the owner's decisions, as given in the DA-06 acceptance text, with the agent's reading of
where each applies. The record does not add decisions. Items the owner has not decided are listed as open.

## 1. Instruction

The owner's instruction was to proceed through DA-06 and complete terminal qualification, and to finish the first eye.
The authorized disposition was `DRAGONFLY_I_PRODUCTION_QUALIFIED_SCOPED`, conditional on the required responsibilities
being demonstrated. The protected boundaries stayed in force: no modification of protected Alex or Chrysalis production
source or of `rust/incremental-fst`; no DF II or III; no remote push; no public publication; no downstream deployment.

## 2. Representation and scope

- **R2 retained** as the initial representation. R3 is not pursued. No further prefilter experiments and no broad sweeps.
- **W2 dense-output T-SCAN miss accepted as a scoped limitation.** T-SCAN is not relabelled PASS. The measured W2 leftmost
  ratio is recorded in the receipts (section 6 of the qualification report).

## 3. Decisions

| ID | Decision | Where it is applied |
|---|---|---|
| D-01 | Identifiers, Option A: a surface identifier is stable while its surface is referenced. Removal and re-admission within one change set preserves it. Across committed change sets it may be reallocated, with recognition renewal. Retired identifiers are not recycled within a store lifetime. Identifiers are not durable cross-store entity identities. | Chrysalis integration contract §9; production contract §4 and §8 |
| D-02 | Catalog copy-on-write accepted for the initial release. Measured cost recorded: about 518 ms for a recognition-relevant upsert and about 640 ms for a metadata-only upsert at 200,000 surfaces. Batch mutation is recommended. A catalog redesign is a future investigation, not a release item. | Production guide §8; production contract §7 |
| D-03 | Complete `KeyLimit` verification and the remaining resource refusals are required within DA-06. | `resource_refusal` tests; `DA06-LIFECYCLE-200000-V01.json` (refusal observed after renewals) |
| D-04 | Chrysalis is authoritative for normalized surface membership and allocated surface identifiers. The catalog is authoritative for reference sets, entries, scopes and related metadata. Coherent mutation, snapshot construction and failure handling span both. The protected Chrysalis value representation is not modified. | Chrysalis integration contract §3 and §9 |
| D-05 | `DELTA_NOT_REQUIRED`. | `reports/DRAGONFLY-DELTA-DISPOSITION-V01.md` |
| D-06 | Ignored raw logs are kept in the Library without changing ignore rules and without force-adding them. Committed administrative sidecars are inspected against evidence-hygiene practice. Unnecessary sidecars are excluded from the release package and from the tracked release tip, without rewriting history and without disclosing sensitive administrative values. | Qualification report §9; release manifest |

## 4. Required responsibilities

The owner required the following in DA-06. Where each is met is given in the qualification report.

- Generation currentness that distinguishes lexical revision from recognition inventory (`Currency`, `GenerationStatus`).
- The recognition fingerprint documented as collision-limited: not proof of equality and not authentication.
- A generation-specific concurrent digest cross-check (`concurrency.rs`, and the sustained harness).
- Resource accounting by component (`DA06-ACCOUNTING-V01.md`).
- Reuse accounting reported separately from digest cost.
- Alex divergences documented (`DA06-R05-COMPATIBILITY-V01.md`, classes D1 to D8).
- R05 treated as a distinct lineage, with a bounded compatibility check on one registry and one text. No Dynamic NER or NLI rerun.
- Terminal QA: correctness, resource refusal, concurrency, sustained operation, shipping performance, the standalone and
  Chrysalis-integrated examples, exact dependency resolution, advisory audit, clean-checkout reproduction, production
  documentation, versioned packaging, hashes, a local release commit and tag, and Library registration with readback.

## 5. Open items the owner has not decided

| ID | Item | Status in this release |
|---|---|---|
| R-DA04-03 | Reading of the T-REUSE digest bound (`≤ 5%` of build). Ratio of medians is 4.44% to 4.92% across post-change runs. Per-round maximum reaches 5.53%. | Open. Reported as PASS_SCOPED on the ratio-of-medians reading. The owner has not confirmed the reading. |
| R-DA06-MEM-01 | The 1.5 GiB construction-memory target and how to measure it (heap peak, or process working set). | Open. Both figures are reported. The heap peak of compilation is 177 MB (kernel, above baseline). The process working set is 877 to 1,652 MiB (0.86 to 1.61 GiB) in the sustained run, and 1,696 to 1,704 MiB (1.66 GiB) after the renewals in the four accounting runs. Both include the bulk-load residue. |
| R-DA04-02 | Bulk-load superlinearity (about 18 s at 200,000 surfaces). | Open, not gated by the release, as decided. |
| R-DA06-R05-01 | Consumer-side filters needed before any R05-compatible adoption. | Open. The owner decides whether an R05-compatible adapter is wanted. |
| — | The 640 ms metadata-only upsert figure in D-02 was not reproduced. The agent measured 440 to 484 ms. | Reported. The owner's figure is kept as the decision text. |

## 6. Scope of this record

This record accepts the decisions above. It does not accept any claim that the work is production-ready outside the scope in
the production contract. It does not authorize deployment, publication, or a remote push. The owner keeps final adoption and
deployment authority (directive section 73).
