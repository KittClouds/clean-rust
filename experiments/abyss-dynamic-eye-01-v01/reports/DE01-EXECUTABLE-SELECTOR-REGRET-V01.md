# DE-01 Executable Selector Regret

Each frozen selector sees only initial candidate intervals, acquisition costs, setup groups and exact scores acquired through the permitted source interface. The ex-post oracle separately sees realized scores and fixed winning membership; selectors are checked not to receive those values. The oracle uses the independent-interval-box, additive-cost model and is an ex-post lower bound.

| Population | Candidates | Ex-post lower bound | Fixed ID cost (+regret) | Widest interval | Unresolved comparisons | Cost-aware ambiguity | Setup-aware |
|---|---:|---:|---:|---:|---:|---:|---:|
| DEV | 82 | 19 | 648 (+629) | 727 (+708) | 35 (+16) | 36 (+17) | 42 (+23) |
| SELECT | 575 | 35 | 5200 (+5165) | 4242 (+4207) | 40 (+5) | 40 (+5) | 49 (+14) |
| SCALE-4096 | 2375 | 71 | 19447 (+19376) | 18172 (+18101) | 82 (+11) | 86 (+15) | 94 (+23) |
| STRESS | 9429 | 83 | 82000 (+81917) | 76946 (+76863) | 105 (+22) | 105 (+22) | 117 (+34) |

All five policies per scale return the same exact ordered top-k scores and IDs; total 20 policy-scale results preserve exact parity. The ex-post oracle has regret zero by definition and is not an executable method.

Detailed policy costs, exact source reads, logical bytes, policy CPU and setup fees:

| Scale | Policy | Reads | Logical bytes | Integer cost | Setup | Regret | CPU ms |
|---|---|---:|---:|---:|---:|---:|---:|
| DEV | fixed-id-order | 72 | 4608 | 648 | 0 | 629 | 1.290 |
| DEV | widest-interval | 80 | 5120 | 727 | 0 | 708 | 1.464 |
| DEV | unresolved-comparison-count | 5 | 320 | 35 | 0 | 16 | 0.057 |
| DEV | cost-aware-ambiguity | 6 | 384 | 36 | 0 | 17 | 0.072 |
| DEV | setup-aware-ambiguity | 6 | 384 | 42 | 6 | 23 | 0.094 |
| SELECT | fixed-id-order | 564 | 36096 | 5200 | 0 | 5165 | 62.711 |
| SELECT | widest-interval | 467 | 29888 | 4242 | 0 | 4207 | 59.982 |
| SELECT | unresolved-comparison-count | 7 | 448 | 40 | 0 | 5 | 0.894 |
| SELECT | cost-aware-ambiguity | 7 | 448 | 40 | 0 | 5 | 0.894 |
| SELECT | setup-aware-ambiguity | 7 | 448 | 49 | 9 | 14 | 0.955 |
| SCALE-4096 | fixed-id-order | 2134 | 136576 | 19447 | 0 | 19376 | 1136.696 |
| SCALE-4096 | widest-interval | 1995 | 127680 | 18172 | 0 | 18101 | 1010.173 |
| SCALE-4096 | unresolved-comparison-count | 12 | 768 | 82 | 0 | 11 | 5.621 |
| SCALE-4096 | cost-aware-ambiguity | 13 | 832 | 86 | 0 | 15 | 7.189 |
| SCALE-4096 | setup-aware-ambiguity | 12 | 768 | 94 | 12 | 23 | 7.045 |
| STRESS | fixed-id-order | 9114 | 583296 | 82000 | 0 | 81917 | 21403.306 |
| STRESS | widest-interval | 8546 | 546944 | 76946 | 0 | 76863 | 26637.024 |
| STRESS | unresolved-comparison-count | 10 | 640 | 105 | 0 | 22 | 22.850 |
| STRESS | cost-aware-ambiguity | 10 | 640 | 105 | 0 | 22 | 55.682 |
| STRESS | setup-aware-ambiguity | 10 | 640 | 117 | 12 | 34 | 37.735 |

The interval-radius rule is a frozen synthetic rule, not an empirical decoder. The max-cut result is exact only for the stated independent interval-box, fixed-membership, additive acquisition model; correlated domains, partial refinement, output/evidence costs, and shared setup-cost optimization need separate references.
