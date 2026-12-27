# FORAGE-LAW-A001 expanded domain V02

FR-G6 passes on V02 only. Proposed research evidence, qualification HOLD.

The original 60-coordinate domain remains at 17/18. The original manifest SHA-256 is B445A27369CC0437C68A359C9520CD4A602873846249B9D4A5D0420B8F8839FB. Its first 323 records remain byte-identical in V02. The Python verifier checks the original sensor inputs, raw result prefix and snapshot record bytes, then checks the appended 18 trials against the Pass III derivative.

V02 adds (0,1,1) and (3,1,1), each at unit cost, to every seeded bank. These were the previously explored coordinates. The bank, labels, original costs, original jam index, permitted budget and minimum two-pin rule are unchanged. This is a targeted domain repair on known seeds. It cannot estimate unseen-domain generalization.

All 18 matched the true law in exactly two probes each, the minimum allowed under this verification rule. Across the banks, requests fell from 52 to 36 and cost from 65 to 36 units. The original total includes an unresolved 18-probe case. These are acquisition costs under changed domain access. The new coordinates are cheap and outside the original jam draw. See paired-domains.json. Seed 2026122615 C2 selected hypothesis 7 after active readings at pins 61 and 60. The odd parity of context 1 enables both witnesses.

The extra stress run replaces the original jam with a constant 999 at each new coordinate in turn. All 36 cases matched the oracle and recovered correctly. Three quarantines occurred. A jam outside the chosen trace need not be detected. This does not demonstrate universal jam identification.

## Native changes

The session now resets mutable state separately from the prediction table, avoiding a 65,536-byte table clear on this 64-bit build. All in-domain entries are overwritten before use. The equivalence test reads cached values. The picker gathers positive-weight indices once per call. These changes preserve all original traces. Their latency impact is unknown.

The original and new executables each attempted six timing runs on the same V02 inputs, alternating order. All twelve reported QUIET_HOST_BLOCKED at the 15 percent gate. No latency or native speedup estimate is admitted. The benchmark uses the last fixture assigned to each benchmark slot. The timing commands also check exact outputs.

## Reproduction

Use PowerShell 7 with the same Odin dev-2026-12 compiler and Python 3. Run build-forage-law.ps1 from this directory, then stress.ps1. The latter uses the V02 executable. Both scripts write under C:\orraea-odin-target\forage_law\v02. Archive this target before rerunning to preserve these measurements. Build receipt covers the main invocation. Supplementary execution has its own stress/resources.json. The final SHA-256 manifest covers both invocations and excludes itself. Recompute each line using Get-FileHash on the absolute path starting at character 66 and compare with the first 64 characters.
