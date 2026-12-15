# GR-00 SISA-K0 · Final Readiness Contract Amendment 04

Campaign: grimoire-gr00-sisa-kernel-v01
Authorization: OWNER_GO__GRIMOIRE__GR00__CLEANROOM_CLOSURE (parent OWNER_GO__GRIMOIRE__GR00__FINAL_READINESS_CLOSURE)
Accepted checkpoint before this amendment: 7a86ed5d (H10 development checkpoint, GR00_SISA_K0_HOLD)
Status: prospective. Recorded before either evaluator is modified. No evaluator source is changed by this document.

Items marked **[drafter decision, owner to confirm]** were not fixed by the owner directive. The drafter chose the reading shown. The owner may overrule any of them before the independent implementation begins, and such a change must be recorded as a further amendment.

## 0. Precedence

Where documents conflict, the higher document governs:

1. This amendment (04).
2. GR00-FINAL-READINESS-CONTRACT-AMENDMENT-03.md.
3. Pre-terminal hardening amendment 02, recorded as section 15 of GR00-PRETERMINAL-HARDENING-CONTRACT.md.
4. GR00-K0-CONTRACT-V02-ADDENDUM-01.md.
5. GR00-K0-CONTRACT-V02.md.
6. GR00-CANONICALIZATION-CONTRACT-V01.md.

One conflict is resolved here explicitly. GR00-CANONICALIZATION-CONTRACT-V01.md section 6 describes a fixture surface (`PRED`, `DOMAIN`, `ASSERT`, `QUERY`) that is not the surface the K0 candidate and the v03 reference implement. The fixture grammar of GR00-K0-CONTRACT-V02.md section 17 (`FIXTURE`, `ENTITY`, `CONCEPT`, `PREDICATE`, `DOMAIN`, `PUBLISH`, `ASSERT`, `ADMIT`, `ASK`, `FIND`, `STATE`) governs. Canonicalization section 6 is superseded for fixture syntax only. Its rules that still apply are: lines starting with `#` and blank lines are ignored, keywords are case-sensitive, and a format error stops the run with exit status 2 and no stdout.

**[drafter decision, owner to confirm]** Line numbers used in provenance and in OP_ERROR lines count physical lines of the fixture file, starting at 1. Blank and comment lines are counted.

## 1. A04-C1 · Reserved instruction names are scoped by grammatical position

### 1.1 Rule

The reserved head list of GR00-K0-CONTRACT-V02.md section 8 is unchanged. Its scope is narrowed. A reserved spelling is rejected only where the grammar places an instruction head. It is an ordinary identifier everywhere else.

Classification follows the grammatical position of the token. It is not based on a global spelling blacklist.

### 1.2 Positions

| Position | Example | Classification |
|---|---|---|
| Fixture statement keyword | `event ...` as a line | Format error (unknown statement). Exit 2, no stdout. |
| Instruction head: first element of a compound expression that is not a binding pair | `(property (ref Key))` in term or proposition position | `OP_ERROR UnsupportedInstruction:property`. Run continues. |
| Role name: first element of a binding pair `(ROLE TERM)` inside `rel` | `(property (ref Key))` in the bindings of `(rel OWNS@1 ...)` | Role name, not an instruction. Valid if declared for the predicate. |
| Undeclared role name | `(property ...)` in `rel` bindings, `property` not declared for the predicate | Existing undeclared-role error. Not `UnsupportedInstruction`. |
| Declared identifier: entity, concept, predicate, domain, context, fixture, assertion or source name | `ENTITY property`, `PREDICATE property 1`, `(ref property)` | Ordinary identifier. Governed by the identifier and registry contracts. |
| Literal payload | `(value str HEX)` where HEX encodes the spelling | Data. Not classified. |

A binding pair is identified by the position its enclosing `rel` form gives it, not by its spelling. In `(rel PRED@V (ROLE TERM)*)`, every element after `PRED@V` is a binding pair. Its first element is a ROLE. Its second element is a TERM.

Terms are expressions. A parenthesized form in term position is an instruction head candidate, and the rule in the table applies to its first element.

### 1.3 Order

Validation order is unchanged from GR00-K0-CONTRACT-V02.md section 4: parse, then instruction-head classification, then the single left-to-right pass, then the whole-tree resource checks. Within the pass, the first instruction head that is reserved is reported.

### 1.4 Unknown heads

A non-reserved, unregistered token in instruction-head position is `InvalidExpression:SYNTAX`, as GR00-K0-CONTRACT-V02.md section 8 already states. This amendment does not change it.

## 2. A04-C2 · Multiple FIXTURE blocks

### 2.1 Structure

A fixture file may contain one or more `FIXTURE` blocks. A block runs from its `FIXTURE <id>` line to the line before the next `FIXTURE` line, or to end of file.

Each block initializes a fresh independent machine state. The following are reset at the start of each block:

- The registry and its generation counter.
- Pending declarations.
- The assertion ledger.
- The evidence store.
- Context-local evidence generations.
- Admission receipt identities.
- All fixture-local sequence counters.

No state carries across a `FIXTURE` boundary. Context isolation semantics apply within a block exactly as before.

### 2.2 Identifiers

Fixture identifiers are unique within one fixture file. A duplicate fixture identifier is a format error.

**[drafter decision, owner to confirm]** The duplicate-identifier rule is classed as a format error, because it can only be detected by reading the whole file. Exit status 2, no stdout.

Identifiers of registry objects, admission receipts and similar objects may repeat across blocks. Within one block, they keep their existing uniqueness rules.

