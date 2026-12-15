# DEFECTIVE REFERENCE NEGATIVE CONTROL (`Stage R1 · CA-1R`)

- **R1.1 Mandatory Nonidentity Witness (`M0=P1=swap(e1,e3), M1=I`):** Repaired accepts (`M0 e3 = e1`, `True`); Defective rejects (`M0 e3 = e3`, `True`).
- **R1.2 Exhaustive First-Link (`168 x 168 x 7 = 197568`):** Repaired `197568` correct / `0` incorrect; Deliberately Defective `28224` correct (`28,224 = 168*24*7` accidental `P1 x = x` coincidences) / `169344` incorrect (`169,344 = 6/7` failure rate).
- **R1.3 Multi-Link Invariant (`M_i = L_i M_0^((-1)^i) R_i`):** `120/120` prefixes verified across even/odd parities (`120` non-commuting pairs) with future product blocking verified.
