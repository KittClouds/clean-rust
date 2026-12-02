# Semantic Graph 0.2 draft

Input remains source-selected text, public typed entity registry and original
Unicode code-point extent. Model input excludes mechanics, action labels,
completeness declarations and family IDs. Compiler metadata cannot grant truth.

Content nodes retain Graph 0.1 relation identities, typed roles and topic literals.
They do not assert truth, polarity or currency. Operator nodes point to content
or another operator. Ordered nesting is meaningful: REPORT(NEGATE(P)) differs
from ASSERT(NEGATE(REPORT(P))). Shared content and source identities are supported.
Sources use declared agent registry identities, not fabricated evidence authorities.

Operators: ASSERT, NEGATE, REPORT, QUOTE, HISTORICAL, GOAL, HYPOTHETICAL,
UNCERTAIN, NOT_STATED, INSUFFICIENT_EVIDENCE. The last three are distinct:
explicit recorded uncertainty, explicit unstated status, and insufficient evidence.
An absent assertion creates none of these automatically. Each operator retains
temporal reference and source endorsement (endorsement is not a truth certificate).

Evidence for every node uses original text code-point intervals. These are
proposed supporting spans, not semantic certificates. Constituents reference
roots; unresolved material remains visible and blocks complete acquisition.
Caps: 16 content nodes, 64 operators, depth 8. Cycles, orphans, dangling references,
invented entities, wrong typed roles, unknown operator types and source omissions
are rejected. Overflow must be reported, never silently truncated.

Only direct ASSERT at PRESENT, optionally containing one NEGATE immediately
above content, yields a proposed current fact. Reports, quotes, history, goals,
hypotheticals and epistemic operators are never promoted. Even an endorsed report
does not become a known fact. Denying a report does not negate its inner event.
Projection of explicit uncertainty/goals will be separately tested against the
unchanged BANK engine; Graph 0.2 itself is independent of BANK projectability.

This is an engineering draft, not yet an authoritative independent target contract.
