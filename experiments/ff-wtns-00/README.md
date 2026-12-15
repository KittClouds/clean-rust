# FF:WTNS-00 Grounded Change Intelligence

WTNS-00 is active under Frizz. This development milestone is a standalone
read-only Rust CLI for pinned pairs of narrow release statements and an offline
smoke for the original FF09 feature path.

## Run locally

From the repository root on the lab host:

```powershell
cargo build --manifest-path experiments/ff-wtns-00/Cargo.toml --target-dir D:/cargo-targets/ff-wtns-00 --release --locked --offline
$wtnsExe = 'D:/cargo-targets/ff-wtns-00/release/wtns.exe'
& $wtnsExe compare experiments/ff-wtns-00/examples/cutover.json
& $wtnsExe compare experiments/ff-wtns-00/examples/insufficient.json
cargo test --manifest-path experiments/ff-wtns-00/Cargo.toml --target-dir D:/cargo-targets/ff-wtns-00 --locked --offline
```

Results go to stdout as JSON. Request and pin errors produce a nonzero exit and
an error on stderr. The three synthetic text files are pinned with LF bytes.
The engine accepts CRLF as well, with receipts bound to the actual CRLF bytes.

## Input and authority

The request identifies a `subject`, an optional ISO calendar date `as_of`, and
two records named `before` and `after`. File paths resolve relative to the
request. The wire format is in `contracts/request.schema.json`. Each record
supplies a source ID, version ID, file path, full-byte
SHA-256, its scope status (`operative`, `proposal`, or `unknown`), authority
identifier if known, and optional effective interval (`effective_from`,
`effective_until`, exclusive end). The caller is responsible for establishing
the metadata from its source system. The output echoes it for inspection. A
hash binds bytes and an asserted identity. Source policy and authority metadata
need separate support from the caller.

The CLI uses the subject as its query. The initial grammar understands these
single-line forms, where `V1`, `V2`, and authority names are exact literals.
Double quotes delimit multiword literals. Free-form subject questions and
arbitrary Markdown prose are outside this milestone's extraction coverage.

```text
Production authority: V1
V1 is the production authority.
V2 replaces V1 as the production authority, effective 2026-08-11.
Authority for production authority transfers from ReleaseBoard to Operations, effective 2026-08-11.
```

Use an explicit date for a dated cutover. With no date and no effective
intervals, the result is scoped to the two supplied operative records. For
an explicit factual cutover, one span can witness the former value, the new
value, and the transition. An authority transfer names the exact old and new
authority identifiers and needs a supported operative value under the new
authority. Disagreement between effective dates for a combined factual and
authority cutover leaves the intermediate state unresolved in this version.

`wording_changed`, `factual_change`, and `authority_change` are separate,
nullable outputs. The resolver reports `CONFLICT` when admitted operative
assertions disagree without a bound replacement. It reports
`AUTHORITY_UNRESOLVED` when an observed authority dispute prevents a current
state. The result retains `missing_obligations`, `conflicts`, and
`unresolved_authority` separately. Uninterpreted nonblank lines are surfaced
with original span coordinates and hashes and prevent a conclusive current-state
answer. Their text is omitted from stdout. A proposed
replacement can appear in the extracted record without displacing the prior
operative value. Spans are zero-based, half-open UTF-8 byte offsets and include
both source and snippet hashes.

## Development evidence

`examples/bank-v5-dev-probe.json` names a previously discussed construction
prompt and report as a single exposed source family. The baseline returns an
explicit incomplete result on these narrative Markdown documents. This probe
has no independent adjudication and supplies no qualification denominator.
`development-receipt.json` records the release tests, replays and fresh-process
CLI timing for this milestone.

`assets.json` records the verified checkpoint hashes and the successful
invented native smoke. Reproduce it with
`py -B experiments/ff-wtns-00/ff09_smoke.py` on the local CUDA configuration.
It runs the original dual-depth extractor and frozen Full and Checked logic
on two invented `HOLDS` prompts. The batching parity check exercises the
Voice head. The original prompt interface includes evidence statements,
inventory, and closure. Mapping release prose into those inputs is a separate
engineering problem. The Rust decision path has no model dependency.

The real-source candidate comparison, independent source labels, and fixed
QPS-menu probe are outstanding. The next comparable result needs permissioned
revision families with exact evidence spans and explicit status and time scope,
then a shared candidate menu for the cheap extractor and any admitted model
adapter. Keep unfamiliar document coverage and false sufficiency visible.
