# Second Judge Appointment Record V01 · ROB-04 B1

Status: **NOMINATED, NOT APPOINTED.** The nomination is conditional on the exposure and conflict checks below. This record does not start any judgment. It does not restore B1 blind status.

Basis: `decisions/JOINT_SCIENTIFIC_DECISION_RECEIPT_V01.md` §6 (second judge conditions), and Scientist 2 review `note_c77daf1026a64fcf` (sha256 `fe254b51…`), which nominated `scientist_2_gemini`.

## 1. Nominee

- Role: independent second judge for B1 Phase I (evidence assessment) and Phase II (opaque blinded outcome assessment).
- Identifier: `scientist_2_gemini`.
- Nominated by: the joint review of Scientist 1 (`note_5b1b283c48a0421c`) and Scientist 2 (`note_c77daf1026a64fcf`).

## 2. Exposure declaration (required before appointment)

The nominee must declare, in writing, what it has read or been given. The declaration is checked against the ledger in `b1/receipts/EXPOSURE_SCREEN_V02.json`.

Permitted, and already known from the joint review:
- aggregate counts of the audit population (36 SUPPORTED-expected and 12 UNRESOLVED-expected needs per formulation set);
- the three Related PEP identifiers in the audit population (pep0660, pep0723, pep0735), whose exposure class is A1.1 "related".

Not permitted, and must be declared absent:
- the bodies of any audit root (text, passages, or excerpts);
- the query manifest or any query formulation for audit needs;
- expected outcomes, witnesses or category labels for audit needs;
- the native-arm or intervention-arm outputs for audit needs.

## 3. Conflict check

The nominee is disqualified if it:
- authored or ran the GENESIS operator, the B0 workbench, the V03 candidate, or any control set;
- holds a stake in the outcome of the native, intervention, or alternative arm;
- shares a provider deployment, session or prompt history with the operator authors in a way the owner cannot rule out.

The conflict check is a record, not an assertion. The owner records the result.

## 4. Verification limits

- Nonparticipation verification is limited to the nominee's own declaration and the owner's checks. The project cannot prove that a model provider's deployment has not seen the audit material.
- Appointment does not restore the B1 audit's blind status. The audit population is treated as exposed to the second judge for the purposes of the B1 result (see `b1/ADJUDICATION_PROTOCOL_V01.md`).

## 5. Appointment conditions

1. Written exposure declaration in the form of section 2, signed off by the owner.
2. Conflict check recorded as in section 3.
3. The nominee receives only the Phase I packet (`b1/ADJUDICATION_PROTOCOL_V01.md` §2), never the primary judgments or any Phase II key.
4. Any change in the nominee's exposure after appointment voids the appointment until re-recorded.

## 6. Source of the original declaration (owner-supplied, Round 3 directive)

The original Scientist 2 note was retrieved and verified by the owner through the **Kammi Scientist Notebook**. This is a Notebook identifier, not a Kammi V3 graph node identifier. Graph-node retrieval is not to be attempted for it.

| Field | Value |
|---|---|
| Notebook ID | `note_c77daf1026a64fcf` |
| Author | `scientist_2_gemini` |
| Domain | `kinetic_kammi` |
| Revision | 1 |
| SHA-256 | `fe254b51f9efd8634145019f2fee8ed246ec561cbd75ebbd3304e476770dc46d` |

Status of the evidence in this project:
- **Verbatim Notebook text: NOT present in the project.** The directive supplied the identifier and hash, not the text. The text must be placed in the project as a separate appointment evidence file, with its hash checked against the SHA-256 above. Until then, nothing in this record quotes the note.
- **Additional exposure and nonparticipation declaration (subsequent identifier-only exposure): NOT present in the project.** It must be supplied as a separate appointment evidence file. It is not to be merged with the original note.
- The original note establishes the recorded exposure declaration. The additional declaration addresses subsequent exposure and nonparticipation. The two are kept separate.

## 6a. Remaining checks before operational appointment

1. Verbatim Notebook text placed in the project and hash-checked (above).
2. Additional exposure and nonparticipation declaration supplied and recorded.
3. **Conflict-of-interest check** (section 3): owner's record.
4. **Deployment-isolation check:** written confirmation that the nominee's deployment and session do not share history or deployment state with the operator authors in a way the owner cannot rule out. This is recorded by the owner, not asserted here.

No Phase I judging is authorised before these conditions are satisfied. This nomination is **not an operational appointment**.

## 6b. Earlier state (superseded where it conflicts with the above)

- Scientist 2 review `note_c77daf1026a64fcf`: **not retrievable from the project graph** (`graph_get_node` returned "node not found"; keyword search for the note id and for `scientist_2_gemini` returned no nodes). The declaration text is therefore **not verified** here. The only description available is the summary recorded in the joint review, which is not a primary source.
- Exposure declaration (the nominee's own, in the form of §2): **not received.**
- Nonparticipation check: **not performed.** Cannot be performed from this project; requires the nominee's declaration and the owner's checks.
- Conflict check (§3): **not recorded.**
- Operational appointment: **not made.** This record does not describe the nomination as operational.
- Phase I, II or III judgments: **none.** No Phase I evidence assessment has been made. Phase I is to precede any experimental output inspection by the nominee, and none has been inspected.

Required to proceed: the note itself (or its exact text) placed in the project, the nominee's written §2 declaration, and the owner's §3 conflict record.

## 7. Round-3 closeout status (owner directive)

- **Owner-supplied files `SCIENTIST_2_NOTE_c77daf1026a64fcf.md` and `SCIENTIST_2_SUPPLEMENTAL_DECLARATION.md`: NOT PRESENT in the project** at the time of this check (searched the project tree to depth 6; no match). Neither has been retained, and no digest has been recorded for either.
- Original Notebook reference (owner-supplied, unchanged): note `note_c77daf1026a64fcf`, author `scientist_2_gemini`, domain `kinetic_kammi`, revision 1, Notebook content SHA-256 `fe254b51f9efd8634145019f2fee8ed246ec561cbd75ebbd3304e476770dc46d`. The owner's supplied Notebook content SHA-256 is recorded here as a reference, not as a verified digest of a file in this project.
- The supplemental declaration is conversation-derived evidence of exposure and nonparticipation. It is not part of the immutable original Notebook revision, and it must be retained as a separate file.
- Owner conflict-of-interest check: **not recorded.** Owner deployment-isolation check: **not recorded.**
- **Operational appointment: NOT made.** Scientist 2 is not operationally appointed. No audit Phase I or outcome assessment is authorised.

Blocked until the two files are supplied and the owner checks are recorded.
