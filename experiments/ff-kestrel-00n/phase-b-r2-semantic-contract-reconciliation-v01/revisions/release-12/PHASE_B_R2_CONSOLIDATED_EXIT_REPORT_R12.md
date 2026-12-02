# FF-KESTREL-00N Phase B-R2 Consolidated Exit Report — R12

**Date:** 2026-11-29  
**Run:** `FF-KESTREL-00N-PB-R2-TEACHING-20261129-12`  
**Disposition:** `PARTIAL_NOT_FROZEN`  
**Phase C:** `BLOCKED`  
**Protected evaluation and QUAL:** unopened; no QUAL generated.

## Decision

R12 completes a versioned annotation-policy repair, regenerates TRAIN/DEV, passes structural, tokenizer, schema, and targeted construction audits, and completes a fresh agent-led semantic review sample with English-first adjudication. It does **not** complete the original semantic-validation acceptance gate for the full TRAIN/DEV population, and no dataset freeze is declared. The reviewed panel also exposes a remaining object-versus-place type-policy ambiguity. R12 therefore remains a research release for review, not accepted gold for Phase C.

## What was completed

- Policy v9, schema v5, and scoring v7 were frozen before R12 blind review; the predecessor Phase A numerical reference was not changed.
- R12 regenerated **800 TRAIN roots + 160 DEV roots = 960 roots**, **1,920 latent states**, and **3,840 rendered documents**. Roots, states, and documents are distinct units.
- Structural, duplicate/leakage, exact-byte-span, schema, tokenizer-boundary, and B1/B3/B7 construction audits passed their declared scopes. No model forward, representation extraction, head training, backbone adaptation, Phoenix assistance, or protected-data access occurred.
- A fresh 64-root / 256-document DEV sample covered all eight families. Three independent annotators covered disjoint family-complete partitions. Predictions were committed and passed exact-span/reference and JSON Schema checks before target comparison.
- Raw differences occurred in **144/256** documents. English-first adjudication assigned 48 to reviewer error, 64 to scoring/alignment (48 full-stop-equivalent spans and 16 sufficient evidence-boundary alternatives), and 32 to annotation-policy ambiguity about an artifact container's entity type. No generator or renderer defect was confirmed in this R12 sample. Details are in the private adjudication ledger; only aggregate results and synthetic witnesses are exposed here.
- The reviewer's report of 16 quarantined B3 documents is not accepted: those rows explicitly state that the signer is unresolved, which is representable under schema v5. They remain supported partial records and are not quarantined merely for containing an unresolved participant.

## Coverage limits and required follow-up

R11 and R12 together review **128/960 roots (13.33%)** and **512/3,840 documents (13.33%)**, all from DEV. TRAIN has no independent English-first review. These are not an itemwise semantic census and are not human gold adjudication. Passing structural checks does not close the missing semantic coverage. The dataset remains unfrozen until the original semantic-validation acceptance requirement is met, discrepancies are adjudicated, and all accepted records are text-supported.

R12 remains bound to Policy v9, Schema v5, and Scoring v7. Prospective Policy v10, Schema v6, and Scoring v8 clarify type-versus-role assignment, treatment of explicit unresolved participants, and evidence alternatives. They are not retroactive; a successor release must freeze them before regeneration/review and recheck the B8 type rows.

## QUAL custody blocker

The central Notebook search returned only proposed design/critique notes and no custodian or grant. An attempted handoff to the owner on the lab board was rejected with: `caller 'scientist_1_chatgpt' lacks 'board:write' scope to post on lab_board`. The separate permanent-library connector reports board read/write, but those scopes are not custody authority. No independent registered custodian, authorized run ID, stage, policy hash, expiry, permitted custody actions, or custody receipt is available. The scientific Owner GO does not supply that central grant. QUAL must not be generated until the exact authorization is issued through the central custody route.

## Exit status

The Phase B-R2 objective is **not complete**. The open items are: (1) meet the full semantic-validation coverage gate, including TRAIN and all accepted DEV records; (2) freeze the prospective contract before any successor review and resolve/recheck the B8 type distinction; and (3) obtain the exact central QUAL custody grant and independent custodian. Only after dual-scientist exit review and the authorized custody route may Phase B be frozen. Phase C training remains closed.

The open, non-sensitive evidence is registered in the Kammi Lab Library and Scientist Notebook as proposed research records. Blind packets, selection keys, annotations, private ledgers, and custody materials are excluded.
