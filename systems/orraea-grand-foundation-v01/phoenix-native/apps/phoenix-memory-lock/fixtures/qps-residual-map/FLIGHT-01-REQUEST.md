# Phoenix QPS: first workspace residual flight

**Decision now: `PREPARATION_ONLY`.** The mapper is accepted at the fixture level. This packet asks for one versioned workspace scope, independent witness review, and a separate grant to run the two frozen inputs. It contains no workspace rows or judgments. A completed form records approval; it cannot grant permission on its own.

**Product question:** after QPS, BM25F, and deterministic source/time handling get the same menu, does the remaining error come from discovery, selection, or packing?

## One workspace, one frozen scope

Nominate one owned or explicitly consented Phoenix workspace with notes and conversation turns that preserve real decisions and changes. Start with one authorized scope. The export must contain **all eligible passages in that scope**, including distractors, rather than a hand-picked collection of witness passages. If privacy requires excluding sources, record the exclusions and narrow the claim to the resulting scope. No protected panels, unrelated chats, or previous release judgments.

The [request form](flight-01-request.template.json) has blank fields for the workspace, allowlist, authorities, and review roles. The scope owner binds source and version identities, session scope, cutoff/generation, and a private output directory. Freeze the allowlist before opening source bodies for cohort construction. Never expand it because a witness is missing. Keep the completed form and both inputs outside the repo.

| Comparison setting | Flight 01 value |
| --- | --- |
| Bounded depths | 24 and 32; depth 160 only on separate approval before input freeze |
| Primary depth | **32** |
| Context budget | **24 items and 32,768 bytes** |
| Resolver shortlist cap | 12 passages; capacity screen only, no model contact |
| Minimum distinct families | 20, including at least 10 with complete supporting sets |

## Prepare the two inputs independently

1. **Scope owner or export operator** creates the immutable, scope-filtered `workload.json`, following the [input contract](README.md). Retain source locators and UTF-8 byte offsets into the exact source versions. Keep the original chunk/turn boundaries and stable insertion ordinals. Record where each pre-ranking runtime field came from and how attachment bytes were counted. If a field exists only in development, put it in that lane; if neither lane has it, leave it unknown.
2. **Question author** chooses fresh questions without viewing mapper output, including these 20 proposed intake slots: four current, three historical, three change, three ambiguous-subject, two conflict, and five potential insufficient-evidence families. A slot is a sampling intention, not a label. Freeze wording, family assignments, and any request-side hints before witness annotation. Current and historical questions can both use the mapper's `single_state` shape; retain the intake stratum in the private review record. Paraphrases, renamed variants, repeated cases about the same decision/transition, and cases dependent on the same answer witness cannot count as independent families. If the scope cannot support the coverage honestly, stop for review.
3. **Independent witness reviewer** reads the authorized source snapshot, not ranked output. For each question, record each acceptable minimal supporting set. Bind source versions, passage IDs, half-open byte ranges, required attachments, and the temporal relationship that makes the set valid. For a change, include the prior and replacement decisions plus the effective-time witness when needed. Preserve both sides of unresolved conflicts. An explicit rejection or negation needs its own supporting statement. Label `insufficient` only after a documented search of the permitted snapshot; if review cannot distinguish absence from ambiguity, resolve it before sealing or record the exclusion.
4. **Adjudicator** resolves disagreement without access to ranking or the mapper output. A reviewer may mark wrong-subject, wrong-relation, or wrong-state foils only from observed source evidence. A passage is not negative because it was not selected as a witness. Keep notes on alternatives, exclusions and disagreements in a separate private review receipt. The mapper operator is not the sole witness judge.

Freeze `workload.json` and `witnesses.json` separately with their SHA-256 digests and a shared snapshot ID. If any label, query, depth, field, or scope changes after freeze, issue a new version. Do not silently repair the cohort after seeing rankings.

## Execution request

Before the run, an approver reviews the completed form, scope and custody refs, independent review, family counts, both input identities, and the exact executable. The debug executable identified in the form is a candidate from fixture testing, not a released binary. Use those bytes only if they remain present and approved; if rebuilt, bind the new executable and repeat fixture qualification. Git HEAD alone does not bind the diagnostic source files. Require a positive execution grant referencing this exact tuple. If depth 160 was not approved at input freeze, use only 24 and 32.

Once authorized, run `qps_residual_map <frozen-workload> <frozen-witnesses>` once and capture stdout into a new file in the approved private directory. Preserve failure output separately rather than overwriting the attempt. The private run record should bind UTC start/end, process arguments or their private manifest references, return status, executable path and SHA-256, the two pre/post execution input SHA-256 values, scope and grant references, and receipt SHA-256. Cross-check the contract, snapshot, `kind`, authorized depth list, primary depth, budgets, and the mapper's input BLAKE3 identities. Do not publish the receipt: it omits prose but contains workspace and source identities.

## Return the decision with its denominators

- For each actual bounded depth, report the number and fraction of **witnessed questions** with a complete set in the internal pool, in the returned menu, and fitting in that menu. Report complete delivery for QPS, within-menu BM25F, and runtime rules across witnessed questions and conditional on the oracle fit. List development-only rescues separately.
- At the primary depth, count distinct families for `discovery`, `selection`, `packing`, and `context_cannot_fit` separately. Derive these from `cases[].depths[]` at `requested_depth == 32`, grouping by `runtime_rules.class` and counting unique `cases[].family` values inside each class. Families can appear in several classes; do not sum the columns. The mapper's combined packing-or-unfit count and narrower semantic-shortlist count still drive the existing decision unchanged.
- For each arm, report offers / all questions and false offers / offers (undefined when there are zero offers). Separate false offers on witnessed-but-incomplete queries from those on adjudicated `insufficient` queries. A packing failure in this proxy identifies a product debugging lead; it does not establish live coordinator parity.
- Report exactly the mapper decision: `DISCOVERY_FIRST`, `PACKING_FIRST`, `ULTRABERT_SHADOW_PROTOTYPE`, `CHEAP_METHOD_SUFFICIENT`, or `INSUFFICIENT_EVIDENCE`. Treat it as a priority for a next study, not approval to begin one.

**Ready for scope review. Not ready to execute.** No model inference, fitting, protected evaluation, production modification, or new workspace export is authorized by this packet.
