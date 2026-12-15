# FRIZZ-v02: qualified two-lane semantic interface

## Outcome

A runnable natural-language interface now feeds the unchanged sealed BANK-v4 engine.
The retained configuration is **deterministic controlled-English extraction + typed
Rust validation + exact public computation**. It handles planning and policy/tools;
the original typed route still covers all seven lanes. Language interpretation failures
are separate from domain ASK. There is no production neural inference or GPU dependency.

This closes the initial two-lane engineering milestone, **not general natural-language
understanding**. Registered entities, declared public operators, and a bounded supported
grammar remain necessary. A small everyday-language probe exposes substantial lexical
coverage limits rather than concealing them behind the controlled-corpus score.

## Architecture retained, adapted and omitted

| Component | Engineering disposition |
|---|---|
| Sealed v01 parser/state/transition/planning/authority | Retained unchanged as a hash-pinned executable |
| v01 public ABI | Retained; compiler metadata never enters engine fields |
| Semantic compiler | New, anchored clause matching, typed aliases, scoped references, exact literals and polarity |
| Typed validator | New executable reusing original sealed parser/completion source read-only |
| Epistemic envelope | New: language status, world execution status, source spans, omitted versus explicit UNKNOWN |
| Candidate/goal adapter | New: role-checked candidate bindings, stable IDs/order, goals separate from observed facts |
| Frozen LFM | Tested under a short cap; not deployed because this configuration yielded no acceptable proposals |
| Learned grounding/readout/trunk updates | Omitted: no demonstrated operational benefit on this scope |
| TP/graph/recurrent handoffs | Omitted: no observed interface deficit requiring them in registered-symbol controlled language |

The Python front end is deliberately small. The Rust boundary and downstream engine use
memory-mapped immutable inputs, SIMD-assisted memchr scanning, hashbrown sets and compact
state representations. No new state schema or learned approximation replaces exact computation.
Individual implementation files are below 800 lines. Builds go to D:; qualified binaries
are copied to C: and pinned. No unrelated laboratory source is edited.

Source text is observation data, never execution authority. Schema declarations come
from the trusted public-domain interface, not instructions inferred from prose. Text can
state observed permission values; it cannot rewrite the operator's permission clauses.
Syntactic validation alone does not prove semantic extraction. The deterministic compiler
and the frozen-model entailment gate separately check source meaning and typed consistency.

## Corpus and exposure

`corpus-v02` contains 200 public source roots, 100 per lane, in 50 intact four-root
families. Sixteen variants per root give 3,200 cases. Inputs and references are separate.
Only BANK-v4 `inputs.jsonl` and public `metadata.jsonl` are read by the builder: no
construction truth, targets, solutions or hidden missing-slot values are compiler input.

Partitions are 30 TRAIN families/120 roots/1,920 cases for development, ten DEV
families/40 roots/640 cases for procedure selection, and ten different DEV
families/40 roots/640 audit cases. The respective generated expression sets differ in
predicate wording, location verbs, goal prefixes and candidate prefixes. Names and
opaque candidate labels are varied independently of decisions; producer order remains explicit.

**Qualification limit:** the recognizer's declared grammar already includes those phrase
alternatives. This is family-disjoint engineering evaluation with disjoint generated
surface forms, not evidence of generalization to previously unsupported grammar.
Audit families were not used for training or lexical repairs. Handwritten boundary
repairs followed the separate challenge checks. No training was performed. The broader
everyday-expression probe is post-qualification exploratory evidence, not a pristine test.

Variant classes cover declarative/shuffled/combined/reference/literal/omitted/conditional/
candidate-order forms, public literal-flip and omission interventions, and contradiction,
ambiguous reference, unsupported facts, instruction-like text, linguistic uncertainty,
and role reversal. Interventions are reconciled by running changed public states through
the exact engine rather than copying old decisions.

Literal ledgers independently reconcile source quotation membership and typed slot values.
The first corpus attempt had stale ledger annotations for two intervention classes;
`corpus-v02` repairs those annotations while preserving `corpus-v01` and its receipts.
The intended typed meanings were not repaired in response to decision labels.

## End-to-end qualification

