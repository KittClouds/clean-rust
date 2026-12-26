# CAMP FANG-Ω · `a002` · Harvested Equations & `Tenaea · Rung 1` Blueprint Pack

- **Zero floating-point types (`float=0`), zero runtime GF(257) division/modulo (`gf257_divmod=0`), `MEM leaks=0 bad_frees=0`.**
- **Exported bundle:** `C:/orraea-odin-target/camp-fang-a002/tenaea-r1-blueprint-pack/` (`Cold-H 0x00020500`, `cap_hex: 79087a959d3d1914b34de729382817d46e6ce3b130402969067505ce293d1295`, `mother: e1adacbf1109c7b371276575012e32535e72411b8e8dbe7d32521f75d905d8f8`).

## 1. Exported `64 B` Blueprint Capsules (`tenaea-r1-blueprint-pack/`)

| File | Bytes | Magic | SHA-256 | Encoded Mechanism |
|---|---:|---|---|---|
| `tenaea_g1_curl_cap.bin` | 64 | `0x31474E54` (`TNG1`) | `ba996f63aa135ee3ada90b72324633577292b6342e4a8f007b999099bfe7dda8` | `CurlGated_Hybrid`: `curl_thr=512`, `h=1024`, `eta=520`, `cadence=8` |
| `tenaea_g2_sel_cap.bin` | 64 | `0x32474E54` (`TNG2`) | `e4f3f61404d9d1340002e012e2509c05a81434a5996229e7a2df98ddd64dc04f` | `S2_Witness_Hyst_Clamp`: `spike_thr=25000`, `curl_thr=600`, `hyst=3`, `hold=6` |
| `tenaea_g3_gf257_cap.bin` | 64 | `0x33474E54` (`TNG3`) | `e8913c21b75b48c45817a29315d73eb0755978281e0df45b91bf9e93c79bfe83` | `GF257_BM + RankGuarded_Hybrid`: `p=257`, `rank_refuse=10` (`N=24`), `res_thr=800` |
| `tenaea_g4_opchain_cap.bin` | 64 | `0x34474E54` (`TNG4`) | `9faf1e9ea6a6ed66ffa0e71d553be8ee7319d07d69834a3cab02d9a3041e34ac` | Canonical `SL3_Z` Heisenberg chain `[E01, E12]` (`L=2, ops=[0,1]`) |
| `tenaea_g5_active_cap.bin` | 64 | `0x35474E54` (`TNG5`) | `e0030f7b2f4976f927f63cdf0d7fedbafc9dd183d5a71be1350d53dc2af670bf` | `Active_JesterEcho_Guarded`: `hyps=12`, `budget=12`, `guard=1` |

## 2. Verified Key Equations (Integer Silicon)

1. **Curl Witness (`G1`):**
   $$W_{\text{curl}}(x, y) = \bigl|\bigl(F_x(x, y + h) - F_x(x, y)\bigr) - \bigl(F_y(x + h, y) - F_y(x, y)\bigr)\bigr|, \quad h = 1024$$
   *(Switch between `Int_ExtraGrad` when $W_{\text{curl}} > 512$ and momentum when conservative; see `NEGATIVE-RESULTS.md` for `G1C` shared-`n2` caveat.)*
2. **Non-Conservative ExtraGradient (`G1B`, `1,024/1,024` on `Pure_Minimax`, `Skew_Saddle`, `Conservative_Ravine`):**
   $$m_t = \theta_t - \lfloor \eta F(\theta_t) / 4096 \rfloor, \qquad \theta_{t+1} = \theta_t - \lfloor \eta F(m_t) / 4096 \rfloor$$
3. **Heavy-Tail Guarded Median-Sign (`G2A`, `R8_WinsorMedianSign`):**
   $$\Delta\theta_j = -250 \cdot \operatorname{sign}\!\bigl(\operatorname{median}(g_{t,j}, g_{t-1,j}, g_{t-2,j})\bigr)$$
4. **Division-Free $\mathbb{F}_{257}$ Folding Reduction (`G3A`, `0` `%` and `0` `/`):**
   Since $256 \equiv -1 \pmod{257}$, for $0 \le x \le 65536$:
   $$x \bmod 257 \equiv (x \mathbin{\&} \text{0xFF}) - (x \gg 8) \quad (\text{normalized with } \pm 257)$$
   Combined with `[257]u16` Fermat inverse LUT ($a^{255} \bmod 257$ via 8 squarings; note `u16` is required because `256` overflows `u8`).
5. **Non-Commutative Lie-Bracket Test (`G4`):**
   $$\|[A, B]\|_1 = \|AB - BA\|_1 \quad (\text{XOR over } \mathbb{F}_2,\; \text{exact } \mathbb{Z}\text{ for } SL_3(\mathbb{Z}) \text{ & Walsh})$$
6. **Active Witness-Splitting Probe Selection (`G5`, `ARIADNE` + `JesterEcho`):**
   $$x^\star = \arg\min_{x \notin \text{seen}} \bigl|2\cdot|\{h \in \mathcal{H}_{\text{alive}} : h(x)=+1\}| - |\mathcal{H}_{\text{alive}}|\bigr|$$
   Paired with OOD structural bit-variation mask `seen_var_bits` (`0` silent inversions on `Adversarial_Structural_Mismatch` across both `n=4` and `n=6`).

## 3. Blind Observatory Recovery Matrices (`G1A` & `G2B`, Shuffled Unlabeled `Q16`)

- **`G1A` Curl (`12,288`):** `GDA` **`3,072/3,072`**, `Symplectic` **`3,072/3,072`**, `ExtraGradient` `1/3,072` (`2,958 → GDA`), `OptimisticAdam` `0/3,072` (`2,531 → GDA, 539 → ExtraGrad`).
- **`G2B` Modern Opts (`16,384`, scale-free):** `Lion` **`4,096/4,096`**, `RMSProp` **`4,096/4,096`**, `AdamW` **`3,379/4,096`** (`717 → RMSProp`), `Sophia_Clip` **`2,273/4,096`** (`1,296 → AdamW, 525 → RMSProp, 2 → Lion`).
