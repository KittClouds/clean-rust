# REFINERY III · A1-P native transfer

## Scope

A1-P was transferred as an opt-in, feature-gated serving treatment over the existing raw-exact GNRF v1 persistence. It uses exact IEEE-754 bit-pattern dictionaries and packed posting codes. It does not change retrieval mathematics or serialized file bytes.

## Exactness

Six alternating paired blocks used the same SCALE100K population, generation manifest and frozen 160-query schedule, after 32 warmup queries per block. All result digests, warmup digests, source identities, generation identities and artifact hashes matched. Open-time source-builder calls were zero. The 7,120-check W1-H / IDX-P1 compiled-open golden suite passed with zero mismatches.

## Tradeoff

| Measure | Raw C0 | A1-P | A1-P change |
|---|---:|---:|---:|
| Compact serving capacity | 145,754,445 B | 126,525,227 B | −19,229,218 B |
| Adjusted post-write live bytes | 117,943,149 B | 98,745,083 B | −19,198,066 B / −16.3% |
| Post-query private bytes | 212,238,336 B | 179,494,912 B | −32,743,424 B |
| Query p50 | 4.688 ms | 6.101 ms | +30.6% |
| Query p95 | 6.733 ms | 10.997 ms | +59.8% |
| Query p99 | 7.834 ms | 12.119 ms | +45.8% |
| Compiled open median | 1.864 s | 2.023 s | +8.5% |

Percentiles are nearest-rank per run and medians over six alternating paired blocks. The latency increases are material and must remain visible.

## Disposition

A1-P is a memory-specialized candidate for workloads that value lower retained allocation enough to accept slower queries and somewhat slower activation. It is not the default, not a general-purpose winner, and not a persistent-size reduction. Keep raw C0 as the general-purpose incumbent.

## Evidence

measurements/scale100k-native-a1p-paired-summary-v02.json. The retained 282,103,911-byte GNRF v1 artifact has SHA-256 d18490bde97f46999333f5fc9c65cff7c746f9f7dccd327dd28a096a27b68d0c for both serving treatments.
