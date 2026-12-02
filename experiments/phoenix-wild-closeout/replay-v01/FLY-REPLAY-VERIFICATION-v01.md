# Independent replay-v01 verification

**Candidate:** `wild02-preserved-replay`  
**Intake seal root:** `sha256:09cf70e848bb28424581488fb19d55964948840b62092d0f30a18ce028baea47`  
**Disposition:** `PASS WITH LIMITS`  
**Scope:** source, provenance, invented-fixture, and replay-control verification only.

No historical reference, terminal case, protected archive, WILD-03 path, model/scorer execution, or protected replay was accessed. No WILD source was edited.

## Intake and artifact pins

The seven candidate files listed in the intake receipt matched their recorded byte counts and SHA-256 values. The eighth receipt entry, `wild02-preserved-replay.exe`, was not present under the candidate directory. Chief later bound the sealed debug binary at:

```text
D:\phoenix-target-overgraph\wild02-preserved-replay-v01\debug\wild02-preserved-replay.exe
```

That file was independently verified as `2,818,048` bytes with SHA-256:

```text
db65ca8e0e2728b27e8774df0a6fe1864a9d10886d1adc6f2b3c1ed09a4994c5
```

The intake receipt itself is `2,601` bytes with SHA-256 `8c10ac76901cf5b7076569dfc635defd017b850767fee37dcf955a3cef80a580`. The synthetic receipt matched its sealed hash `f0c99ab5864ae1030d9fd551c7a8e066daa85d3fc3feea837432ce2e04395b90`.

## Independent rebuild

The candidate was rebuilt from the current pinned `Cargo.lock` without changing source:

```powershell
$env:CARGO_TARGET_DIR='D:\phoenix-target-overgraph\wild02-independent-review-v01'
cargo build --locked --offline -j 1
```

The build completed successfully. The independently rebuilt binary was `2,818,048` bytes with SHA-256:

```text
9bf6e32cb7555197ab60fa8c935f284c7c828c672a4b0c53815b76925f2dd066
```

The byte hash differs from the sealed debug binary while the size matches. This is accepted as a build-target/path-dependent difference; the source-to-binary check is therefore a successful current-source locked rebuild, not historical executable identity.

## Synthetic smoke

Command:

```powershell
python -B synthetic_smoke.py `
  'D:\phoenix-target-overgraph\wild02-independent-review-v01\debug\wild02-preserved-replay.exe'
```

Observed result:

```json
{
  "status": "PASS",
  "primary_records": 2,
  "repeat_parity": true,
  "saved_field_comparison": true,
  "existing_output_refused": true,
  "bad_hash_refused": true,
  "protected_inputs_used": false,
  "binary_sha256": "9bf6e32cb7555197ab60fa8c935f284c7c828c672a4b0c53815b76925f2dd066"
}
```

The smoke uses invented workload, witnesses, metadata, and configuration in a temporary directory. It does not read historical files. It confirms fresh-process decision determinism, create-only output behavior, input-hash refusal, saved-field projection/comparison, and detection of a deliberately changed decision.

## Source and semantic audit

### Frozen symbolic path — PASS

`src/main.rs` constructs only `HunterV2Config::pcw_omega_v2()`. It does not import the campaign entry point, split generator, fitter, terminal generator, or historical model weights. The frozen configuration checks the contract, primary ID, threshold, workload hash, and witness hash. The split manifest checks exactly one `terminal_wild` row and cross-checks workload/witness hashes and counts.

### Label/decision separation — PASS WITH LIMITS

The query metadata sidecar supplies only query ID, track, regime, and subcase. The runtime verifies coverage and track/regime consistency and constructs empty template/entity/source metadata and empty gold-edge collections. No historical judgment or decision is consumed by the replay executable. The `historical_reference.py` projector exports only query ID, track, regime, and subcase.

### Historical projection and comparison — PASS

`historical_reference.py` pins the historical JSON by SHA-256, requires the exact primary-depth field set, rejects missing or duplicate query IDs, compares the saved decision fields, reports unmatched IDs and field-level mismatch counts, and returns failure when parity is false. It refuses an existing output and refuses output paths inside the source workspace.

The compared decision fields are:

```text
family, shape, outcome, class, witness_in_pool, witness_in_menu,
complete_packed, complete_std_proxy, sufficient_claim, false_sufficiency
```

It also compares track, regime, and subcase; query identity is enforced by the key set.

### Binding and identity — PASS WITH LIMITS

Every referenced workload, witness, config, split manifest, and metadata file is read and hash-checked. Cross-file identity checks are present. However, the binding object itself is not checked against an expected hash or an allowlisted path set. The runtime trusts the caller-provided paths and hashes. Exact membership must therefore be enforced by the external Chief custody/replay binding.

Several input structs also permit unknown JSON fields because they do not use `deny_unknown_fields`. Hash binding protects the frozen bytes, but schema strictness is not complete.

### Destination containment and refusal controls — PASS

Replay refuses an existing destination, creates files with `create_new`, and rejects destinations whose parent is inside the source workspace. The Python comparison path applies the same existing-output and source-workspace containment controls. The synthetic smoke exercised both refusal paths.

### Runtime and receipt completeness — PASS WITH LIMITS

The replay receipt binds the binding hash, five input hashes, binary hash, decisions hash, metrics hash, system, split, depth, and record count. It does not bind the source/dependency closure, Cargo lock hash, build command, or a separate runtime implementation hash. Those must be carried by the external release/build receipt for protected use. The replay writes outputs sequentially rather than staging and atomically promoting a complete receipt, so an interrupted run can leave a partial destination that must be discarded by custody policy.

### Source-to-binary provenance — PASS WITH LIMITS

The independent locked offline rebuild succeeded and the synthetic smoke passed with the rebuilt binary. The candidate `Cargo.toml` depends on the current workspace path `../../phoenix-wild-02`; that dependency source closure is not included as a complete hash-bound member set in the replay-v01 intake receipt. This prevents a claim of historical source/binary identity. It does not prevent current-source functional verification.

## Decision fields that remain unavailable historically

The reviewed closure does not establish a frozen historical per-query ledger for:

- ordered selected passage IDs;
- ordered packed passage IDs;
- per-query graph decisions and accepted/rejected edge identities;
- per-query records at non-primary depths;
- historical timing parity under identical conditions.

The aggregate report and preserved final artifacts can support aggregate reconciliation once released, but they cannot substitute for those missing per-query records.

## Final assessment

`PASS WITH LIMITS` is the correct independent candidate disposition. The implementation is functionally verified on invented inputs, the symbolic path and refusal controls behave as documented, and the current source rebuild is reproducible under `--locked --offline`. Release remains conditional on Chief binding:

1. the external sealed binary location or a reviewed rebuild closure;
2. the exact approved binding members and their hashes;
3. the dependency/source identity used for the replay binary; and
4. an explicit disposition for the unavailable historical per-query fields.

No protected replay should occur until those runtime controls are bound. This result makes no claim about WILD scientific validity or about terminal exposure beyond the prior chronology review.
