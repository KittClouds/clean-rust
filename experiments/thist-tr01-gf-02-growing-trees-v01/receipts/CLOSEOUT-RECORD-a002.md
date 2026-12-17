# research-run-thist-tr01-gf-02-growing-trees-v01-closeout-a002

campaign: thist-tr01-gf-02-growing-trees-v01
classification: preservation, custody and scientific closeout; NOT a new experimental run
attempt: a002 (closeout of a001)
status: completed (closeout)
lifecycle: proposed
qualification: HOLD
authority: proposed; no promotion, no production use, no successor campaign
linked experimental evidence: research-run-thist-tr01-gf-02-growing-trees-v01-r00-r01-a001 (Notebook revision r-orraenix-4eec03385e5dc9b6da1ebf92f0901c01406f89bcb31d8be6e674d3ab6f466ec9; Library research:run:thist-tr01-gf-02-growing-trees-v01:a001:eaacff5767cf9eb18c3a). a001 is not modified or superseded.
retention: metadata only (paths, sizes, hashes, status, provenance, short summary); no source text, parsed payloads or vectors
review: AI-only. Independent scientific verification remains outstanding.

## Execution and attribution
- Experiments (R00 and R01) and a001: executed and registered by Claude Sonnet 5.5 (Claude Code), 2026-12-13.
- Preservation commit and closeout receipts: written and committed by Claude Sonnet 5.5 (Claude Code), 2026-12-13. The commit trailer names Claude Haiku 5.5 as the session attribution instruction required; this is attribution text, not a change of author.
- This a002 registration: executed by Claude Haiku 5.5 (Claude Code), 2026-12-13, under the owner's GO. Classification: closeout, not an experiment.

## Preservation
- Local branch: thist-tr01-gf02-snapshot-2026-12-13 (local only; not pushed; not merged)
- Campaign base commit: f307b8d4e780568a1b9c48a97723da12ff8633cf (checkout HEAD at 03:42 -0500; campaign files written after)
- Closeout commit: 6b322297ad2d9d6f322026ebcdd547121180d34f; tree d0e514af9f4ac90ab1d399ad98f326549afd7ea3; 71 files added under experiments/thist-tr01-gf-02-growing-trees-v01/
- Isolation: temporary Git index; main index, HEAD and working tree not used for staging; six unrelated rust-native changes left as found.
- Preservation manifest: manifests/PRESERVATION-MANIFEST.json, 70 files, SHA-256 3864f41f63ce3c9d8dac32b7721e5c72e420216b0daf25c0040de98966919cc7
- External custody: D:/thist-tr01-gf-02-data, 48 files, 60 MB, manifests/EXTERNAL-DATA-CUSTODY.json; retained; not in git.

## Retained limitations
1. Historical reproduction used a transcribed harness (native/src/bin/r00_historical.rs), not the original executable.
2. The distortion measurement covered all 36,018,828 unordered node pairs of the H0-SCALE joined tree (dimension 8, tau 2; rho_min 0.581934, rho_max 1.0; synthetic root included). Its 1.72 is max/min rho.
3. Parent-relative precision was tested through depth 128 within the stated ranges (caterpillar, branching 3, dimensions 2 and 8, tau 0.5 to 4, 60 pairs per configuration).
4. The public API agreement check covered only 500 sampled pairs (max |delta| 4.37e-07).
5. Cross-frame distances were not evaluated; cross-frame use is refused and tested only as refusal.
6. Independent scientific verification remains outstanding.

## Corrections
Append-only, in the commit: receipts/CORRECTIONS-APPEND-ONLY.md (three items). The a001 deliverables are not edited.

## Dependencies outside git (mutable or local-only)
- D:/thist-tr01-gf-02-data (external run data; custody manifest above).
- experiments/phoenix-hybrid-01 corpora and .phxe1 pages (some untracked, over 10 MB).
- Cargo target directory outside the repository (regenerable).
- Path dependencies on rust-native/phoenix/crates/phoenix-hyperbolic, phoenix-native/crates/phoenix-memory-embeddings and rust/phoenix/crates/phoenix-hyperbolic (all clean at the base commit).
- Scripts contain absolute D: and C: paths.

## Closeout receipts (path | bytes | SHA-256, client-computed)
- receipts/ISOLATION-AND-BASE-RECEIPT.md | 1534 | eda0074fdf51d4ea4d2d598ad684e940b1a2f77b39a85a0d65a3a07ac86033b9
- receipts/SCIENTIFIC-CLOSEOUT-RECEIPT.md | 5777 | a27db6ec591576ae2fade16995ef21f5948946551c6699a9fd7415f139eae7cc
- receipts/CORRECTIONS-APPEND-ONLY.md | 837 | 009c80c5e9605245dee2258c5b65884a1aa636c3fc6234ed1aaa27c00c33b49b
- receipts/REGISTRATION-CROSSWALK.md | 1882 | 0ad55190d0152bbfdb311707a239483153364328e148b91df1ba87af011cb0c5
- receipts/POST-REGISTRATION-CHECKS-a001.json | 2426 | 00c759a6797b1c24b967b3b398d1ed7a02669e0e8ca191a73c6773872964fd6a
- manifests/PRESERVATION-MANIFEST.json | 14150 | 3864f41f63ce3c9d8dac32b7721e5c72e420216b0daf25c0040de98966919cc7
- manifests/EXTERNAL-DATA-CUSTODY.json | 8428 | 7c8ccba5a9dd5d9d4a1211b3cd57a148088ecc73ba31d2eaa2691bf6614b28ad
