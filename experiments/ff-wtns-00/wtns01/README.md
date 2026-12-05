# WTNS-01 real-document claim extraction

`wtns-markdown` extracts claims from pinned Markdown and sends the original
byte coordinates and typed claims to the shared WTNS-00 resolver. The original
`wtns compare` command retains its plain-record contract.

## Run

From the repository root:

```powershell
cargo build --manifest-path experiments/ff-wtns-00/Cargo.toml --target-dir D:/cargo-targets/ff-wtns-01 --release --locked --offline
& 'D:/cargo-targets/ff-wtns-01/release/wtns-markdown.exe' compare experiments/ff-wtns-00/wtns01/bank-v5.json
cargo test --manifest-path experiments/ff-wtns-00/Cargo.toml --target-dir D:/cargo-targets/ff-wtns-01 --release --locked --offline
```

The request shape and byte-pin checks are shared with WTNS-00. The Markdown
response adds authority receipts, excluded span receipts, proposed values and
explicit denials. The nested `decision` preserves the WTNS-00 result shape.

## Extraction and source authority

The extractor binds a leading subject in a Markdown heading, recognizes
supported status and disposition labels in that scope, and accepts explicit
subject statements, dated active and passive replacements, and dated authority
transfers. It retains the original bytes of styled assertions as evidence.
Proposal and negation annotations remain distinct from positive values. Dated
denials outside the direct replacement grammar may still require clarification.

Headings, explicit examples, Markdown quotes, comments, and fenced blocks are
accounted for separately. Lines in a narrow set of auxiliary sections can be
excluded when they mention neither the subject, any known value in the pair,
nor a recognized change or authority cue. Direct subject statements are checked
even in auxiliary sections. Recognized disagreements surface before ordinary
missing evidence. Unrecognized relevant lines and ambiguous indentation still
block a conclusive state. The scope and cue rules are deliberately bounded.

Each source receipt exposes `caller_asserted_authority` and, where eligible,
`source_established_authority` with original attestation spans. A textual
attestation is support within the pinned record. The hash does not authenticate
the author or establish their right to govern. Explicit draft or holder evidence
that disputes caller metadata causes an authority abstention. Any conflicting
assertions derived from the disputed metadata remain in the trace.

## Native FF09 diagnostic

```powershell
py -B experiments/ff-wtns-00/wtns01/ff09_probe.py experiments/ff-wtns-00/wtns01/ff09-probes.json
```

The probe uses the original LFM3 `L14_conv` and `L15_global` feature extractor,
FF09 Full and Checked heads, query polarity compiler, and frozen thresholds.
Both heads receive the same candidate and question. The diagnostic uses an
empty inventory with open-world closure and records whether the original
selector accepts the input. It also records raw-candidate results when the
original selector rejects the input. These outputs provide no source authority.

The raw candidates include eight authored controls and one exact span from the
already exposed BANK-v5 report. The authored expectations live separately from
the input and are not loaded by inference. The span probe uses the same pinned
report as the Markdown CLI. It is not a matched end-to-end score. An independent
source adjudicator has not supplied a revision panel, so there is no
independently adjudicated change-answer comparison yet.

## Observed development results

On the exposed Bank-v5 pair the original CLI extracted zero claims. The
Markdown CLI recovered the proposed build clause and the qualified construction
disposition with exact spans. The decision stayed unresolved, with 167 lines
still needing interpretation and 30 explicitly scoped out. The pair provides
no governing-authority or applicable-transition judgment for this comparison.

Full and Checked each matched 4/8 authored diagnostic expectations. With the
original selector preserved, it admitted 4/8 authored probes and all four got
the expected classification. The four rejected authored probes all became
false `SUPPORTED` judgments in the raw-candidate bypass. They cover a predicate
foil, explicit source negation, and unadopted and rejected proposals. Checked
deferred on zero of these. The unscored Bank-v5 status query was `UNKNOWN`
for both. Keep this raw FF09 path diagnostic until there is evidence of a
grounded answer improvement with the same authority and sufficiency rules.

See `development-receipt.json` for exact output, replay and timing facts.
