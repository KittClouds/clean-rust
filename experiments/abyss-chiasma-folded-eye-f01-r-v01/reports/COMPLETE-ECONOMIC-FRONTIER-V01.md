# Complete economics frontier (bounded kernel evidence)

The JSON companion records all three populations, 24 paired rounds, p50/p95 timings, logical products, 72-byte cached accumulator, source bytes, and initial exact acquisition. The measurements cover warm resident update kernels only.

DEV has no favorable per-update economics; incremental p50 is 200 ns slower. SELECT has equal p50 but a 100 ns worse incremental p95 and a measured 1 us initial acquisition. STRESS has a 100 ns lower incremental p50 and 17.5 us lower observed p95, with 0.7 us initial exact acquisition. Under a simple p50-only arithmetic, a 0.7 us fixed acquisition divided by 0.1 us per-update difference is about seven updates; this is only a conditional kernel estimate, not a validated lifecycle break-even because construction, source reads, checking, mutation, evidence delivery and storage were excluded.

The final exact resource totals are maintained in `resource/RESOURCE-LEDGER-V01.json`; per-run admissions, measurements, failures and conservative debits are in `resource/USAGE-LEDGER-V01.jsonl`. The largest sampled process RSS in the journal is below 20 MB. RSS samples are observations; the campaign guard applies its 2 GiB job limit. D: was the admitted target because G: was unavailable; no G: writes occurred.
