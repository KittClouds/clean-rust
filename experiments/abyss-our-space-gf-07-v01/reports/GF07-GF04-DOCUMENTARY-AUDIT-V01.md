# GF-07 GF-04 documentary audit · V01

## Reconciled contract and evidence

GF-04's frozen V03 evidence contract binds source identity, generation, units, query, arithmetic, permitted distance path, full population coverage, deterministic tie handling and delivered evidence. The historical synthetic review reports 28 fixtures (n through 16,384, d through 64), 56 top-10 sets, 168 block certificates, 135,274,496 interval-containment checks and zero reported invalid deliveries. Its original economics identify direct exact scan as the winner on the frozen workload.

The historical V02 verifier covered raw scores and bitplane blocks but did not execute compatible live bound intersections. V03 added 151,424 intersections with source/generation/unit/score-contract equality checks. This audit therefore treats V03 as the operative receipt and records V02's narrower coverage; it does not broaden the claim.

## Corrected execution lineage

- `replay_gf04_verifier.py` V01 failed before starting the verifier because its relative import path omitted `experiments`; the captured stderr is preserved.
- `replay_gf04_verifier_v02.py` imported the original verifier unchanged, copied 28 input fixtures byte-for-byte (15,701,504 bytes of bitplanes), and redirected outputs to the isolated GF-07 results directory.
- The replayed receipt SHA-256 equals the historical receipt: `9d78cb6422642f8772eba18e84bdab0c035be7d32f9099f97d75eb7d9729db2b`.
- Replay: 151,424 objects/compatible intersections, 56 top-k queries, 168 block certificates, 135,274,496 interval checks, zero mismatches and zero invalid/mismatched evidence deliveries. Elapsed verifier time was 46.895 s; process-tree peak was about 196.5 MB.

## Disposition

The V03 synthetic receipt is reproduced exactly. The verifier uses separate NumPy int64 score calculation, Python arbitrary-precision bound/ranking checks and an independent packed-bit decoder. The upstream producers remain shared artifacts under audit; this replay does not establish upstream encoder independence, physical I/O savings, cold-cache performance, archive completeness or production qualification. Qualification remains HOLD.
