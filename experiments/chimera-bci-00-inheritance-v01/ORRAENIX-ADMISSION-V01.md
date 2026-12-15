# BCI-00 — The Inheritance Chamber

Campaign: chimera-bci-00-inheritance-v01  
Owner direction: BCI-00 only, 2026-12-14  
Disposition: A and B admitted for bounded synthetic exact-reference use; C unavailable  
Campaign result: partial  
Scientific qualification: HOLD

## Admission decision

Admit instrument A, the dense exact integer statevector, and instrument B, the structurally independent explicit Hadamard path enumerator, for the declared finite synthetic contract. They agree on all 12 registered fixtures with zero full signed-vector mismatches. The 11-test suite passes, including the maximum 65,536-path boundary and malformed-input refusal.

Instrument C, Qiskit Aer CPU statevector, was unavailable because neither qiskit nor qiskit_aer is installed. It was not installed or substituted. Therefore the full three-reference comparison remains incomplete and this attempt is registered partial.

## Frozen contract

- n in 1..=12; initial state |0...0>.
- q0 is the least-significant bit; gate sequence is chronological.
- Gate family: H, X, Z, CX, CCX.
- Output acceptance uses a Boolean AST: const, bit, not, and, or, xor.
- H is the exact unnormalized integer butterfly (a,b)->(a+b,a-b); total squared norm is 2^h and acceptance probability is the accepted squared-amplitude sum divided by 2^h.
- B retains every explicit path, uses tuple-state transitions independent of A's dense basis kernel, and aggregates signed counts only at terminal outputs.
- h<=16 and at most 65,536 path leaves; no hard process-memory cap was enforced.

## Reconciled inheritance

Six exact Notebook revisions and full payload digests are pinned in SOURCE-MANIFEST-V01.json. The separate Project CHIMERA short ID note_5f708c52ff224daa cited by Scientist 2 was not resolved to an exact current R02 record and remains an explicit lineage gap.

The inherited reviews are theory/design evidence, not local computational receipts. Their corrections are preserved in SCIENTIST-HANDOFF-V01.md. The matched-spectrum fractions and identity-estimator errors were checked as formula arithmetic only; the underlying operators were not rebuilt. No complexity equality, universal impossibility, or performance conclusion is claimed.

## Evidence

Local workspace: C:\code land\clean-rust\experiments\chimera-bci-00-inheritance-v01  
Execution receipt: results/BCI-00-EXECUTION-RECEIPT-V01.json  
Test receipt: results/BCI-00-TEST-RECEIPT-V01.json  
Source pins: SOURCE-MANIFEST-V01.json  
Artifact hashes: ARTIFACT-SHA256-MANIFEST-V01.json  
Scientist handoff: SCIENTIST-HANDOFF-V01.md  
Artifact manifest SHA-256: 215cb8f80e46defeb6a179c8fd8a83cb6a636b39a985516e82375bb9a992eaef

No Greenfield CHIMERA source was modified. This is a shared working Notebook admission and proposed Library metadata, not permanent binary custody, theorem qualification, or production authorization. Stop after BCI-00 pending separate direction for BCI-01.
