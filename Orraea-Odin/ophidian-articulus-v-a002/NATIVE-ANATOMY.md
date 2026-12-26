# NATIVE ANATOMY · `SOMA PRIMA` (`op2_live_anatomy.odin`)

`Live_Body` embeds a persistent `tw.TileChip`, `tw2.Tw2_Walsh_Ep`, `tw2.Tw2_Cap_Ep`, and `w_bin_acc[16]i16` across every uninterrupted 4,096-tick lifetime (`N1` path). Allocated on heap via `new(Live_Body)`; pointer-safe cloning uses `live_body_copy(dst, src)` to rebind `chip.tiles[i].user` pointers.

## Legal Relationships

- **`REL_A` (WALSH only):** Delivers `x_bit` (`±1`) and `x_idx` (`0..15`) via sealed `Axon_Packet_64` to `node 0` (`tw2_ep_walsh` -> real `wv.fwht_column`). Predicts before feedback using `w_bin_acc[x_idx]`; updates `w_bin_acc` only after `z_a` reveal. Never touches `CAP`.
- **`REL_B` (CAP only):** Predicts before feedback via real `cap.cap_pred(&cap_ep.model, y_idx, col=0)`. Delivers `z_b` (`±1`) feedback packet to `node 1` (`tw2_ep_cap` -> real `cap.cap_observe_online` at `col=0`). Never touches `WALSH` or `col 1..3`.
- **`REL_COOP` (WALSH → `chip.pipes[0]` → CAP):**
  1. Sends `x_bit` to `node 0` (`tw2_ep_walsh`, real `wv.fwht_column`).
  2. If wire `(0 -> 1)` exists in `chip.wires` and sender is active/unquiesced, sender packs its own `walsh_ep.samples[last_idx]` + spectrum coeff into CRC-sealed `Axon_Packet_64` and pushes onto `chip.pipes[0]` with `ready = t + wire.delay`.
  3. Receiver `node 1` pops only ready (`ready <= t`), CRC-valid packets from `chip.pipes[0]`, extracting `got_x` strictly from `pkt.payload[0]`. Missing/severed/delayed/CRC-corrupt packets yield `has_x = false -> col = 3`.
  4. Predicts via real `cap.cap_pred(y_idx, col)` **before** seeing `z_coop`; feeds `z_coop` (`±1`) to `tw2_ep_cap.on_recv` **after** prediction.

## Native Preflight Results (`PF-01..PF-15`: **ALL PASS**)

| Control | Evidence | Result |
| --- | --- | --- |
| `PF-01` Donor custody | 59/59 frozen files across 9 roots SHA-256 verified | **PASS** |
| `PF-02` Native invocation | `321,915,698` WALSH ops, `383,640,742` CAP ops in `N1` tournament | **PASS** |
| `PF-03` Persistent state | `cap.e.count >= 16`, `walsh_ep.has_obs == true` across lifetime | **PASS** |
| `PF-04` Independent competence | `ECHO`: WALSH `256/256`, CAP `135/256`; `H3-B`: CAP `256/256` | **PASS** |
| `PF-05` Relational synergy | `H1_SYNERGIA` (XOR): WALSH `127`, CAP `135`, **COOP `255/256`** | **PASS** |
| `PF-06` Physical severance/quiesce | `tw2_sever`: `135/256`; `tw2_ablate_organ`: `135/256` | **PASS** |
| `PF-07` Payload & CRC causality | In-transit payload sign flip: **`100%`** flipped `got_x`; bad CRC: **`384/384` dropped** | **PASS** |
| `PF-08` Temporal causality | `tw2_set_delay(0,1,1)`: `137/256` (delayed `x_{t-1}` breaks sync XOR) | **PASS** |
| `PF-09` Inactive acquisition | Zero CAP `omega` writes on `REL_A`; zero `col 1..3` leaks on `REL_B` | **PASS** |
| `PF-10` Feedback causality | `apply_feedback = false`: `113/256` (zero learning) | **PASS** |
| `PF-11` Deterministic replay | Bit-exact match across independent live runs & `S1 == S0` | **PASS** |
| `PF-12` State isolation | Separate `Live_Body` instances + `live_body_copy` rebind | **PASS** |
| `PF-13` Observation isolation | Bit-exact `P_E0(H_A) == P_E1(H_A)` over 4,096 ticks | **PASS** |
| `PF-14` Cost accounting | Separate `W` (donor ops), `M` (packets), `T_probe`, `N_obs`, `donor_b` | **PASS** |
| `PF-15` Intervention integrity | Post-ablation `tw2_compile` DRC valid | **PASS** |
