# PANTHEON-LACEY-a001 — The Elementary Chemistry of Plasticity

- **Status:** `partial` (`10/12` primary elements live on disk; `ACULEUS` and `CRYOSTASIS` `UNAVAILABLE_ON_DISK`) · **Authority:** `proposed` · **Qualification:** `HOLD` · **Review:** AI-only self-audit (zero creatures, zero `CRYOMORPHIA` claims).
- **Charter:** [PANTHEON-LACEY-a001.md](../../charters/PANTHEON-LACEY-a001.md)
- **Attempt Source & Verifier:** [attempts/lacey-a001/](../../attempts/lacey-a001/build-lacey.ps1) (`float_hits=0`, `do_hits=0`, `1T==2T` exact determinism)
- **Output Root:** [runs/lacey-a001/](file:///C:/orraea-odin-target/pantheon/runs/lacey-a001/)
- **Manifest:** `ARTIFACT-MANIFEST.json` (`4,212` B, SHA-256 `158036a516954b0efbc0af48443afb0042f3061b2c31c3d1a9c6745a5dc715e0`, `19` run artifacts + `7` source files)
- **Inherited Note:** `pantheon-lacey-proxy-pass01-20261223@r-orraenix-512196fcb8e9080eac50044554e877fc6ca06c850a4a76ff91e1b8ce9e90a662` (`1,281` B, SHA-256 `39e1b947d05d79046eaf7f718f22a939b2664d6bce6896b67097baa282b96a25`)

## Summary

Evaluated `106` compounds (`28` exploratory = `26.42% >= 15%`) across `17` chambers (`P01..P14` + unseen `P15..P17`) and `16` seeds (`seed_base=200001`) = `28,832` native Odin episodes in `0.919s` (`2` worker threads). All `10/10` admitted primary frozen donors passed smoke verification and all `119` locked files across `17` donor trees remained byte-immutable. Independent verifier `MATHEMATICAL-VERIFICATION.json` passed `10/10` checks (`0` mismatches); `27/105` admissible compounds sit on the 6D minimized Pareto frontier (oracle excluded).

## Key Nuances (Preserved Verbatim)

- **`ACULEUS` & `CRYOSTASIS`:** `UNAVAILABLE_ON_DISK` (never silently proxied); `pantheon_local_thaw` is explicitly labeled local-only, not a donor.
- **`IL-1` Noncommuting Isomers (pair-level caveat):** Transport-order collapse (`transports > 0` in `Serial_Fwd`/`Conditional` vs `0` in `Serial_Rev`) holds across all `3/3` checked pairs. The `INTERACTION-LAWS.md` summary sentence (`P05` `3` vs `444`, `P10` `380` vs `776`, lower `err_post` under `Serial_Rev`) strictly holds on the two non-`CREDIT` pairs (`METAPLASIA_FWD` vs `METAPLASIA_ISOMER_REV`, `METAPLASIA_GRAND_8` vs `METAPLASIA_GRAND_8_REV`). For `CREDIT`-bearing `MAXIMAL_11_COND` vs `MAXIMAL_11_REV`, `COND` achieved lower `err_post` (`11,565` vs `12,734`) and fewer `false_mods` (`3,628` vs `10,279`), but higher `P05` (`630` vs `109`) and `P10` (`630` vs `575`).
- **`IL-2` Silence Theorem (`Glasswing`):** `GW_Two_Speed_Cusum` (`slack_q8 >= 384`) cannot alarm on 1-bit errors (`e_q8 in {0, 256}`), matching `CTRL_FROZEN` identically (`19,173` `err_post`, `0` alarms; `GENESIS_PLUS_GLASSWING == GENESIS_FULL == 14,615`).
- **`GENESIS` attribution:** `GENESIS_FULL` (`14,615`, `P05=0`) matches `GENESIS_SUB_NO_YGG` and `GENESIS_BIN_PRIS_FERRY` (`14,615`), while removing `NOESIS` drops `P02` defense (`159 -> 403`, `err_post=18,220`) and removing `FERRYMAN` hurts `P04` (`942 -> 1,567`) while improving `P14_long` (`7,079 -> 4,656` due to single-shot `perm_locked`).
- **`L05_FERRYMAN_x_SYZYGY` negative:** `22,161` `err_post` (worse than `CTRL_FROZEN` `19,173`).
