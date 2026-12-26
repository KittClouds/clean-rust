# DOCALC-LAW-A001

Proposed research library. Scientific qualification remains HOLD.

From this directory on Windows with Odin dev-2026-12, Python 3.10+ and PowerShell 7 on PATH, run

```powershell
pwsh -NoProfile -File ./build-docalc-law.ps1
```

The driver builds with native speed optimization, strict vet and bounds checks, runs two separate processes, checks both raw JSON and snapshot bytes, invokes the independent Python oracle, checks negative modes, and verifies the SHA-256 manifest. Build and run products live under `C:\orraea-odin-target\docalc_law`. The manifest uses absolute paths and excludes its own digest. Recheck with

```powershell
Set-Location C:\orraea-odin-target\docalc_law
foreach ($line in Get-Content DOCALC-LAW-A001-MANIFEST.sha256) {
    if ((Get-FileHash -LiteralPath $line.Substring(66)).Hash -ne $line.Substring(0,64)) { throw $line }
}
```

Run law.exe in a writable output directory. Default mode prints deterministic JSON to stdout and writes and reloads docalc_law_snapshot.bin. From the same directory use --byte-flip (expected exit 4), --tamper-sweep, or --timing. These regenerate the expected evidence in memory and check the saved file. Diagnostics go to stderr. Timing uses the Windows system CPU counters, a one-second preflight, and a second check over the measurement block. Discard the entire block on QUIET_HOST_BLOCKED. Successful p50 and p95 are nanoseconds per call from 41 batches of 16. The resource receipt covers direct processes of that invocation, with sampled per-process peak working sets. It excludes development time and separate compiler subprocess accounting.

## Library

Import src as law. Build expressions using unit(), v(0..2), inv(t), op(a,b). Interned handles have process lifetime. Example

```odin
x := law.v(0)
tr: law.Trace
result := law.prove(law.inv(law.inv(x)), x, law.WORLD_LISTS, nil, true, &tr)
assert(result.status == law.OK_PROVED)
```

Use probe, canonical, discover, prune, prove, sweep, audit and verify_certificate for aligned receipts. Pass the last receipt as prev to chain operations. The raw search API exposes the mask, maximum expansions and term size. Its false return includes exhausted limits. A concrete counterexample establishes falsity. The prover uses a deterministic heap with insertion order as its last tie breaker. The heuristic is a search preference with no optimality guarantee.

A step is [action, path]. Its polar glyph uses ring depth bit_length(path) minus one, rule tick action and path bits path. Remove the leading one and read remaining bits left to right, zero for left or unary child and one for right. Paths that overflow 32 bits are refused during composition. Primitive IDs are 1 through 11 in specification order. Macro IDs start at 100. Macros reference existing vocabulary entries by index. Preserve those indices when composing a vocabulary. Pruning here operates on independent Level-1 candidates.

## Reading the evidence

The masks array follows GROUP_SL2Z, LISTS, MAT2X2, BIJ8, XBAR_REV_PIPE, ABELIAN_Z256, TRAP_NON_INV. Each bit i records the observed validity of rule i in the supplied environments. Finite probes cannot establish a universal law. XBAR compares every byte. The Python oracle uses the supplied Pass III tuple kernels independently of Odin and also checks every successful intermediate semantic equality, structural target, receipt chain and snapshot digest.

The certs array begins with a null sentinel. Each subsequent entry is [world, lhs, rhs, fault, expanded length, endpoint disagreements, trace]. Prefix digits 0, 2, 3 encode unit, inverse and product. Digits 4 to 6 encode x, y and z. The snapshot contains seven probe receipts followed by one receipt per certificate. Each 64-byte record uses the native little-endian layout. The terminal 32 bytes are SHA-256 over the records. A fixed field input induces a permutation of the previous 64-bit state. The entire message space cannot be injected into 64 bits. Preserve the terminal root separately. The unkeyed chain and digest detect corruption and provide no author authentication.

Training repeats three directed primitive proofs four times each. Round two uses three cyclic substitutions. The adversarial control adds 55 traces. Holdout pruning uses different substitutions. The two-branch fixture uses b_xy paired with b_yz. The search rows are [steps, expansions] in this order

1. Two branches with blind primitive and blind Level-2 search.
2. Three branches with blind and guided primitive search.
3. Three branches with blind and guided Level-1 search.
4. Three branches with guided Level-2 search.

The zero-step row at 1500 expansions is a refusal. The 535x ratio concerns expansions only. Six adjacent input collisions on [-8,8] for max(0,2v+4) rule out inversion. Missing the operand swap and assuming commutativity both yield counterexamples in the five non-abelian worlds. Cancellation also fails for lists and transpose matrices. Fixed paths have bounded reach. REPEAT_SWEEP repeatedly chooses a strict size decrease, with 16 rounds by default. It certifies the reached term without guaranteeing a unique global normal form.

## Bounds

Single-threaded scratch state. Use trusted well-formed terms of depth at most 31 and at most 128 nodes including intermediates. Matrix and list checks admit at most 16 variable occurrences with these fixed generators. Terms use a 262143-node intern pool, 65535 search visits, 512 distinct mining candidates, 16 words of length at most eight, four recursive levels and 128 flat steps. Arena and input shape limits are caller preconditions and some violations assert. Start a fresh process for an independent run. No general-purpose proof assistant or external dependencies are required.
