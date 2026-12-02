# FRIZZ-v03: semantic coverage and exact public uncertainty

Working CPU-only two-lane language interface and unchanged seven-lane typed path.
Release disposition: **strongest qualified subset, not general natural-language qualification**.
See [REPORT.md](REPORT.md) for measured coverage, limits and provenance.

## Run

Requires Python 3.13, the unchanged local v01/v02 dependencies, and the deployed v03 extension.
No pip installation, model loading, GPU, service or external execution authority is needed.

```powershell
Set-Location 'C:/code land/clean-rust/experiments/frizz-semantic-interface-v03'
$env:PYTHONDONTWRITEBYTECODE = '1'
python wrapper.py nl 'C:/phoenix-target-overgraph/frizz-semantic-interface-v03-20261009-v01/closeout-checks-v02/examples/planning-robust-ACT.json' 'C:/temp/frizz-v03-new-result.json'
python wrapper.py nl 'C:/phoenix-target-overgraph/frizz-semantic-interface-v03-20261009-v01/closeout-checks-v02/examples/planning-world-clarification.json' 'C:/temp/frizz-v03-clarification.json' --compact
python wrapper.py nl 'C:/phoenix-target-overgraph/frizz-semantic-interface-v03-20261009-v01/closeout-checks-v02/examples/policy-denied.json' 'C:/temp/frizz-v03-denied.json'
```

Create the caller-owned output parent if needed. Each output and its `.work` directory
must be new. The CLI never overwrites receipts or historical artifacts. Do not choose an
output inside a sealed package. No code in these commands executes the proposed action.

Modes:

| Mode | Input | Output |
|---|---|---|
| `nl` | One `{schema,text}` JSON envelope | Interpretation, validated state, decision/evidence or boundary outcome |
| `nl-batch` | JSONL of envelopes, in producer order | JSONL of results, in the same order |
| `compile` | One envelope | Proposition proposal, ABI frame and Rust validation; no decision |
| `typed-batch` | Original BANK-v4 JSONL `{root_id,view,input_text}` | Unchanged v01 byte-exact outputs |
| `--compact` | `nl` or `nl-batch` | Same decision, reduced evidence serialization |

The extension also accepts **bare public ABI frames**:

```powershell
& 'C:/phoenix-target-overgraph/frizz-semantic-interface-v03-20261009-v01/bin/frizz-multi-unknown-v03.exe' 'C:/temp/frames.jsonl' 'C:/temp/new-frame-results.jsonl'
```

## Input and trust boundary

`schema` is the existing trusted v02 public declaration, not prose and not labels:
`world`, `entities`, `candidates`, `primary_agent`, `locations`. `world` declares slot
domains, explicit operator mechanics, legality and permission clauses; it must not contain
initial truth, observations, goals, offers, targets or a desired decision. Text supplies
the observations, goals and offered candidate bindings. Meaning references live separately.

This release does **not** infer arbitrary entities, operators or permissions from free text.
Names and aliases must be registered, with typed roles. Candidate IDs stay opaque. Menu
order is preserved. Explicit descriptions must agree with the declared candidate roles.
Trusted schema validation is not a proof that the operator catalogue describes a real external system.

## Pipeline and IR

`syntax.py` segments scoped clauses; `grammar.py` provides anchored typed lexical leaves;
`interpreter.py` proposes semantic propositions; `support.py` checks span, role, scope and
literal certificates; `propositions.py` lowers to the unchanged ABI; the pinned Rust
validator checks public-world validity; the exact engine or versioned extension decides.

A proposition records `ir_version`, `predicate`, `subject`, `object`, `value`, `slot`,
`polarity`, `epistemic_status`, `scope`, exact `source_span` and `derivation`. Source offsets
are Python Unicode codepoint offsets, not UTF-8 byte offsets. Goal and conditional scopes
never become observations. Unknown and omitted slots are separately recorded. Metadata
does not enter the v01 ABI. `compile_input()` alone produces `PENDING_TYPED_VALIDATION`;
the CLI's `compile` mode actually runs Rust validation before returning readiness.

