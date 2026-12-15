# WTNS-003 question-driven change intelligence

`wtns-question` is a read-only CLI for two hash-pinned document versions. It returns documentary findings and a separate governing determination. Its automatic selector uses the question, scoped source assertions, headings, and paired revision values. Each finding lists its discovery signals and IDs of supporting and qualifying evidence.

## Request and output

Send the following JSON shape to `wtns-question compare <question-request.json>`.

```json
{
  "pair": {
    "subject": "Runtime",
    "before": {"path": "before.md", "source_id": "runtime-doc", "version_id": "v1", "sha256": "<full digest>"},
    "after": {"path": "after.md", "source_id": "runtime-doc", "version_id": "v2", "sha256": "<full digest>"}
  },
  "question": "What changed for Runtime, and what scope remained?"
}
```

The subject is an optional identity hint. The CLI attempts to bind a named subject from the question to text present in both sources. A caller may add legacy `facets` for the explicit-facet diagnostic. `documentary_atoms` records field values and bounded decisions, conditions, quantities, and receipts. `interpretations` carries the original typed engineering-document atoms. Both use `trace_spans` to cite exact UTF-8 ranges of the pinned bytes. The output retains unresolved and excluded spans separately.

The optional `pair.as_of` specifies query time. A governing conclusion requires a supplied `governing_policy` with `subject`, `authority`, and `trusted_source_ids`, plus matching pinned declarations and source attestations. The prior exact resolver checks the operative transition and time. Intake caller metadata or time ordering alone cannot certify a state. The reported policy basis is conditional on the policy the caller supplied.

## Opened development

On Episode Assignment, Candle and BANK-v5, the automatic path recovers the intended scoped findings with the subject supplied or inferred. It preserves BANK-v5's 32-family construction quota and reported shortfalls. It keeps the fresh-population and attempt-closure requirements as a separate future qualification.

The five additional Rust tests cover automatic multi-field discovery, conflicting statuses, a withdrawn decision, a numeric quota and a future requirement, UTF-8 provenance, and a positive authority cutover alongside denial of authority when its policy is absent. All 43 Rust tests passed. Rebuilt older CLIs reproduced the six original real-source comparison outputs, and the rebuilt explicit-facet CLI reproduced the three incumbent outputs. The v01 source and three binary identities are recorded in the pre-review freeze. [Candidate freeze](D:/wtns003/v01-freeze/manifest.json)

## Run

```powershell
$m = 'experiments/ff-wtns-00/Cargo.toml'
$t = 'D:/cargo-targets/wtns003-v01'
cargo build --release --locked --offline --manifest-path $m --target-dir $t
& "$t/release/wtns-question.exe" compare D:/wtns003/opened-v01/candle-integration.final.derived.request.json
cargo test --locked --offline --manifest-path $m --target-dir $t
```

The evaluation protocol requires a source-only review before executing on fresh families. `run.py` verifies each adjudicated excerpt against its pin, gives the engine only its input contract, checks every evidence reference, and records deterministic replays and fresh-process cost. `measure.py` combines the committed output hashes with semantic adjudication. The evaluation report gives the comparison order and distinguishes the assisted control from automatic inference.

[Comparison and opened repair results](RESULTS.md)

The current opened-development executable is [wtns-question.exe](D:/wtns003/v03-opened-freeze/wtns-question.exe). Its frozen v01 comparison remains available separately.
