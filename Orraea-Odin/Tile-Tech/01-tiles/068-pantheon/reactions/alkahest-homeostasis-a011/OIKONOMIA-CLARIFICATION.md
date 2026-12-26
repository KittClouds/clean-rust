# OIKONOMIA (`alkahest-oikonomia-a010`) — Coverage & Stride-Aliasing Clarification

`alkahest-oikonomia-a010`'s native `50M`-step loop used:
- Function index: `idx = step & 1023` (`N = 1024`)
- Decision gate: `(step & 31) == 0` (stride `s = 32`)

By the cyclic coverage law, the reachable population size is:

$$\frac{N}{\gcd(N, s)} = \frac{1024}{\gcd(1024, 32)} = \frac{1024}{32} = 32 \text{ slots (3.125\% of } N\text{)}$$

With half having positive utility (`16` slots × `256 B` = `4,096 B`), persistent memory never approached the `65,536 B` hard cap (`6.25%` utilization), so **genuine native resource contention and price inflation were not triggered** in that loop.

In `HOMEOSTASIS-a011`:
- `C03` retains this exact aliased schedule (`s = 32`, reachable `32/1024`) as a **negative control**.
- `H01` uses a **coprime stride** (`s = 37`, `gcd(1024, 37) = 1`, reachable `1024/1024 = 100.0%`) and independently verifies visitation before large-scale benchmarking (`COVERAGE-RECEIPT.json`).
