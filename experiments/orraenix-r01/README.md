# ORRÆNIX R01 · Scientist's Workbench

## Local build and launch

The adapter is a standalone Cargo workspace. It uses the sibling, pinned ORRÆA Block III crates. Build the workspace and verify its independent process tests from this directory.

```powershell
cargo test --offline --locked
cargo build --offline --locked
```

Build `phoenix-shell` in the isolated Phoenix successor worktree. The shell has its own lock file and can build without bringing the ORRÆA SQLite dependencies into the same executable.

```powershell
$env:CARGO_TARGET_DIR = 'D:\orraenix-r01-shell-target'
$env:CARGO_BUILD_JOBS = '1'
cargo build --offline --locked -p phoenix-shell --release
```

For a functional desktop build with lighter final code generation, keep the same release dependencies and use:

```powershell
cargo rustc --offline --locked -p phoenix-shell --bin phoenix-library-shell --release -- -C lto=thin -C opt-level=0 -C codegen-units=16
```

Use `scripts/Start-Orraenix.ps1` with absolute shell and worker executable paths and a new synthetic fixture directory. Use `-Smoke` to exercise the real shell provider and graph snapshot builder without opening a window. Without that switch, the script opens the inherited desktop shell with its own local manuscript workspace.

The synthetic external scientist demonstration uses the actual stdio server and two host-assigned principals.

```powershell
python scripts/scientist_demo.py D:\orraenix-r01-workspace-target\debug\orraenix-workspace.exe D:\orraenix-fresh-fixture
```

Start with [architecture](PHOENIX-R07-ARCHITECTURE.md), the [implementation and acceptance report](PHOENIX-R07-INTEGRATION-REPORT.md), or the [scientist walkthrough receipt](receipts/SCIENTIST-WORKBENCH.json).

The [numerical walkthrough](receipts/NUMERICAL-WORKBENCH.json) uses `scripts/Test-OrraenixNumerical.ps1` with the existing executable, model, and runtime from ORRÆA's pinned CPU fixture. It runs in an isolated pipe and fixture directory.
