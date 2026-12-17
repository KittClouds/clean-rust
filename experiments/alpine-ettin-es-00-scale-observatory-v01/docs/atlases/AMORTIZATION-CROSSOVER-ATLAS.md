# Amortization crossover atlas

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

| Mechanism | Construction | Saving per unit | Break-even | Class |
|---|---|---|---|---|
| Ordinary memo inventory (R = 16384) | 137 s (R cold solves) | ~6.2 s per 2000-query stream vs cold | ~22 streams (~44k queries) | measured, mix-dependent |
| Canonical over ordinary (R = 16384) | +20.6 s canonicalization | ~1.2 s per stream | ~17 streams | measured, mix-dependent |
| Canonical over ordinary (R = 16) | +0.03 s | ~0.8 s per stream | < 1 stream | measured |
| P5 compiled table (A = 8) | 0.59 s compile floor | walk ≈ free | not computed (compile per instance in E) | unresolved |
| Learned proposal A7 s32 (n = 64, c_o = 1 s) | 51.3 s training | 0.44 s per task vs R32 | 116 tasks | measured; dominated by A2 |
| Learned proposal (c_o ≤ 10 ms) | 51 s | ≤ 0 | never | measured |

Amortization crossovers are reported as intervals between measured points, never as interpolated thresholds.
