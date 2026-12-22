# `WARPER-LAB-a001` — Results Report (`proposed` / `HOLD`, AI-only self-audit)

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `warper-lab-a001`
- **Package:** `Orraea-Odin/warper-lab/` (`package warper_lab`, Odin `dev-2026-12-nightly:709b1cf`, `-o:speed -microarch:native -vet`, bounds checks ON)
- **Authority / Disposition / Review:** `proposed` / `HOLD` / `ai_only_self_audit` (not human-adjudicated, not independently verified, not production-promoted)
- **Binary:** `G:/warper-lab-target/warper_lab_a001_cli.exe` (`543,232` B, SHA-256 `c8be3608ef9b66607f3a9229dd137c3e3ddd51e85c058b18d4c402b1c94a477a`)
- **Dual-Pass Determinism:** `RUN-01 == RUN-02` = `b7f253d3ad7693a910a2dd1256bf7823ad2c3da0a03c1ca237727447c4190693`

---

## 1. Resolution of the Owner's `pi_AND` / `pi_OR` Mathematical Seam Catch

In [`Orraea-Odin/jesternomics-a002/src/jn2_warper.odin`](../../../jesternomics-a002/src/jn2_warper.odin) lines **372–386**:

- `hom_and_admitted` tested **projection** `pi_AND(x) = x & g` for raw XOR-homomorphism: `(x ^ y) & g == (x & g) ^ (y & g)` -> **`true`**.
- `hom_or_refused` tested **a different projection**, `pi_OR(x) = x | g`, for raw XOR-homomorphism: `(x ^ y) | g == (x | g) ^ (y | g)` -> **`false`** (on bits where `g = 1`, LHS = `1`, RHS = `1 ^ 1 = 0`), so `!or_ok = true`.

The owner's mathematical identity check is confirmed by `warper-lab-a001`'s live `seam_audit`:

| Identity | Result | Notes |
| --- | --- | --- |
| `(x & y) & g == (x & g) & (y & g)` | `true` | `AND` survives raw under `pi_AND` |
| `(x \| y) & g == (x & g) \| (y & g)` | `true` | `OR` survives raw under `pi_AND` |
| `(x ^ y) & g == (x & g) ^ (y & g)` | `true` | `XOR` survives raw under `pi_AND` |
| `(~x) & g == ~(x & g)` | `false` | Transforms to relative complement `g ^ u` (cost `1`) |
| `(x ^ y) \| g == (x \| g) ^ (y \| g)` | `false` | Why `jn2_warper.odin` refused raw `pi_OR`; transforms to `(u ^ v) \| g` (cost `2`) |
| `(x & y) \| g == (x \| g) & (y \| g)` | `true` | `AND` survives raw under `pi_OR` |
| `(x \| y) \| g == (x \| g) \| (y \| g)` | `true` | `OR` survives raw under `pi_OR` |
| `(~x) \| g == ~(x \| g)` | `false` | Transforms to `g \| (~u)` (cost `2`) |

---

## 2. Stage III · Zero-Hint Minimum-Cost Operator Transport (`Transport_Table_64`)

Exhaustive search over `28` AST combinators (`448 = 2 × 8 × 28` search ops, zero hardcoded hints). Every entry verified both pointwise on all `8` `(x, y, g) ∈ {0, 1}^3` triples and live across `DX ∪ NA` `32,768`-bit sample pairs (`tv32k_errs = 0`). Capsule table SHA-256: `ab7f4a5b819cd395ce7bf0c5afb6f1c7066c46a3e30484edbbae18b78f644605`.

Summary: **`16/16` discovered**, **`7` survived raw**, **`9` required transformation**, **`0` `tv32k` mismatches**.

| Projection | Op | Comb ID | Discovered Law | Cost | Raw Survived? | Verified |
| --- | --- | ---: | --- | ---: | --- | --- |
| `pi_AND(x)=x&g` | `NOT` | `9` | `g^u` | `1` | `false` | `true` |
| `pi_AND(x)=x&g` | `AND` | `2` | `u&v` | `1` | `true` | `true` |
| `pi_AND(x)=x&g` | `OR` | `3` | `u\|v` | `1` | `true` | `true` |
| `pi_AND(x)=x&g` | `XOR` | `4` | `u^v` | `1` | `true` | `true` |
| `pi_AND(x)=x&g` | `XNOR` | `28` | `(u^v)^g` | `2` | `false` | `true` |
| `pi_AND(x)=x&g` | `NAND` | `26` | `(u&v)^g` | `2` | `false` | `true` |
| `pi_AND(x)=x&g` | `NOR` | `27` | `(u\|v)^g` | `2` | `false` | `true` |
| `pi_AND(x)=x&g` | `IMP` | `18` | `((~u)\|v)&g` | `3` | `false` | `true` |
| `pi_OR(x)=x\|g` | `NOT` | `11` | `g\|(~u)` | `2` | `false` | `true` |
| `pi_OR(x)=x\|g` | `AND` | `2` | `u&v` | `1` | `true` | `true` |
| `pi_OR(x)=x\|g` | `OR` | `3` | `u\|v` | `1` | `true` | `true` |
| `pi_OR(x)=x\|g` | `XOR` | `21` | `(u^v)\|g` | `2` | `false` | `true` |
| `pi_OR(x)=x\|g` | `XNOR` | `5` | `~(u^v)` | `2` | `true` | `true` |
| `pi_OR(x)=x\|g` | `NAND` | `23` | `(~(u&v))\|g` | `3` | `false` | `true` |
| `pi_OR(x)=x\|g` | `NOR` | `24` | `(~(u\|v))\|g` | `3` | `false` | `true` |
| `pi_OR(x)=x\|g` | `IMP` | `8` | `(~u)\|v` | `2` | `true` | `true` |

