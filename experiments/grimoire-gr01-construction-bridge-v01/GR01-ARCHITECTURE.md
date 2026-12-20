# GR-01 · Architecture (A0, V01)

- **Authorization:** `OWNER_GO__GRIMOIRE__GR01__CONSTRUCTION_BRIDGE`
- **Campaign:** `grimoire-gr01-construction-bridge-v01`
- **Status:** A0 design. No GR-01 code exists and nothing has been executed.
- **Companion contracts:** `GR01-CONSTRUCTION-CALCULUS.md`, `GR01-RECOGNITION-ENVELOPE-CONTRACT.md`, `GR01-EXPERIMENTAL-CONTRACT.md`.

## 1. Entry boundary

A1 and later require the GR-00 engineering qualification and source freeze. As of 2026-12-08 they are not met.

| Entry record required by the directive (section 4) | State |
|---|---|
| Qualified GR-00 source identity | Pending. Disposition is `GR00_SISA_K0_HOLD`. |
| SISA-K0 instruction inventory | Known: sixteen instructions (section 3). Pinned at qualification. |
| Native consumer interface | Known: section 4. Pinned at qualification. |
| Canonical encoding version | Known in source (`grimoire.canonical.v3` grammar; identity tags v2 and v3). Pinned at qualification. |
| Semantic and instance identity contracts | Known. Pinned at qualification. |
| Evidence and authority boundaries | Known: section 5. |
| Resource limits | Known: section 6. |
| Qualification disposition | `GR00_SISA_K0_HOLD`. |

Open GR-00 item: the corrected ChatGPT reference (R2) is not on disk. The three-way comparison with R2 has not run.

## 2. Pipeline and observable boundaries

```text
recognition envelope        (input; supplied, synthetic)
  -> occurrence lattice     (alignment: spans over token positions)
  -> construction snapshot  (immutable registry generation)
  -> chart matching         (matches, captures, guard outcomes)
  -> semantic templates     (GR-01 AST; scope is structural)
  -> renderer               (GR-01 AST -> K0 surface text)
  -> K0 validation          (validate_closed / validate_find)
  -> candidate set + outcome + derivations
```

Each arrow's output is serialisable, so a failure can be assigned to one stage.

## 3. What K0 provides

Sixteen instructions: `REF VAR VALUE TYPE REL EQUAL TRUE FALSE NOT AND OR EXISTS FOR_ALL ASSERT ASK FIND`.

Properties of K0 that constrain GR-01, read from the current source:

1. **Input is text.** `validate_closed` and `validate_find` take S-expression strings. There is no public AST constructor. GR-01 therefore builds its own typed AST and renders it with one renderer. Templates never concatenate strings, and no source text enters the rendering: only validated identifiers and literals do.
2. **`EQUAL` is identifier identity.** Two different entity identifiers evaluate to `REFUTED`. K0 has no alias or co-reference mechanism. See section 7, decision D1.
3. **There is no implication.** `implies` and `if` are reserved heads. Restricted quantification ("every courier who owns a box ...") is `UNSUPPORTED_SEMANTIC_TARGET`. GR-01 does not rewrite it as `OR(NOT ..)`.
4. **Quantifiers and `FIND` range over declared domains**, per context. A noun needs an explicit domain mapping.
5. **`FIND` is top-level only.** A query cannot be nested inside a proposition.
6. **The canonical form flattens, sorts and deduplicates `AND` and `OR`.** Negation and quantifier order are not normalised. Program agreement is measured on the canonical form, so operand order is not a distinguishable property and is not claimed.

## 4. Consumed interface

| Use | API |
|---|---|
| Registry snapshot | `Registry::snapshot(generation)` |
| Validate a proposition | `validate::validate_closed(src, snapshot, context)` |
| Validate a query | `validate::validate_find(src, snapshot, context)` |
| Prepare an assertion proposal | `Store::prepare_assertion` (pure; does not record) |
| Evaluate (conformance harness only) | `eval::ask`, `eval::find` |

## 5. Authority boundary

The transducer takes `&Snapshot` and never takes `&mut Registry` or `&mut Store`. It emits assertion **proposals** and does not call `record_assertion` or `admit`.

`TrustedHarness::acquire` is a public function, so K0 cannot stop a dependent crate from admitting evidence. GR-01 enforces the boundary in two ways:

- the transducer's public signature has no mutable store;
- a source check fails the build gate if `TrustedHarness`, `admit(` or `record_assertion` appears outside the conformance harness.

## 6. Limits

K0 limits apply to every emitted program: 4096 AST nodes, list depth 128, arity 32, identifier 64 bytes, string literal 256 bytes, binder depth 32, domain 4096, canonical 65536 bytes, 1,000,000 evaluation steps. GR-01 search limits are in the calculus, section 8.

## 7. Design decisions taken at A0

These are mine, open to the owner's correction before terminal freeze.

| ID | Decision | Reason |
|---|---|---|
| D1 | The identity family emits `EQUAL` over whatever entity identifiers the envelope's reference candidates name. GR-01 never merges identifiers. "Alice and Agent7 refer to the same registered identity" is `SUPPORTED` only if both surfaces carry the same registered identifier; otherwise K0 returns `REFUTED`, which states that the identifiers differ and nothing about the world. | K0 property 2. |
| D2 | Add one construction-level category, `Property` (a proposition with one open subject position). It is never emitted to K0. | Negation, coordination and quantified subjects can then compose with one verb phrase without whole-sentence templates. |
| D3 | Binders are held as structural indices in the GR-01 AST and named only by the renderer (`$v0`, `$v1`, ...). | Substitution cannot capture. |
| D4 | The query word's domain comes from the interpretation environment, not from the pattern. A missing domain is `UNRESOLVED_REFERENCE`. | "Who" has no domain of its own. |
| D5 | Distinct programs means distinct pairs of (computational act, canonical form). | `ASK` and `ASSERT` of one proposition stay distinct. |
| D6 | One crate, `grimoire-construction`, with modules `envelope`, `registry`, `matcher`, `template`, `transduce`; harness and baselines in `tests/` and `examples/`. Dependencies: `grimoire-k0`, `serde`, `serde_json`. | The directive permits one compact crate. |

## 8. Not in scope

Everything in sections 4 and 20 of the directive. In particular: no K0 change, no new instruction, no learning, no Pharos, Reality or Zipper interface.
