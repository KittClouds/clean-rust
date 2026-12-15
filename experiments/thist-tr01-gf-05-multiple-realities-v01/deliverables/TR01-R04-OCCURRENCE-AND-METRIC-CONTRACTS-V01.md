# R04-C · Occurrences and what a distance is allowed to mean

Campaign `thist-tr01-gf-05-multiple-realities-v01` · exploratory research · authority: proposed · qualification: HOLD · review: AI only

Evidence: `results/r04b.json` (occurrences), `results/r04c.json`, controls c08-c13. Regenerate with `scripts/build_deliverables.py`.

## Occurrences without unfolding

A serial diamond has 3k+1 identities and 2^k root paths. An occurrence is addressed by (identity, path rank); the path is decoded on demand.

| diamonds | identities | paths to the last element | unfolded occurrences | implicit bytes | decode ns | round-trip failures |
|---|---|---|---|---|---|---|
| 1 | 4 | 2 | 5 | 64 | 238.25 | 0 |
| 4 | 13 | 16 | 61 | 208 | 273.2 | 0 |
| 10 | 31 | 1024 | 4093 | 496 | 519.6 | 0 |
| 20 | 61 | 1048576 | 4194301 | 976 | 573.25 | 0 |
| 40 | 121 | 1099511627776 | 4398046511101 | 1936 | 1058.0 | 0 |
| 80 | 241 | 1208925819614629174706176 | 4835703278458516698824701 | 3856 | 2297.55 | 0 |
| 120 | 361 | 1329227995784915872903807060280344576 | 5316911983139663491615228241121378301 | 5776 | 2998.6 | 0 |
| 130 | 391 | exceeds u128: reported as none | - | 6256 | - | 0 |

## A product distance over whatever two items share is not a metric

With factors `A=(0,?,0)`, `B=(0,0,?)`, `C=(?,0,10)`, the shared-factor distances are [0.0, 0.0, 10.0]: the triangle inequality fails.

| share of factors missing | ordered triples | triangle violations |
|---|---|---|
| 0.0% | 1728000 | 0 |
| 10.0% | 1728000 | 40270 |
| 30.0% | 1728000 | 175936 |
| 50.0% | 1728000 | 349578 |

## Several occurrences per identity

Closest-pair distance on `{0}`, `{1, 99}`, `{100}` gives [1, 1, 100]; Hausdorff gives [99, 99, 100].
On 1,000,000 random triples closest-pair broke the triangle inequality 228,570 times and Hausdorff 0 times.
Hausdorff is a metric on **sets of positions**, not on identities: two identities with the same positions are at distance 0.

## Absence

Truncating every factor at λ and giving an absent factor distance λ keeps the triangle inequality but changes distances between present items.
The anchored extension, distance λ + d(x, origin) to "absent", keeps it and changes none.

| extension | λ | present pairs | present pairs altered | triangle violations |
|---|---|---|---|---|
| truncated | 0.25 | 44850 | 42625 | 0 |
| anchored | 0.25 | 44850 | 0 | 0 |
| truncated | 0.5 | 44850 | 37769 | 0 |
| anchored | 0.5 | 44850 | 0 | 0 |
| truncated | 1.0 | 44850 | 24393 | 0 |
| anchored | 1.0 | 44850 | 0 | 0 |
| truncated | 2.0 | 44850 | 3471 | 0 |
| anchored | 2.0 | 44850 | 0 | 0 |
| truncated | 4.0 | 44850 | 0 | 0 |
| anchored | 4.0 | 44850 | 0 | 0 |

The admissible one-point values are exactly those with `|f(x) − f(y)| ≤ d(x,y) ≤ f(x) + f(y)` (Katětov);
the condition agreed with a direct triangle check in all 20,000 random cases.

The implementation returns different results, never a number that hides the difference: exact, bounded, conditional lower bound, or outside the contract.
An inapplicable factor is outside the contract; unknown and stale factors are never silently treated as absent.

## Bounds for factors not yet acquired

4000 items, 4 factors, 200 nearest-neighbour queries.

| sketch values per factor | share of factors acquired | unsound bounds | nearest-neighbour errors |
|---|---|---|---|
| 0 | 37.2% | 0 | 0 |
| 1 | 9.2% | 0 | 0 |
| 4 | 0.1% | 0 | 0 |
| 8 | 0.0% | 0 | 0 |
| 16 | 0.0% | 0 | 0 |

**Scope:** in two dimensions a sketch of 4 or more values is larger than the point itself. This shows the bounds are sound, and pays off only where a factor is expensive to fetch.

## Different relations do not compose by union

Over 5000 pairs of random strict orders the union had a cycle 3628 times; the intersection was never anything but a strict order.
