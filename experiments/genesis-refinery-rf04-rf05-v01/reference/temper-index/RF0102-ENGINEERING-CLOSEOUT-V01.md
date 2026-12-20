# GENESIS REFINERY RF0102 · Engineering closeout

**Attempt:** `genesis-refinery-rf0102-v01`  
**Candidate:** W1-H / IDX-P1, compiled format v1  
**Disposition:** bounded engineering success; submit for independent engineering-scientist review  
**Authority:** proposed evidence only; no production or Memory Ascent authority

## Outcome

RF0102 produced a native Rust interface and portable serialized snapshot candidate. A fresh process opened the compiled file with zero source-builder calls, searched it, and resolved a requested UTF-8 byte slice through host-supplied permission and source-provider traits. The five compiled artifacts were parsed by the independent decoder. The connected S01 lifecycle runs had exact query-result digest parity.

## Acceptance answers

1. **Can native acquisition and query use one independent Rust library boundary?** Yes, through `NativeIndex`, `NativeWorkspace`, `GenerationSpec` and typed source inputs.
2. **Does open avoid source-to-index reconstruction?** Yes; builder-call instrumentation was zero on open. State is still deserialized into owned runtime structures.
3. **Are identity, configuration and coordinates retained?** Source namespace/resource, document/revision, source digest and byte length are bound in the manifest and cross-checked against the index. Query hits preserve the kernel's source binding and exact score bits.
4. **Is source access host-controlled?** Yes within this API path: the host provides a permission gate and revision provider; permission is checked before provider access and again before byte return.
5. **Is the artifact portable and checked?** It has explicit magic/version/lengths, dual section hashes, logical JSON records, range/structure validation and an independent decoder. It is not a zero-copy runtime format or signed artifact. The format avoids Rust memory-layout persistence, but execution was verified only on Windows x86-64.
6. **Was exact retrieval behavior retained?** W1-H / IDX-P1 compiled reopen passed 7,120/7,120 golden checks. W1-E / IDX-P1 source-rebuild regression passed 7,120/7,120; W1-E snapshot open is not supported.
7. **Is it economically superior?** Not established overall. Open was faster than build on the matched small fixture, while snapshot writing cost more than build. Benefits depend on reuse and scale.
8. **Were protected references preserved?** The A002 parent copy matches 324/324 pinned files. Eleven of thirteen frozen kernel modules remain byte-identical; two have additive-only snapshot plumbing, with exact parity checked as above. The original freeze manifest remains unchanged.
9. **Were dependencies kept narrow?** Yes for the audited runtime closure: 31 normal packages; no SQLite, ONNX or WGPU. Lockfile is unchanged.
10. **What is next?** Independent review and GE-05 lifecycle/economics qualification. Do not integrate with Memory Ascent or production from this disposition.

## Regression and history

Final workspace execution: 125 passed, 0 failed, 0 ignored across 31 test targets; four Refinery tests were added and no A002 test identities were removed. The parent A002 inventory was 121. Historical GE-03 V01 and GE-03C A004 reports of 98 and 95 remain unexplained. An erratum corrects this attempt's initial machine receipt, which had mistakenly emitted zero for those historical counts; the original receipt is preserved.


The W1-H/IDX-P1 compiled-reopen golden receipt and W1-E source-rebuild receipt are listed in the artifact inventory. The initial source hash freeze and all current deltas are explicit; this closeout does not claim 13/13 current byte identity.

The strict isolated release-package Clippy command returned 30 existing core diagnostics and was not clean. The diagnostics were in inherited core/kernel code; none pointed into the new Refinery-specific source modules. No frozen computation was edited to suppress them. The complete log and exit status are retained in `receipts/RF0102-RELEASE-CLIPPY-V01.log` and `.json`.

## Economics and residual work

Four warm-cache lifecycle repeats reported median build 7.176 ms, write 9.430 ms, open 3.455 ms, first post-open query 81.5 µs, and an identical query digest. This demonstrates saved activation work after persistence exists, not lower total one-shot work. Allocator-live bytes and cold-cache costs were unavailable. See `RF0102-ECONOMY-REPORT-V01.md` and `RF0102-GE05-INHERITANCE-V01.md`.

## Package and registration

The source-only release package, isolated package build, sample synthetic compiled artifact, hashes, and artifact inventory are recorded under `release/rf0102-v01/`. The Library registration outcome, canonical run key and readback hashes are recorded separately in `receipts/RF0102-LIBRARY-REGISTRATION-V01.json`. The registration is metadata-only; no source text or compiled payload is uploaded.
