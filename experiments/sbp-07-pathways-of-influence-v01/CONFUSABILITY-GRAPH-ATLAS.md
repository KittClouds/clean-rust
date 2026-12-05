# Confusability Graph Atlas (`SBP-07 Stage A3`)

- **Full Cartesian Support (`F(x, r, w)`):** Equivalence partitions give `4` behavioral classes (`ceil(log2 4) = 2` bits).
- **Correlated `C5` Odd-Cycle Support:** Vertices `0..4`, edge context `r in E(C5)` -> `chi(C5) = 3` (`2` fixed bits; shared decoder `15 B`), decoded `10/10`.
- **Best `1`-bit `2`-Coloring Upper Failure:** Max edge identification = `0.80` (`4/5` edges).
- **Key Principle:** Restricted confusability non-adjacency is **not** transitive equivalence (`0~2` and `2~4`, yet `(0,4) in E(C5)`!).
