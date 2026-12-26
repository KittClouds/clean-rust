# PANTHEON · REACTOGENESIS-a001
### Evolutionary Pressure on Executable Reaction Laws Between Frozen Competent Organs

**Campaign:** `pantheon-reactogenesis-a001`  
**Standing:** `proposed` · **Qualification:** `HOLD` · **Review:** `ai_only_self_audit`  
**Binary:** `C:\orraea-odin-target\pantheon\runs\reactogenesis-a001\reactogenesis_a001.exe` (`546,816 B`, SHA-256 `9df8a5ca28f1411222c8c9f55cae1a2d0943a73b0ada71a2a8342eaf792db52d`)

## 1. Mission

Instead of evolving individual organs, **REACTOGENESIS** freezes pairs of already-competent PANTHEON organs $(A, B)$ and gives **NEMESIS** evolutionary authority over the **stateful executable reaction law** sitting *between* them:
$$
(m_{t+1}, s_{t+1}) = R_\theta(s_t, a_t, b_t).
$$
Both unmodified 1D NEMESIS (`nemesis/src` exact census over $x_t = \operatorname{sat}(a_t - b_t)$, `57,536` collapsed 1–3 step machines) and full 2-organ stateful Reaction NEMESIS (`238,627` collapsed 1–3 step laws over $(s_t, a_t, b_t)$ using live `nm.apply` `#simd[32]i8`) attack:
- **1 Negative Control (`RX0`):** Pure unpredictable noise (must NOT falsely `DEFEAT`).
- **6 Favorable Lab Organ Combinations (`RX1`–`RX6`):** `WALSHVEIL × CAP`, `KINTSUGI-FANO × PALINDROMIA`, `QST-V3 × JESTER-V2`, `CAP × SYNAPTOGENESIS`, `JANUS × GLASSWING`, `AXON × DENDRITE`.
- **1 Recursive Organogenesis Crucible (`RX7`):** Freezes the winning `RX1` reaction $R_1^*$ into a brand-new composite organ $O_{WC} = \operatorname{Organ}(\text{WALSHVEIL} \xrightarrow{R_1^*} \text{CAP})$, then unleashes NEMESIS a **second time** on $O_{WC} \xrightarrow{R_2} \text{SYNAPTOGENESIS}$!

## 2. Live Frozen Donors Consumed (`14 / 14` Live, `90 / 90` Custody Unchanged)

- `nemesis/src` (`624,989,851` ops), `walshveil/src` (`307,200` FWHT), `cap-frozen/src` (`727,040`), `kintsugi-fano/src` (`242,118`), `palindromia/src` (`450,560`), `qst-v3/src` (`112,640`), `jester_v2/src` (`112,640`), `synaptogenesis-frozen/src` (`307,260`), `janus/src` (`112,640`), `glasswing-tempest-a002/src` (`112,640`), `axon_tile/src` (`337,920`), `dendrite_axon/src` (`112,640`), `credit/src` (`2,129,920`), `cbwa-v2/src` (`3` live crystal seal/verify/reconstitute calls, `144 B`).

## 3. Exact Reproduction Commands

```powershell
# 1. Build (zero-float, zero-do, strict -vet -warnings-as-errors) & run 4/4 Odin tests
& "C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\reactogenesis-a001\build.ps1"

# 2. Dual-pass deterministic execution (run1 == run2, root 0ffbde9428b0d481)
& "C:\orraea-odin-target\pantheon\runs\reactogenesis-a001\reactogenesis_a001.exe" --steps=3 --finals=16 --out="C:\orraea-odin-target\pantheon\runs\reactogenesis-a001\run1"
& "C:\orraea-odin-target\pantheon\runs\reactogenesis-a001\reactogenesis_a001.exe" --steps=3 --finals=16 --out="C:\orraea-odin-target\pantheon\runs\reactogenesis-a001\run2"

# 3. Independent Python step-by-step replay, 3-SE & 90-file custody oracle
python "C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\reactogenesis-a001\oracles\verify_reactogenesis.py"
```
