# HOLONOMIA-A001 — Negative Results, Cryptographic Guardrails & Topological Limits

Every mathematical ceiling and security boundary of `HOLONOMIA-A001` is recorded explicitly here so zero-key gauge camouflage is never overstated.

## 1. Security Boundary of Zero-Key Camouflage (Partial/Tree Leakage vs Full-Snapshot Readability)

Zero-key vertex gauge camouflage ($U_{ij} \mapsto g_i U_{ij} g_j^{-1}$) is **information-theoretically hiding against any partial/acyclic read** (Crucible 2 proves constructively that all `1,023` edges of a full spanning tree covering all `1,024` vertices can be gauge-fixed to `0`, leaking `0` bits).
- **Crucial caveat:** Because reading a closed loop requires **zero decryption key**, an adversary who captures a **complete, simultaneous snapshot containing all edges of a secret's closed loop** can evaluate the same Wilson loop and read the flux!
- **Real engineering scope:** Zero-key gauge camouflage defeats **partial memory dumps, side-channel single-address reads, uncoordinated snapshots across ticks (where each edge is read at a different camouflage tick!), and spanning-tree leaks** — whereas defeating a full simultaneous memory freeze requires combining `HOLONOMIA` with a secret key (e.g. `PALINDROMIA-V2` keyed physics or secret loop geometry).

## 2. Discrete Stokes' Aggregate-Charge Nullspace (`256 / 256` Confirmed in Crucible 3)

Walking the intact outer perimeter of a dead `6×6` crater (`60` wiped interior edges) recovers the **exact total sum** $S = \sum_{(r,c)\in \text{crater}} f_{r,c} \pmod{256}$ (`256 / 256`), **but cannot distinguish two different interior layouts sharing the same total sum** (`256 / 256` indistinguishable in Crucible 3). Perimeter-only readout resolves aggregate crater charge, not individual interior coordinates.

## 3. Non-Abelian Conjugacy-Class Reduction ($Q_8$: `8` Elements → `5` Gauge-Invariant Classes)

Under arbitrary non-Abelian vertex gauge transformations, a closed Wilson loop transforms by conjugation $W \mapsto g(v_0) W g(v_0)^{-1}$. Thus raw group elements `+i` and `-i` mix under vertex camouflage, reducing the gauge-invariant observable at a single plaquette from `8` elements to **`5` conjugacy classes** (`{+1}, {-1}, {±i}, {±j}, {±k}`), unless the reader shares a common basepoint frame across multiple loops (as in Crucible 4's commutator `[loop_i, loop_j] = -1`).

## 4. Toric Code Logical-String & Gauge-Star Blindness (`0 / 500` in Crucible 5)

Local `2×2` plaquette curvature detects **100% (`1,000 / 1,000`)** of single-edge forgeries, **but has two exact zero-curvature nullspaces**:
- **Single-vertex star flips (`0 / 500`):** Physically identical to a legal vertex gauge transformation — changes `0` secrets and `0` curvature.
- **Full `32`-edge non-contractible torus strings (`0 / 500`):** Leaves every `2×2` plaquette flat while modifying the global torus homology secret (`d = 32` logical distance, identical to Kitaev's toric code!).

## 5. Compact-Torus Gauss Law (Zero Net Global Flux)

On a closed compact `32×32` torus, the sum of all plaquette fluxes is identically `0 (mod 256)`. Every localized secret flux `+f` planted at `(pr, pc)` therefore requires a compensating anti-flux `-f` parked at a designated sink plaquette (e.g. `c = 30`).

Qualification remains **`proposed` / `HOLD` / `ai_only_self_audit`**.
