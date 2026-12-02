# WTNS-005 evidence menu and authority hardening

WTNS-005 is a read-only DEVELOPMENT successor to WTNS-004. Its contextual menu can propose source material for interpretation. The signed authority verifier and the structured-record documentary path remain separate. The frozen lexical proposer emits unverified interpretations.

## Run locally

Build the versioned verifier with the crate's locked Rust dependencies. The menu and comparison use Python 3.13 and the standard library.

```powershell
$env:CARGO_TARGET_DIR = 'D:/cargo-targets/wtns005'
cargo build --release --locked --manifest-path .\Cargo.toml
python -B .\menu_cli.py D:/wtns005/cli-smoke/request.json --proposals
$fixture = 'D:/wtns005/authority-audit'
$registry = "$fixture/cutover-effective.hardened.trust.json"
$registryPin = (Get-FileHash -Algorithm SHA256 $registry).Hash.ToLowerInvariant()
& "$env:CARGO_TARGET_DIR/release/wtns-verify-hardened.exe" verify "$fixture/cutover-effective.request.json" $registry $registryPin
```

The registry digest command is for replaying the local sandbox fixture. Real authority would require an independently authenticated registry digest. Omit both registry arguments for structured-record-only use. The menu request includes `subject`, `question`, `scope`, `before` and `after`. The two pins each carry `path`, `source_id`, `version_id` and `sha256`. Paths resolve within the request directory. Selected primary regions and context spans carry exact byte offsets and digests. Malformed command fences and oversized units are marked deferred. For budget reporting the selector charges each region plus its attached context, counting words and punctuation.

The provenance contract verifies pinned UTF-8 bytes. The authority contract assumes a trusted out-of-band SHA-256 for the exact scoped registry and snapshot. An issuer must have explicit `adopt`, `supersede` or `revoke` permission for the corresponding action, a matching subject, scope and jurisdiction, and the required pinned witnesses. A successor with explicit predecessor edges needs both `adopt` and `supersede`. Intervals are start-inclusive and end-exclusive. A complete snapshot is the exact set of envelope digests attested by the registry for the requested date and scope. If an input within that snapshot is invalid, the verifier leaves authority unresolved.

## Development comparison

Every WTNS-004 menu was replayed against its recorded digest. The fixed pair ceiling was 24 regions and 2,048 tokens for each arm. The matched-spend control used the contextual selector with the incumbent's actual capped token budget for each pair. All 674 primary and context spans in the two main arms passed pin, digest, UTF-8 boundary and range checks.

| Opened set | Menu | Complete excerpts | Adverse excerpts | Both sides of conflict | Tokens charged |
| --- | --- | ---: | ---: | ---: | ---: |
| WTNS-003, 5 families | WTNS-004 | 4/28 | 0/7 | 0/1 | 5,832 |
| WTNS-003, 5 families | Contextual | 24/28 | 6/7 | 1/1 | 9,085 |
| WTNS-003, 5 families | Matched-spend contextual | 16/28 | 6/7 | 1/1 | 5,735 |
| WTNS-004, 4 cases including 1 authored conflict | WTNS-004 | 14/16 | 6/7 | 1/1 | 3,300 |
| WTNS-004, 4 cases including 1 authored conflict | Contextual | 16/16 | 7/7 | 1/1 | 5,448 |
| WTNS-004, 4 cases including 1 authored conflict | Matched-spend contextual | 15/16 | 7/7 | 1/1 | 3,263 |

Context windows preserve wrapped prose, lists, scoped headings, table rows with column context, and complete fences with adjacent explanations. A relevance-only ablation using the same windows recovered 20/28 complete and 5/7 adverse excerpts on WTNS-003. Adding query-coverage and obligation cues raised those to 24/28 and 6/7. WTNS-004’s four cases had identical excerpt and adverse recall in both contextual variants. The full-budget candidate prioritizes the observed complete-excerpt and adverse recall gains.

