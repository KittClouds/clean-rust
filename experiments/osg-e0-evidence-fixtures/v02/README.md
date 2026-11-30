# OSG-E0 v02: owner rulings (a)-(d) as an isolated contract layer

Status: discovery, not qualification or promotion. v01 is preserved unchanged. The OSG engine is unchanged. Nothing here authorises production use.

## Where things are

- `contract/SEMANTIC_FINGERPRINT_CONTRACT_v02.md`: the written contract. It defines sfc-v02, the ingest rules, the factual versus qualified classification, and the selector. Read this first.
- `fixtures/osg_e0_v02_fixtures_v01.json`: 30 isolated fixtures (ruling a: 11, b: 9, c: 6, d: 4). Expectations were written from the contract before the first run.
- `checker/`: standalone crate. It depends on `osg_engine` by path, read-only. Build and run: `cargo run --release --offline` in `checker/`.
- `receipts/OSG-E0-V02-RUN-RECEIPT-v01.json` and `.md`: per-fixture results, observed outcomes, checks, and engine source hashes. `receipts/SFC-V02-TEST-VECTORS.json`: fingerprint test vectors.

## The two arms

- **contract_v02**: contract gate (b) → unchanged engine on the admitted records only → contract classifier (a) and selector (c). Raw digests and sfc-v02 implement (d).
- **engine_as_is**: the unchanged engine on the raw ingest stream, which is v01 semantics. Scorecard only. It shows which rulings the engine already meets.

Every fixture runs under nine transforms: rename, reverse order, reverse lists, serde re-serialisation, three span variants, and a combined run. Outcomes are compared in role space. The three engine arms (flat B1, graph C0, reference over the C0 journal) must agree.

## Result (v01 run of the v02 set)

| | Fixtures | contract_v02 pass | engine as-is pass |
|---|---|---|---|
| (a) factual vs qualified | 11 | 11 | 0 |
| (b) ID reuse and supersession | 9 | 8 | 0 |
| (c) priority selection | 6 | 6 | 0 |
| (d) raw digest and sfc-v02 | 4 | 4 | 0 |
| **Total** | **30** | **29** | **0** |

- Outcome checks: 270 total, 268 pass. Engine parity breaks in the contract arm: 0.
- Negative control (scratch copy): the correct fixture passed. The three flipped expectations failed on every transform, including first-writer-wins.
- v01 regression: rerunning the v01 checker gives a receipt byte-identical to the committed one. v01 still reports 24 of 30.
- Engine source hashes: all six match the v01 receipt. The engine did not change.

### The one contract failure: V2-B09 (owner decision)

B09 has two events with the same evidence ID. They differ only by a trailing period. Under the contract they are byte-different, so the ID is quarantined.

Under span variants, the transform changes every span by the same equivalence. Both copies then become byte-identical, so no collision remains and the admitted set changes. The outcome changes under a span-equivalence transform, which the original invariance requirement forbids.

The cause is not a checker artifact. Raw-byte identity (rulings b and d) conflicts with span-equivalence invariance. Two options for the owner:

1. **Keep raw-byte identity.** B09 becomes a documented exception to span invariance.
2. **Identity on normalised content, with raw digests kept for audit.** A same-ID pair that differs only in raw bytes is an idempotent replay with a `raw_variant_replay` diagnostic. B09 would then admit one copy, and the invariance holds.

I recommend option 2, because the original requirement is explicit. I have not changed the contract to make B09 pass.

### What the unchanged engine does with the same inputs (scorecard)

- **(a)**: the engine's factual flag matches in all 11 fixtures. It has no channel for qualified opposition, so the qualified field is never produced. Its factual set agreed with the contract's factual set in every fixture and every transform.
- **(b)**: the engine silently overwrites a reused ID. In B02, the second record replaces the first and the anchor reads `Refuted`. In B04 it flags a contradiction between a superseded record and its successor, because it has no supersession concept.
- **(c)**: 4 of 6 disposition expectations fail. The engine picks the lexicographically first satisfied path (`flat_engine.rs:262`), not the declared priority. It cannot escalate an ambiguous or undeclared witness.
- **(d)**: the engine stores a digest of the normalised span (v01), so it cannot produce a raw digest and a fingerprint side by side. The contract stores the raw digest in `content_digest` and computes sfc-v02 separately.

## Interpretations (for owner confirmation)

1. **Quarantine both, not first-writer-wins.** First-writer-wins makes the admitted set depend on arrival order, which breaks the invariance requirement. Quarantine-both does not.
2. **Identity is byte identity** (see B09 above).
3. **Equal declared priority escalates** as `AMBIGUOUS_WITNESS`. It is not broken by fingerprint or identifier. A fingerprint tie-break would be a further decision.
4. **Single-level supersession only.** Chains are rejected with a reason. Supersession is decided on the whole ingest set, so its validity does not depend on order.
5. **sfc-v02 covers claim content only**: normalised span, polarity, epistemic status, and applicable window. Identifiers, raw digest, lifecycle, integrity, authority class, scope, and supersession are excluded.

## Limitations

- The rulings are relayed by a peer session. I have not verified them against an owner record.
- The contract arm passes its fixtures by construction: I wrote the contract, the fixtures, and the checker. What it shows is internal consistency and invariance under the transforms. It does not show that the rulings are right.
- Fixtures are small synthetic worlds at one evaluation time each. Supersession is single-level. Priorities are declared per proposition.
- The engine-as-is arm is a scorecard, not a regression. It is not a comparison of equal inputs: the engine cannot receive the classification or the quarantine.
- No real corpus, no Frizz or Neon data, no sealed or protected evaluation data. The engine was not changed. Nothing was trained.

## Recommended next step

Rule on B09 (options 1 or 2), and confirm interpretations 1 to 5 in the contract. If the owner picks option 2, add a v03 contract and fixtures with that rule, keep v02 as recorded, and rerun. Engine changes, if any, come only after those rulings.
