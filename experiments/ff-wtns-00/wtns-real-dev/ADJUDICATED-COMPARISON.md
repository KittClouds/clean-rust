# WITNESS real-source adjudication comparison

The frozen WTNS-01 and WTNS-002 arms made the same decisions on the three pinned pairs. Their governing-state abstentions were all warranted. Each arm missed three answerable source-reported changes and the separate unchanged Candle integration conclusion. A new, read-only scoped CLI can return all four documentary findings alongside the authority limits.

## Evidence and units

The supplied adjudication manifest matches SHA-256 `174cf8fbe872a3531784c6f788c5bc4c6bde8d94e95d76f69650c87928785e22`. Its five files, both preservation archives, the six source pins, and the frozen outputs were checked. The case records contain 35 primary excerpts plus two supplemental BANK-v5 excerpts, `B-E02a` and `B-E02b`. All 37 quotes match the pinned UTF-8 byte slices exactly. The excerpt scores below use the 35 primary excerpts. Both arms and the scoped candidate retained the two supplements.

One independent blind AI reviewer wrote the judgments. The 28 inventory rows include 25 positive or negative source-supported judgments and three missing governing-state witnesses. The atomic score checks typed components, source identity, and evidence overlap according to a published transcription of those judgments. Excerpt retention checks every non-whitespace byte against observed admission spans. The adverse denominator comprises the 21 primary excerpts whose reviewer role includes `QUALIFIES`. A retained excerpt can still be uninterpreted. [Adjudication manifest](D:/wtns-dev-review/2026-11-22-v01-adjudication/adjudication-integrity-manifest.json)

## Results

| Measure | WTNS-01 | WTNS-002 | Scoped development CLI |
|---|---:|---:|---:|
| Primary excerpts retained | 31/35 | 31/35 | 35/35 |
| Primary excerpts wrongly excluded | 4/35 | 4/35 | 0/35 |
| Retained primary excerpts with no overlapping interpretation | 29/31 | 29/31 | 2/35 |
| Adverse excerpts retained | 19/21 | 19/21 | 21/21 |
| Source-supported atomic judgments exact | 1/25 | 1/25 | 24/25 |
| Partial atomic judgments | 1/25 | 1/25 | 1/25 |
| Source-reported changes missed | 3/3 | 3/3 | 0/3 |
| Supported unchanged scope missed | 1/1 | 1/1 | 0/1 |
| Unnecessary abstention on documentary findings | 4/4 | 4/4 | 0/4 |
| Correct governing-state abstentions | 3/3 | 3/3 | 3/3 |
| Explicit authority-unresolved decisions | 1/3 | 1/3 | 3/3 |
| False sufficiency among documentary offers | N/A, zero offers | N/A, zero offers | 0/4 |
| Governing-state offers | 0 | 0 | 0 |
| Complete mixed-scope answers | 0/3 | 0/3 | 3/3 |

There were zero unsupported governing-state assertions. The governing-state false-sufficiency rate has no denominator because no arm issued one. The review contains zero answerable governing-state cases. The new CLI’s abstention on governing state therefore measures the intended boundary on these inputs and does not measure governing-state resolution coverage. [Frozen comparison](D:/wtns-dev-review/2026-11-22-v01-comparison/frozen-comparison.json) · [Final per-excerpt and per-atom scorecard](D:/wtns-dev-review/2026-11-22-v01-comparison/scoped-attempt-04-score.json)

### Where the frozen paths fail

