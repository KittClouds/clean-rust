# DRAGONFLY-CLEAN-ROOM-PROVENANCE-V01

Campaign: `dragonfly-aho-v01` · Directive §13 · Recorded: 2026-12-06 (DA-00).

This record states what each room was exposed to. It is not a claim of formal clean-room separation, and it does not present the implementation as one.

## 1. Role statement

Directive §13 asks for a separation between a **specification room** (may inspect upstream source) and an **implementation room** (works from approved specifications, published algorithms and oracle fixtures).

**Disclosure.** Practical role separation could not be maintained in this campaign. A single operator performs DA-00 (specification), DA-01 (oracle), DA-02 (kernel) and the later phases. The operator read the Alex consumer source (repository code, which is the behavioural target and not upstream source). The operator did **not** read Daachorse upstream source in any phase of DA-00 (section 3).

The Dragonfly kernel is therefore an **independent reimplementation under a documented, non-separated process**. It is not a formally separated clean-room implementation. Any claim of independence rests on the facts recorded here and on the test evidence, not on a separation of personnel.

## 2. Exposure log, DA-00

Read or inspected by the operator:

| Material | Form of access | Purpose |
|---|---|---|
| `rust-native/phoenix/crates/phoenix-alex/src/{surface,normalize,fuzzy,lib,api,sentence}.rs` | full read of matcher-relevant ranges; blob hashes | behavioural target (repository code, not upstream) |
| `rust/phoenix/crates/phoenix-alex/src/*` | diff and blob hashes against the native tree | demonstrated correspondence |
| `phoenix-types/src/lib.rs` (`LexiconEntry`, `ScopeKey`) | excerpt | input and scope types |
| `experiments/bend-ac-00/{README.md,PROTOCOL.md,oracle/Cargo.toml,oracle/Cargo.lock}` | full read | historical protocol and pin |
| Cargo manifests and lockfiles of the repository | grep for `daachorse` | versions and checksums |
| `rust/incremental-fst/src` | grep for public signatures | Chrysalis adapter surface (DA-04) |
| The owner directive `DRAGONFLY-I-DIRECTIVE-DA-01-V01` | full read | commission |
| `cargo info daachorse@5.1.0` | crate metadata and download into the cargo registry cache | version and licence metadata (MIT OR Apache-2.0). The archive was **not extracted or read** |
| `~/.cargo/registry/cache/.../daachorse-0.4.1.crate` | sha256 only | pin identity (`96cc885f…`, equal to the lock checksum). The archive was not opened |

## 3. Not read by the operator in DA-00

- Any Daachorse source file (0.4.1 or 5.1.0), in the cargo registry or elsewhere.
- The upstream commit `7e94aa16917fd97c19f77f5791117bd1ba4018f4`. The directive names it; it was not fetched.
- The published papers in directive §11 (Aho & Corasick 1975; Kanda, Akabe & Oda 2023; Hendrian et al.). They are cited, and their content is not used to derive any source line in this phase.

**Note.** Compiling the oracle (DA-01) makes cargo extract Daachorse 0.4.1 into `~/.cargo/registry/src`. That extraction is a build side effect. The operator must not open those files, and the kernel code must not refer to them. This record will be updated if that rule is broken.

## 4. Permitted use of Daachorse

Under directive §13 (specification room), Daachorse is used as:

- a **black-box behavioural reference** (`leftmost_find_iter` with `LeftmostLongest`, compiled into the isolated oracle workspace);
- a **competitive benchmark** (the same workloads, with the same semantics and separated phases);
- a **dependency of the oracle and benchmark workspaces only**.

Daachorse is not a dependency of `dragonfly-aho`, `dragonfly-alex` or `dragonfly-chrysalis`. Those crates have no `daachorse` entry in their `Cargo.toml`, and the qualification record checks this.

## 5. Sources for the implementation

The kernel is built from:

- the behavioural contract (`contracts/DRAGONFLY-ALEX-BEHAVIORAL-CONTRACT-V01.md`) and the operating envelope;
- the oracle fixtures and the oracle's outputs (DA-01);
- the standard construction of the Aho–Corasick automaton (BFS over the trie, failure and output links) as a published algorithm. It is written from its definition, not translated from any implementation;
- the Rust standard library.

## 6. Licences

Daachorse is licensed MIT OR Apache-2.0 (from `cargo info`). The kernel copies no Daachorse code, so no attribution obligation arises from the kernel. Any future proposal to reuse upstream code directly must be recorded separately and checked against the licence (directive §13).

## 7. Statement

No Daachorse source has been copied, paraphrased or translated into any Dragonfly artifact. If a later phase breaks this, the break is recorded here as a dated entry and the affected artifact is quarantined.