| Opened set | Menu | Primary regions | Unique source bytes covered | Documents covered | Regions with no reference overlap | Clearly irrelevant among reviewed |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| WTNS-003 | WTNS-004 | 120 | 26,106/115,251 | 10/10 | 84/120 | 3/10 |
| WTNS-003 | Contextual | 103 | 38,500/115,251 | 10/10 | 59/103 | 7/10 |
| WTNS-004 | WTNS-004 | 69 | 14,636/38,043 | 8/8 | 56/69 | 2/8 |
| WTNS-004 | Contextual | 60 | 23,422/38,043 | 8/8 | 48/60 | 3/8 |

The relevance sample consists of the first and last reference-unmatched regions per arm and case, deduplicated by byte coordinates. This is a small developer review of 31 unique regions. The reference-overlap column measures contact with recorded excerpts. The reviewed column measures clear irrelevance in the sample. Neither column supports an overall false-positive rate.

| Opened set | WTNS-004 p50 / p95 | Contextual p50 / p95 | Peak traced allocation, WTNS-004 / contextual |
| --- | ---: | ---: | ---: |
| WTNS-003 | 6.20 / 12.48 ms | 49.99 / 64.55 ms | 0.25 / 1.24 MiB |
| WTNS-004 | 5.88 / 14.37 ms | 29.01 / 104.77 ms | 0.22 / 1.80 MiB |

Measurements include local source reads and menu construction, using 12 warm-process repetitions per case on Windows. Peak traced allocation is Python allocation measured separately from the timings and excludes interpreter baseline memory.

## Failure attribution

- **Admission.** WTNS-004's clause-sized menu fragmented the older desktop drive instructions from their contradictory command. The contextual menu recovered both sides. Four WTNS-003 complete excerpts still missed. The Reader audio smoke caveat was incomplete, and the historical HTML pair lost both adjacent provision excerpts and the effective-date note.
- **Proposal.** The unchanged lexical proposer cited 1/28 complete excerpts from WTNS-004's menu and 7/28 from the chosen menu on WTNS-003. Its adverse citation recall moved from 0/7 to 1/7, and it still missed at least one side of the drive contradiction. Seventeen of the 24 fully admitted excerpts did not receive complete citations. The four WTNS-004 cases stayed at 12/16 complete citations and 5/7 adverse citations. Same-menu lexical replay was exact in 36/36 case-by-menu runs. Citation coverage by itself leaves proposition meaning and attribution unverified.
- **Verification.** The hardening affects the signed-envelope boundary. Prose proposals still require independent documentary verification, and governing findings require scoped authority through the authenticated registry and snapshot. This run measured evidence coverage and authority behavior separately. It provides no independent end-to-end score for the successor.

## Authority audit and reproduction

The successor passed 38/38 sandbox scenarios, with exact output replay in both arms. The parent passed 34/38 against the successor's contract. Both rejected the tested signed duplicate keys and unknown fields, including escaped nested duplicates. The parent differed on the three new permission checks and on duplicated supersession references. The successor exercised positive cutovers, inclusive start dates, effective and repeated revocations, no revival, revocation-of-revocation rejection, invalid signatures, witness mismatches, scope mismatches, interval overlap, equal-priority conflict, and incomplete snapshot refusal.

Each run mints ephemeral test keys. All original outputs stay alongside their inputs and public registries. Ordinary unit and integration tests cover 8 Rust and 5 Python cases. The menu CLI replay was byte-identical with four Python hash seeds.

```powershell
cargo test --locked --all-targets
python -B -m unittest test_menu -v
python -B audit_authority.py D:/wtns004/v01-freeze/wtns-verify.exe D:/cargo-targets/wtns005/release/wtns-verify-hardened.exe 'C:/Program Files/Git/usr/bin/openssl.exe' D:/wtns005/new-audit-run
python -B evaluate.py D:/wtns005/new-development-run.json --audit D:/wtns005/region-review.json --repeats 12
```

The frozen manifest, sandbox receipt, opened comparison and annotations live under `D:/wtns005`. The [independent protocol](PROTOCOL.md) defines the later source-separated evaluation. WTNS-004 remains the immutable parent.