> **Grammar bound:** Costs are exact minima *within the 28-combinator AST grammar* (`Comb_ID 1..28`), not global minimum gate counts across arbitrary Boolean circuits (for example, under `pi_AND`, `(u^g)|v` would also express `IMP` with 2 ops instead of `((~u)|v)&g`'s 3, but `(u^g)|v` is outside the 28-combinator grammar).

---

## 3. Stages I, II & IV · Reconstruction, Composition & Negative Controls

All suites ran against `275` raw non-trivial `DX ∪ NA` guards and `41` Round-2 fragments (`serial_eq_wl = true`, zero hardcoded guards, zero hardcoded transport maps):

| Suite | Projection | Solved | Recover Errors | Avg Surviving Guards | Ops Total |
| --- | --- | ---: | ---: | ---: | ---: |
| `deep_and` | `pi_AND(x)=x&g` | **`120/120`** | `0` | `1.00` | `39,420` |
| `deep_xnor` (needs transported `NOT -> g^u`) | `pi_AND(x)=x&g` | **`120/120`** | `0` | `1.00` | `39,420` |
| `deep_or_dual` (needs `pi_OR` + `(u^v)\|g`) | `pi_OR(x)=x\|g` | **`120/120`** | `0` | `2.00` | `39,420` |
| `deep_comp` (`D2(a) & D2(c)` composed meet) | `pi_AND(x)=x&g` | **`120/120`** | `0` | `2.00` | `39,420` |
| `deep_lit` (honest non-single-guard boundary) | `pi_AND(x)=x&g` | **`0/60`** | `0` | `0.00` | `16,500` |

**Honest negative controls:**
- `deep_or_dual` attempted under `pi_AND`: **`120/120` failed** (`deep_or_with_pi_and_fail = 120`).
- `deep_or_dual` attempted under `pi_OR` with raw un-transported `XOR`: **`120/120` failed** (`deep_or_with_raw_xor_fail = 120`).

**Implementation note during bring-up:** The initial draft of `deep_comp` used `D2(a) & D2(b)`, which is symmetric in `(a, b)` just like `a & b`, yielding `60` unique truth vectors (`60/60` solved). It was changed to `D2(a) & D2(c)` (composing one guard from the left operand and one from the right) to break symmetry and produce `120` distinct targets (`120/120` solved).

---

## 4. Stage V · Child-Process `Cold-H` Capsule Generalization

Using read-only `cbwa-v2` (`a007`) and `mnemosyne-bc01` (`a007`, envelope ABI `0x00020500`):

- **Child Write (`--cold-write`):** `ok=true`, `records=2`, `inc_w=1`, `digest=ab7f4a5b819cd395ce7bf0c5afb6f1c7066c46a3e30484edbbae18b78f644605`, `leaks=0`, `bad_frees=0`.
- **Virgin Child Verify (`--cold-verify`):** `ok=true`, `inc_w=1 -> inc_r=2`, `reopen_bytes=0`, `sha_checks=0`, `handles=0`, **`xnor=120/120`**, **`or=120/120`**, **`rediscover_ops=0`**, identical `digest`, `leaks=0`, `bad_frees=0`.
- **Corrupted Frame Test (`--cold-corrupt-verify`, single byte `XOR 0x55` at midpoint):** `corrupt_frame_rejected=true`, `leaks=0`, `bad_frees=0`.

---

## 5. Hygiene, ABI, Timing & Scope Boundaries

- **Struct ABI:** `Transport_Law_4 = 4 B` (align 4), `Transport_Table_64 = 64 B` (align 64), `Warper_Capsule_128 = 128 B` (align 64).
- **Tests:** `odin test` `3/3` PASS in `792.8511ms`, bounds checks ON, `-vet`, `0` leaks, `0` bad frees.
- **Warm Allocations:** `0` allocs / `0` bytes across `256` full Stage III + Stage IV warm cycles.
- **Static Scan:** `files_scanned=5`, `float_hits=0`, `bright_eye_hits=0`.
- **Timing Sidecar (non-deterministic, stored separately):** `ws_build_us=12737.70`, `stage3_discover_us=2505.80`, `stage4_suites_us=21232.30`, `pre_sidecar_leaks=0`, `bad_frees=0`.
- **Limitations:** Single-operator transport laws over 28 combinators and Boolean projections `pi_AND`/`pi_OR` only; non-divisible `deep_lit` (`0/60`) remains out of reach; Stage III discovers pairwise laws on `{0, 1}^3` (which generalizes exactly to bitwise vectors of any width, checked on `32,768` bits), not arbitrary multi-stage algebraic transforms or relational/numeric domains. All findings are `proposed` / `HOLD` AI-only self-audit.