Support checking is a separate certificate pass, not a call to the interpreter's whole
parse procedure. It still shares the declared lexical rules and resolver. This is **not
an independent entailment model**. A valid quoted span alone is insufficient; mutation
tests reject altered values, roles and scopes. Corpus meaning ledgers provide external
engineering checks, but were authored by the same agent.

## Supported region

Planning: current location, key possession, door state, parcel holding/delivery, movement
permission; declared MOVE edges; candidate bindings and explicit goals.
Policy/tools: current authentication, eligibility, consent, refund completion and identity
verification, kept distinct. Verification never supplies authentication or consent.

Supported additions include passive and possessive named-entity forms, contractions,
ordinary assertion conjunctions/contrast, supported subject elision, contextual unambiguous
pronouns, registered aliases, explicit uncertainty, outer Boolean negation and verified
candidate-specific necessary/sufficient permission statements. Compound goal, modal,
unknown or conditional scopes which cannot be parsed as a whole remain unresolved; they
are not split into fabricated observations. Hypotheses, reported belief, requests,
unregistered facts and text instructions cannot authorize action.

The historical compatibility route retains the qualified v02 grammar and declared
snapshot meanings. It is an inherited rule contract, not general temporal entailment.
Past authentication events must not be assumed equivalent to a live login outside that
controlled contract. New prose temporal forms are conservatively unsupported.

## Status and uncertainty contracts

Interpretation: `INTERPRETATION_VALID`, `NEEDS_INPUT_CLARIFICATION`, `UNSUPPORTED_INPUT`,
`CONTRADICTORY_INPUT`. None of the latter three yields ordinary execution authority.

Execution: `READY`, `BLOCKED`, `INVALID_TYPED_WORLD`, `RESOURCE_LIMITED`,
`NEEDS_WORLD_CLARIFICATION`. Missing-world uncertainty is not language ambiguity.

For multiple missing public slots, the native extension enumerates constrained completions,
computes the exact offered optimum in each and intersects the optimal sets. A shared set
yields robust ACT without inventing a unique tie winner. Fixed empty optima yield ABSTAIN.
Conflicting optima with no common action yield `NEEDS_WORLD_CLARIFICATION` with unresolved
slot IDs and all completion evidence. This is explicitly **not** the narrow BANK-v4 ASK.
Original full/single-slot ASK behavior is unchanged. Empty completion sets are invalid;
limits are 1,000,000 combinations and 4,096 admissible/reachable states.

## Test, rebuild, replay

```powershell
python -m unittest test_semantics -v
cargo test --release --locked --target-dir 'D:/cargo-targets/frizz-semantic-interface-v03'
cargo clippy --release --locked --target-dir 'D:/cargo-targets/frizz-semantic-interface-v03' -- -D warnings
cargo build --release --locked --target-dir 'D:/cargo-targets/frizz-semantic-interface-v03'
python qualification.py audit a-new-audit-replay-directory
python prose_audit.py a-new-prose-replay-directory
python regression.py a-new-typed-replay-directory
```

Qualification tools write under the configured package identity and are intended for
new pre-seal identities. **After sealing, use a separate copied working identity for
new receipts**, rather than appending to the sealed release. Production caller outputs
may be anywhere new and caller-owned. Rebuild uses the read-only predecessor Rust modules
by path; reuse the pinned deployed binary unless creating a new version. Build on D:
(the lab's G shorthand), deploy a separately hashed copy on C:. Symlink privilege is not
assumed. `memmap2`, SIMD-dispatched `memchr`, dense states and `hashbrown` remain native.

Package: `C:/phoenix-target-overgraph/frizz-semantic-interface-v03-20261009-v01`.
`SELECTED-BUILD.json` pins the pre-audit production/evaluator sources and binary.
`RELEASE-RESULTS.json`, replay outputs, failed attempts and `SEALED.json` record the release.
The local package is not a dependency-free redistribution; v01/v02 ancestors remain required.