### 2.3 Format errors and output

Operations before the first `FIXTURE` line are malformed fixture input. This is a format error.

**Whole-file validation before output.** A conforming runner reads and validates the complete fixture file, including every block's statement syntax and every fixture identifier, before it prints any stdout line. If any format error exists anywhere in the file, the run exits with status 2 and prints nothing to stdout. The reason goes to stderr.

This is required so that a malformed later block produces no partial stdout.

An operation error (`OP_ERROR`) in one block does not stop the run. Later operations in that block and all later blocks still run, as GR00-CANONICALIZATION-CONTRACT-V01.md section 6 and GR00-K0-CONTRACT-V02-ADDENDUM-01.md section I-09 already state.

### 2.4 Provenance and identities

Fixture-local provenance is `fixture:<fixture-id>:line:<n>`, where `<fixture-id>` is the identifier of the block containing the statement and `<n>` is the physical line number in the file (section 0).

The source, semantic and instance identity contracts are preserved as stated in GR00-K0-CONTRACT-V02.md section 7 and the amendments. Source identity is determined by expression text and is unchanged. Semantic identity is determined by canonical form and referenced signature digests and is unchanged. Instance identity changes only through its provenance label, which now names the block.

### 2.5 Output lines

Output lines carry the block identifier in their first tab-separated field, as the existing format does (`<fixture>\t<op>\t...`). Declarations still print nothing on success.

## 3. Required direct fixtures

The following are required test cases. Each is an independent case whose expected result is stated normatively. Exact output lines are generated from the frozen specification packet, not copied from any evaluator.

### 3.1 A04-C1 cases

| ID | Case | Normative expected result |
|---|---|---|
| R1 | Reserved spelling `property` as a declared role of a predicate | Accepted. No `UnsupportedInstruction`. The assertion is admitted. |
| R2 | `property` declared as an entity and used through `(ref property)` | Accepted. The entity is registered as an ordinary identifier. |
| R3 | `property` declared as a predicate and used as `(rel property@1 ...)` | Accepted. The predicate is an ordinary identifier. |
| R4 | `(property (ref Key))` in term or proposition position, where `property` is an instruction head | `OP_ERROR UnsupportedInstruction:property`. Run continues. |
| R5 | `property` as an undeclared role in `rel` bindings | Existing undeclared-role error. Not `UnsupportedInstruction`. |
| R6 | Reserved instruction nested in a proposition, e.g. `(and (rel P@1 ...) (event ...))` | `OP_ERROR UnsupportedInstruction:event`. |
| R7 | `(value str 70726f7065727479)`, which is the string `property` in canonical hex | Accepted as a string value. Not classified as an instruction. |

### 3.2 A04-C2 cases

| ID | Case | Normative expected result |
|---|---|---|
| B1 | File with one `FIXTURE` block | Normal output for that block. Exit 0. |
| B2 | File with two valid blocks | Each block's output is independent. Exit 0. |
| B3 | Same registry identifier defined in two blocks | Accepted in both. Each block has its own registry. |
| B4 | Same admission receipt identifier in two blocks | Accepted in both. No cross-block receipt collision. |
| B5 | Evidence asserted and admitted in block 1, absent in block 2 | Block 1 finds it. Block 2 does not. |
| B6 | Pending declaration made in block 1, not published | Not visible in block 2. Operations in block 2 that depend on it give the existing error for an undeclared name. |
| B7 | Registry generation advanced in block 1 | Block 2 starts at the initial generation. |
| B8 | Duplicate fixture identifier in one file | Format error. Exit 2, no stdout. |
| B9 | Operation before the first `FIXTURE` line | Format error. Exit 2, no stdout. |
| B10 | Block 1 valid, block 2 malformed | Format error. Exit 2, no stdout, including no output for block 1. |

## 4. Historical attempts

The UNQUALIFIED clean-room attempt and its exposure receipt are retained unchanged:

- `reference/gr00_cleanroom_reference_UNQUALIFIED.py`
- `receipts/GR00-CLEANROOM-REFERENCE-EXPOSURE-RECEIPT.json`
- `reference/gr00_cleanroom_AMBIGUITIES.md`

The attempt is not independent evidence. It is recorded as follows.

| Observed failure | Classification |
|---|---|
| Rejected all 23 binder-fixture lines as `UnsupportedInstruction(property)` | Specification ambiguity (contract section 8 wording) **and** implementation reading defect (the reserved list was applied to role names). Resolved by A04-C1. |
| Format error at the second `FIXTURE` block of the multi-context population | Specification ambiguity (contract silent on multiple blocks). Resolved by A04-C2. The attempt's runner also did not implement multiple blocks, which is an implementation failure. |
| Repository context was present in the implementer's session | Information-boundary failure. The independence claim of that attempt is void. |

Any new attempt carries a distinct attempt identity. No earlier attempt is overwritten.

## 5. Scope limits

- The SISA instruction set is not expanded.
- No K1 or K2 functionality is introduced. No GR-01 functionality is introduced.
- Exit codes are unchanged: 0 for success, 2 for format errors.
- Output field formats are unchanged except where this amendment states otherwise.
- Resource limits in GR00-K0-CONTRACT-V02.md section 10 and the amendments are unchanged.

## 6. Relationship to the specification packet

This amendment is an input to the consolidated normative specification packet (GR00-CLEANROOM-SPECIFICATION-PACKET.md). The packet must incorporate sections 0 to 3 of this amendment. The packet is hashed and frozen before any independent implementation begins. Freezing is not part of this document.
