# ORDERED-RELATION-ROUTING-REPORT · `fpi-00-frozen-plastic-interface-v04`

Evaluates Organ C (**Ordered Relational Routing**) and Organ D (**Antisymmetric Orientation**) across `R2_DirectRole_RISC`, `R3_OrderedRouter_RISC`, and `R4_Antisym_RISC`.

## 1. Structural Mechanism Comparison

- **`R2_DirectRole_RISC` (`61,471` params):** Assigns semantic roles `(obs_ctx, obs_ent)` and `(qry_ctx, qry_ent)` directly inside the `4` token-span pointer heads `SpanPtr(4096, 3)`. Achieves strong precision (`0` wrong query writes on both `TUNE` seeds, `corr_3cls = 0.7500 / 0.7556`), yet pointer accuracy tops out at `86.9% obs_ctx`, `80.4% qry_ctx` on `DEV_B_TUNE` because direct role pointers must simultaneously detect entity spans AND decide contextual role inside every linear token score.
- **`R3_OrderedRouter_RISC` (`167,609` params):** Decouples syntactic operand detection (`obs_a1 <= obs_a2`, `qry_a1 <= qry_a2`) from relational role routing consuming **preceding, intervening, and following** cues `[h_pre, h_left, h_mid, h_right, h_post]` (`5 * 24 = 120` dims). Improves `TUNE` `loc_obs` to `90.5%–92.9%` (`s20261203`), yet unconstrained router weights commit `12–16` `wrong_query_address_commits` (`SWAP -> MATCH` inversions) and lower binary swap score (`0.6000–0.7167`).
- **`R4_Antisym_RISC` (`231,881` params):** Combines ordered operands (`proj_arg: 4096->20`) and surrounding/intervening role cues (`proj_cue: 4096->20`) through the exact **antisymmetric orientation functional**:
  $$\Gamma(o; a, b) = g_\theta(o_{\mathrm{pre}}, a, o_{\mathrm{mid}}, b, o_{\mathrm{post}}) - g_\theta(o_{\mathrm{pre}}, b, o_{\mathrm{mid}}, a, o_{\mathrm{post}}), \quad \Gamma(o; b, a) = -\Gamma(o; a, b),$$
  and pairs high-certainty orientation (`min(|p_dir - 0.5| * 2) >= 0.05`) with explicit `AMBIGUOUS_REPEATED` / `MISMATCH` / `NO_OBS` gating. On `DEV_B_TUNE`, `R4` wins **both seeds** (`corr_3cls = 0.8889 / 0.8778`, `bin_role_swap = 0.8583 / 0.8583`, `swap_recall = 0.8333 / 0.8333`, **`0` wrong-query writes**).

## 2. Generalization Limit Exposed on `DEV_B_CONFIRM`

When `R4_dual_s20261203` faced completely unseen confirmation syntax clusters (`BC_C5..BC_C8`) plus unseen multiword `Diorite` traps (`BC_C4`):
- On seen syntaxes (`G_PROSE`, `G_PASSIVE`, `G_PREFIX`) with 100% unseen `CONFIRM` lexemes (`BC_C1..BC_C3`), `R4` achieved **`1.0000`** on `corr_3cls`, `swap_recall`, `bin_ba`, and `loc_obs`.
- On `BC_C6` (`G_BYSTANDER_PREP`) and `BC_C8` (`G_COLON_REV <-> G_BYSTANDER_PREP`), observation span pointer accuracy collapsed (`loc_obs = 0.10–0.15`), pulling overall `swap_recall` to `0.5000` (`wrong_query_address_commits = 13`). As isolated in `BINDING-ORACLE-LOCALIZATION.md`, supplying gold observation operand spans (`D1_GOLD_OBS`) raises `R4` from `0.7167` (`swap_recall = 0.5000`) immediately to `0.8833` (`swap_recall = 0.7583`), while an extra `~11.7%` gap to `D4_GOLD_ROLES` (`1.0000`) stems from ordered router orientation error on novel prepositional templates.
