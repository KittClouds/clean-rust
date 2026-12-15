# FRIZZ-v06: learned semantic admission

CPU-only hybrid extension of sealed v05. Planning and policy/tools only for the
new learned route. The original typed engine still covers all seven lanes.
Nothing here trains or replaces the exact planner.

## Run

Use the installed Python runtime (onnxruntime, tokenizers, NumPy):

```powershell
$frizzPython = 'D:/phoenix-upstream/gliner25-eval-20260825/py312/Scripts/python.exe'
$frizzSource = 'C:/code land/clean-rust/experiments/frizz-semantic-interface-v06'
& $frizzPython -B "$frizzSource/wrapper.py" nl request.json result.json
& $frizzPython -B "$frizzSource/wrapper.py" nl request.json compact.json --compact
& $frizzPython -B "$frizzSource/wrapper.py" typed-batch typed-inputs.jsonl typed-results.jsonl
& $frizzPython -B -m unittest discover -s $frizzSource -p test_semantic.py -v
```

Outputs and work directories are create-only: select unused destinations.
`compile` emits IR without execution; `nl-batch` consumes one envelope per line.
`stream - new-work-directory --compact` reads stdin JSONL and emits compact
results, reusing the immutable CPU model/cache but not request discourse state.
No actions or tools are actually executed.

## Input/output

Input is exactly `{schema, text}`. Schema is the unchanged v02 public contract:
`{world, entities, candidates, primary_agent, locations}`. Entities have declared
identities/types/names/aliases; candidates have opaque IDs, labels, action types
and role bindings. World contains public mechanics, not hidden initial states,
serialized decisions or target labels. Existing `examples-v01` includes complete
planning and policy/tools requests. Do not put instructions inside observations.

Output contains compiler status, source-aware IR and spans, validated typed
frame, exact decision or world clarification, and conditional authority.
Unsupported/contradictory/linguistically ambiguous material returns no decision.
World UNKNOWN may yield domain ASK or a separate world clarification, never
invented false values. It is not the same as input interpretation ambiguity.

## Selected architecture

1. Return successful sealed-v05 interpretations unchanged.
2. Segment unfamiliar documents using existing quote-aware boundaries.
3. Classify source roles with a small frozen-NLI feature readout (11 classes,
   including world UNKNOWN separate from language ambiguity).
4. Preserve every sentence/source scope; reuse tested typed proposition leaves.
5. For remaining atomic clauses, compare finite typed meaning hypotheses using
   frozen NLI. Bind only explicitly mentioned registered entities.
6. Require role score .60/margin .20; proposition entailment .96/margin .35;
   unknown scopes must bind an unknown claim. Unresolved composites block.
7. Lower to existing IR, validate with pinned native validator, and use unchanged
   exact engine/multi-unknown completion with original action authority.

Source support and proposals share the same pretrained representation. These
scores are **not independent entailment proof**. Schema correctness does not
prove prose fidelity. The authority label explicitly states that exactness is
conditional on the admitted meaning. A frozen audit measures false admission.

## Assets and limits

Model: `D:/phoenix-models/nli-deberta-v3-small`, CPU ONNX export, external tensors
and tokenizer pinned in SELECTED-BUILD.json. Local bytes are attested; upstream
revision is not. Two caption readouts (71 and 81 examples; 800 updates each,
600-second prospective budget each) were fitted without backbone updates or
decision labels. Selected head: ROLE-HEAD-v02.json, 61 x 11 weights. GLiNER was
one bounded alternative probe, not selected. No extraction or GPU training.

Pairs are batched 16, capped at 256 tokens without truncation; CPU threads 4/1;
pair cache 16,384. Text cap 100,000 characters plus inherited world/search caps.
Do not substitute arbitrary models/tokenizers or silently truncate input.

Sealed ancestors remain external read-only dependencies. Native Rust binaries
were reused unchanged; no Rust rebuild or speculative SIMD rewrite was needed.
Existing mmap/memchr/hashbrown computation remains the trusted exact path.

## Evidence and qualification

See package REPORT.md and create-only receipts under
`C:/phoenix-target-overgraph/frizz-semantic-interface-v06-20261009-v01`.
Opened v04/v05 audits are development only. Families remain grouped; selection
is family-disjoint engineering data, not fresh language confirmation. Chief's
new documents are separately agent-authored, not human authored. Isolation is
procedural on a shared user filesystem; thread-history metadata exposure is
disclosed. No protected evaluation is opened.

The selected source/models/scorer freeze precedes fresh input release. One
committed inference and one integrity-only replay are permitted, alongside the
unchanged v05 comparison. No audit-driven repair or alternate prediction
selection is allowed in that identity. Failures are preserved and sealed.
