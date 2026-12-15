# AMBIGUITIES: gr00_cleanroom_reference.py

Every point where files 01-06 are unclear or silent, with the decision taken and the reason.
Numbering is sequential. Count: 101 entries.

## A. Input and lexical rules

1. **Identifier grammar.** Not defined. Decision: `[A-Za-z_][A-Za-z0-9_-]*`, ASCII only. Reason: the spec gives only a size limit; this is the conventional shape and fits the fixture ids and assertion ids used in the packet.
2. **Identifier length unit.** Decision: UTF-8 bytes, limit 64. Reason: file 01 says "bytes".
3. **Length versus charset order.** A too-long identifier gives `ResourceLimit:IDENTIFIER` before any charset check. Reason: limits are structural bounds, checked first.
4. **Variable token.** Decision: `$` followed by an identifier. A bare `x` in a binder or term position is a syntax error. Reason: packet shows `$x` only.
5. **Whitespace.** Decision: space, tab, LF, CR, FF, VT are separators and trim characters. Reason: file 05 says "ASCII whitespace"; tabs are output separators and may appear in input.
6. **Input encoding.** Decision: the whole file must be valid UTF-8, else a format error. A UTF-8 BOM is not stripped and makes line 1 an unknown statement (format error). Reason: silent on encoding.
7. **Line handling.** Decision: split on LF; each line is trimmed. Reason: file 05 defines this.
8. **Repeated FIXTURE.** Decision: format error. Reason: silent; file 05 requires FIXTURE to be the first effective statement.
9. **Statements before FIXTURE.** Format error, as file 05 says.
10. **Statement arity.** Decision: exact token counts per statement (ENTITY/CONCEPT 1 argument, PUBLISH 0, STATE 1, PREDICATE at least 2, DOMAIN at least 4, ASSERT/ADMIT/ASK/FIND minimum as shown). Wrong counts are format errors. Reason: file 05 says "malformed statements are format errors" without listing shapes.
11. **Query-id, receipt-id and fixture-id tokens.** Query ids are not validated (any non-space token is the op). Receipt ids are validated (see the receipt identifier entry in section F). Reason: file 05 gives no rule for query ids.

## B. Format error versus operation error

12. **Where a malformed expression is reported.** Decision: parse errors inside a proposition (unbalanced parentheses, unknown head, wrong list shape, trailing text) are `OP_ERROR InvalidExpression SYNTAX`, not format errors. Reason: file 04 section 4 lists syntax errors as validation rejections and file 06 defines `InvalidExpression SYNTAX`. Format errors are reserved for statement structure.
13. **Empty proposition.** Format error (no tokens after the prefix). Reason: a statement with no proposition is a malformed statement.
14. **Generation token.** `@` followed by a canonical decimal. Anything else is a format error. Reason: file 05 gives the form.
15. **Budget token.** Detected when the token after the generation begins with `budget=`. Malformed numbers are a format error. Reason: file 05 gives the form; detection rule is implied.
16. **Member token shapes in DOMAIN.** Decision: a value-domain member without `:`, with an unknown kind, or with a payload malformed for its kind is a format error. Reason: file 05 defines member token forms; amendment 02 section 1.1 calls a malformed member a malformed member.
17. **Member kind mismatch.** Decision: a well-formed literal of the wrong kind (for example `bool:true` in an i64 domain) is `RegistryRejected MEMBER_TYPE` at PUBLISH. Reason: the code exists in file 06 and I-10 says the kind "must equal" the domain type.
18. **Entity-domain member containing `:`.** Decision: `RegistryRejected MEMBER_TYPE`. Reason: such a token is not an entity identifier.
19. **Reserved or unknown type token in PREDICATE.** Decision: any type token outside `entity|bool|i64|u64|str` is a format error (`unknown type`). Reason: file 05 says so; amendment 03 A03-C2 requires rejection, and the format error is the only rejection mechanism the statement grammar gives.
20. **Non-canonical version or generation (for example `01`, `-1`).** Format error. Reason: file 05 says "canonical unsigned decimal".
21. **Unknown statement keyword.** Format error, exit 2. Reason: file 05.
22. **Exit status for unreadable file or missing argument.** Decision: unreadable file exits 1 with a message on stderr; a wrong argument count exits 2 with a usage message on stderr. Reason: silent; exit 2 is reserved for format errors.

## C. Declarations and PUBLISH

