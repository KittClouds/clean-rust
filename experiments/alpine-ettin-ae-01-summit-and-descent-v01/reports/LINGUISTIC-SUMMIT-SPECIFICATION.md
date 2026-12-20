# AE-01 Linguistic Summit Specification (L2 & Template Splits)

**Module:** `src/lang.rs`  
**Contract:** `contracts/WORLD-AND-EPISODE-SCHEMA.md`

## 1. Template Family Isolation (`TPL_A` vs `TPL_B`)
To separate syntactic surface memorization from genuine compositional generalization:
- **`TPL_A` (Active Canonical — `AE-TRAIN`, `AE-DEV`, standard `AE-SELECT`):**
  - `TPL_A_SINGLE`: `"Velk Mara into Elara."`, `"Nuf Vorn."`, `"Zorp Mara and Elara."`, `"Velk Mara, Elara, and Vorn."`
  - `TPL_A_SEQ`: `"First velk Mara into Elara, then nuf Vorn."`
  - `TPL_A_AFTER`: `"After velking Mara, Elara, Vorn, zorp Kestrel and Mara."`
  - `TPL_A_IF_ELSE`: `"If Mara is empty, zorp Elara and Vorn; otherwise dax Vorn into Kestrel."`
  - `TPL_A_IF_ONLY`: `"If Mara holds alpha, velk Elara into Vorn."`, `"Unless Mara is empty, nuf Vorn."`
  - `TPL_A_NEG`: `"Never dax Mara into Elara."`, `"Do not dax Mara into Elara."`
- **`TPL_B` (Unseen Passive / Fronted `Before` / Nested `Unless` — `AE-SELECT` & `AE-CONFIRM` `heldout_templates`):**
  - `TPL_B_BEFORE_PASSIVE`: `"Prior to nuffing Kestrel, let Mara and Elara be zorped unless Elara holds beta."`
  - `TPL_B_ENSURE_BEFORE`: `"Ensure Oak's spare vessel is zorped with Oak's main vessel before nuffing Pine's vault."`
  - `TPL_B_REFRAIN`: `"Refrain from velking Oak's upper crate into Pine's vault."`
  - `TPL_B_SHOULD_FAILING`: `"Should Mara be empty, let Elara and Vorn be zorped; failing that, let Vorn be daxed into Kestrel."`
  - `TPL_B_LET_UNLESS`: `"Let Mara and Elara be zorped unless Elara holds beta."`
  - `TPL_B_PASSIVE_SINGLE`: `"Let Oak's upper crate be velked into Pine's vault."`

## 2. Same-Surface Entity Collision & Role Disambiguation
- Containers may share `surface` (e.g., `"Oak"`/`"Oak"` with distinct `role_tag`s `"main"` vs `"spare"`, `"upper"` vs `"lower"`, `"inner"` vs `"outer"`).
- **Disambiguated Reference:** `"Oak's spare vessel"` / `"Oak's main vessel"` resolves uniquely to a single physical handle (`is_ambiguous_reference = false`).
- **Ambiguous Reference:** Omitting the `role_tag` modifier (e.g., bare `"Oak"`) produces `is_ambiguous_reference = true`; `parse_prompt` emits all candidate `InstructionAst` bindings, generating the exact multi-denotation outcome set (`expected_world_states.len() > 1` whenever the candidate handles differ in effect) and yielding `UNKNOWN` on conflicting relational queries.

## 3. Lawful Diagnostics Separation (D1..D3)
`parse_prompt(prompt_text, containers_meta, nonce_verbs)` operates strictly on public surface fields. Diagnostic fields (`parsed_hint_d1_spans`, `parsed_hint_d2_handles`, `parsed_hint_d3_ast`) are emitted on episodes solely for D1..D7 causal descent attribution and are never read by operational specimens (`ExactS0Machine`).
