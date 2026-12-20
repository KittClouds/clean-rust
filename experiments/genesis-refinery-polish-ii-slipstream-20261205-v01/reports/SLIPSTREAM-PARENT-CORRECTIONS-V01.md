# Polish inheritance corrections — V01

This is an append-only correction record for the new Slipstream attempt. No earlier Polish report, release manifest, Library registration, measurement or erratum has been changed.

## Parent identity label

The protected Polish release manifest is `reference/parent-reports/POLISH-RELEASE-MANIFEST-V01.json`, SHA-256 `e063452852eccd668f62d3602964b3ada4a9b3d8d31ee85ea23ddaace282d4a7`.

In that manifest, `parent_release_manifest_sha256` is `0dc18f85cb8cc225098810ab1ea5dbb890915bed73a97dd2a96d421f68e4e8bd`. Direct hashing shows that value identifies `RF0102-REFERENCE-MANIFEST-V01.json`, not the Polish release manifest named by the field. The parent registered `source_sha256.parent_release_manifest` with the same value. This is a parent-reference/release-manifest naming mismatch; it does not by itself show a candidate-source mismatch. The current attempt pins both source and release identities explicitly in its own preflight and reference manifest.

## Protocol erratum fields

The inherited `POLISH-PROTOCOL-ERRATUM-01.md` contains unresolved literal placeholders: `$sha`, `$ph`, and an unexpanded PowerShell expression. The preserved repeat schedule exists at the parent workload path with SHA-256 `a88e77c3c43b318ec28f9375de3eda39fb013ffa3a152990fb4b63a01db2eaad`. The population digest stated in the source lineage is `76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef`.

The prior receipt named for `$ph` has not yet been located in the protected parent tree. No digest is substituted for it here. This correction preserves the unresolved field for follow-up against the registered artifact inventory.

## Historical regression counts

The inherited 98-versus-95 test-count difference remains unreconciled by the retained evidence. The parent’s current final configurations report 60 default and 65 A1-P feature-enabled tests. Those counts do not explain the historical difference. This attempt will inventory its own targets and test identities without rewriting the historical record.

## Slipstream final regression inventory addendum — 2026-12-05

The final Slipstream workspace command passed 64 tests with zero failures in the current target/feature configuration. A separate A1-P and logical-posting-counter integration target passed 5/5. This current inventory does not reconstruct or explain the inherited Polish 98-versus-95 count. The historical difference remains unresolved.
