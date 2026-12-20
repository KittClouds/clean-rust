from pathlib import Path
import sys
P=Path(sys.argv[1])/"phase-h-a003"
(P/"reports").mkdir(parents=True,exist_ok=True)
atlas="""# CHIASMA F01-R Phase H - A003 Integrated Observatory

Attempt: phase-h-a003-a001  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Qualification: HOLD; no promotion or F02.

HG0-HG4 passed. HG1 refused 5/5 receipt controls. HG2 recorded 20 invalidations across m={2,4,8,16,32}, with zero stale leaks. HG3 controls and 144/144 current parity rows passed with zero mismatches. HG4 refused revoked and score-only anchors and passed cross-process checkpoint recovery.

HG5 is blocked. The 72-cell matrix covers six arms, 12 population/fanout cells, three guarded processes per population, and 576 interleaved samples per cell. Scoped warm-resident E3 total exceeded E0 in 12/12 median cells; modeled E5 total also exceeded E0 in 12/12. No favorable scoped crossover was observed.

This is not complete lifecycle economics. E1 returns a scalar allowance and unresolved status; E2 measures a support primitive, not full asynchronous cancellation; E4 uses a portfolio fixture, not a source-bound certificate; E5's rebase gate is not wired into dispatch. Retained bytes are estimates; overlapping generations, cold/file-backed acquisition, delivery, and isolated-host noise were not measured. A complete lifecycle crossover is unestablished.

The baseline manifest SHA-256 is 74a24d240de259e2acb51f348e170fe4176644a398cbd3e67067c11b420aa979. Current A003 binary identity applies only to this build. Historical A001/A002 binaries, BCI-03/V-A pins, and Living Eye V02 remain unavailable evidence. G: was unavailable and no writes were made. Target: D:\\abyss-chiasma-folded-eye-f01-r-target.
"""
(P/"reports"/"TERMINAL-ATLAS-V02.md").write_text(atlas,encoding="utf-8")
handoff="""# Scientist Handoff - CHIASMA F01-R Phase H A003

To: Myne - @Kammaria - Abyss / Our Space  
Attempt: phase-h-a003-a001  
Disposition: F01_R_PHASE_H_PARTIAL__EXPLICIT_BLOCKER  
Qualification: HOLD

H0-H4 passed. The independent verifier reports 144/144 frozen DEV/SELECT/STRESS rows with zero score, RN32, identity, sparse-update, support, or pair-winner mismatches; five current native tests pass. Receipt refusals were 5/5, summary invalidation recorded 20 events with zero stale leaks, and anchor revocation/readmission plus checkpoint recovery passed.

The measured H5 matrix completed 72 arm cells over DEV/SELECT/STRESS and fanout M={1,4,16,64}, with three guarded processes per population. On the scoped warm-resident model, E3 and modeled E5 totals were higher than E0 in all 12 population/fanout median cells. No favorable crossover appeared.

HG5 is blocked because multiple arms remain primitives or disconnected fixtures, retained memory is an estimate, and overlapping generations, cold/file-backed acquisition, evidence delivery, and isolated-host noise were not measured. This is a scoped negative result, not a complete economic frontier or universal conclusion.

No production promotion or F02 execution is authorized. Historical A001/A002 binaries, BCI-03/V-A pins, and Living Eye V02 remain unavailable evidence. Preserve all attempts and keep qualification HOLD.
"""
(P/"reports"/"SCIENTIST-HANDOFF-V02.md").write_text(handoff,encoding="utf-8")
print("reports-written")