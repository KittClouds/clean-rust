# WTNS-002 Contextual Evidence Admission

`wtns-context` compares two pinned UTF-8 records for one named subject. It emits an evidence admission trace, atomic interpretations with local relationships, and the existing WTNS decision. It accepts the same request as `wtns-markdown`. SHA-256 and UTF-8 validation occur before parsing. The command reads both inputs and writes the result to stdout.

## Run the developer tool

From the repository root in PowerShell:

```powershell
$wtnsTarget = 'D:/cargo-targets/ff-wtns-002'
$manifest = 'experiments/ff-wtns-00/Cargo.toml'
cargo build --release --locked --offline --manifest-path $manifest --target-dir $wtnsTarget
& "$wtnsTarget/release/wtns-context.exe" compare experiments/ff-wtns-00/examples/cutover.json
& "$wtnsTarget/release/wtns-context.exe" compare experiments/ff-wtns-00/wtns002/demo/request.json
cargo test --locked --offline --manifest-path $manifest --target-dir $wtnsTarget
```

The plain cutover establishes V2. The compound example contains a separate report, a reported board approval, and a direct withdrawal assertion. The three interpretations share one span. The withdrawal leaves current authority insufficiently evidenced. The tool names the unresolved withdrawal while keeping the reported approval visible.

## Output contract

- `trace.spans` assigns each nonblank source line an ID and an admission decision. The original snippet, UTF-8 byte range, source/version identity, source SHA-256, and span SHA-256 allow exact replay. Heading ancestry and adjacent spans refer to context, with no automatic evidentiary weight.
- `trace.interpretations` assigns atomic claim IDs. Interpretations carry a predicate, source commitment, value, prior value where applicable, actor, polarity, condition, and effective date when stated. An absent actor remains null. Event time is reported separately from authority. A report commits the author to the occurrence of the report and attributes the embedded claim to its speaker.
- `trace.relations` records `REPORTS`, `WITHDRAWS`, `REJECTS`, `QUALIFIES`, and `SUPERSEDES` links where the scoped text and available identities permit. A withdrawal link to a reported approval records that the withdrawal concerns that approval's release. It does not establish that the approval itself was revoked.
- `resolved` contains the shared resolver's decision, evidence, and missing obligations. The outcome distinguishes `SUPPORTED_CHANGE`, `NO_SUPPORTED_CHANGE`, `CONFLICT`, `AUTHORITY_UNRESOLVED`, and `INSUFFICIENT_EVIDENCE`. Authority receipts distinguish caller assertions from source attestations. Independent author authentication is outside this CLI's scope.

Admission is conservative. Typed assertions retain the existing resolver path. A locally complete report can be kept as evidence of reporting without blocking a separately supported cutover. Future withdrawals can be time-scoped out for an earlier query. Material unbound references and compound tails remain unresolved. Quoted or historical material with adverse cues can reopen an earlier structural exclusion. A heading such as `If QA passes` suppresses operative projection even when the enclosed clause is syntactically valid. Known conflicts and authority disputes still take precedence over missing evidence.

## Evidence and measured limits

The authored six-pair contrast panel runs the two paths with the same source bytes, question, and authority metadata. Its endpoint is exact outcome and current value, with separate assertions for byte provenance, atom identity, and relationship attachment.

| Measure | WTNS-01 | WTNS-002 |
|---|---:|---:|
| Exact outcome and current value | 3/6 | 6/6 |
| Unsupported current-state offers / offers | 1/2 | 0/3 |
| Unnecessary abstentions / answerable cases | 2/3 | 0/3 |

Of four adverse test spans, WTNS-002 excluded 0/4, recovered the expected withdrawal on both spans with an adjudicable withdrawal claim, and retained two as unresolved. There were zero wrong withdrawal interpretations among the two emitted. The panel checks behavior on authored contrasts drawn from known failure modes. It supplies no independent estimate of adverse-evidence recall or grounded answer accuracy.

The previously opened BANK-v5 revision pair still yields `AUTHORITY_UNRESOLVED` and 167 unresolved spans. It demonstrates that ordinary project prose and source authority remain the practical coverage constraints. No independently adjudicated real source pair or protected case was scored in this increment. FF09 remains the separate WTNS-01 diagnostic and supplies no evidence authority here. A specialist comparison requires a shared authentic span menu with source commitment, lifecycle, and adverse cases labeled independently.

The replay receipt records six byte-identical legacy comparisons and repeated contextual outputs, output hashes, per-request process latency, and peak working set. Rerun it with the original release binaries available:

```powershell
python experiments/ff-wtns-00/wtns002/replay.py D:/cargo-targets/ff-wtns-002 `
  --original-v00 D:/cargo-targets/ff-wtns-00/release/wtns.exe `
  --original-v01 D:/cargo-targets/ff-wtns-01/release/wtns-markdown.exe
```

## Research decisions

- Keep immutable evidence beside its contextual interpretation. Use explicit unresolved results when disambiguation or complete decomposition fails. [Claimify](https://aclanthology.org/2025.acl-long.348/) · [DnDScore](https://aclanthology.org/2025.emnlp-main.1205/)
- Track which adjacent spans and headings may affect the interpretation. Preserve material adverse spans even if the system cannot parse them. [CORRECT](https://aclanthology.org/2025.naacl-long.154/) · [eTracer](https://aclanthology.org/2026.emnlp-main.314/)
- Represent the reporting event and embedded proposition separately. Keep temporal scope separate from authority and semantic support. [Zero-Shot Belief](https://aclanthology.org/2025.codi-1.10/) · [Lifecycle Faithfulness](https://aclanthology.org/2026.groundlm-1.18/)
- Report false offers and unnecessary abstentions with their denominators. Judge real-document improvement against independently labeled source families. [Verify with Caution](https://aclanthology.org/2025.findings-acl.1175/)
