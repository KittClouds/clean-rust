# GE-03I inheritance for GE-05 v1

## Measured in A002

- The release Inspector completed the connected paired-fixture path in 12–13 ms in two single-process observations, one per graph provider. Each handled 133.6 KB of distinct input files, admitted 19,494 source bytes across the two synthetic document revisions, returned a 9,499-byte source slice only in explicit-permission runs, examined 200 edges, and discovered 201 states.
- External process supervision reported roughly 1.8 MB peak commit for these two fixture-only CLI calls. This is a per-invocation observation, not whole-system or steady-state memory qualification.
- The engineering campaign used about 3.16 GiB of D: growth, 0.85 GiB of supervised elapsed time, and less than 0.11 MiB of captured command output. The D: capacity concern was resolved by relocating Cargo target and temporary files.

## Open GE-05 work (not executed)

Measure full operation costs across request sizes; source and graph bytes actually read; retained and temporary memory; provider construction versus reopen; concurrent readers; generation pinning and old/new overlap; interruption and crash behavior; atomic publication; stale-input handling; and aggregate resource enforcement. The two small fixture timings do not predict those results. No lifecycle architecture was implemented under GE-03I.