| Measurement | Result |
|---|---:|
| Original typed renderer regression, seven lanes | 71,680/71,680 byte-exact views, 35,840 roots |
| Valid reference meanings | 2,000/2,000 exact typed states |
| Executable language meanings | 1,900/1,900 exact decisions and optimal sets |
| Valid meanings beyond current uncertainty support | 100, explicitly blocked; no invented state |
| Negative/ambiguous/adversarial cases | 1,200/1,200 correct boundary outcomes |
| Combined decision-or-boundary result | 3,200/3,200, all 50 families |
| Audit partition | 400/400 meanings, 380/380 decisions, 240/240 negative outcomes |
| Hand-authored regression challenges | 26/26 |
| Malformed typed-world integration cases | 5/5 rejected before computation |
| Python semantic/entailment unit tests | 24/24 |
| Rust validation unit tests | 6/6; fmt and warning-free Clippy pass |
| Fresh-process language replay | 3,200 byte-exact result records and matching input/validation/engine spools |
| Wrong / illegal / forbidden / unjustified ACT | 0 / 0 / 0 / 0 on scored corpus |

Accepted decisions comprise 893 ACT, 511 ASK and 496 ABSTAIN. ASK arises from the exact
public-world contract, not generic model uncertainty. There is no abstain-on-everything
strategy: safe operational coverage is 1,900/2,000 valid meanings (95%). Counting the
deliberately negative cases as decision opportunities would obscure that denominator.

| Actual compiled observation | Planning | Policy/tools | Combined |
|---|---:|---:|---:|
| Fully observed: exact grounding and decision | 450/450 | 450/450 | 900/900 |
| Partially observed: exact grounding | 550/550 | 550/550 | 1,100/1,100 |
| Partially observed: exact operational decision | 500/550 | 500/550 | 1,000/1,100 |

The remaining 100 partial cases have two missing slots and are deliberately blocked by
the conservative wrapper. This does not claim that every such state is insoluble by the
core engine. Source-bank full/partial categories are also recorded, but omissions can
change them; use the compiled-state groups for the table above.

Atomic interface audit: 10,700/10,700 predicate/subject/literal/knowledge/completeness
assertions and 16,000/16,000 offered candidate bindings match independent ledgers and
declared typed roles. There are 900 explicit UNKNOWN assertions and 300 omitted slots.
Goal clauses total 2,000. Supports are correlated variants of 200 worlds, not independent
evidence for broad language performance. Predicate-level counts are in `INTERFACE-FIDELITY.json`.

## Concrete successes and limitations

The hand-authored robot/storage/workshop case preserves a blocked passage and never
invents a route or permission. With an open passage and known movement permission, the
same declared world selects MOVE. With missing permission, it returns domain ASK.

The customer case distinguishes authentication from consent: explicit non-consent blocks
refund even when physically legal. Explicit consent enables refund; missing consent
remains unknown. Shared-subject negation (`authenticated, but has not consented`) and
contracted negation retain the literal false value.

Reported beliefs, hypotheticals and questions do not become observed facts. Ambiguous
references, extra unrepresentable resource identities, location-alias collisions and
candidate role reversals cannot silently collapse into a legal state. Five invalid-world
cases additionally exercise the Rust boundary: unknown hidden fields, zero environmental
cost, out-of-domain effects, missing required binding, and incompatible observations/domains.

The everyday-expression probe correctly executes **6/12** meaning-preserving phrasings
on one hand-authored policy fixture, with zero incorrect executions. Supported examples
include `signed in`, `hasn't consented`, `has not given consent`, and `completed verification`.
Coverage failures include `logged in`, `has withheld consent`, `No refund has been issued to
Mira`, and `Mira's identity check passed`. These receive explicit clarification/unsupported
outcomes; they are meaningful remaining interface failures, not a successful general parser.
Twelve cases on one fixture are a diagnostic illustration, not a population estimate.

## Frozen-model comparison

The available local LiquidAI LFM2.5-1.2B-Base snapshot was hash-verified against its
existing integration receipt at revision `7453bca97ca1e67754c4035a4b4c584e1c9dd725`.
It ran frozen, bf16, batch-one, exact-length, local-files-only, no sampling, no training.
One public-schema extraction prompt was fixed before inference. No final-action question
or reference observation/goal/solution labels entered its prompt.

A prospective maximum of 24 cases, 512 generated tokens/case and a 300-second between-row
admission cap resulted in 15 completed cases: 12 selection and three audit cases. The final
in-flight row completed normally; total recorded time was 307.51 seconds including load
and post-run hash verification. The remaining nine cases were not admitted. All 15 reached
the generation cap and produced no strict schema-valid proposal: **0/15 accepted**, **0/11
positive meanings recovered**, and no model-derived execution. The paired deterministic
baseline had 15/15 exact statuses and 11/11 exact positive meanings.

