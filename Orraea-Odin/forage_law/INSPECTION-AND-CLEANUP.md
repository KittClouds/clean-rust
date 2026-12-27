# Inspection and cleanup

Source changes are confined to Orraea-Odin/forage_law. Prior local scaffolding was adapted into standalone files. Runtime imports use local packages and Odin core. The Windows CPU sampler uses the system Kernel32 API. No external package installation, commit, push or production integration.

C:\orraea-odin-target\forage_law contains the executable, fixtures, snapshots, raw JSON, build logs, receipt, mismatch log and manifest. The manifest excludes itself and lists absolute paths. Recheck each line by comparing Get-FileHash on the path from character 66 with the first 64 characters. Preserve the target before rerunning if a historical copy is needed.

The resource receipt describes the final build script invocation. CPU covers direct measured children, peak working set is sampled per process and wall time covers that invocation. Exploratory Python checks, editing, the failed build-script invocation and subprocess trees are outside those counters. Campaign-wide resource compliance is not independently certified.

No scratch source or dependency cache is needed. No predecessor cleanup was performed. Keep the target for independent review.
