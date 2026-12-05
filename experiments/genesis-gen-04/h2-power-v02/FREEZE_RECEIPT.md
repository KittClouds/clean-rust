# GEN-04 H2 Power Engineering v02 — qualification freeze

**Freeze state:** `CANDIDATE_AND_QUALIFICATION_CONTRACT_FROZEN`
**Freeze time:** 2026-11-28, before the fresh qualification command.
**Authority boundary:** synthetic-only. This is not prospective admission.

## Frozen items

- Candidate: stratified bounded empirical-Bernstein bound (SEBB) on paired
  world-level RU differences; variational intersection-union test (IUT), with
  continuous threshold enclosure, fixed development thresholds `0.30`, and
  no Bonferroni adjustment over thresholds.
- Population weights, 18-cell allocation, IID-with-replacement assumptions,
  fixtures, effect sizes, pairings, seeds, repetition count, Wilson screens,
  power gates, and decision rule: `PREREGISTRATION.md`.
- Fresh qualification repetitions: 2,000 per fixture and each total
  `120, 300, 600, 900, 1,200`.
- Fresh qualification output path:
  `experiments/genesis-gen-04/h2-power-v02/results/qualification/`.
- Release executable built with Rust 1.96.0, placed on the designated D: target;
  executable SHA-256:
  `D9ED25B381630C107FFAC24E712E9D1E847EDFD4E56A48D107D5D6AEF29EE4C0`.

## Frozen source and contract digests

| Artifact | SHA-256 |
|---|---|
| `PREREGISTRATION.md` | `FB67DB0C0720D5547D90EDB3D19EFD9526BEC45689A6A13AC7EFBE3AB792D182` |
| `Cargo.toml` | `9CCB82F8353B4EA374B20F4CCA7EF3A8FF48B9CF0C2FC8D1679D675ADDA6792C` |
| `src/main.rs` | `C1E39860292BA0429F512E14E1F084E6411EF8678E9A0C7E3B70A478D8BC57B8` |
| `src/math.rs` | `5B181A9B41865B4F73330631791512C457BA7186AD54CF9B7F4E0F60C656F75E` |
| `src/dgp.rs` | `CC4993973F59ECAA4BBB3BC9D979F0495A635385A13A76BB6E913370B2F5816E` |
| `src/run.rs` | `0CF585222E0584D2138B5CE40774BCE35A4410C2FF8E6F5EBB8122D005D9B506` |
| Canonical V02.1 `stats_lock.rs` (read-only identity check) | `17D0FA92048487C50078C8509605C5B8ECD115AE7D60CC442949B81D66FA626F` |
| Preserved V02.2 wild-bootstrap candidate source | `C7803E78E0541FEF5D1B67EBACC18D25A024FB711EBE55E1E4A8E67722865848` |

## Prequalification checks

- Unit tests: 11 passed, 0 failed.
- Release development smoke: 120 repetitions per fixture at N=120 and N=1,200.
- Development output repeated independently; both CSV receipts have SHA-256
  `69186D68C4126811EE68B7BAD1583E915DAB524E2ECDD0C48DA850E03844A2C8`.
- Smoke evidence is development-only and is excluded from qualification
  denominators. Its low power did not alter the candidate, fixtures, gates,
  or qualification repetition count.

No edits to frozen source, contract, candidate, fixtures, or gates are permitted
after this receipt. Any needed correction requires a new candidate generation
and a fresh qualification seed namespace. Qualification outcomes are not yet
available at the time of this freeze.
