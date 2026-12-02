# FRIZZ-v04 discourse grounding

An isolated CPU-only extension of the sealed v03 compiler. The exact v01
engine, v02 Rust validator, and v03 multi-unknown executable are reused at
their original hashed paths. No historical package is edited or rebuilt.

## Run

Requires Python 3.13 and the existing packages under
`C:/phoenix-target-overgraph`. Use PowerShell:

```powershell
$env:PYTHONDONTWRITEBYTECODE='1'
cd 'C:/code land/clean-rust/experiments/frizz-semantic-interface-v04'
python wrapper.py nl 'C:/path/request.json' 'C:/path/new-response.json'
python wrapper.py nl-batch 'C:/path/requests.jsonl' 'C:/path/new-results.jsonl' --compact
python wrapper.py compile 'C:/path/request.json' 'C:/path/new-compiler-result.json'
python wrapper.py typed-batch 'C:/path/bank-inputs.jsonl' 'C:/path/new-typed-results.jsonl'
python test_discourse.py
```

Output/work directories must be new. Failed attempts are retained rather
than overwritten. Native tests compile into `D:/cargo-targets`; deployed
executables remain on C:. Existing Rust machinery retains mmap, memchr
byte scans, hashbrown and dense/compact search implementations. JSON parsing
remains serde_json; no unmeasured SIMD-JSON replacement was introduced.

## Interface

Language input is exactly `{schema, text}`; inspect v02's public `schema.py`
for the declared world/entity/action ABI. Do not put observations, targets,
hidden initial states or decisions inside `schema.world`. Facts, desired
goals and offered candidate descriptions come from text. Existing bank
typed-batch input is unchanged and bypasses the language compiler.

Detailed output contains `compiler`, `decision_result`, `world_clarification`
and `authority`. The compiler retains v03 proposition IR, source spans,
epistemics and the typed frame; v04 admissions also contain request-local
`discourse` mentions, bindings, alternatives, attachments and scopes.
Source offsets are Python Unicode character offsets, not UTF-8 byte offsets.

Clarification about meaning is `NEEDS_INPUT_CLARIFICATION` with no typed
frame. A valid interpretation with conflicting public completions is
`NEEDS_WORLD_CLARIFICATION`. Neither is a generic domain ASK. ACT/ASK/ABSTAIN
are emitted only by the unchanged exact world machinery. Resource limits
are explicit non-decisions. Compact output projects these fields without
changing computation or authority.

## Implementation

1. Preserve all accepted v03 results through a hashed compatibility route.
2. For previously blocked input, build typed request-local discourse state.
3. Compose licensed clauses; resolve references by entity type and explicit
   antecedents, never gender, utility or a nearest-name guess.
4. Separately replay a source-support certificate walker. Lexical reducers,
   clause segmentation and binding rules are shared, not an independent
   entailment oracle. External reference meanings measure semantic fidelity.
5. Lower only representable current facts/goals to the stable ABI.
6. Validate with Rust and execute public completions/exact decisions.

Supported extensions include possessive references, typed parcel references,
participles, inverted locations, contrast/current/aspect markers and typed
boolean complements. A past pickup can establish discourse participants,
but does not assert current possession. Previously/reported/hypothetical
claims cannot become current facts. Unrecognized clauses reject the whole
request. Ambiguous references carry alternatives but never execute across
guessed readings. All discourse state is reset for every request.

## Qualification and limits

Chief owns the independent challenge. Freeze `SELECTED-BUILD.json` before
input release; commit predictions before reference release. Both corpus and
build hashes are retained. No final-audit repair or retuning is permitted in
this identity. Historical prose is opened development evidence only.

This is a bounded symbolic compiler, not broad natural-language understanding.
There is no learned model, GPU dependency, or persistent service. Human-authored
language generalization is unmeasured. See `REPORT.md` and the package receipts
for achieved coverage, boundaries and representative failures.
