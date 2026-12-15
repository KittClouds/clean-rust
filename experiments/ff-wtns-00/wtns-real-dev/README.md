# WITNESS real-source development pilot

The cohort contains two Git revision pairs and the previously opened BANK-v5 brief/report pair. The manifest pins the Git objects and raw UTF-8 digests. The replay stages the original bytes and supplies identical inputs to the unchanged WTNS-01 and WTNS-002 binaries. It supplies no governing authority or effective date based on Git order.

## Development replay

| History | WTNS-002 interpretations | Unresolved spans in both arms | Outcome in both arms |
|---|---:|---:|---|
| Canonical Episode Assignment | 0 | 263 | `INSUFFICIENT_EVIDENCE` |
| Candle integration | 0 | 125 | `INSUFFICIENT_EVIDENCE` |
| BANK-v5 | 2 | 167 | `AUTHORITY_UNRESOLVED` |

No current-state conclusion was issued on these three unadjudicated cases. All six arm/pair outputs replayed byte-for-byte, and all 718 WTNS-002 trace spans verified against the pinned source bytes. These counts describe engine behavior. Independent evidence and outcome accuracy remain unmeasured.

### Observed failure locations

- **Episode Assignment, interpretation.** The assertion about the new producer begins at after bytes `[14970,15067)`, and the qualification about the frozen dataset gate begins at `[15399,15498)`. The lines are retained as unresolved. The trace carries no atom for either the implementation or the remaining condition.
- **Candle, interpretation.** The explicit scoped decision at after bytes `[54,127)` and the unchanged integration guard beginning at `[3579,3658)` are both retained as unresolved. The training progress inside that guard yields no atom either.
- **BANK-v5, admission.** The construction report's fenced receipt contains exact replay at after bytes `[783,854)` and `UNTOUCHED_CONFIRMATION_ELIGIBLE=false` at `[1084,1121)`. The engine excludes both as `fenced_example`. The block documents completed construction checks and limits on what those checks qualify. Correct future admission needs to distinguish recorded receipts from illustrative examples within the source context. The existing conclusion remains authority-unresolved.

These are engineering observations from the source text and trace. The cut points are the engine's line spans, and a reviewer may bind one claim to several spans or use a narrower source range. The runtime currently receives the subject string only. The reviewer packet also provides the intended question so it can flag cases whose answer needs finer scope than this ABI represents.

## Reproduce

```powershell
python experiments/ff-wtns-00/wtns-real-dev/replay.py D:/wtns-dev-review/2026-11-22-v01-rerun `
  --markdown D:/cargo-targets/ff-wtns-01/release/wtns-markdown.exe `
  --context D:/cargo-targets/ff-wtns-002/release/wtns-context.exe
```

The output directory must be new. Share its `review-inputs` subtree for independent adjudication. It contains the full source bytes, questions, and reviewer instructions. The sibling `engineering` subtree holds raw outputs and a machine-readable receipt. Adjudication is pending. No held-out material was used and FF09 was not run on this cohort.
