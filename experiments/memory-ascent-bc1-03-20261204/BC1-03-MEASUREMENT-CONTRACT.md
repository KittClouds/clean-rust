# BC1-03 measurement contract and declared uncertainty

Frozen before the three-run release qualification. The owner-directed margin-of-error allowance applies only to descriptive speed and memory-size measurements. It does not waive byte integrity, authorization, protocol, recovery, admission, or the hard process/job cap.

## Speed

No latency threshold is registered by BC1-03. Latency is descriptive and reported per run as p50/p95/min/max with exact sample counts. Therefore a speed result cannot fail an unregistered cutoff; variation between repeats is reported, not converted into a pass criterion. Direct native dispatch and MCP round trips are separate lanes: the former excludes serialization and transport; the latter includes pipe I/O and the independent Python client's JSON parse. Their difference is not treated as a pure transport cost.

## Memory-size measurement tolerance

Read the host page size before execution. Windows working-set and commit accounting is page-granular. For an absolute sampled working-set/private-commit target, an exceedance of at most one host page is within measurement resolution. For a retained increase computed from two independently sampled medians, the tolerance is at most two host pages. Preserve and report the unadjusted readings and the target delta. A result beyond those bounds does not pass by margin of error.

The 256 MiB Job Object commit limit is enforced and has no tolerance. Exact protocol and operation admission limits, returned bytes, source hashes, revision IDs, payload digests, and database counts have no tolerance. The 100 ms sampler's sampled maximum is not an exact continuous-time peak; lifetime OS peak counters are reported separately and are not used to invent a phase-specific peak.

## Decision procedure

Evaluate all three fresh gateway runs independently. Apply the page-resolution rule only to the memory-size targets above. Do not change the workload, fixtures, target values, tolerance, or sample schedule after inspecting qualification results. Report raw values, adjusted status, counter/page resolution, and all unavailable metrics. Any integrity, authorization, transport, interruption, restoration, or hard-ceiling failure remains a hard failure regardless of measurement error.
