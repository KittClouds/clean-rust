# PH-03 · Native Consumer Guide

**Crate:** `pharos-lexicon` (experiment workspace at `experiments/pharos-ph03-three-eyes-v01/workspace`)  
**Executable Reference Example:** [ph03_three_eyes_demo.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph03-three-eyes-v01/workspace/crates/pharos-lexicon/examples/ph03_three_eyes_demo.rs) (`cargo run --offline -p pharos-lexicon --example ph03_three_eyes_demo`)

## 1. Choosing a Lexical Profile

- Keep `LexicalProfile::v2()` when bit-for-bit PH-02 `AlexV1` normalization and the 4-token cap are required.
- Use `LexicalProfile::v3()` to enable generalized multi-token admission (`>4` tokens up to `256` bytes), Unicode-preserving normalization (`NormalizationPolicy::UnicodeV3`), and `GeneralizedStore` generation reuse:

```rust
let mut lex = PharosLexicon::new(LexicalProfile::v3())?;
lex.register(&auth)?;
let g1 = lex.build_generation()?;
```

Exact-only recognition (`lex.acquire(text, &scope, &binding, AcquisitionBudget::FROZEN)`) performs **zero** structural tokenization and **zero** approximate indexing.

## 2. Registering Structural Rules (Eye II · `dragonfly-nfa`)

Define tokens in a `StructuralVocabulary` and register `StructuralRuleSpec` patterns with capture slots (`Pattern::capture(...)`):

```rust
let mut vocab = StructuralVocabulary::new();
let t_said = vocab.define("said", 0);
lex.set_structural_rules(
    Arc::new(vocab),
    vec![StructuralRuleSpec {
        id: 1,
        version: 1,
        name: "attribution_cue".into(),
        domain: "narrative".into(),
        pattern: Pattern::seq(vec![Pattern::capture(0, Pattern::any()), Pattern::literal(t_said)]),
        approx_capture_slots: vec![0],
    }],
    CompileLimits::default(),
)?;
```

Prepare the source once with `lex.prepare_source(text, SourceBinding::Unbound, AcquisitionBudget::FROZEN)?` and pass it to `lex.acquire_structural(&prep, &SourceBinding::Unbound, &ScanLimits::default())?`.

## 3. Running Approximate Lookup (Eye III · `dragonfly-lev` / `dragonfly-lev-chrysalis`)

Invoke `lex.acquire_approximate(&ApproximateQuerySpec { ... }, ApproximatePopulation::AdmittedSurfaces)?` specifying `Policy::Osa` or `Policy::Levenshtein`, `Radius::ONE` / `Radius::TWO`, and `ApproxLimits::ENVELOPE`. The underlying `ApproximateIndex` compiles lazily via `OnceLock` on first use. Tied candidates are returned together without silent winner synthesis.

## 4. Selective Three-Eye Cooperation (`AcquisitionMode::Composed`)

Combine exact, structural anchor skipping, and unmatched-capture approximate recruitment in one call:

```rust
let coop = lex.acquire_with_mode(
    &prep,
    &ScopeKey::default(),
    &SourceBinding::Unbound,
    AcquisitionMode::Composed(CooperationPolicy {
        enable_exact: true,
        enable_structural: true,
        enable_approximate: true,
        exact_to_structural: ExactToStructuralPolicy::MandatoryAnchorProofOrFallback,
        structural_to_approx: StructuralToApproxPolicy::UnmatchedCaptures {
            policy: Policy::Osa,
            radius: Radius::ONE,
            limits: ApproxLimits::ENVELOPE,
        },
        record_receipt: true,
        ..CooperationPolicy::default()
    }),
)?;
```

Inspect `coop.receipt` (`MechanismDecision`) to audit why any eye executed or was skipped, `coop.currentness` (`Currentness::Current` vs `Historical`) when querying an older snapshot `lex.acquire_in_with_mode(&g1, ...)`, and `coop.is_complete()` (or `IncompleteReason`) before asserting negative evidence.

## 5. Error, Quarantine & Access Semantics

- Authority sync failures leave prior published generations intact and place the authority into `Quarantine`; recover explicitly via `lex.resynchronise(&auth)`.
- Metadata-only / governance mutations keep `g2.automaton_reused() == true` in both `v2` and `v3`.
- Custom `AccessPolicy` implementations filter or redact source/identity fields on `ThreeEyesResult` without bypassing store immutability.
