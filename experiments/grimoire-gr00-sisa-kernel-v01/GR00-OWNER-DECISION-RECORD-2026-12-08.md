# GR-00 · Owner decision record (2026-12-08, prospective)

Status: owner decisions, recorded prospectively. Historical HOLD records are preserved unchanged.

## Packet verification (this record)

- Package: `D:\1Download\GR00-ChatGPT-Reference-with-Packet.zip` (9 files).
- Original specification packet inside the zip, `Pasted text(20261208-053951).txt`: 43,006 bytes, SHA-256 `bc185fb59ac0a6dea3cace9f8ce06bbbe03bc583af667a303613c2dd05947c71`. Matches `REFERENCE-RECEIPT.json`.
- Compared with the frozen packet `GR00-CLEANROOM-SPECIFICATION-PACKET.md` (42,306 bytes, SHA-256 `91d51289…`): the text is identical after stripping carriage returns. The zip copy uses CRLF line endings (700 lines, 700 bytes). The two packets have the same content. This is a line-ending difference only.
- The eight reference files match the hashes in `REFERENCE-RECEIPT.json`. Their content was not changed.

## Owner decisions

1. **Accept the separately authored ChatGPT reference** under a revised independent-implementation requirement. Prior conceptual exposure is disclosed in its README. Absolute clean-room isolation is no longer required. The seven-condition revised requirement is in `GR00-INDEPENDENT-IMPLEMENTATION-GATE-AMENDMENT-PROPOSAL-V01.md`; the owner should confirm it is the intended text.
2. **Unsupported declaration type tokens are fixture format errors, exit 2.** This resolves the reported contract contradiction. The reference already does this (see `preflight`, `DOMAIN` and `PREDICATE` type checks).
3. **Run the three-way differential** against the existing development populations.
4. **Reconcile actual computational discrepancies** against the governing mathematical specification.
5. **After the remaining semantic requirements pass,** proceed with the previously authorized terminal conformance and benchmarks. This is not authorized yet.

## Scope limits (owner direction)

- Stop pursuing local LLMs, private inference, AppContainer infrastructure, API provisioning, writer gateways and further author-isolation mechanisms. They are not GR-00 qualification requirements.
- Do not weaken mathematical correctness. Do not conceal failed tests. Preserve the HOLD records.
- The kernel remains formally on HOLD until the revised requirements are met and the three-way comparison has run.
