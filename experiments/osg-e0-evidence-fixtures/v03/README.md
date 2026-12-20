# OSG-E0 v03: identity, rendering equivalence, and explicit transitions

Status: discovery, not qualification or promotion. v01 and v02 are preserved unchanged. The OSG engine is unchanged. Nothing here authorises production use.

## Where things are

- `contract/IDENTITY_CONTRACT_v03.md`: the written contract. Read this first. It supersedes v02 for identity and transitions only.
- `fixtures/osg_e0_v03_fixtures_v01.json`: 23 isolated fixtures, pre-registered before the first v03 run.
- `checker/`: standalone crate. It depends on `osg_engine` by path, read-only. Build and run: `cargo run --release --offline` in `checker/`.
- `receipts/OSG-E0-V03-RUN-RECEIPT-v01.json` and `.md`: per-fixture results, observed outcomes, the audit of raw digests, and engine source hashes. `receipts/RENDER-V03-TEST-VECTORS.json`: the declared rendering-equivalence contract, tested.

## How the owner's refinements are implemented

| Refinement | Implementation | Where tested |
|---|---|---|
| 1. Preserve raw digests | `content_digest` = BLAKE3(raw span), never normalised. Every replay group keeps all its distinct raw digests in the audit. | V3-D01 (three copies, audit = 3), V3-R01 (audit = 2) |
| 2. Replay only when all identity-bearing fields agree | Identity key covers every field except the raw span (compared through RE-v03), `content_digest`, and lifecycle. | V3-R01 to R03 (replay), V3-N03 to N09 (each field: collision) |
| 3. sfc-v02 never establishes replay; provenance, modality, attribution, authority and integrity must not vanish | sfc-v02 is informational only and is unchanged. Scope, window, provenance, modality, attribution, authority class, and integrity are all identity-bearing and compared exactly. | V3-N03 (scope), N04 (provenance), N05 (attribution), N06 (authority class), N07 (integrity), N08 (modality), N09 (temporal) |
| 4. Lifecycle and authority changes need explicit transitions | Records must arrive Active. `supersede`, `withdraw`, and `revoke_authority` are separate transition events. | V3-T01, T02 (implicit lifecycle rejected), T05, T06 |
| 5. Order-independent quarantine for genuine collisions | Every decision is a function of the multiset of items. Both copies of a collision are quarantined. | V3-N10 (reversed order), and every fixture under `reverse_order` |
| 6. Accept the B09 trailing-period variation under a declared contract, not universal stripping | RE-v03 removes exactly one terminal full stop. No other punctuation is changed. | V3-R01 (B09 replay), N01 (`?` kept), N02 (decimal kept), and the 8 vectors in `RENDER-V03-TEST-VECTORS.json` |

Negative controls: V3-N01 to N10 (ten genuine collisions, including the punctuation cases and an arrival-order check).

## Result

- Fixtures: **23 of 23 pass**. Checks: 207 total, 207 pass. Engine parity breaks: 0. Every fixture runs under all nine transforms.
- Rendering-equivalence vectors: 8 of 8 as expected.
- Negative control (scratch copy, not committed): the correct copy passed. Five deliberately wrong expectations failed. Two were replay-versus-collision flips (meaningful `?` punctuation, and a different origin). The others were a transition, an audit count, and an authority disposition.
- v01 regression: the rerun receipt is byte-identical to the committed one.
- v02 regression: the rerun receipt is byte-identical to the committed one. v02 still reports 29 of 30. B09 still fails under v02 rules, as recorded.
- Engine source hashes: all six match the v01 receipt. The engine did not change.

## Investigation findings

1. **B09 is resolved as the owner decided.** The trailing-period variant is an idempotent replay under RE-v03, and the outcome is invariant under all transforms. The contract does not establish universal punctuation stripping: RE-v03 changes one class of punctuation, the terminal full stop.

2. **Identity is strict by design, and that has a consequence.** Any difference in the 17 identity-bearing fields makes two same-ID records a collision. Both are quarantined. Re-delivery of the same content is idempotent, but a distinct source, provider, origin, scope, modality, window, authority class, or integrity status is never silently merged.

3. **`observed_at` is identity-bearing, which may be wrong.** A genuine re-observation of the same claim under the same evidence ID, at a later time, would be quarantined. No fixture exercises this, because every fixture uses `observed_at = 1`. This is the strict reading of refinement 3. If re-observation should be idempotent, `observed_at` must be excluded from the identity key. That is a one-line change plus a new fixture. **Owner decision needed.**

4. **The admitted copy is the least raw span.** A replay group admits one representative. Choosing the least raw span keeps the choice order-free. It is deterministic, not a claim that the least raw span is "correct". Every distinct raw digest stays in the audit.

5. **Transitions are explicit and single-level.** A record cannot carry a non-Active lifecycle (`implicit_lifecycle_change`). Two different supersessions of one target are both rejected (`ambiguous_transition`). A target that is also another transition's `by` is rejected (`unsupported_chain`), conservatively. Multi-level supersession is not expanded; it remains a future investigation.

6. **Authority revocation is modelled.** A `revoke_authority` transition calls the engine's own `RevokeAuthority`. The disposition is `BLOCKED_AUTHORITY`, and the evidence stays as it was. An evidence-authority-class change on the same ID is a collision, not a transition.

7. **Compatibility break (intentional).** v02's inline `supersedes` field is not part of v03. A v02-style `supersedes` key is now rejected at parse time (`deny_unknown_fields`). Before this change the checker silently dropped such keys, which would have lost a supersession without any error. v02 supersessions must be re-expressed as transition events.

8. **The decision arm is the unchanged engine on admitted records only.** The v02 engine-as-is comparison arm is dropped here. It was a scorecard of v01 semantics, and v03 does not depend on it.

## Open questions for the owner

1. Should `observed_at` be identity-bearing? (Finding 3.)
2. Should a collision that is quarantined also raise an escalation distinct from a rejection? Currently it is only a quarantine with a diagnostic.
3. Confirm the representative rule (least raw span), or name another content-determined rule.
4. Confirm that single-level supersession is acceptable for this ticket.

## Limitations

- The refinements are as relayed in the owner's `OWNER:GO` note. I did not verify them against a separate owner record.
- The checker passes its own fixtures by construction. Those fixtures were written from the contract before the run, but the contract and the checker share one author. What the result shows is internal consistency and invariance under the transforms. It does not show that the rules are right.
- Fixtures are small and synthetic, one evaluation time each. No real corpus, no Frizz or Neon data, no sealed or protected evaluation data. Nothing trained.
- RE-v03 does not handle abbreviations (`e.g.` renders as `e.g`), and it accepts a space before the terminal full stop as rendering-only (declared in the vectors).
- The engine was not changed. The engine-as-is arm was removed from v03, so there is no v03 scorecard of unchanged-engine behaviour.
