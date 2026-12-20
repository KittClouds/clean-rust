# ROB-01B Fixed Candidate Menu Manifest v01

The menus are the decisions in `inputs/rob01b_packets.json`, frozen before audit measurement. Each decision is a
query operand `a`, a candidate operand `b` (as it appears in text), a candidate occurrence `cand_sid`, and a query scope and time.

## Provenance of the menus

- All candidates are evaluator-supplied controlled cases. None come from ROB-01A discovery. This is declared under the directive's
  §8 rule: evaluator-supplied verification cases isolate specific semantic distinctions and are not discovered candidates.
- No accessibility improvement is claimed for any candidate in this menu.
- Within each root, every verifier arm receives the same decisions and the same packet. No candidate removal, reordering, or delivery effects.

## Counts

| Partition | Roots | Strata | Decisions |
|---|---:|---:|---:|
| development | 36 | 12 x 3 | 149 |
| audit | 36 | 12 x 3 | 151 |
| total | 72 | 12 | 300 |

## Frozen identities

- packets: `inputs/rob01b_packets.json`, sha256 `5adfcab8ec3159ddfbb257db189a4ad0907dff073d7a203668ef56e263fe0423`
- generator: `instruments/rob01b_generate.py`, sha256 `06a39a134a8c91a80e134a46671f1b12539ba7e35be3885e853f5bd128094e95`
- full freeze hashes: `receipts/ROB01B-FREEZE-RECORD.json`

## Menu variants per stratum

Within each stratum the audit and development roots differ by entity prefix, namespace, family and topic vocabulary,
and by root variant (presence of authorisations). See `ROB01B_SOURCE_FAMILY_MANIFEST_V01.md` for the per-stratum variant rules.
