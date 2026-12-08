# GR-00 · R2 comparison, attempt 3 (after owner decision B5)

Verdict: **`GR00_SISA_K0_HOLD`**. The only open item before readiness is reference revision R3.

## Owner decision B5 (2026-12-08)

Asked whether a proposition form where a term belongs should be `TypeMismatch:TYPE_TERM`, the owner replied "Yes, type mismatch". Applied to the Rust candidate and the v03 reference.

## Evidence

| Check | Result |
|---|---|
| fmt, clippy `-D warnings`, tests | pass, 119 tests |
| A = B | every population and the fuzz |
| A = R2, byte for byte | v02, v03, h03, h10 binders, multi-context; v01 same format error |
| A against R2, differences | h01 and four probes: domain member order only (decision B1, awaits R3) |
| Fuzz, 5,856 mutants | 34 lines differ, all rejected on both sides; apparent multi-fault inputs (decision B4), not each checked |
| Defect injection | control pass, 15 of 15 detected (`DEFECT-INJECTION-RECEIPT-V05.json`) |
| Source manifest | `manifests/hardening/GR00-R2-SOURCE-MANIFEST.json`, 195 files, verify pass |

Receipts: `GR00-THREEWAY-R2-A003.json`, `GR00-R2-PROBES-A003.json`.

## R3 request

> Order literal domain members by value, not token bytes: bool false before true; i64 and u64 numerically; str by decoded UTF-8 bytes. Entity members stay ordered by identifier bytes. Apply the order to storage, the registry digest, FIND iteration and FIND output. Change nothing else, and add tests for u64 2/9/10 and the empty string.

R2 already agrees on decisions B2, B3 and B5 for the cases tested here.
