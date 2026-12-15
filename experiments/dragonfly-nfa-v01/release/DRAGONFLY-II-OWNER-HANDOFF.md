# DRAGONFLY-II · Owner handoff · `dragonfly-nfa` v0.1.0

**Proposed disposition:** `DRAGONFLY_II_PRODUCTION_QUALIFIED_SCOPED`
**Local tag:** `dragonfly-ii-v0.1.0` on commit `9139f07e7082830b24757995ac8dc0bf0237a4d5`
**Review label:** exploratory, AI-only. No human reviewer was involved.

## What is ready

- A packed tagged Thompson NFA crate, `dragonfly-nfa` 0.1.0, in `rust/dragonfly/crates/dragonfly-nfa`. It is a workspace member with `publish = false`.
- A consumer guide and contract, `rust/dragonfly/DRAGONFLY-II-PRODUCTION-GUIDE.md`.
- Two consumer examples: `standalone_consumer` and `pharos_consumer`. Both pass.
- Verification: 27 unit tests and a doc test pass. The oracle suite passes on 3,000 randomised cases, and all eight injected faults are detected. Clippy with warnings denied and rustfmt are clean.
- A clean export of the tag reproduces the crate's tests, the workspace tests, the examples and `cargo package`.
- Authoritative screen A2: PF-1 to PF-4 pass. Steady-state allocations are 0. Compile of 256 rules takes 0.92 ms. W1 runs at 6.20 M tokens/s, and sustained at 5.47 M tokens/s over 10 seconds.

## Decisions for the owner

1. **Terminal disposition.** Accept `DRAGONFLY_II_PRODUCTION_QUALIFIED_SCOPED`, or change it. The scope is in the terminal disposition JSON.
2. **Two wording departures from the frozen contract.**
   - The oracle lives in `src/oracle.rs` under `cfg(test)`, not in a `tests/` directory. It is not shipped.
   - Match normalization and generation are recorded on the result buffer, not on each match. A single scan has a single input, so the tags are the same for every match in it.
   Accept both, or direct a change.
3. **PF-5 (Discovery Virus comparison).** Not exercised, so no relative speed is claimed. Decide whether this comparison is wanted before adoption.
4. **Common-anchor limitation.** Rules that share a frequent first token (W2 diagnostic) run at about 0.47 M tokens/s. Accept this for consumers in that situation, or ask for a further correction.
5. **Dragonfly I DA-06 acceptance record.** Still uncommitted, as before. Its commit and its `da06-qualification-record-v01:a001` status (failed or superseded) remain your decisions. This handoff does not touch them.

## Things to know

- **Sibling dependency.** `dragonfly-chrysalis` depends on `rust/incremental-fst` by path. Any clean reproduction must include that tracked crate. The package of record for the workspace is the source archive, `release/packages/dragonfly-ii-v0.1.0-source.tar`, which includes both trees.
- **Line endings.** This machine has `core.autocrlf=true`. A default checkout writes CRLF into the crate files. The committed blobs are LF. Reproductions should use `core.autocrlf=false`. The source manifest uses blob hashes, so it does not depend on this.
- **Ignored test.** One Dragonfly I Chrysalis concurrency test (60 seconds, `#[ignore]`) was not run in this qualification. It was accepted in Dragonfly I.
- **Retained failures.** Screen A1 failed PF-3 and PF-4 and is kept as a failed attempt. The first clean-export attempt failed because it omitted `rust/incremental-fst`. That was an export error and is kept too.
- **Records commit.** The release records in `experiments/dragonfly-nfa-v01/release/` are committed after the tag, as in Dragonfly I. The tag does not include them.

## Not done

- No remote push, publication or deployment. The tag is local only.
- Double Wing has not started. It stays deferred until all three eyes are complete.

## Library registrations (metadata only)

| Run key | Status | Content |
|---|---|---|
| `research:run:dragonfly-nfa-v01:dn02-screen-a1-v01:a001` | failed | Pre-correction screen, log |
| `research:run:dragonfly-nfa-v01:dn02-screen-a2-v01:a001` | succeeded | Authoritative screen, log |
| `research:run:dragonfly-nfa-v01:dn02-clean-export-attempt-01-v01:a001` | failed | Export error, log |
| `research:run:dragonfly-nfa-v01:dn02-clean-export-attempt-02-v01:a001` | succeeded | Clean reproduction, log |
| `research:run:dragonfly-nfa-v01:dn02-release-qualification-v01:a001` | succeeded | Qualification report, disposition, owner handoff, release manifest |

Source text, parsed documents and secrets are not stored. Hashes are recorded in each manifest, and in the release manifest for the packages.
