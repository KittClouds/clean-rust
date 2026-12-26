# CREDIT-LAW-A001

Layer 5 synthetic integer attribution library. Status proposed. Scientific qualification HOLD.

## Reproduce

Use PowerShell 7 on Windows, Odin dev-2026-12 and Python 3.10+ with its standard library. From this folder run

```powershell
pwsh -NoProfile -File .\build-credit-law.ps1
```

The driver builds the CLI with speed optimization, native microarchitecture, bounds checks and strict vet. The Python oracle's fixture mode writes the seeded input coordinates, noise, corruption masks and random targets into the two isolated run directories. It supplies no attribution decisions or repair keys. The default CLI runs from a directory containing inputs.bin, prints deterministic JSON to stdout and creates credit_law_snapshot.bin. The driver compares both runs, invokes the separate Python checker and exercises three additional modes.

```powershell
Set-Location C:\orraea-odin-target\credit_law\run1
..\law.exe --byte-flip > $null
# Expect exit 4
..\law.exe --tamper-sweep > $null
..\law.exe --timing > $null
```

Diagnostics are on stderr. Timing checks mean system utilization over one second before measurement and again across the block. Discard all timings if QUIET_HOST_BLOCKED appears. Otherwise the figures are p50 and p95 nanoseconds per invocation from 41 batches of eight. GRAPH measures a Law A fault, TARGET measures single-stage refusal of the dual fault, and MITM measures its recovery. Wall and CPU fields in CREDIT-LAW-A001-RECEIPT.json describe the recorded build and gate invocation. Peak working sets are per directly launched process, sampled via the Windows process API. Descendant compiler processes and development attempts are outside these measurements.

CREDIT-LAW-A001-MANIFEST.sha256 lists source and output files using absolute paths. The build driver verifies every entry and excludes the manifest itself. To recheck from the output root

```powershell
foreach ($line in Get-Content CREDIT-LAW-A001-MANIFEST.sha256) {
    if ((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)) { throw $line }
}
```

## Library contract

Import src as credit. Supply the preceding Receipt as the optional prev argument to chain operations. Zero initialization starts a new chain. Top-level operations return a 64-byte aligned Credit_Law_Receipt_64. Stage indices start at zero, with 255 for no stage. Tags 0, 1, 2 and 3 mean unknown, true, false and contested. Consult the tag and status together. A zero fault with unknown tag means insufficient evidence for a patch.

- shapley_credit_exact_int consumes one equal-length i32 slice per organ and an i32 target slice. Provide an int output slot per organ. Supports 1 to 8 organs and up to 256 examples on a 64-bit host. The result is signed credit summed and encoded in a u64, aux is K factorial, and the two metrics are expected scaled total and unscaled grand-coalition saving. Negative individual credit is preserved. The independent oracle sums all permutations for the four-organ fixture.
- localize_single_graph_step mutates a Graph only for a unique certified winner. localize_and_repair_graph_compound uses a private working copy for at most two greedy patches and rolls back on a tie. Bits 1 through 4 denote A, B, boundary and mode. A tie reports the suspect bits in aux for FORAGE without dispatching an external service. Both graph metrics are odd-row L1 errors. A unique certified improvement may leave residual error.
- Graph points are interleaved. Even indices fit candidates, odd indices score them. The sparse gate requires three wins, positive sign balance, gain greater than twice damage, positive holdout saving and the full-set cross-product test. This follows the Owner specification where Pass II used two wins and no losses. The second step reuses the same validation split. It supplies no independent estimate of future error.
- Graph inputs are bounded research integers. Use up to 256 rows, coordinates in [-8,8], contexts in [0,15], targets in [-4096,4096], and small atom parameters as in the fixtures. C0 and C2 fit slopes -5 to 5 and biases -8 to 8. C1 fits the interval value -5 to 5. Predicate geometry stays fixed. Boundary thresholds span -10 to 10. Mode candidates include both chain orders. The search can only identify faults expressible in these families. Greedy repair is incomplete.
- strict_reversible_target_prop and selective_target_prop_localize_and_repair accept 1 to 6 stages and equal input and observed target slices of up to 256 bytes represented as integers. All stage keys and samples must be in 0..255, rotations use the low three bits, and admitted multipliers are odd 1..15. The pipeline is mutable. Diagnostics count byte disagreements before and after repair. A successful single-stage result contains the key, stage index and consensus count. A contested result names tied stage indices in aux. Strict inversion refuses clamps. Selective inversion counts valid witnesses at the input before checking health. Seven or fewer witnesses through a clamp produce UNKNOWN and FAULT_SATURATED. Clamp key proposals also need 75 percent agreement including inactive samples.
- meet_in_middle_2stage_repair searches reversible pairs. For each first key it propagates four probes through the intervening stages and infers a second key against the inverse suffix. The filter costs O(L² × 256) with a bounded number of fields per stage. Each survivor adds a full O(NL) check. The returned mask names the two stages. Multiple matching stage pairs produce CONTESTED. Equivalent parameterizations within the same pair can exist. Probe agreement alone cannot prove general key identifiability. The CLI additionally compares all 256 clean outputs for each positive repair and checks innocent stage identity.
- Local key inference covers XOR and additive offsets, rotation offsets, multiply-stage XOR and additive offsets, nibble offsets and clamp thresholds. Rotation widths and multipliers are fixed. Majority voting is a deterministic acceptance rule. Structured outliers can still induce a wrong majority.

## Evidence

The raw JSON reports scaled phi, family totals, repairs, diagnoses, allocation count and terminal root. Family order is TINY, RARE, BURST, OFTEN, GROWS, BELL, WIDE, ONE_SIDE. Each row counts false blame on healthy targets, correct Law A labels and correct boundary labels over ten seeds. Labels alone do not establish exact parameter recovery on noisy graphs. Repairs begin with a null sentinel. Diagnosis columns are fault, tag, stage, result, aux, error before, error after, status.

The 285 snapshot records hold Shapley, six clean graph cases, 240 noise decisions, six corrupted pipeline repairs, a single-stage refusal and dual repair, five strict/selective pairs, and twenty random targets. The final 32 bytes are SHA-256 over the little-endian records. Reload requires the expected terminal root. Each fixed input word acts bijectively on the preceding 64-bit state. The chain compresses many records into one root and cannot be collision-free. Trusted root custody is external. The unkeyed digest provides corruption detection without author authentication.

The pasted build specification ended at the CR-G2 heading. Subsequent controls use the supplied Pass II experiments and the explicit component contracts. The Python verifier reuses the supplied evaluator and noise definitions, independently fits graph candidates, enumerates Shapley permutations, compares repaired functions and replays the chain. The receipt and timing scaffolding was adapted locally from DOCALC with no runtime or import dependency.
