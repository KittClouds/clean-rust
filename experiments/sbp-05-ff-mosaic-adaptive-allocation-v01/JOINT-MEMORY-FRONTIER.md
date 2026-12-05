# Joint Persistent + Peak Working Memory Frontier (`SBP-05 Stage C`)

- When `peak_cap == B` (`1x`) at `B <= 4,096 B`, `CFG_7_DENSE_DUAL_GROUP_OR` (`2,704 B` persistent / `6,800 B` peak) is **strictly inadmissible**.
- At `2x peak` (`8,192 B`) with `B = 4,096 B`, `CFG_7` becomes admissible and leads on `W04_high_collision`.
- Zero safety or capacity breaches observed across all `7440` paired episodes: `True`.
