# Phoenix WILD-01 and WILD-02 preservation

The preservation snapshot contains 95 files and occupies 8,622,978 bytes. It captures the two experiment trees, including untracked source, Cargo locks, benchmark inputs, outputs, reports, and selected existing release artifacts. The manifest records the captured local Fabrique and lexical QPS dependencies and the scoped Git state. Build intermediates are excluded.

- Library seal `sha256:0ff2705c1578cd0d92e4f93fa4fa20532e4e057e05e809c3154ff98f07a9b260`
- Seal event `sha256:16d014913c5e5414949b2e8ebf5631288ca625f334bb3f0e61eed96379ff3efa`
- Archive `sha256:7bdb6ee5ab12bd4fee10f45b56e20baa21bc6904780550e940c9a06ff4bdf2db`
- Manifest `sha256:89cd5c9d5c3516565ad7c78515dc543288c688b1983cce41050d3195eb0440a9`

The Library verified the seal's two-object closure. Both archive copies passed a full membership and per-file SHA-256 readback. The second copy is on physical disk 1 at `D:/phoenix-wild-preservation/wild-01-02-v01`. The workspace is on physical disk 0. Both copies are on the same host. No off-host backup or Library restore has been verified.

The archive contains historical terminal material. Admission to Library custody did not create any reader grant. Keep the archive and its local copies out of general agent handoffs.

This is the preservation milestone. The historical compiler identity and terminal-exposure chronology remain unresolved. The failure-atlas indexing, decision-level reproduction, architectural and claim audit, Codex transfer package, and WILD-03 starting-boundary record remain open. No experimental execution, scoring, or WILD-03 work occurred during capture.
