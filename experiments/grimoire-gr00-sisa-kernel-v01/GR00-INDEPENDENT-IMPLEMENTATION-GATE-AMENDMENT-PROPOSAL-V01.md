# GR-00 · Proposed amendment: proportionate independent-implementation gate (V01)

Status: **PROPOSED, NOT IN FORCE.** Takes effect only when the owner confirms it in writing. Until then, the H11 clean-room requirement stands as pinned.

Origin: owner message during the H11 session, 2026-12-08. The owner asked to replace the absolute clean-room requirement with the proportionate requirement below.

## 1. Proposed requirement

An independent reference qualifies for differential comparison when all seven conditions hold:

1. **Separately authored source code.** The reference is written by a process that did not write the candidate implementation.
2. **No copying or consultation of candidate implementation code.** The author has not read the candidate implementation source during reference authoring.
3. **Derivation from the normative specification.** The reference is derived from the frozen normative specification, identified by its SHA-256.
4. **Reference source locked before differential comparison.** The reference's source hashes are recorded before any comparison with the candidate.
5. **Explicit disclosure of prior conceptual exposure.** The author discloses what it saw before authoring: architecture discussion, development summaries, contracts, or other material.
6. **Independent expected-result fixtures.** Expected results come from a source other than the reference author. Where the author writes the tests, the expected values are not independent.
7. **Full reconciliation of discrepancies.** Every disagreement between reference and candidate is classified and resolved before a verdict. Nothing is dropped.

## 2. What the amendment does not do

- It does not mark any existing reference as qualified. Each candidate must be checked against the seven conditions on its own record.
- It does not relax the frozen packet. Condition 3 requires the frozen packet, identified by its hash.
- It does not decide the ten interpretation decisions in packet section 14. Those still need owner confirmation before any reference is final.

## 3. Open points for the owner

- **Proportionality threshold.** Define what counts as material prior exposure under condition 5. A reference that saw development summaries is not the same as one that saw candidate outputs.
- **Who can write expected-result fixtures** under condition 6, given the same conversation or model cannot author both the implementation and its tests.
- **Whether a non-independent reference can still be used**, for example as exploratory evidence labelled as such, and never as a qualifying oracle.

## 4. Current candidate against the proposed conditions

Reference: ChatGPT-authored Python candidate, disposition `CHATGPT_REFERENCE_DRAFT_NOT_H11_CLEANROOM_QUALIFIED`, receipt `REFERENCE-RECEIPT.json` (received 2026-12-08).

| # | Condition | Status | Evidence |
|---|---|---|---|
| 1 | Separately authored | Met | Authored in a separate conversation. |
| 2 | No candidate code consulted | Met, per disclosure | README states that no Rust or Python implementation source was read. |
| 3 | Derived from the frozen specification | **Open** | The receipt binds a 43,006-byte pasted packet (`bc185fb5…`). The frozen packet is 42,306 bytes (`91d51289…`). The diff is pending. |
| 4 | Source locked before comparison | Met | Hashes recorded in the receipt. Re-verified in isolation on 2026-12-08. |
| 5 | Exposure disclosed | Met, but material | README discloses that the author saw the architecture discussion, development summaries and contracts. |
| 6 | Independent expected-result fixtures | **Not met** | Tests were written in the same conversation as the runner, and one expected value was changed after a failure. |
| 7 | Full reconciliation | Not started | No candidate differential has been run. |

Reproduction check (isolated copy, 2026-12-08): 22 of 22 tests pass, and `example.gr00` reproduces `example-output.txt` byte for byte.
