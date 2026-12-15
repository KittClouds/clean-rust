# CHIASMA BCI-02 Foundation Continuation V03

**Disposition: Phase A remains unsatisfied. Scientific qualification remains HOLD.**

## Pass II–V custody and replay status

The supplied archive remains 20,405 bytes with SHA-256 47f3d5250a847a14c27b182202920ba18136dbd6892dd28a258dad140db004fb. A007 reverified all ten payloads from the archive. Its five frozen expected result files also match the archive manifest exactly. The V02 artifact manifest still verifies all 40 of 40 listed artifacts.

A004 failed while compiling the replay controller helper, before Python launch. A005 failed its helper compile preflight, before Python launch. A006 refused its own output directory because the controller had been stored inside that directory. These attempts and their source hashes are preserved.

A007 admitted the archive under the amended controls: a four-thread Python ceiling, two-processor affinity to be applied and read back while suspended, one active job process, 2 GiB process/job memory ceilings, 6 GiB available-RAM floor, 4 GiB D: free-space floor, and the original CPU/wall limits reduced for prior measured consumption and conservative reserves. All ten extracted members and all five expected artifacts match.

A007 then failed during final summary construction. The only logs are empty evidence_memory stdout/stderr files, and no result JSON exists. Because no per-step receipt was persisted, the resume state, effective affinity readback, thread peak, guard cause, and process CPU/RSS measurements are unavailable. There is no expected-result comparison to report. Treat A007 as an unresolved stopped attempt, not a successful replay or a scientific result.

At the stop check, available RAM was 6,082,150,400 bytes, below the unchanged 6,442,450,944-byte (6 GiB) floor. A later sealing read measured 6,540,185,600 bytes, above the floor. The host therefore recovered after the stop snapshot, but A007's minimum available RAM was not durably recorded and cannot be inferred from either reading. D: had 395,336,798,208 bytes free; G: remained untouched with 245,760 bytes free. The evidence tree was 2,468,452 bytes against its 2 GiB ceiling. No further replay was launched. A008 is an unexecuted controller draft and has no replay outputs.

The old A002/A003 measured replay consumption remains 0.546875 process CPU seconds and 0.948261 wall seconds. A prior Python version probe was unmetered and reserved at 1 second each. A007's tool wall time was 1.535531 seconds; its process CPU was not recorded, so 4 CPU seconds and 2 wall seconds are conservatively reserved. Budgets were not reset. The A007 stop and reserves are captured in BCI02-REPLAY-STOP-DECISION-A007-V01.json.

## First Incarnation inheritance boundaries

- **H04:** accepted within the frozen Stage B scope.
- **H07:** accepted for the Explicit checkpoint contract only.
- **H05:** admitted as separately identified derived exact-rational successor evidence: 380 original cases accepted and 760 mutation controls rejected. Historical executable responses and build-time executable identity remain unavailable.
- **H06:** INHERITED_AUTONOMOUS_SELECTOR_EVIDENCE_UNAVAILABLE. No autonomous-selector qualification is inherited; BCI-02 must establish its own selector and continuation evidence under RC-H10.
- **Executable custody:** the 36-executable snapshot remains current custody evidence only; it does not establish retrospective build-time identity.
- **Pass I:** PASS_I_EXECUTABLE_REPLAY_DEFERRED__ORIGINAL_EVIDENCE_UNAVAILABLE.
- **Living Eye V02:** remains unavailable evidence.

## Stop state

The replay gate did not pass. A007's missing per-step receipt prevents determining whether its first replay stopped on a resource guard or whether the two-processor restriction was successfully used by a resumed process. The transient RAM-floor breach also prevents treating the later above-floor reading as evidence that A007 remained within its memory gate. The authorized stop condition is therefore preserved.

The inheritance matrix remains provisional. Confirmation populations were not frozen. Phases B–G, native Cargo builds, candidate construction, and ORRÆNIX registration did not start. G: and all frozen predecessors remain untouched. Scientific qualification remains HOLD.