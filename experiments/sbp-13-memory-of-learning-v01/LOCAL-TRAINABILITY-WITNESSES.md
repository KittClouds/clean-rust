# LOCAL TRAINABILITY WITNESSES (`Stage A1`)

- `S1=(1,0,0)` init grads `(gb, gc)=(-0.0, -0.0)` -> `f_final(e2)=0.0` (anchor `f(e1)=1.0`).
- `S2=(1,0,1)` init grads `(gb, gc)=(-1.0, -0.0)` -> `f_final(e2)=0.934028`.
- Causal Rescue (`c<-1` on `S1`): pre-learn `f(e2)=0.0`, post-GD `f(e2)=0.934028` vs Sham (`c=0`) `0.0`.

## Ellipsoid Support Function vs Radial Reachability (`r=2.0`)
| Coord | sigma | Support `r ||N^T Jt^T u||` | Radial `r * sigma` |
|---:|---:|---:|---:|
| e_0 | 1.00 | 2.0000 | 2.0000 |
| e_1 | 0.30 | 0.6000 | 0.6000 |
| e_2 | 0.03 | 0.0600 | 0.0600 |
| e_3 | 0.00 | 0.0000 | 0.0000 |
