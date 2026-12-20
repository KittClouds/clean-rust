# CBWA v2.5 · A007 Results

**Attempt:** `cbwa-v2-a007`  
**Parent:** `cbwa-v2-a006` (`cbwa-v2.4`)  
**Authority:** proposed owner-authorized engineering run  
**Scientific qualification:** HOLD  
**Model/network/GPU contact:** none  
**Commits or pushes:** none

## Implementation

- Added a monotone irreversibility radius with reverse ordering on undo-window duration, saturating deadlines, and chained observer-disclosure bounds in microbits. Disclosure preview conjoins each attested observation into the current belief formula, checks protected predicates in both polarities, and commits only through a separate revision-checked helper.
- Added radius-gated authorization above the existing base decision. `cond_safe_action` was not changed. Denied base states remain denied; contingent actions with any positive escaped-entropy upper bound are held.
- Added `Continuation_Contract` with M/P/G/menu summary digests and exact-H archive digest, plus a canonical 160-byte little-endian SHA-256 generation envelope. Parent generation and digest are checked against the active parent. Raw cross-generation clock queries still return `History_Generation_Mismatch`.
- Added zero-allocation selective record views over caller-supplied immutable cold bytes. The interface verifies the exact archive H digest and each selected record digest before exposing a span. This is not a cold-file reader or durable MNEMOSYNE implementation.
- Extended verifier-attested `Missing_Distinction_Witness` metadata with present-signature, receipt, generation, height, and history-digest fields. Historical continuation divergence is classified only when the present signature matches and both distinct history digests are nonzero.

## Verification

Build command: `build-a007.ps1` using Odin `dev-2026-12`, `-o:speed -microarch:native -vet -vet-packages:cbwa_v2`, bounds checks enabled, test seed `20261218`.

- **33/33 tests passed:** all 28 inherited A006 tests plus T11–T15.
- Odin test memory tracking reported no leaks or bad frees. T14 measured zero warm allocations across 32 canonical-envelope and selected-history calls.
- **A007 red team passed, seed 20261218:** 256 disclosure-chain / XOR-secret cases, 256 sandbox-escape attempts, 256 envelope-tamper attempts, and 256 tier-downgrade attempts. Detected entropy underestimates, secret leaks, accepted sandbox escapes, accepted tampering, and accepted downgrades: all zero. The inherited 256-case A006 red team also passed.
- **Inherited T10 rent regression:** stationary rent-gated payoff `13,548`, `40` evictions, `0` readmissions, `0` truth mismatches; regime shift at task 250 payoff `12,884`, `44` evictions, `4` readmissions, `0` stale active rules, `0` truth mismatches. These are the existing synthetic T10 harness outputs, not a new live workload result.
- Test runtime recorded by the final runner pass: `99.0028 ms`. Test executable was not retained by Odin's test runner. A007 rent and red-team executables were emitted to `G:\cbwa-v2-target\` under A007-specific names.

## Custody and limits

A005's 10-file frozen source snapshot and A006's 19-file frozen source snapshot reverified against their manifests. A006's two retained binaries also reverified. Against the A006 source snapshot, only `src/types.odin`, `src/learning.odin`, and `src/proposer_socket.odin` differ; `src/provenance.odin` (including `cond_safe_action`) and `src/poset_decay.odin` are unchanged. All edits are within `Orraea-Odin/cbwa-v2`; unrelated preexisting `systems/` paths remain untouched.

The new history interface validates byte slices already supplied in memory. No durable cold archive layout, asynchronous or positional disk read, MNEMOSYNE integration, GRIMOIRE learner integration, ÆON coordinate-discovery integration, production authorization, or scientific qualification was performed. SHA-256 digests provide integrity binding, not signatures or trusted custody by themselves. All results remain bounded synthetic engineering evidence; qualification remains **HOLD**.

See `attempts/a007/BUILD-TEST-LOG.txt`, `CBWA-V2.5-A007-RECEIPT.json`, and `CBWA-V2.5-A007-SOURCE-MANIFEST.json` for the sealed run record.