23. **Deferred versus immediate declaration errors.** Decision: identifier charset, duplicate roles, member type and membership, duplicate members and conflicting definitions are checked at PUBLISH (deferred). Identifier length, predicate arity, domain cardinality and literal size are checked at the declaration line and the declaration is not added. Reason: file 01 section 9 and amendment 02 section A02-C2 place validation at PUBLISH; file 04/10 say limits are "enforced at declaration".
24. **Which line a PUBLISH error reports.** Decision: the PUBLISH statement's line, `line:<PUBLISH line>`. Alternative (the offending declaration's line) was rejected because the output format has no field for it. Reason: file 05 says the op for a PUBLISH error is `line:<n>`.
25. **Failed PUBLISH keeps the batch.** Decision: the pending batch stays; later PUBLISH calls repeat the failure until nothing can fix it, since fixture grammar has no discard. Reason: file 01 section 9 and amendment 02 section A02-C2; amendment 03 `discard_pending` is native-only and not in the fixture grammar (see report).
26. **Empty PUBLISH.** Decision: it still creates the next generation (a copy of the previous one). Reason: file 01 says PUBLISH "creates generation G+1".
27. **Namespaces.** Decision: entities, concepts, predicate keys `PRED@V` and domains `(context, id)` are separate namespaces. Reason: the packet describes separate kinds but does not say whether an entity and a concept may share a name.
28. **Identical redeclaration.** Decision: entities and concepts are always identical no-ops. Predicates are identical when they have the same key and the same role set, regardless of input order. Domains are identical when type, completeness and sorted member tokens match. Reason: file 01 section 9 and file 02 I-04.
29. **Duplicate role in a PREDICATE line.** `RegistryRejected DUPLICATE_ROLE` at PUBLISH. Reason: amendment 02 section 3 / file 01 section 3 place this at publication.
30. **Zero-role predicate.** Allowed. Canonical signature is `(predicate P 1)`. Reason: file 01 sets no minimum arity.
31. **Predicate version size.** Any canonical decimal (no 64-bit bound). Reason: silent on version bounds.
32. **Domain members: sort order.** Decision: bytewise order of the member token (for example `i64:-5` before `i64:10`, `i64:10` before `i64:9`). This order is used for storage, for the registry digest, for FIND iteration and for FIND output. Reason: file 05 defines "ascending member-token order (bytewise)" for FIND output; file 01 says "sorted" without a value order. Using one order everywhere keeps outputs consistent.
33. **Domain members must exist.** Entity members must be entities of the new generation, including entities declared earlier in the same batch. Reason: file 01 section 9 says "of the new generation".
34. **Domain member count.** Counts every token including duplicates. A count above 4096 is `ResourceLimit DOMAIN` at the declaration line. Reason: silent on counting; duplicates are rejected later, so counting them first is the stricter reading.
35. **String member size.** A member with more than 256 decoded bytes is `ResourceLimit LITERAL` at the declaration line. Reason: amendment 02 section 1.3 gives the limit; the declaration-time rule follows from the table.

## D. Expressions and validation

