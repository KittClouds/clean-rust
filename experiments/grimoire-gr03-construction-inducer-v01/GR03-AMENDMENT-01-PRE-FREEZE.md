# GR-03 · Pre-Freeze Amendment 01

- **Scope:** Reconciles the recovered `grimoire-induction` `0.2.0` implementation against the A0 design contracts (`GR03-*.md`) and `GR03-OWNER-DECISION-RECORD-2026-12-08.md` prior to source freeze.
- **Authority note:** Documents engineering seams and exact implementation choices required to interface cleanly with frozen GR-00 (`grimoire-k0`) and frozen GR-01 (`grimoire-construction`) without modifying either dependency or weakening any acceptance criterion.

## A1. Predicate Carrier & Overlay Mechanism (`grammar.rs`)

- **A0 departure:** `GR03-ARCHITECTURE.md` §3 anticipated emitting `Rel(pred@v, ...)` directly inside a GR-01 template without modifying GR-01. In the frozen GR-01 schema (`grimoire-construction`), `PropT::Rel { pred, .. }` takes a capture slot name (`Category::Predicate`) rather than a literal predicate key string.
- **Decision:** Keep frozen GR-01 unmodified. A lowered candidate (`grammar::Lowered`) pairs a schema-valid GR-01 `Construction` with one `Carrier` per distinct predicate in the candidate's `Tmpl`. Each carrier selects a lexical anchor from the induced pattern (preferring words outside the base bank, then by position) and replaces it in the GR-01 pattern with `Item::Slot { category: Category::Predicate, form: Some(tag) }` where `tag = format!("{id}.R{k}")` is unique to that construction.
- **Overlay rule:** `grammar::overlay(env, carriers)` appends a `predicate` occurrence over each matching lexical occurrence while leaving all existing occurrences intact.
- **Hypothesis integrity:** Carrier tags carry only the candidate's own deterministic digest and enumerated predicate; neither oracle state nor gold labels ever enter lowering or overlay.
- **Representability consequence:** Because each distinct predicate requires a carrier anchor word, `representable` candidates additionally require `predicates.len() <= lex_count` (`carrier_shortfall` prune in both `learner.rs` and `checker.rs`).

## A2. Base Bank Filtering vs Coexistence Diagnostic (`grammar.rs`)

- **A0 departure:** `GR03-CONSTRUCTION-PUBLICATION-CONTRACT.md` describes adding the induced construction onto the existing GR-01 construction set.
- **Decision:** Because GR-01's predicate-slot constructions (`vp.active`, `vp.passive`, `s.passive.inverse`, `s.wide-exists`) accept unspecified or generic predicate slots that would fire independently on overlaid predicate occurrences, `grammar::base_bank()` retains all frozen GR-01 constructions without `Category::Predicate` slots (`np.*`, `s.clause`, `vp.neg`, `subj.coord`, `vp.coord`, `s.and`, `s.or`, `act.*`, etc.). `grammar::full_bank()` retains the full frozen GR-01 registry separately for the coexistence diagnostic.
- **Preservation:** Frozen `GR01-CONSTRUCTION-REGISTRY.json` and `grimoire-construction` code remain untouched.

## A3. Repeated-Variable Candidates (`Unregistrable`) (`learner.rs`, `grammar.rs`)

- **A0 reconciliation:** `GR03-INDUCTION-CALCULUS.md` §2 step 4 keeps repeated-variable readings (e.g. `X lex X`), while GR-01 requires distinct capture names per binding (`variables == (2, 2)` via `grammar::representable`).
- **Decision:** Rather than discarding repeated-variable generalizations during anti-unification (which would allow `F13`-style reflexive demonstrations to falsely identify a split `[0, lex, 1]` pattern), `learner::prepare` marks them `Prepared::Unregistrable` and `learner::read` checks them directly via `surface::readings_of`, `grammar::program`, and `validate_closed` (read-only K0, no oracle access). Both `learner.rs` and `checker.rs` classify a trial where all surviving candidates are unrepresentable as `UNSUPPORTED_TARGET`.

## A4. Underspecified `form` on Induced `Property` (`grammar.rs`)

- **Decision:** Lowered `Construction::form` is `None`. Under frozen GR-01 Amendment 01 (`transduce.rs`), an unspecified form matches any sub-constituent form requirement (`"base"` in `vp.neg` / `act.ask.yn`, `"finite"` in `s.clause` / `act.find.who`), allowing a single induced `Property` to compose across active clauses, negation, coordination, and questions without inventing morphology rules.

## A5. `Property` Object Scope (`grammar.rs`)

- **Decision:** Lowered `Interface::Property` templates bind the open subject variable `"s"` on the outside and unpack the captured `"o"` `Subject` via `PropT::Give { subject: "o", var: "k", body }` inside `"s"`. Quantified objects (`a Key`) therefore take scope over the induced relation consistently with the gold transfer cases.

## A6. Program-Side Atom Lifting Under Structural Supervision (`learner.rs`)

- **A0 reconciliation:** `GR03-INDUCTION-CALCULUS.md` §2 step 5 specifies joint anti-unification of surface and structural program.
- **Decision:** `program_shapes` and `lifted_atoms` extract the observed connectives and variable-lifted atoms from the demonstrations' `Payload::Structural` programs when `!config.exhaustive`. Setting `Config { exhaustive: true, .. }` bypasses atom lifting and enumerates the full predicate/template grammar as the reference comparison. All surviving candidates remain subject to full restriction over every usable observation.

## A7. Predicate-Space Sizing & Family Split (`oracle.rs`)

- **Implementation detail:** The generator assigns a single-predicate `in_space` (`m = 1`, the target predicate) to the `"binding"` and `"pattern"` strata to isolate binding/segmentation behavior, and supplies the full 16-predicate space (`P00@1..P15@1`) to `"joint"`, `"spurious"`, `"underdetermined"`, `"out-of-space"`, and `"resource"`.
- **Family split:** Seven development families (`F01`, `F02`, `F03`, `F04`, `F06`, `F10`, `F13`) and seven held-out terminal-only families (`F05`, `F07`, `F08`, `F09`, `F11`, `F12`, `F14`) satisfy the experimental contract requirement of ≥4 families absent from development (`F09` non-verb-initial blocked in P0; `F14` ternary blocked in all conditions).

## A8. Runner & Verification Scope (`runner.rs`)

- **Exhaustive reference check:** Outcome parity (`ind.outcome == ex.outcome`) is verified on all `112` `GR03-S` trials; exact survivor-set equality (`ind.survivors == ex.survivors`) is verified on all complete/tractable `GR03-S` trials (`flags.all()`), excluding incomplete limit hits (`resource/choices`, where `MAX_CHOICES = 64` stops surface enumeration early while exhaustive 16-predicate enumeration retains unresolved `interference` across all 16 predicates).
- **Condition replays:** `P1` replays all `64` `joint` trials; `P2` replays a `16`-trial subset sampled uniformly without replacement using a fresh `p2_seed` drawn after the freeze, reporting direct-only and composed-separated outcomes independently.
- **Preserved boundaries:** No modifications to GR-00 (`grimoire-k0`), GR-01 (`grimoire-construction`), or GR-02 (`grimoire-gr02-correspondence-learner-v01`). No relaxation of any conformance or experimental criterion in `GR03-EXPERIMENTAL-CONTRACT.md` §4.
