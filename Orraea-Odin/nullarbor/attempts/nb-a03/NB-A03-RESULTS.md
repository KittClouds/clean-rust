# Project Nullarbor `NB-a03` (Camp 4 · Self, Other & The Dreaming Spider)

- **Campaign / Attempt:** `ginger-kitsune-odin-lab-v01` / `nullarbor-nb-a03`
- **Parent Attempt:** `nullarbor-nb-a02` (manifest `e713d3fa6b43fa0205b56c2ef7ea1042428d1883e084bdb1f90366d56c5f2900`, untouched)
- **Owner GO Pin:** `owner-go-nullarbor-nb-a03-camp4-self-other-dreaming-v01` (`r-orraenix-124ba53c6e69886f48800559dd6e2c0f4e80ec3e42463568b38fe27f7d8d721d`)
- **Status / Authority / Qualification:** `completed` / `proposed` / `HOLD`
- **Final Blind Camp:** `true` (zero visual modalities or `orraea-eyes` imports)

## Verification Summary (`NB4-G0`–`NB4-G9`)

- **Build & Unit Tests:** Odin `dev-2026-12`, `-o:speed -microarch:native -vet`, bounds checks **ON**, **`13/13` tests passed in `479.329ms`** (Camp I–IV full regression), **`0` leaks**, **`0` bad frees**, **`0` warm allocations** across 256 hot cycles.
- **Zero-Float Logic Lock:** `true` (all lease, agency, stealth, counterfactual, `VOI_K`, and `B_think^adv` paths use checked integer `i128` / `u128` / `u64` arithmetic).
- **Custody (`NB4-G0`):** `CUSTODY OK: cbwa=28/28 mn_src=45/45 mn_art=42/42 nb0/nb1/nb2 exact rust_clean=True`
- **Determinism (`NB4-G8`):**
  - `NB-A03-RECEIPT.json` (`RUN-01 == RUN-02`): `508c2a64ef8c9159ee58ed532cae1a0f817d9064d47565811ca958de075d169b`
  - `NB-A03-BETS-LEDGER.json` (`RUN-01 == RUN-02`): `c1026715f78f0fc76059972f26b5795382008c975f55c9492791ce643e914200`
  - `G:/nullarbor-target/nullarbor_a03_cli.exe`: `571392` B, `96c36329e48b355cc2fa934afda60217b90bd3d23c21ff344b96156ed80e8497`
- **Host Timing Sidecar (isolated):** `nb4_01` `7700` ns, `nb4_02` `154300` ns, `nb4_03` `12100` ns, `nb4_04+Cold-H` `147765900` ns (`total` `147940000` ns).

## Headline Metrics

- **Blindness & Secret-Swap (`NB4-G1`):** `full_loop_swap_divergences = 0`, `perm_reuse_mismatches = 0`.
- **Body & Cane (`NB4-G2`):** default-deny `READ_EXCL = 0`, wiretap dropped only `READ_EXCL` keeping reach (`10` vs `4`), `k = 4` cracked cane caught pre-snap (`0` trips, `0` stale tool commitments), mimic stays `.Unresolved_Boundary` (`0` unsupported `SELF` commits).
- **Agency (`NB4-G3`):** Tide = `PASSIVE`, Mirror = `MIMIC`, Quiescent Spider #2 = `UNRESOLVED_AGENCY`, Stateful Spider #2 = `ADAPTIVE_OTHER` (`0` false positives).
- **Dual-Cap Stealth & Retro Audit (`NB4-G4`):** `Rattle_On_01` expected OK (`1/2`) but pointwise `V_g^max` REFUSED (`1/1`); Stealth-Blind leaked XOR nest while Kairos blocked move 2 (matched frozen `cbwa-v2.5` disclosure chain); retroactive law `t=10 -> t=20` locked bit 2 at `t=21`; DPI check holds.
- **Dreaming Firewall & Kairos (`NB4-G5`, `NB4-G6`):** downstream cone `4` vs full world `24` (`6x` locality saving, exact parity); `pre_dream_digest == post_dream_digest`; Narcissus loop added `0` actual witnesses / `0` `Auth_Proven`; 16 B CUT refused conflict; `r_t=6` `B_think=0` (`0` trips); `8/5` skew naive crashed while `B_think^adv=1` stopped safely (`0` trips); live mutation triggered `Dream_Preempted_By_World`.
- **Cold-H Continuity (`NB4-G7`):** `reopen_payload_bytes = 0`, `reopen_payload_sha_checks = 0`, `replay_exact = true`, `dreamed_persisted = 0`.

## Honest 8-Bet Adjudication (`NB-A03-BETS-LEDGER.json`)

| Bet | Name | Verdict | Evidence |
|---|---|---|---|
| `Bet-01` | The Elastic Body | **`SUPPORTED`** | reach 10 vs 4, default-deny READ_EXCL=0, wiretap dropped only READ_EXCL keeping mechanical reach, 0 unsupported SELF commits. |
| `Bet-02` | The Phantom Limb | **`SUPPORTED`** | k=4 crack caught pre-snap after shallow e_a==0 passed k=1..3; cross-epoch handle reuse preserved wear; 0 trips, 0 stale commitments. |
| `Bet-03` | Anti-Animism | **`SUPPORTED`** | Tide=Passive, Mirror=Mimic, Quiescent=Unresolved_Agency, Stateful Spider#2=Adaptive_Other (0 false positives). |
| `Bet-04` | Reflexive Secrecy | **`SUPPORTED`** | Rattle_On_01 passed expected (1/2) but refused pointwise (1/1); Blind leaked XOR nest while Kairos blocked move 2 (cbwa-v2.5 matched); retro t10->t20 locked bit 2; DPI holds. |
| `Bet-05` | Counterfactual Locality | **`SUPPORTED`** | cone_work=4 vs full_world_work=24 (6x locality saving) with exact checksum parity. |
| `Bet-06` | The Dream Firewall | **`SUPPORTED`** | pre_dream_digest == post_dream_digest, Narcissus loop added 0 actual witnesses / 0 Auth_Proven, 16 B CUT refused conflict, 0 dreamed persisted. |
| `Bet-07` | Kairos Urgency | **`SUPPORTED`** | r_t=6 B_think=0 (0 trips); 8/5-skew naive crashed (rem 4<6) while B_think^adv=1 stopped safely (rem 6>=6, 0 trips); live mutation triggered Dream_Preempted_By_World. |
| `Bet-08` | Dreaming Earns Its Rent | **`BOUNDED_MIXED`** | Structured strata 3/4: Arm D WON (+17 vs +14; +18 vs +13). Simple passive strata 1/2: Arm D trailed Arm A by 2 units (gating check tax, 0 dream ticks spent). Honest BOUNDED_MIXED. |