36. **Identifiers in expressions.** Length check (ResourceLimit) before charset check (`InvalidExpression BAD_IDENTIFIER`).
37. **Empty expression token.** `$` alone is `BAD_IDENTIFIER`.
38. **Bare atom in proposition position** (other than `true`/`false`) or in term position (other than `$x`): `InvalidExpression SYNTAX`. Reason: the grammar admits only those forms.
39. **Reserved heads.** Decision: list heads only. All list heads are scanned pre-order over the whole tree before the validation pass, so a reserved head anywhere reports `UnsupportedInstruction` first. Reason: file 01 section 4 item 2 precedes the single pass.
40. **Unknown non-reserved heads** (including `find` inside a proposition): `InvalidExpression SYNTAX`. Reason: file 01 section 8.
41. **Parse before validation.** Parse errors (SYNTAX, DEPTH) are raised before any validation error, even when a validation error occurs earlier in the text. Reason: file 01 section 4 "parse, then ...".
42. **Depth.** Decision: list nesting depth. The top-level list is depth 1. Atoms do not add depth. The check happens when a list is entered, so a 129th nested list is `ResourceLimit DEPTH`. Reason: file 01 says depth is checked on entry to each list.
43. **Node count.** Decision: every atom and every list in the expression tree, including the outer list. For FIND this is the whole `(find ...)` text. Checked after the validation pass. Reason: file 01 says "reader counts atoms and lists" and places node count after the pass.
44. **Order inside one node.** Decision: form and identifier checks on entry, then children left to right, then the node's own type checks. Reason: file 01 section 4 describes a single left-to-right pass; this is the most literal reading.
45. **Connective arity.** `(and P)` and `(or)` are ARITY on entry, before the operands are checked. Reason: arity is a form check and is known from the list length.
46. **Binder depth check position.** Decision: after the binder name and domain checks, before the body. Binder depth limit 32; the 33rd nested binder is `ResourceLimit BINDER_DEPTH`. Reason: file 04 section 12 and amendment 02 section 11 table.
47. **Domain lookup in binders.** The domain is looked up in the expression's context at the named generation. Reason: file 01 section 4 item 3 and file 02 I-05.
48. **REL check order.** Decision: `@`-split and predicate identifier, version canonical check, predicate existence (`UNKNOWN_PREDICATE`), then `ARITY` (more than 32 bindings), then per binding in order: form, role identifier, `DUPLICATE_ROLE`, `UNDECLARED_ROLE`, term validation, `ROLE_TYPE`, and finally `MISSING_ROLE` for the first missing role in sorted role order. Reason: file 02 I-07 and file 04 table.
49. **Undeclared role and its term.** The role error is reported before the term is validated, so a bad term under an undeclared role is not reported. Reason: left-to-right reading of I-07.
50. **Role presence versus term errors.** `MISSING_ROLE` is reported after all bindings. Reason: file 02 I-07 says so.
51. **TYPE check order.** Term validation, then `TYPE_TERM`, then concept lookup (`UNKNOWN_CONCEPT`). Reason: left-to-right.
52. **EQUAL check.** Both terms are validated first, then types are compared (`EQUAL_TYPES`). Reason: left-to-right.
53. **Literal shapes.** `(value str)` or `(value bool)` (kind valid, payload missing): `BAD_LITERAL`. Other wrong shapes: `SYNTAX`. Unknown literal kind: `BAD_LITERAL`. Reason: amendment 02 section 1.2 says "empty payload" is `BAD_LITERAL`.
54. **Literal check order.** Decision: shape and hex (`BAD_LITERAL`), then size (`ResourceLimit LITERAL`), then UTF-8 (`BAD_UTF8`). Reason: amendment 02 section 1.3 says the size limit counts decoded bytes, and the UTF-8 check needs the decoded bytes first. The order matters only for an oversize, invalid UTF-8 literal.
55. **Uppercase hex.** `BAD_LITERAL`. Reason: file 01 says HEX is lowercase, so uppercase is not canonical.
56. **Integer literals.** Canonical decimal only (no leading zeros, no `+`, no `-0`). Out-of-range i64 or u64 is `BAD_LITERAL`. Reason: file 01 section 6 gives the canonical forms; the packet sets no range error code.
57. **Variable scope and shadowing.** Innermost binder wins. Unbound variables are `ScopeViolation UNBOUND_VARIABLE`, including in branches never evaluated. Reason: file 01 section 4 item 4 and file 02 I-01.
58. **Binder types.** A variable's type is the member type of its domain. Reason: file 01 section 2.

## E. Canonicalization, identities and step accounting

59. **Canonical size.** Checked after canonicalization for ASK, FIND (on the canonical query text), ASSERT and ADMIT ground atoms. `ResourceLimit CANONICAL` when the length exceeds 65536. Reason: file 01 section 10 gives the limit without saying which canonical text it measures; the query text is the closest match.
60. **Source identity for ASK and ASSERT.** The proposition text after the prefix (and budget), trimmed. Reason: file 05 "the expression trimmed"; the budget and generation are part of the prefix, not the expression.
61. **Source identity for FIND.** The whole `(find ...)` text, trimmed. Reason: file 05.
62. **Predicates referenced.** Every `rel` node in the canonical tree, including those in branches that are never evaluated. Reason: file 01 section 7 says "each referenced predicate version" without limiting to evaluated branches.
63. **Empty signature block.** `canonical + "\n"` with no sig lines. Reason: file 05 gives this exact rule.
64. **Canonical query form for FIND.** `(find <domain-id> <canonical body>)`, with the body in `$x` index 0. The domain identifier (not its member type) is included. Reason: file 05 and amendment 02 section 3.
65. **FIND identities.** Reported in both COMPLETE and INCOMPLETE lines (source, semantic, instance). Reason: file 05 gives both formats; amendment 02 section 3 overrides addendum I-08.
66. **Provenance line.** `fixture:<fixture-id>:line:<n>` with `n` the statement line. Reason: file 01 section 7.

67. **Step accounting: what is charged.** Decision: one step per proposition node visit (including `true`, `false`, `rel`, `type`, `equal`, `not`, `and`, `or`, quantifiers), one step per quantifier member iteration, and one step per FIND candidate. Terms, the FIND root and the ASK root (other than as a proposition visit) are not charged separately. Reason: file 01 section 14 says "expression-node visit", and the addendum and amendment use the same term; terms are substituted rather than visited.
68. **Step timing within an iteration.** Decision: the iteration step is charged before the member's body is evaluated. Reason: silent on ordering; it only matters at the budget boundary and this choice is the one consistent with "steps used so far".
69. **Addendum I-11 (empty incomplete domain, "no step is spent").** Decision: the quantifier's own node-visit step is still charged. Only member iterations are free. Reason: file 01 section 14 charges every expression-node visit; I-11 reads most naturally as "no candidate step", and the literal reading of file 01 is required by file 05.
70. **Budget refusal.** A step that would exceed the budget is refused and not counted (addendum I-13). `Incomplete` reports the steps actually used. Reason: I-13.
71. **Budget zero.** Allowed. The first charge fails, so the result is incomplete with `steps=0`. Reason: silent; the default of zero is the literal reading.
72. **Budget above 1,000,000.** `ResourceLimit STEPS`, checked after the generation check and before validation. Reason: file 05 says "a larger value is ResourceLimit STEPS"; the order is chosen to match the generation-first order in file 01.
73. **Operation check order (ASK/FIND).** Context identifier, generation (GenerationMismatch), budget, parse, reserved scan, validation, node count, canonical size, evaluation. Reason: file 01 section 4 order and file 05.
74. **Incomplete FIND.** `classes` lists only the candidates classified before the budget ran out. `next` is the first member not classified. Reason: file 01 section 15 and file 05.
75. **Result count limit.** `ResourceLimit RESULTS` is never produced. Reason: amendment 02 section 11 states the result count equals the domain size, which is at most 4096.

