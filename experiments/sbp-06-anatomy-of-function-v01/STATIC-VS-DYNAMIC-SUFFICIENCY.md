# Static vs Dynamic Sufficiency Report (`SBP-06 Stage A3`)

- `A3` static sum requires only `3` equivalence classes (`(0,1) ~ (1,0)`), yet maintaining exact online sum across `SHIFT_APP_0` on `(0, 1, 2)` forces deterministic transition closure error = `0.25` (`1/4` states!).
- Adding the `1`-bit `newest_bit` (`b1`) boundary distinction restores `4` exact behavioral classes with `0` closure errors (`C3-03` established).
