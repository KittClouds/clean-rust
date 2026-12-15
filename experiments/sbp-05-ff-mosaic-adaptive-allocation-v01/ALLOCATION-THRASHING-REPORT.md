# Allocation Thrashing Report (`H < H*`)

Fast-oscillating stream (`W07_oscillating_fast_H10`, `H=10 < H*`) where switching cannot pay off its migration + warmup cost:
- `C05_naive_instant_switch`: `L_T = 937.08`, switches = `199.0` (severe thrashing!).
- `C08_cost_aware_online_192B`: `L_T = 220.73`, switches = `10.1` (anti-thrash oscillation penalty doubles effective `H*` and holds steady!).
- `C02_fixed_CFG5_hybrid`: `L_T = 84.87` (zero-switch baseline wins when true period < break-even!).
