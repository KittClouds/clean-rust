# QPS residual opportunity map

`qps_residual_map` is an offline diagnostic, not a recall mode. It uses the
actual bounded QPS search and the full-pool evidence API on a supplied,
already scope-filtered snapshot. It does not open a workspace, run a model,
contact a service, or change any source or production state. It writes the
receipt to standard output only. The two JSON files here are fictional
contract fixtures; `kind: fixture` always yields `INSUFFICIENT_EVIDENCE`.

From the native workspace:

```powershell
cargo test --offline --locked -j 1 -p phoenix-memory-lock --bin qps_residual_map
cargo run --offline --locked -j 1 -p phoenix-memory-lock --bin qps_residual_map -- `
  apps/phoenix-memory-lock/fixtures/qps-residual-map/workload.json `
  apps/phoenix-memory-lock/fixtures/qps-residual-map/witnesses.json
```

## Authorized workload

Prepare the two inputs separately and freeze them before any comparison.

- The workload contains an immutable export of versioned chunks and/or turns
  from one permitted scope, plus fresh query texts and preregistered family
  IDs. Related query variants share a family. The tool does not verify that
  asserted family independence or the declared authorization is real.
  `kind: authorized` requires a nonempty `authorization_ref`; it is a custody
  reference, not an access grant. Use only approved, non-protected snapshots.
- Start with item and byte limits matching the intended interaction (source
  defaults are 24 and 32,768). Declare a primary depth and depths for diagnosis,
  e.g. 24/32/160. All calls are bounded under the same 256 internal cap; no
  exhaustive retrieval or production-depth change is implied. IDs must be stable
  across runs; for exact tie parity with a coordinator export, preserve its
  corpus insertion ordinals as the passage IDs. Include 24 to mirror default
  workspace recall, but use a primary depth greater than the item budget when
  testing selection: if the menu is no larger than the budget, order can change
  what survives byte packing but cannot change the nominal selected set.
- Runtime facts are only what the target path actually has before ranking.
  Optional development facts fill missing entity and valid-time fields in the
  diagnostic arm only. They must not use witness annotations. An absent interval
  means unknown; an interval with an open end means explicitly open-ended.
  Never substitute source or ingest time for valid time. Capture request hints
  independently of witness adjudication. `as_of_ms` is allowed for a single
  state, never applied to the old half of a transition. Supply
  `temporal_provenance` with the immutable observation/decision/annotation
  reference and available source, assertion, observation, and occurrence clocks.
  These fields are carried through for audit, not used as fallback validity.
- Witnesses from independently established judgments share the snapshot ID and
  carry an adjudication reference. Record **every acceptable minimal set** of
  source-bound passages, preserving exact half-open UTF-8 byte ranges in the
  original source version. Mark a span if it also requires that passage's
  metadata attachment. Use `explicit_negative` only when an actual negative
  statement supports the answer; use `insufficient` with no sets when the
  permitted snapshot contains no sufficient evidence. An unresolved conflict
  can be supported *as a conflict* and must include its conflicting witnesses.
- `attachment_bytes` is the byte charge for the passage's indivisible attachment
  in this export, including needed temporal/provenance evidence. Derive it from
  the intended export representation and record that method with the snapshot.
  Explicitly judged `semantic_foils` may identify a wrong subject, relation or
  state. An unjudged candidate is not a foil.
- Receipts omit raw query and passage text, but retain IDs, source/version and
  session locators, timed metadata, offsets, and input BLAKE3 hashes. Treat
  receipts with workspace identities as private. Hashes bind the two input
  files; they do not prove external provenance or authorization.

## Interpretation

The v2 receipt preserves per-query admission failures. A first-depth
`QueryTooLarge` or `EmptyQuery` from bounded QPS produces a case with
`admission.status: query_rejected`, a typed reason, the unchanged adjudicated
outcome, and no retrieval-depth rows. Other query errors and evidence-prefix
divergence still abort. The query-group limit is unchanged; the receipt reports
it alongside the separate candidate cap and menu depths.

At each depth, `queries` and `answerable` are the full frozen denominators;
`admitted_queries` and `admitted_answerable` are the corresponding denominators
after admission. Rejected queries produce no candidates, delivery, or offers.
Do not add them to `discovery`, `selection`, or `packing`. Report rates against
the full cohort and the admitted subset separately, with undefined rates when
the relevant denominator is zero. A decision requires the existing family
floors on the admitted subset; `CHEAP_METHOD_SUFFICIENT` also requires zero
query rejections, so the cheap lane cannot earn a clean result by skipping cases.

The oracle first checks set availability in the full internal pool, then in the
actual returned menu. The evidence API's ordering/score prefix must match the
bounded API bit for bit on every query/depth. The three primary arms reorder
the same returned menu: QPS order, within-menu BM25F (`lexical_score`), and BM25F
with deterministic entity/source/session/valid-time compatibility. This is not
independent lexical candidate generation. Rules prefer a known match over
unknown over a known mismatch, with BM25F as the stable tiebreaker. The optional
metadata lane measures whether bringing otherwise unavailable metadata into
the comparison could fix a case without neural inference.

The shared packer is an explicitly **offline proxy**, not a coordinator latency
or exact payload-parity test. It records the intended item-limited prefix,
fills whole-text items in score order, then fills indivisible attachments.
The ideal ceiling calculates the cheapest *available* acceptable set at the
same item budget, charging each required text and attachment once. It never
chooses production context or changes ranking. Classifications distinguish:

- `discovery`: no complete witness set in the returned menu. The internal-pool
  flag shows whether more of the same bounded pool could have exposed it.
- `context_cannot_fit`: the set is available but no alternative fits the
  item/byte budget under the declared representation.
- `selection`: available and feasible, but neither the nominal prefix nor
  packed text contains a complete set of witness passages.
- `packing`: the text selection contains (or would contain before truncation)
  the witnesses, but the final packet drops text or needed attachments.
- `complete` / `insufficient_in_snapshot`: delivered evidence and independently
  judged absence are separate outcomes.

The diagnostic sufficiency policy offers only a single-state packet with a
packed attachment matching requested entity and as-of time plus any requested
source/session. It never offers a transition/conflict by default. Reports give
the number of offers and false offers; zero offers is not evidence of reliable
abstention or a safe operational threshold.

The decision is an engineering screen, not a statistical or release gate.
At the declared primary depth, require at least 20 distinct family IDs including
10 witnessed families. Count distinct affected families separately for each
category (a family can appear in more than one). `DISCOVERY_FIRST`,
`PACKING_FIRST`, or `ULTRABERT_SHADOW_PROTOTYPE` needs at least five affected
families and strict dominance over the other two counts. A shortlist residual
must fail selection after *all* runtime controls, must not be fixed by
development-only metadata, and must retain both a feasible witness set and a
selected, explicitly judged foil in the capped interleaved shortlist. “Affordable”
here means limited candidate count and packet fit, **not** measured inference
latency. `CHEAP_METHOD_SUFFICIENT` requires complete delivery on every witnessed
question, no observed false offers, and at least five insufficient families;
report offer coverage even there. Everything else is `INSUFFICIENT_EVIDENCE`.
These rules only prioritize follow-up work. They neither authorize it nor
establish workspace transfer.