## F. Evidence, admission and assertions

76. **Evidence key.** The canonical encoding of the ground atom. Records are not keyed by registry generation. Reason: file 01 says the status is of "the ground key"; the canonical form already includes the predicate version.
77. **Assertion identifiers.** `A<k>` per context. Failed assertions do not consume an id. Reason: file 05.
78. **ASSERT validation generation.** The latest published generation. Reason: addendum I-06.
79. **ADMIT validation generation.** The latest published generation. Reason: addendum I-06.
80. **ADMIT check order.** Context identifier, receipt identifier (length, then charset), ground validation, `NOT_GROUND_ATOMIC`, canonical size, source syntax (`BAD_SOURCE`), source matching (`SOURCE_MISMATCH`), then replay or `RECEIPT_CONFLICT`. Reason: file 01 section 11.1 says all checks run before any mutation; the order within them is not stated.
81. **Receipt identifier errors.** Too long: `ResourceLimit IDENTIFIER`. Bad charset: `AdmissionRejected BAD_RECEIPT`. Reason: file 06 gives BAD_RECEIPT; receipts are identifiers for the size limit.
82. **Owner label grammar.** The identifier grammar, length 64. Anything else is `BAD_SOURCE`. Reason: silent; the label is only a label (amendment 02 section 4.2).
83. **assertion source lookup.** Identifier must exist in the same context. Absent assertion is `SOURCE_MISMATCH`, not `BAD_SOURCE`. Reason: file 01 says the source "must exist ... (SOURCE_MISMATCH otherwise)".
84. **Receipt digest source.** The source string as written in the statement. Reason: file 05 gives the digest formula with `source`.
85. **Receipt digest generation.** The latest generation at admission, in decimal. Reason: file 05.
86. **Replay.** A replay returns the sequence of the original record and changes nothing. A different digest under the same receipt id is `RECEIPT_CONFLICT`. Reason: file 01 section 11.1.
87. **Admission and status ordering.** A record's sequence is the context-local count after increment. Status tests `first sequence <= snapshot evidence generation`. Reason: file 01 section 11.1 and file 05.
88. **Snapshot evidence generation.** The current record count, since the program is single-threaded and evaluation reads the same state. Reason: file 01 section 9.
89. **ASK on an unknown context.** Empty state is created; no error. Reason: addendum I-05.

## G. Registry digest, STATE and output

90. **Registry digest scope.** Latest generation's full snapshot, all contexts. Reason: file 05 lists the body and says STATE's `registry:<G>` is the latest generation.
91. **Domains in digest.** Ordered by context, then identifier, bytewise. Empty member lists keep the trailing space. Reason: file 05 specifies both.
92. **STATE on an unknown context.** Zeros and empty lists. Reason: file 05.
93. **Receipt list.** Sorted by receipt id, bytewise. Reason: file 05.
94. **Output op for ASSERT, PUBLISH and declaration errors.** `line:<n>`. Reason: file 05.
95. **Output op for ADMIT errors.** The receipt identifier as written. Reason: file 05.
96. **GenerationMismatch line.** Ends with a tab, empty code. Reason: file 05.
97. **Output encoding.** UTF-8 bytes, LF line endings. No output at all when there are no lines.
98. **Format errors and output buffering.** All output is held until the end, so a format error anywhere in the file produces no stdout. Reason: file 05 "no standard output".

## H. Harness trust boundary (amendment 02 section 4)

99. **Admission authority in the fixture.** The fixture runner is the trusted harness, so ADMIT statements are accepted from the fixture. The `owner:` label is recorded and is not authenticated. Reason: amendment 02 section 4.2 and file 04 section 5.2 define the fixture harness as the trusted boundary.

## I. Not implemented

100. **`discard_pending`.** Not implemented. Amendment 03 section 6 says no fixture statement exists for it and the three-way differential does not exercise it.
101. **`STATE` as an instruction.** Implemented only as the file 05 inspection statement.
