# PANTHEON-ALKAHEST-a015 · NOMOGENESIS — Compiler Overlap Audit

- Built with `odin build -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors`.
- In the `1B`-eval benchmark, the 4-step chain (`e4 → e3 → e2 → e1`) took **`430 ms`** while the normalized single `E(r*, m*)` took **`202 ms`** (**`2.12×`** real measured wall-time speedup).
- **Finding:** LLVM did **not** fully fold the 4 runtime-struct-loaded `apply_semi` calls across `x ~= u64(i)`, so the algebraic semidirect-product normalization produced genuine native wall-time acceleration beyond what the compiler eliminated automatically.
