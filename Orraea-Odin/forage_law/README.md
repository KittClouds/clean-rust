# FORAGE-LAW-A001

Standalone Odin Layer 9 research library. Proposed / HOLD. FR-G6 is partial.

Run from this directory with PowerShell 7, Python 3 and Odin dev-2026-12 on PATH.

    pwsh -NoProfile -File ./build-forage-law.ps1
    Set-Location C:\orraea-odin-target\forage_law\run1
    ..\law.exe
    ..\law.exe --timing
    ..\law.exe --byte-flip
    ..\law.exe --tamper-sweep

The script regenerates test fixtures, builds with native speed, vet and bounds checks, runs two processes, checks byte equality, invokes the Python oracle and verifies the generated SHA-256 list. Byte flip deliberately exits 4. Mode diagnostics use stderr. The fixture loader is for trusted local inputs only.

## API and scope

Import src as a local Odin package. Give run_forage_session_v3 a caller-owned Frame, up to 64 laws, 128 distinct positive-cost coordinates, one quarantine bit per coordinate, Options, a sensor callback, the previous Receipt and a Ticket. Only contested or unknown tags and the five local producer IDs are admitted. No producer dependency is linked. The callback sees the requested coordinate, pin and step. Synthetic truth and expected answers stay outside the investigator. For ADD_PAIR set pair=true and supply two simple atoms. Coefficients and atom fields are bounded to one million in magnitude. Use one frame per concurrent call. Summary operations return sealed receipts. Arithmetic helpers return plain values.

Use 3072 Q12 penalty, quarantine threshold 2 and minimum 2 clean pins for ordinary sessions. Minimum 1 selects the clean hard-elimination control. A fixed open-addressed histogram combines identical predictions. Cost comparisons use wide integer products. Each session caches predictions and rebuilds losses from distinct remaining pins after updates. This trades bounded scratch memory for zero hot allocations. The three most recent readings determine a median. A diagnostic fourth reading can establish a stuck fingerprint.

Noisy verification includes conservative extra gates. At least one retained prediction must exceed two units in magnitude. A quiet inactive prediction with median magnitude 9 through 23 vetoes certification. In diverse contexts a negative-x challenge can supplement minimax after three or four sampled pins if coverage was one-sided. Fresh active coverage can replace a repeat and gross dispersed misses can receive diagnostic reads. All are charged. These choices were tuned on supplied examples. They are finite controls without a general statistical guarantee.

## Evidence

The supplied Pass III text SHA-256 is 7ED7E8F34C2C0324141AC4323E4DA93C4EDCEC3C7BF7AB069AA908A5FD18BCBA. oracles/pass3_reference.py derives from its Python kernel and generators. Pass II reproduction is excluded. The independent Python path applies the same revised two-burst residual test, posterior penalty, hard control and verification gates. Its dictionary implementation recomputes probe sequences independently of Odin. This is implementation parity with shared scientific assumptions. CREDIT, morphism, BFT, multi-jam and wake-loop controls are local synthetic examples. The BFT case is a contested pair resolved after a wake, with no distributed voting service.

Raw JSON starts with five CUSUM triples and a rolling digest of 69,633 posterior values. Subsequent arrays give status, Belnap tag, winner or -1, probes, cost, quarantined count, distinct count and ordered pin indices. See cases() in oracles/verify_forage_law.py for fixture order. inputs.bin is little-endian signed 32-bit fixture data including a sensor grid. The snapshot stores five CUSUM receipts and one receipt per session. A 64-bit reversible mixing step chains the fields with the previous root. SHA-256 covers the serialized records. Reload requires an independently retained expected root. Neither a checksum nor this compact chain authenticates an adversary with authority to replace the trust anchor.

## Results

- FR-G0 passed strict build, hygiene, repeatability, tracking and layout checks.
- FR-G1 recovered all 33 thresholds in at most six probes in hard mode. With two-pin confirmation, cost fell from 484 to 297. Across 16 mixed laws it fell from 64 to 36. These are probe cost units.
- FR-G2 through G4 resolved the synthetic tickets, stopped hidden equivalence after one probe, refused invalid and overjammed inputs, retracted the spoof and all three jammed pins, and recovered 20 of 20 noisy pin cases without false quarantine.
- FR-G5 produced zero alarms on both spike streams. Both drift signs first woke at zero-based tick 71 after a shift at tick 60. The jammed noisy continuation recovered the true law.
- FR-G6 recovered 77 of 80 noisy cases, including 9 of 10 BURST and 8 of 10 WIDE. Zero wrong noisy certifications and zero false certifications on 30 strangers. Sealed recovery was 17 of 18. See NEGATIVE-RESULTS.md.
- FR-G7 matched Python, passed tamper controls and reported QUIET_HOST_BLOCKED. No latency claim.
