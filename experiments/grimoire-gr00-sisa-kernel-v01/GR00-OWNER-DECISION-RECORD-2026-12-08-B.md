# GR-00 · Owner decisions after the R2 comparison (2026-12-08, prospective)

The owner replied "Yes, accept all four" to the recommendations in `GR00-THREEWAY-RECONCILIATION-R2.md`. Historical receipts are unchanged. The frozen packet is unchanged; where it differs, this record governs.

1. **Domain member order is by value:** bool false before true; i64 and u64 numerically; str by decoded UTF-8 bytes; entity members by identifier bytes. It applies to storage, the registry digest, `FIND` iteration and `FIND` output. Supersedes packet 6.3's token-byte rule. The reference needs revision R3.
2. **A term form where a proposition belongs is `TypeMismatch:TYPE_TERM`.**
3. **A bare reserved word is `InvalidExpression:SYNTAX`.** A reserved head is the first element of a compound expression (amendment 04).
4. **An input with several faults must be rejected; which code is reported is not specified.** Every terminal invalid case carries exactly one fault, and its code is compared.
