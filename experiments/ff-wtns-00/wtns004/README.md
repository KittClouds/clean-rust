# WTNS-004 semantic proposal and evidentiary verification

This isolated WITNESS crate keeps the WTNS-003 freeze and original replays intact. Two bounded proposers feed a read-only Rust verifier. The lexical arm uses contextual lexical cues. The neural arm uses the same candidate menu with a frozen CPU DeBERTa NLI export. Both issue extractive clauses with proposed facets, operator roles, polarity, scope, obligations, and exact source references.

## Five evidence states

1. **Verified source bytes.** The verifier checks source and revision identity, full-source SHA-256, UTF-8 boundaries, and span SHA-256.
2. **Typed consistency.** It checks the proposal schema and requested scope. Model-free numeric records use a typed comparator and a validated decimal literal, with an explicit bounded unit field preserved for comparison. Governing records use valid Gregorian dates and right-open applicability intervals.
3. **Proposed interpretation.** A candidate's text, polarity, source commitment, and facet are tagged as proposals. An invented interpretation can cite valid bytes, as the laundering regression deliberately demonstrates.
4. **Documentary finding.** The current automated independent proof route uses complete typed JSONL records. The verifier builds outcomes from the pinned records themselves. Opposing typed assertions produce a conflict, and material adverse or conditional records leave the affected result unresolved. A prose proposal can surface a material qualification for review. It has no promotion route into a verified prose conclusion.
5. **Governing authority.** Signed external records resolve this channel under an out-of-band policy and complete snapshot. Their result is independent of both proposers and source wording.

## Authority envelope

Each Ed25519 signature covers the exact UTF-8 payload string prefixed by the bytes `WTNS governing-envelope v1\0`. The JSON payload has an ID, issuer, subject, jurisdiction, scope, effective start and optional right-open end, action, explicit supersession IDs, and witness roles bound to exact source bytes. Actions are `{"kind":"adopt","value":"V2"}` and `{"kind":"revoke","target":"prior-id"}`. A revoke is effective permanently from its start. An adoption's explicit supersession retires earlier records from its effective start. Expiry does not revive a superseded record.

The trusted registry is supplied separately with a SHA-256 digest obtained out of band. Each issuer binds an Ed25519 public key and its subject, jurisdiction, permitted scope, precedence, and required witness roles. The registry also binds an authenticated, complete envelope list for the same scope and query date. Each member digest is SHA-256 over payload bytes, one NUL byte, and lowercase signature hex bytes. This detects omissions and substitutions in the supplied authority set. Verifying its completeness is conditional on the party that issued the trusted snapshot. The library API takes the trusted registry as a separate argument.

An issuer attests the roles of the signed witnesses. The verifier checks their pins and the presence of all required roles. It does not independently authenticate the real-world meaning of a witness merely from its byte hash. Precedence follows the registry and explicit valid edges. Ambiguous equal-precedence active adoptions return conflict. Chronological order alone cannot resolve them. The tests cover positive cutover, revocation, equal-rank conflict, signature forgery, missing witness, and withholding a snapshot member.

## Run

```powershell
$dir = 'experiments/ff-wtns-00/wtns004'
$target = 'D:/cargo-targets/wtns004'
cargo test --locked --offline --manifest-path "$dir/Cargo.toml" --target-dir $target
cargo build --release --locked --offline --manifest-path "$dir/Cargo.toml" --target-dir $target
$fixture = 'D:/wtns004/authority-controls-v02'
$receipt = Get-Content "$fixture/receipt.json" -Raw | ConvertFrom-Json
$cutover = $receipt.cases | Where-Object id -eq 'effective-cutover'
& "$target/release/wtns-verify.exe" verify "$fixture/effective-cutover.request.json" "$fixture/effective-cutover.trust.json" $cutover.trust_sha256
python -B "$dir/test_propose.py"
```

A request contains `question`, `subject`, `jurisdiction`, `scope`, optional `as_of`, and `before` and `after` source pins with relative or absolute path, source ID, version ID, and SHA-256. Add `structured: true` for the explicit typed JSONL contract. Each line has `facet`, `scope`, `role`, `polarity` and a value object such as `{"kind":"quantity","comparator":"minimum","literal":"32","unit":"families"}`. Omit `proposals` and `authority` for plain model-free operation. Use `run.py --help` for the two proposer arms. The tests provide complete executable signed-envelope and structured-record examples.

See [the protocol](PROTOCOL.md) for the experiment sequence. The evaluation preserves proposal coverage, verified-answer coverage, and authority decisions as separate measurements.

The signed CLI controls used ephemeral fixture keys. [Control receipt](D:/wtns004/authority-controls-v02/receipt.json) · [Frozen verifier and model identities](D:/wtns004/v01-freeze/manifest.json)

[Frozen comparison and source-level diagnosis](RESULTS.md)
