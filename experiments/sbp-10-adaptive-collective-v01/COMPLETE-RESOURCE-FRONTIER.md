# COMPLETE-RESOURCE-FRONTIER · FIREFLY XII (`SBP-10`)

| Mode | K=4 Persist B | K=4 Peak B | K=8 Persist B | K=8 Peak B | Stationary Step Loss (`F1` Sched+Inq) | Crossover Step Loss (`F2` Fixed) | Conflicting/Fault Note |
| --- | ---: | ---: | ---: | ---: | --- | --- | --- |
| `M0_sparse_exact` | 592 | 832 | 1152 | 1344 | `low` (`0.00723` `D` spar) | `0.46981` (`D`) | Capacity overflows under dense multi-role bursts |
| `M1_compact_shared` | 544 | 768 | 1824 | 2080 | `0.01858` (`D`) | `0.18794` (`D`) | Shared common copy blast (`K^2 p(1-p)`) on fault bursts |
| `M2_grouped_cow` | 768 | 1088 | 2432 | 3072 | `0.00461` (`F1+inq`) | **`0.07375`** (`F2+inq`) | Best all-round fixed baseline; blocked only if peak cap `<= 1 KiB` (`F4`) |
| `M3_isolated_tmr` | 1280 | 1664 | 3840 | 4992 | `0.03926` (`D`) | `0.04279` (`D`) | Strongest fault tolerance; heavy byte footprint |
