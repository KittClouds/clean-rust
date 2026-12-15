# GE-03I supervisor hard-cap finding v01

The C# Windows Job Object helper compiles after one narrow repair to its exit-code interop. Its one-second timeout control terminated a sleeping child at 1,073 ms and observed 8,450,048 bytes of peak job commit under a configured 256 MiB limit.

The separate memory control does **not** qualify the commit boundary. A child PowerShell process was configured with a 128 MiB job-memory limit; `QueryInformationJobObject` read back the requested flags and limit. A 256 MiB byte-array allocation raised `OutOfMemoryException`, but the helper recorded a 325,513,216-byte peak. This is above the configured limit, so the test cannot be treated as evidence of hard containment. The earlier 512 MiB probe used an ambiguous `New-Object` form and is preserved as an invalid trigger.

The Windows API contract says `JOB_OBJECT_LIMIT_JOB_MEMORY` should make a commit request that exceeds the job-wide limit fail. The observed peak does not satisfy that contract. The helper must be investigated and the limit control repeated successfully before any Cargo build or scientific workload is launched through it. See the Microsoft documentation for [job memory limits](https://learn.microsoft.com/en-us/windows/win32/api/winnt/ns-winnt-jobobject_basic_limit_information) and [extended job limit fields](https://learn.microsoft.com/en-us/windows/win32/api/winnt/ns-winnt-jobobject_extended_limit_information).

No files were created on G: by these C: supervisor smoke checks. The required Cargo target and temporary directories were not created. This finding is not a qualification of the Inspector binary or the full resource envelope.
