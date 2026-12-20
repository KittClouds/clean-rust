# OSG-E0: final version and closure

Status: **E0 is closed.** Discovery and contract work only. Nothing here qualifies or promotes anything, and nothing here authorises production use. The OSG engine is unchanged.

## What E0 established

E0 tested the OSG evidence layer's behaviour under the owner's invariance and contradiction requirements. It produced:

- **A contract for identity and collisions** (v03r1, carried into the final). Replays and collisions are decided on identity-bearing fields, with a rendering-equivalence contract (RE-v03) that removes only a terminal full stop. Identity covers modality, window, scope, provenance, attribution, authority and integrity, so none of them can disappear through normalisation. Raw digests and observation times are kept for audit.
- **Explicit transitions.** Lifecycle and authority change only through transition events. Single-level supersession is the only form admitted.
- **Collision review (final).** Every genuine collision produces a review record. Severity is dependency-aware: escalate when a necessary obligation or a prior justification is lost, audit warning when independent witnesses still suffice, logged review when nothing depends on the collision.

## Versions, and what each one is

Every version is kept as registered. None has been edited after its receipt was produced.

| Version | Folder | Fixtures | Result | Status |
|---|---|---|---|---|
| v01 | `../fixtures`, `../checker`, `../receipts` | 30 | 24 pass, 6 fail | registered; its failures are the findings that led to v02 |
| v02 | `../v02` | 30 | contract 29 pass; unchanged engine as-is 0 pass | registered; B09 fails under v02 rules, superseded for identity |
| v03 | `../v03` | 23 | 23 pass | registered; superseded for `observed_at` by v03r1 |
| v03r1 | `../v03r1` | 28 | 28 pass | registered; the owner's observation-time ruling |
| **E0 final** | `final/` | **38** | **38 pass** | **closure** |

The final version carries all 28 v03r1 fixtures unchanged and adds 10 (`E0-F01` to `F10`):

- `F01`, `F06`: unused collisions are logged for review and do not interrupt operations.
- `F02`, `F04`, `F07`: escalation, from an unresolved necessary obligation or an invalidated justification.
- `F03`, `F05`: audit warnings, where independent witnesses remain sufficient.
- `F08`, `F09`: actual observation timestamps kept in the audit, per identity class.
- `F10`: a multi-level supersession chain is rejected; single-level is the only admitted form.

## Final result

- Fixtures: **38 of 38 pass.** Checks: 342 total, 342 pass. Engine parity breaks: 0. Every fixture runs under nine transforms: rename, reverse order, reverse lists, re-serialisation, three span variants, and a combined run.
- **Negative control** (scratch, not committed): dropping a necessary-path declaration gives a logged-only result. Three flipped expectations fail: an escalation recorded as a warning, a warning recorded as an escalation, and an unused collision recorded as interrupting. A wrong timestamp expectation also fails.
- **Regression:** each registered version's checker, rerun, reproduces its committed receipt byte for byte. The six engine source hashes match v01 in every receipt.

## Files

- `contract/E0_FINAL_CONTRACT.md`: the rules this closure depends on, the owner's disposition, and the list of versions preserved.
- `contract/PHASE4_INTEGRATION_CONTRACT.md`: what E0 deliberately does not do, recorded as the Phase 4 contract.
- `fixtures/osg_e0_final_fixtures_v01.json`: the 38 fixtures.
- `checker/`: standalone crate, `osg_engine` read-only. Build and run with `cargo run --release --offline`.
- `receipts/OSG-E0-FINAL-RECEIPT-v01.md` and `.json`: the final receipt. The Markdown is the narrow closure summary; the JSON has every per-fixture detail, the actual audit values, and the engine hashes.

## Deferred to Phase 4

Recorded in `contract/PHASE4_INTEGRATION_CONTRACT.md`, not implemented here:

- dependency reassessment through the justification and rule graph (derived propositions);
- multi-level supersession and chain resolution;
- re-evaluation when a collision is resolved;
- the transport of operational escalations (queue, owner routing, acknowledgement);
- authority cascades;
- time-based re-evaluation.

## Limitations, stated once

- The rules come from owner instructions relayed in this session. They have not been checked against a separate owner record.
- The checker passes its own fixtures. The contract and the fixtures were written before the run, but by the same author as the checker. The result shows internal consistency and invariance under the transforms, not that the rules are correct.
- Fixtures are small synthetic worlds at one evaluation time each. The dependency model covers only declared necessary paths and declared prior justifications. It does not re-derive anything.
- The control switch in the v03r1 checker (`OSG_E0_CONTROL_IDENTITY_WITH_OBSERVED_AT`) is kept in the code, off by default, for the before-and-after comparison. It is not used in the final run.
- No real corpus, no Frizz or Neon data, no sealed or protected evaluation data. Nothing trained.

## How to run

```powershell
cd experiments\osg-e0-evidence-fixtures\final\checker
cargo run --release --offline
```
