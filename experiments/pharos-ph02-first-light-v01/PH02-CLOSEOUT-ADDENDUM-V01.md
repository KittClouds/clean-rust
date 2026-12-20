# PH-02 closeout addendum v01

Campaign: `pharos-ph02-first-light-v01`. This addendum records what changed between the main Library registration and the close of the bundle. It does not edit any registered artifact. Where it differs from a registered file, this addendum governs.

## 1. Terminal disposition

**`PHAROS_PH02_FIRST_LIGHT_COMPLETE_SCOPED`** (unchanged from the qualification report).

- Extended phrase admission (S-9) is not achieved. The inherited four-token restriction stays in force and is not described as removed.
- Measurement coverage is partial (G13): no 200,000-identity recognition, selection or mutation timing; memory not measured.
- No unresolved source-integrity failure, implementation-caused identity-binding error or incoherent publication is recorded.

## 2. Gate G15 (reproduction and evidence integrity)

Status moves from **PARTIAL** (registered as pending) to **PASS_SCOPED**. Basis:

- Seven Library runs registered through the local authorised route: the main run `a001`, three failed attempts and three measurement runs. Each run has its own run identity. No earlier registered run was overwritten.
- Fifteen artifacts. The Library read-back returned the same SHA-256 for each as an independent local hash of the file (`PH02-LIBRARY-READBACK-V01.json`).
- The one zero-byte artifact (`receipts-PH02-fmt-check-r2.txt`, a format pass with no output) is backed by `receipts-PH02-fmt-exitcode-r3.txt`, which records the command and `exit=0`.

Restriction: registration is metadata-only and the review label is `ai_only`.

## 3. Changes after the main registration

- **None to registered artifacts.** Registered files are unchanged.
- The gate matrix was updated before registration. It was not part of the main run, so its G15 status is the first registered value.
- The qualification report was registered with G15 described as pending. This addendum supersedes that text.

## 4. Library registration record

| Run | Status | Artifacts | Read-back |
|---|---|---|---|
| `ph02-first-light-v01` (main) | succeeded | 9 | 9 of 9 verified |
| `ph02-first-light-v01-attempt-test-r1` | failed | 1 | verified |
| `ph02-first-light-v01-attempt-test-r2` | failed | 1 | verified |
| `ph02-first-light-v01-attempt-clippy-initial` | failed | 1 | verified |
| `ph02-first-light-v01-measure-run-a` | succeeded | 1 | verified |
| `ph02-first-light-v01-measure-run-b-resync` | succeeded | 1 | verified |
| `ph02-first-light-v01-measure-run-c-200k` | succeeded | 1 | verified |

Run keys take the form `research:run:pharos-ph02-first-light-v01:<slug>:a001`.

Raw CLI output carries machine identity fields (installation, principal and connection identifiers, process chain). It is kept outside the repository. The repository holds the curated read-back only.

## 5. Final verification on the bundle's code

- `cargo test -p pharos-lexicon`: 61 of 61 passed (round 5).
- `cargo clippy -p pharos-lexicon --all-targets -- -D warnings`: clean (round 4).
- `cargo fmt -p pharos-lexicon -- --check`: exit 0 (format receipt r3).
- No file under `rust/` modified.

## 6. Open items carried forward

1. **S-9** (five-token admission): unresolved; needs a separately authorised admission route.
2. **F-A7** (withdrawal ordering): recorded in the ledger as S-19; the scientist should append it to the frozen amendment.
3. **S-14** (Blocked and Ambiguous spans suppress shorter matches): a recorded design choice awaiting scientist acceptance.
4. **Mutation cost** O(live keys) in the protected store: residual.
5. **200,000-identity recognition and mutation**: not measured.
6. **Memory** and **concurrency**: not measured or qualified.

## 7. Scope of this closeout

No tag, no push, no production change. The commit that records this bundle lists explicit paths only.