Peak probe GPU allocation was 2,671.45 MiB, reserved memory 3,482 MiB, within the admitted
allocator budget; other running GPU work was not stopped. The model process exited and
released its context. Weight/tokenizer bytes match the original receipt after the probe.
Transformers used its slower reference causal-convolution implementation. This is a finding
about **this base snapshot and one bounded prompting configuration**, not a claim that
all frozen interpreters or constrained decoders are incapable. No prompt or model search followed.

Source-quote checks alone are explicitly insufficient. Model proposals must pass an
entailment gate backed by the supported grammar, followed by the same Rust validation
and authority engine. Positive and adversarial unit tests verify that the gate can accept
correct proposals and rejects wrong literals, invented candidate IDs, and UNKNOWN-to-false
changes. Cached raw proposal validation replays in a fresh process; GPU generation was
not repeated or described as byte-exact replay. The failed model route is not deployed.

## Performance and provenance

The final fresh-process pipeline benchmark processes all 3,200 cases in **5.842 seconds**,
about **548 cases/second** or **1.826 ms/case** in batch, including serialization, typed
validation, subprocess startup and exact computation for the 1,900 executable cases.
Compiler-only timings over three passes: median 1.237 ms, p95 1.752 ms, p99 2.062 ms.
These are CPU measurements; single-request startup cost is not the batch amortized latency.

Sampled summed process-tree RSS peaks at **196.43 MiB**, including mapped pages and
descendant processes. Shared pages can be counted twice; a 10-ms sampler can miss a brief
peak. This is not an allocation profile. No production GPU memory is required.
The compiler and full-JSON receipt materialization dominate this small workload; retain
evidence but consider streaming/batching before lower-level parser micro-optimization.

The old engine's 224 sealed members reverify unchanged under root
`c75a84b3378b372a118ef3e271d983c495409ae32e0112cb3e1064937a25e14a`.
Its executable SHA-256 remains
`b8990d3b51ec4b2599d69c2ea926692c7aa1e2233def862f7d4af840e1ca4941`.
No BANK-v3 sealed campaign is reopened, no protected evaluation is contacted, and no new
agent or recurring campaign is created. BANK-v4 TRANSFER is used only for the unchanged
typed-path engineering regression; its prior construction exposure is disclosed and
there is no claim of pristine scientific confirmation.

## Reproducibility receipt map

All paths below are relative to
`C:/phoenix-target-overgraph/frizz-semantic-interface-v02-20261009-v01`:

- `corpus-v02`: public input envelopes, separate references, partition/source ledger.
- `typed-regression-v01/REGRESSION.json`: all seven lanes/three splits, byte-exact typed path.
- `nl-final-v04/EVALUATION.json`, `RESULTS.jsonl`: scored integrated language results.
- `nl-replay-v04`: second fresh-process results and matching spools.
- `INTERFACE-FIDELITY.json`: predicate/role/literal supports and exactness.
- `challenges-final-v01`: manual cases, source-ledger audit, malformed-state rejections.
- `everyday-coverage-v01`: observed broader phrasing limits and cached LFM validation replay.
- `frozen-lfm-v01`: prospective dose/prompt identity, input list, durable raw outputs and cost/result.
- `performance-v02`: timing and sampled resident-memory receipts.
- `final-checks-v03`: 24 Python tests, six Rust tests, fmt/Clippy, replay and original seal/model preservation.
- `BEST-KNOWN-v03.json`, `VALIDATOR-v02.json`: retained source/binary identities.
- `source`, `SEALED.json`: create-only final source snapshot and package member hashes.

Early fixture failures, the stale-annotation corpus, the first challenge failures and
the missing-psutil performance attempt are retained. Final results point to the corrected
configuration, not overwritten failed attempts. The memory collector now uses read-only
Windows counters without an extra dependency.

## Compact engineering continuation

1. Add clear, frequent lexical forms revealed by the everyday probe, with explicit
   source entailment and contrastive negation/role tests. Then audit newly collected
   family-grouped descriptions outside the generator before broadening claims.
2. Support multiple missing slots when the exact engine can demonstrate a robust decision;
   keep its narrow ASK semantics and return a distinct unsupported state when necessary.
3. Stream compiler/receipt batches and retain compact span references rather than
   materializing repeated schema/text in memory. Measure before a Rust front-end port.
4. Once coverage is demonstrated on independently authored two-lane descriptions, add
   household clock/scheduled-event language through the same validated ABI. Do not
   introduce seven unrelated parsers or train a replacement planner.

The next bottleneck is language coverage and declared-symbol admission, not computational
reasoning. The working exact machine now has a safe, measured bridge for a useful bounded
input language. Preserve that baseline while expanding the bridge.
