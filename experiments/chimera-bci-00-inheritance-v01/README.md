# CHIMERA BCI-00 — The Inheritance Chamber

Campaign: chimera-bci-00-inheritance-v01  
Status: A and B admitted for bounded synthetic reference use; C unavailable.  
Scientific qualification: HOLD.

This isolated workbench reconciles the exact R02 source pins in SOURCE-MANIFEST-V01.json and implements the BCI-00 witness contract only.

## Instruments

- A is a dense integer statevector using unnormalized Hadamard butterflies, reversible basis permutations, and signed Z phases.
- B enumerates explicit Hadamard paths with independent tuple-state transitions, accumulates signed counts only at terminal outputs, and compares the complete signed vector with A.
- C is the proposed Qiskit Aer CPU statevector cross-check. It is unavailable because Qiskit and Qiskit Aer are not installed. No network install or cloud run was attempted.

The canonical basis convention is little-endian: q0 is the least significant bit. Input is the all-zero basis state. Gates are chronological H, X, Z, CX, CCX. Boolean acceptance predicates support const, bit, not, and, or, xor.

The bounded admission contract is n <= 12, h <= 16, and at most 65,536 explicit paths. Allocation and process memory are not hard-capped. The 65,536-path edge was exercised. This does not support performance or hardware portability claims.

## Reproduction

From this directory:

    python verify_bci00.py
    python -m unittest discover -s tests -v

Only Python's standard library is used. Results are written to results/BCI-00-EXECUTION-RECEIPT-V01.json.

## Scientific boundary

The admitted instruments verify exact finite synthetic circuits and their declared output predicates. They do not establish PromiseP=PromiseBQP or any general complexity-theoretic equality. Scientist review notes are predecessor evidence, not local implementation receipts. The Project CHIMERA short ID note_5f708c52ff224daa remains unresolved as an exact R02 source and is recorded as such.

The original Greenfield CHIMERA implementation is a separate project and was not changed.
