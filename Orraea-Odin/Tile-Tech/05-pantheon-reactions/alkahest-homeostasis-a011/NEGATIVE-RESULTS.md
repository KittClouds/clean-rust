# PANTHEON-ALKAHEST-a011 · HOMEOSTASIS — Negative Results & Boundaries

1. **First native build failed the coverage gate (`decided_uniq = 32/1024`, exit `1`).**
   Applying coprime stride `37` per tick and gating decisions on `(step & 31) == 0` produced effective stride `32 × 37 mod 1024` (`gcd = 32`). Caught immediately by our `decided_uniq == POP_N` gate before sealing; repaired with a dedicated `dec_idx` cursor.
2. **Memory price saturated at `64` under sustained `93%` utilization.**
   Because `BASE_MEM_CAP = 65,536 B` held `~20%` of the `320 KiB` population, `mem_price` stayed at `63–64` throughout, while `build_price` stayed at `0` because credit refills (`every 16,384 ticks`) outpaced net admission rate (`1,758` transient exhaustions vs `109,799` total refusals).
3. **Eviction lag at exact phase boundary `step = 20M, 60M, 100M`.**
   Because the phase flipped at multiples of `10M` and eviction was enforced incrementally (one active slot per step as `cur_idx` swept), the `step = 20M/60M/100M` snapshot still showed `mem_used ≈ 57 KiB` before draining down to `16,512 B` by the next checkpoint.
4. **Single-resource regulators fail under dual constraints.**
   `memory_only` starves construction credits; `build_only` overcommits persistent memory (`OFFLINE-OPTIMUM-WITNESSES.json`).
5. **Aliased `C03` negative control covers only `3.125%` (`32/1024`).**
   Retained permanently as evidence that raw event counts without coverage verification can hide absent resource pressure.
