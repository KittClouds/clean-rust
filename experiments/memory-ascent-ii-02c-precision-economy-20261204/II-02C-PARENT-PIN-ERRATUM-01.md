# II-02C Parent Pin Receipt · Erratum 01

**Applies to:** `II-02C-PARENT-PIN-RECEIPT.json`  
**Correction type:** field-label clarification only

The receipt field `fixture_artifact_entries_verified: 133` uses an overly narrow label. The 133 entries are the II-02A manifest's `experiment_artifacts` entries; they are not all fixture files. The correct description is **133 experiment-artifact entries verified**.

The count and verification result are unchanged: 16 source-file entries plus 133 experiment-artifact entries, 149 total; all 149 matched the pinned manifest paths, byte lengths and SHA-256 values. The II-02A manifest digest remains `1844488578205bdccbac2281fe5f67c7d44c441cd76278dfdaf1b007feef8aa3`. The II-02B V05 result remains 189/189 entries verified with no mismatch.

This erratum does not change either parent, the candidate, any scientific result, or the disposition. The original registered receipt remains preserved as filed.
