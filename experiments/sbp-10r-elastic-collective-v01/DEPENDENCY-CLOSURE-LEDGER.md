# DEPENDENCY CLOSURE LEDGER (`Stage A2`)

Iterated fixed-point closure $\operatorname{cl}(U) = \operatorname{lfp}(X \mapsto U \cup \bigcup_{x \in X} \operatorname{dep}(x))$ across `K=4` computational groups:

| Topology | Seed Group(s) | 1-Hop Adj | Iterated Closure $\operatorname{cl}(U)$ | Closure Size | Locality Ratio | Unaffected Groups | Iterated > 1-Hop |
|---|---|---|---|---:|---:|---|---|
| `independent` | `[0]` | `[0]` | `[0]` | `1` | `0.25` | `[1, 2, 3]` | `False` |
| `sparse_dep` | `[0]` | `[0, 1]` | `[0, 1]` | `2` | `0.50` | `[2, 3]` | `False` |
| `chain_dep` | `[0]` | `[0, 1]` | `[0, 1, 2]` | `3` | `0.75` | `[3]` | `True` |
| `shared_factor` | `[0]` | `[0, 1, 2, 3]` | `[0, 1, 2, 3]` | `4` | `1.00` | `[]` | `False` |
