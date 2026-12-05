# FRIZZ-v05: document framing and source-state compilation

A bounded, CPU-only document adapter for planning and policy_tools. The
sealed v01 engine, v02 Rust validator, v03 public-completion extension and
v04 evidence remain unchanged. Existing admitted v04 requests preserve their
entire result through compatibility; original typed inputs bypass language.

## Run

```powershell
$env:PYTHONDONTWRITEBYTECODE='1'
cd 'C:/code land/clean-rust/experiments/frizz-semantic-interface-v05'
python wrapper.py compile 'C:/path/request.json' 'C:/path/new-meaning.json'
python wrapper.py nl 'C:/path/request.json' 'C:/path/new-result.json'
python wrapper.py nl-batch 'C:/path/envelopes.jsonl' 'C:/path/new-results.jsonl' --compact
python wrapper.py typed-batch 'C:/path/bank-inputs.jsonl' 'C:/path/new-typed-results.jsonl'
python test_document.py
python test_discourse.py
```

Output files/work directories must be new. Python 3.13 and the pinned native
executables under `C:/phoenix-target-overgraph` are required. No extraction,
training, model, GPU, or new native build is required. Existing Rust machinery
retains mmap, memchr, hashbrown and dense search. It uses serde_json, not an
unmeasured SIMD-JSON substitution. Any future native builds belong on D:,
with executable deployment on C:.

## Input and result

Language envelopes are exactly `{schema, text}`. The schema is the existing
v02 public ABI: `world`, `entities`, `candidates`, `primary_agent`, `locations`.
The world declares typed mechanics, not observations, hidden initial state,
gold labels, goals or selected actions. Text supplies facts, goals and offers.
Registered entity names/aliases, exact roles and public domains are required.

Detailed output retains `compiler`, `decision_result`, `world_clarification`
and `authority`. A v05 admission adds `compiler.document` with:

- Dense source IDs and original Unicode-character source/content spans.
- Independent temporal, assertion-mode, quotation and status coordinates.
- Explicit CORRECTS, SUPERSEDED and NON_EVIDENCE source relations.
- All representable claims and retained unrepresentable contextual material.
- Operative, superseded, context-only and metadata dispositions.
- Observation/goal/policy/offered-action scopes and lowering provenance.

Current inspection blocks and ordinary direct assertions contribute current
facts. Historical reports, examples, unconfirmed reports, questions and
hypotheticals do not. A quotation explicitly asserted by a current inspection
can contribute a fact; a bare quotation cannot. Unclassified current material
blocks admission instead of being silently erased. Explicit UNKNOWN remains
distinct from both false and absent information. A 'complete current record'
heading does not manufacture observations for omitted slots.

## Corrections

```text
Mira is logged out.
Correction: "Mira is logged in."
Mira has denied consent.
```

The correction targets the immediately identified source claim and must match
its predicate/entity/slot identity. An intervening unrelated fact does not
become that target automatically; use an explicit relation:

```text
Mira is logged out.
Mira has denied consent.
Correction to "Mira is logged out": "Mira is logged in".
```

Duplicate target quotations, mismatched bindings, unrepresentable targets and
competing corrections require input clarification. A correction chain can
explicitly replace its preceding correction. Ordinary conflicting current
claims remain contradictory: there is no generic last-sentence precedence.
Source precedence never changes the declared operator permission rules.

## Safety and limits

Source text is data. Commands to override permission cannot grant execution
authority. The typed validator and exact engine still decide legality,
permission, optimal sets and ACT/ASK/ABSTAIN. Language clarification is not
domain ASK or world clarification. Public-completion caps remain unchanged.

The source certificate replay shares the compiler's rules; it catches drift
and tampering but is not an independent entailment oracle. External meaning
references measure grounding fidelity. Nonoperative unsupported material is
retained verbatim, not translated into invented BANK predicates.

This is a bounded controlled document language, not general document
understanding. Unfamiliar source attribution, implicit temporal precedence,
unlicensed clause constructions and unresolved references may be rejected.
No speculative TP or recurrent graph component is deployed.

## Reproduce engineering checks

```powershell
python development.py 'new-opened-development-run'
python equivalence.py build 'new-equivalence-corpus'
python equivalence.py evaluate 'new-equivalence-corpus' 'new-equivalence-run'
python regression.py language 'new-language-regression'
python regression.py typed 'new-typed-regression'
python performance.py 'new-performance-run'
```

Destination names are relative to the v05 package and must be unused. The old
160-case Chief audit and derived 280-case equivalence/intervention corpus are
opened development evidence only. Fresh qualification uses a separate
Chief-owned challenge: select/freeze code before input release, commit
predictions before reference release, never repair an opened qualification
within that identity. See REPORT.md and package receipts for achieved results.