1. **Admission.** Both versions excluded `EP-E10`, the documented candidate-only projection configuration, and `B-E07`, `B-E08`, and `B-E14`, the reported build, replay, reconstruction, and qualification-limit fields. Fence syntax was used as a proxy for evidence status. Two of those four excerpts carry a reviewer `QUALIFIES` role.
2. **Interpretation.** Both retained the Episode producer and scope passages and the Candle decision, prerequisites, and integration boundary, with no interpretation for either pair. On BANK, both interpreted the proposal and normalized the later disposition. The disposition output omitted full-target attainment. No additional incorrect actor or polarity assignment was observed among the emitted judgments. Almost all of the gap was omission or incomplete scope.
3. **Assembly.** BANK's two surviving values never became an explicit documentary change. All three documentary changes were missed. The original input sends only `subject`, leaving the original question's facets implicit. The output has one scalar outcome and one governing state, so even perfect extraction would still lack a direct way to express Candle prerequisite change and unchanged integration alongside unknown promotion authority.
4. **Authority.** Neither frozen version promoted any of the three source reports to governing fact. BANK explicitly returned `AUTHORITY_UNRESOLVED`. Episode and Candle returned generic insufficiency, so their correct restraint obscured both the supported source claims and the specific missing authority witnesses.

## Scoped implementation

`wtns-scope` accepts a nested legacy `pair` with the six input pins across the three cases, the full `question`, and explicit requested `facets`. The caller selects facets for this prototype. The free-text question is preserved for inspection. It does not automatically route the facets.

The implementation groups wrapped prose without changing the source bytes. It isolates headings, literal blocks, and nonoperative presentation, and admits reported status fields from anchored construction reports. Atomic records carry a source commitment, polarity, argument bindings, and IDs into exact byte provenance. Reconciliation returns one finding per requested facet and a separate governing-state result with the missing witnesses. Detected incomplete document boundaries withhold scoped findings and keep the trace available.

| Case | New scoped answer |
|---|---|
| Episode Assignment | The later source reports the first producer for exact, unambiguous memberships and future capture only. The earlier audit census stays historical. The current census, dataset gate, and deployment remain unestablished. |
| Candle | The later source reports completed contract and trainer prerequisites. Both revisions describe an isolated spike and a narrow CPU inference adoption. Workspace promotion remains unestablished. |
| BANK-v5 | The later source reports full-target construction qualification. The reported capacity and verification fields are source claims. Construction visibility, absent learned results, and ineligible untouched confirmation still limit the finding. External release remains unestablished. |

The remaining partial judgment is `B-12`. The parser distinguishes construction quotas from statistical-power assertions but does not attach the numeric 32-family floor to that interpretation. The two retained primary excerpts without an overlapping atom are the future-confirmation condition `B-E03` and the report date `B-E04`. The date remains a context anchor, separate from effective time.

This is an opened-development result. The new extraction frames and facet mapping were built after the judgments were available. The scoped mode has no authority promotion route and uses bounded engineering-document constructions. Arbitrary prose and automatic question routing remain open. The evaluation used the existing three source histories and no protected population.

## Reproduce

From the repository root in PowerShell, choose fresh paths for regenerated receipts.

```powershell
$m = 'experiments/ff-wtns-00/Cargo.toml'
$t = 'D:/cargo-targets/wtns-scoped-dev-v01'
$a = 'D:/wtns-dev-review/2026-11-22-v01-adjudication'
$f = 'D:/wtns-dev-review/2026-11-22-v01-freeze'
$d = 'D:/wtns-dev-review/2026-11-22-v01-comparison'
$tools = 'experiments/ff-wtns-00/wtns-real-dev'
cargo test --locked --offline --manifest-path $m --target-dir $t
cargo build --release --locked --offline --manifest-path $m --target-dir $t
python -B "$tools/compare.py" $a $f "$d/frozen-rerun.json"
python -B "$tools/run_scoped.py" $a $f "$t/release/wtns-scope.exe" "$d/scoped-rerun" --runs 20
python -B "$tools/score_scoped.py" $a $f "$d/scoped-rerun" "$d/scoped-rerun-score.json"
```

The scoped requests in the replay contain only the question, facet selectors, and pinned sources. Evidence excerpts, gold offsets, and adjudicated claims only enter the scorer. All 38 Rust tests and Clippy with warnings denied passed. The rebuilt original entry points replayed the six real-source outputs byte-for-byte against the frozen archive. [Scoped replay](D:/wtns-dev-review/2026-11-22-v01-comparison/scoped-attempt-04/replay.json) · [Final regression receipt](D:/wtns-dev-review/2026-11-22-v01-comparison/final-regression.json)
