# IG-01R Instrument Qualification V01

All 42 selected RG01 files and 13 frozen kernel modules matched; four historical executables remained untouched. Toolchain: Rust/Cargo 1.96.0, Windows x86_64 MSVC release.

The actual runner's valid sink smoke wrote and verified three synthetic rows. The invalid-parent executable emitted an error, but the PowerShell wrapper treated stderr as terminating before capturing its numeric exit. The earlier Windows error 123 remains without a guessed argument cause.

Bounded tests passed for empty/absent/zero-count information, malformed streams, source binding/span controls, layout round trips, and unsupported entropy configurations. The frozen P2 span_count versus for_each_span error inconsistency was reproduced and left unchanged. Six P1-specific and one P2-specific namespace-shift control are labeled accurately.

All eight Phase B arms completed with 944 invocations and exact equality on the declared result projection. This is not full E0-E5 equivalence. Memory was capped with a Windows Job Object. Disk was a sampled stop, not an absolute quota.
