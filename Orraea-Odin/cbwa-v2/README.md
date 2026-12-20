# CBWA v2

CBWA v2 is an Odin implementation of conditional belief, law admission, provenance, causal history, and rent-gated routing. The package uses a strict distinction between empirical proposals and proof-backed authorization: empirical law variables remain free until an independent verifier discharges them.

## A006 · Learning behind an untrusted proposer

A006 adds three connected research seams:

- `src/learning.odin` selects a cheapest certified world-splitting question, with a minimax worst-branch tie-break, when an action is contingent. It can also synthesize a minimum observed-feature support guard from verified prior successes and a verified counterexample. Indistinguishable observed states emit `Missing_Distinction`; incomplete observations fail closed.
- `src/proposer_socket.odin` validates typed packets against transport-authenticated source identity, rejects malformed/nonterminating/negative-cost proposals, refuses changed-content ID replays, leaves untrusted origin claims unmerged, and accepts counterexample labels for learning only through an independent verifier receipt registry.
- `src/other_minds.odin` tracks one-bit disclosures and checks claims only within the same event or one direct causal-parent edge. It returns a minimal witness and treats exposure counts as a bit-count upper bound, not an entropy estimate.

`src/redteam.odin` provides deterministic small-world SAT enumeration and hostile packet fuzzing. `bench/redteam.odin` emits the run counters. `build-a006.ps1` builds with the pinned Odin compiler, repository flags, and bounds checks enabled; `build.ps1` remains unchanged for the prior attempt.

## A006 evidence

See [CBWA-V2.4-A006-RESULTS.md](CBWA-V2.4-A006-RESULTS.md), [CBWA-V2.4-A006-RECEIPT.json](CBWA-V2.4-A006-RECEIPT.json), and the source and execution hashes in [CBWA-V2.4-A006-SOURCE-MANIFEST.json](CBWA-V2.4-A006-SOURCE-MANIFEST.json). A005 source is preserved under `attempts/a005-source/` and was not rewritten.

## Limits

A006 exercises the typed intake and learning adapters in-process. The verifier registry is an application trust boundary, not a cryptographic identity system or OS process boundary. The Servois counterexample loop is connected to the bridge type but has not been exercised against a live language proposer. The other-mind ledger is a depth-one kernel, not a multi-agent deployment. The deterministic red team is a bounded synthetic harness; passing it does not establish adversarial security or scientific qualification. Qualification remains **HOLD**.

## A007 · Cross-generation continuation contract

A007 adds `src/irreversibility.odin` and `src/continuation_envelope.odin` as an additive alignment layer. `cond_safe_action` and raw mixed-generation clock queries remain unchanged and fail closed. The new radius reverses the undo-window coordinate, chains disclosure predicates against one evolving observer belief, bounds model-count entropy in microbits, blocks protected predicates when either truth value is no longer proven satisfiable, and separates preview from belief commit.

`Continuation_Contract` carries M (model summary), P (proof/frontier), G (generation state), the declared continuation menu, and H (cold exact-history digest). A canonical 160-byte little-endian envelope binds parent identity, capability tier/loss, counts, M/P/G/menu summary digest, and H with SHA-256. `selective_reconstitute_history` verifies H and selected record digests before returning caller-owned zero-copy spans. It is an in-memory read-only interface over bytes supplied by the caller; this attempt does not implement cold-file storage, file I/O, or MNEMOSYNE's persistence/reconstitution service.

`src/cbwa_v25_test.odin` adds T11–T15. `src/redteam_a007.odin` and `bench/redteam_a007.odin` add fixed-seed attacks for chained disclosure, XOR-secret splitting, sandbox escape, envelope tampering, and capability downgrade. Build and run this attempt with `build-a007.ps1`; A006 build inputs and binaries remain preserved. See [CBWA-V2.5-A007-RESULTS.md](CBWA-V2.5-A007-RESULTS.md), [CBWA-V2.5-A007-RECEIPT.json](CBWA-V2.5-A007-RECEIPT.json), and [CBWA-V2.5-A007-SOURCE-MANIFEST.json](CBWA-V2.5-A007-SOURCE-MANIFEST.json).
