# GENESIS V4-04C-01 — Scientific closeout addendum (V01)

**Scope:** read-only reconciliation. No packing operator was implemented. The only new code is a read-only score probe in the isolated tree (`gen-engine-c-instr/src/bin/c_beta_probe.rs`). The canonical `gen-engine/src` is unchanged. Gold fields are used only to classify outcomes here, not in any runtime path.

**Inputs:** `experiments/genesis-gen-00/data/gen00-t1-diagnostic-ge-v02.json` (472 passages, 144 queries); `gen-c-atomic/raw/C_ARMS_RAW.json`; `gen-c-atomic/raw/C_BETA_PROBE.json`; `gen-c-atomic/C_ARMS_ANALYSIS.json`; `gen-c-atomic/C_BETA_RECONCILIATION.json`.

## Closeout status

| Claim | Status | Basis |
|---|---|---|
| Atomic integrity | **Established** | C1 delivers no witness text without its required attachment (stranded text 8 → 0). |
| Witness recovery | **Not established** | Complete delivery is 135/144 in both arms. C1 recovers no historical case. |
| Identity binding (beta to alpha) | **Unresolved** | No runtime-visible relation was found in the packet. See item 2. |

## Physical attribution (preserved from V01)

| Query | C0 (historical) | C1 (atomic) | Visibility class |
|---|---|---|---|
| `fam_v2_ge_comp_1_q7`, `fam_v2_ge_comp_2_q0`…`q6` (8) | PACKING_BUDGET_STARVATION (witness text packed, attachment not) | ADMISSION_OMISSION_IN_MENU (witness object not admitted) | Attachment identity not visible at runtime; selection is by tie order |
| `fam_v2_ge_comp_2_q7` (1) | MENU_EVICTION | MENU_EVICTION | Gold beta not in the menu |

## Answers

**1. Are the 24 beta records identical apart from identity?** Yes. All 24 have the same title (`Beta epoch_5`), text (`Phase beta: epoch_5 arms acoustic_beacon with attached diagram.`, 63 bytes), attachment bytes (2048), validity (from 5000, open-ended), revision group (none) and stale flag (false). Only `id` differs.

**2. Is there a legitimate runtime-visible binding from each beta to its alpha node?** No, not in this packet. The beta records name no subsea node. Their text names `epoch_5` and `acoustic_beacon`, which are shared by all 24 betas. The query text names the node (for example `subsea_node_2_0`), but nothing in the beta record links it to that name. The only links found are:
- ID adjacency. Alpha `80144` sits immediately before beta `80145`, and the pattern repeats through the set. This is fixture arithmetic, excluded.
- Gold witness pairing (`witness_alternatives`). Gold-only, excluded.

So the binding is **unresolved**. The evidence supports "no deployable binding found", not "binding proved absent in the world".

**3. Are the attachment contents available to GEN?** No. The packet and engine carry `attachment_bytes` only (an integer). `PassageRecord` has no content field. GEN accounts for the byte cost and never sees the attachment content. Its information visibility class is **NOT_AVAILABLE**.

**4. Do both arms select the same 15 attachment IDs across all 24 queries?** Yes. Both arms pack the identical set in 24/24 queries: `80145, 80148, …, 80187` (every third ID, 15 items). These are the first 15 attachment-bearing IDs in ascending order.

The mechanism is a score tie. For every attachment-bearing query, the probe shows all 24 beta records in the pool with one identical score (one distinct value per query). Menus order the betas by ascending ID in 24/24 queries. The attachment phase therefore takes the lowest-ID betas in every query, independent of the query's node.

Which 9 queries fail follows from that ordering. The gold beta for each of the 9 failing queries has an ID above the packed range (`80190`…`80214`). The ID order is a fixture property. The tie-break rule is a real runtime behaviour, but in this packet the insertion order and ID order coincide, so the two cannot be separated here.

## Information-visibility classification (separate from physical attribution)

| Item | Class | Note |
|---|---|---|
| Beta content and metadata | Visible, identical | Carries no node identity |
| Beta to alpha binding | **NOT_RUNTIME_VISIBLE / unresolved** | No field in the record or query links them |
| Attachment content | **NOT_AVAILABLE** | Byte count only |
| Attachment selection rule | Runtime-visible, content-blind | Score tie broken by menu/ID order |
| Gold witness association | Gold-only | Excluded from any deployable rule |
| ID adjacency and insertion order | Fixture artifact | Excluded from any deployable rule |

## Implication for any future recovery

The 8 starved witnesses can be recovered only by a rule that binds each beta to its query's node. No such rule is available from the runtime-visible fields. A rule that selects by ID order would reproduce the fixture, not the evidence. A future operator would need an independently legitimate binding source, supplied as a separate, owner-authorized data item. This addendum does not propose one.

## Limits

- One packet (144 queries, 24 attachment-bearing), exposed. No held-out evidence.
- Tie-break order (ID versus insertion) is not separated, because they coincide in this packet.
- Attachment content is not in the packet. The "attached diagram" is a text claim, not an observable object.

## Files

- `gen-c-atomic/C_BETA_RECONCILIATION.json`: per-query attachment sets, gold beta, boundaries, field identity, probe summary
- `gen-c-atomic/raw/C_BETA_PROBE.json`: per-query beta scores (24 queries)
- `gen-engine-c-instr/src/bin/c_beta_probe.rs`: read-only probe
