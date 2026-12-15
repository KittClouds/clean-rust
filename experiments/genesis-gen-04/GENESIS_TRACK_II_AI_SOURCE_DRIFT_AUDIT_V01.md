# GENESIS Track II AI Candidate — Source Drift Audit V01

**Status:** Development audit; no prospective evaluation material accessed  
**Recorded:** 2026-11-29  
**Actor:** Phae (Codex local agent); V3 write identity, if registered, remains separately recorded as authenticated Worker

## Finding

The AI Track II candidate compiles in a separate crate and does not modify the frozen `descriptive-v02` directory. Its source dependency set does, however, import shared GEN-02/03/04 Rust modules from the current workspace. Comparison against `GEN_04_DESCRIPTIVE_V02_FINAL_SOURCE_MANIFEST_V01.json` found 46 of 55 frozen source paths byte-identical and nine changed. Their frozen and current hashes are bound in `GENESIS_TRACK_II_AI_SOURCE_MANIFEST_V01.json`.

The changes were already present in the workspace; this audit did not edit, restore, or overwrite them. The existing Library contains the frozen source manifest, not recoverable source copies for these nine files. No claim is made that the current candidate is byte-identical to the V02 executable.

## Compatibility check

The prior frozen development report and the AI candidate's synthetic report each contain 4,320 Track I case records. A stable case-key comparison found all records in both reports. Every substantive serialized Track I field matched; the sole field with differences was `query_latency_ns`, which differed in 669 cases due to run-time measurement variation. The `track1_descriptive` aggregate objects matched exactly. This is fixture-level compatibility evidence, not proof of equivalence on prospective inputs.

The candidate's six frozen arm identities were independently checked by `--verify-frozen-arms`. All 22 unit tests passed, including unequal crossed-cell/multi-family tests, weighted fractional CVaR boundary/tie tests, release-grant fail-closed tests, role-receipt hash binding, AI refusal/malformed/unjudged handling, unresolved adjudication, and suppression of confirmatory classifications.

## Disposition

Retain the candidate as a versioned development artifact with explicit source overrides. Do not silently rebind the historical V02 source manifest or call this exact V02 source reproduction. Before a prospective release lock, the designated custodian must accept this exact manifest and verify the intended dependency baseline. If the scientific owner interprets “Track I unchanged” as requiring identical frozen source bytes rather than identical experimental contract and fixture behavior, recover/rebuild from those exact source bytes before any prospective input is opened.

No prospective inputs were created, opened, scored, or consumed. No forecasts were read. No contender execution occurred. This audit does not authorize or itself perform a prospective run.
