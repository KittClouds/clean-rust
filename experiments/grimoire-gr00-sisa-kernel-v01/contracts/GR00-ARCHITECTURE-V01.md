# GR-00 SISA-K0 · Architecture (v01)

Owner GO: `OWNER_GO__GRIMOIRE__GR00__SISA_K0`. Campaign: `grimoire-gr00-sisa-kernel-v01`.
Status of this document: A0 contract, written before the kernel code it governs.

## 1. Scope

An isolated engineering kernel for a semantic instruction set (SISA-K0). In this pass it runs
on a generated development population only. A sealed terminal population and benchmarks are
not part of this pass (see the conformance contract).

## 2. Isolation

- Rust: standard library and `sha2` 0.10 only. No other crate, no path dependency.
- `#![forbid(unsafe_code)]` in `grimoire-kernel`.
- No runtime or build dependency on Phoenix, Pharos, Dragonfly, Reality, Zipper, BABEL,
  Alpine Ettin, Frozen Fabrique, JEV or Fly. Those projects may be read as design references
  only. Nothing in this folder imports them.
- Reference oracle: Python 3 standard library only.
- Out of scope by rule: GPU, pretrained model contact, neural components, natural-language parsing.

## 3. Layers

| # | Module | Role |
|---|---|---|
| 1 | `algebra` | Four-valued evidence `(pos, neg)`: NOT, AND, OR. |
| 2 | `atom` | Terms, signatures, typed atoms `APPLY(Signature, Bindings)`, registry with generation counter. |
| 3 | `formula` | S-expression surface syntax, parser, canonical printer. |
| 4 | `ledger` | Append-only assertion history. Admitted evidence is a derived view over it. |
| 5 | `model` | Registry, ledger and finite domains with a completeness flag. |
| 6 | `eval` | Evaluation, quantifiers over finite domains, ASK. |
| 7 | `canon` | SHA-256 formula digest. |
| 8 | `fixture` | Line-oriented fixture runner used by the differential harness. |

## 4. Semantic atom decision (recorded prospectively)

**Decision: `Atom = APPLY(Signature, Bindings)`.**

- `Signature` is a registered predicate name with a fixed arity. Registration happens in the
  `Registry`, which carries a generation counter that increases when a new predicate is added.
- `Bindings` is an ordered tuple of terms whose length equals the arity.
- `Term` is either `Entity(identifier)` or `Variable($identifier)`. K0 has no literal value
  sort; values are entities.
- Atoms are built only through the registry, so unknown names and arity errors appear before
  evaluation starts.

Alternatives rejected:

- Free strings for atoms: no typing, no arity check, and no unambiguous canonical form.
- Untyped relational tuples: they cannot register concepts or roles with a declared arity.
- N-ary AND and OR: kept binary. This avoids conventions for empty operators.

Consequence: `TYPE` and `VALUE` need a sort layer that K0 does not contain. They are deferred
(see the instruction registry).

## 5. Evaluation pipeline

1. Parse: `SYNTAX`, then `BAD_IDENTIFIER`, then `UNKNOWN_PREDICATE`, then `ARITY_MISMATCH`.
2. Evaluate under a context namespace: ledger lookup, connectives, quantifiers.
3. Canonicalise the parsed formula and digest it.

Evaluation-time errors (`UNKNOWN_DOMAIN`, `UNBOUND_VARIABLE`) occur only when the offending
subformula is actually evaluated. See the math contract.

## 6. Deferred from K0 pass 1

`FIND`, `TYPE`, `VALUE`, `SourceIdentity` and `InstanceIdentity` digests. Each is named in the
architecture and recorded as deferred in the instruction registry and the conformance contract.
